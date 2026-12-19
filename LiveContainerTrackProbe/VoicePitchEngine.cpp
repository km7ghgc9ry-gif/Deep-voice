#include "VoicePitchEngine.h"
#include "signalsmith-stretch.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <new>
#include <mach/mach_time.h>

namespace {
constexpr double kSupportedSampleRate = 48000.0;
// Signalsmith's documented tonality limit preserves more high-frequency voice timbre.
constexpr double kTonalityPreservationLimitHz = 8000.0;
constexpr int kBlockSamples = 2048;
constexpr int kIntervalSamples = 480;
constexpr uint32_t kScratchSamples = 4096;
constexpr uint32_t kMaximumRenderFrames = 4096;
constexpr unsigned kSlowCallsBeforeTrip = 3;
constexpr double kRenderBudgetFraction = 0.80;

using PitchStretch = signalsmith::stretch::SignalsmithStretch<float>;

// Constructed lazily on the UI/control thread, never during dylib load.
PitchStretch *gStretch = nullptr;
std::atomic<int> gState{0}; // 0 = not initialized, 1 = initializing, 2 = ready, 3 = circuit breaker, -1 = failed
std::atomic<int> gTargetSemitonesMilli{0};
std::atomic<uint64_t> gProcessCalls{0};
std::atomic<uint64_t> gProcessedFrames{0};
std::atomic<uint64_t> gBypassedFrames{0};
std::atomic<uint64_t> gSlowCalls{0};
std::atomic<uint64_t> gMaxProcessingNanos{0};
std::atomic<uint64_t> gLastProcessingNanos{0};
std::atomic<int> gFailureCode{0};
std::atomic_flag gRenderBusy = ATOMIC_FLAG_INIT;

mach_timebase_info_data_t gTimebase = {0, 0};
int gInputLatency = 0;
int gOutputLatency = 0;
float gAppliedSemitones = 0.0f;

// All work buffers are fixed-size and preallocated before audio processing starts.
alignas(16) float gInputScratch[kScratchSamples];
alignas(16) float gOutputScratch[kScratchSamples];

inline float clampFloat(float value, float low, float high) {
    return std::max(low, std::min(high, value));
}

inline uint64_t elapsedNanos(uint64_t start, uint64_t end) {
    if (gTimebase.denom == 0) return 0;
    const double nanos = (double)(end - start) *
        (double)gTimebase.numer / (double)gTimebase.denom;
    if (!std::isfinite(nanos) || nanos < 0.0) return 0;
    return (uint64_t)nanos;
}

void atomicMaxU64(std::atomic<uint64_t> &target, uint64_t value) {
    uint64_t previous = target.load(std::memory_order_relaxed);
    while (value > previous &&
           !target.compare_exchange_weak(previous, value,
               std::memory_order_relaxed, std::memory_order_relaxed)) {
    }
}
}

extern "C" int DVA_PitchEngineInitialize(double sampleRate) {
    if (gState.load(std::memory_order_acquire) == 2) return 1;
    if (gState.load(std::memory_order_acquire) == 3 ||
        gState.load(std::memory_order_acquire) == -1) return 0;

    int expected = 0;
    if (!gState.compare_exchange_strong(expected, 1, std::memory_order_acq_rel)) {
        return gState.load(std::memory_order_acquire) == 2 ? 1 : 0;
    }

    if (!std::isfinite(sampleRate) ||
        std::fabs(sampleRate - kSupportedSampleRate) > 0.5) {
        gFailureCode.store(1, std::memory_order_relaxed);
        gState.store(-1, std::memory_order_release);
        return 0;
    }

    PitchStretch *engine = nullptr;
    try {
        // Explicit seed: avoid random_device or any platform entropy call.
        engine = new (std::nothrow) PitchStretch(0x44564137L);
        if (!engine) {
            gFailureCode.store(2, std::memory_order_relaxed);
            gState.store(-1, std::memory_order_release);
            return 0;
        }

        // 42.7 ms analysis window and 10 ms hop at 48 kHz. Split computation
        // spreads FFT work over callbacks rather than concentrating one large burst.
        engine->configure(1, kBlockSamples, kIntervalSamples, true);
        engine->setTransposeSemitones(0.0f,
            static_cast<float>(kTonalityPreservationLimitHz / kSupportedSampleRate));
        engine->setFormantSemitones(0.0f, true);
        engine->setFormantBase(0.0f);

        float initialSilence[kBlockSamples + kIntervalSamples] = {};
        float *initialChannels[1] = { initialSilence };
        engine->seek(initialChannels, engine->seekLength(), 1.0);

        gInputLatency = engine->inputLatency();
        gOutputLatency = engine->outputLatency();
        gAppliedSemitones = 0.0f;
        // Preserve the UI-selected target that may have been set before lazy init.
        gProcessCalls.store(0, std::memory_order_relaxed);
        gProcessedFrames.store(0, std::memory_order_relaxed);
        gBypassedFrames.store(0, std::memory_order_relaxed);
        gSlowCalls.store(0, std::memory_order_relaxed);
        gMaxProcessingNanos.store(0, std::memory_order_relaxed);
        gLastProcessingNanos.store(0, std::memory_order_relaxed);
        gFailureCode.store(0, std::memory_order_relaxed);
        mach_timebase_info(&gTimebase);

        // Publish the fully configured object only after every allocation and
        // setup operation has completed on this non-real-time control thread.
        gStretch = engine;
        gState.store(2, std::memory_order_release);
        return 1;
    } catch (...) {
        delete engine;
        gFailureCode.store(3, std::memory_order_relaxed);
        gState.store(-1, std::memory_order_release);
        return 0;
    }
}

extern "C" void DVA_PitchEngineSetSemitones(float semitones) {
    if (!std::isfinite(semitones)) semitones = 0.0f;
    semitones = clampFloat(semitones, -1.5f, 1.0f);
    gTargetSemitonesMilli.store(
        static_cast<int>(std::lround(semitones * 1000.0f)),
        std::memory_order_release);
}

extern "C" int DVA_PitchEngineProcessPCM16(
    int16_t *samples, uint32_t frames, double sampleRate) {
    if (!samples || frames == 0) return 0;

    if (gState.load(std::memory_order_acquire) != 2 || !gStretch) {
        gBypassedFrames.fetch_add(frames, std::memory_order_relaxed);
        return 0;
    }
    if (!std::isfinite(sampleRate) ||
        std::fabs(sampleRate - kSupportedSampleRate) > 0.5 ||
        frames > kMaximumRenderFrames) {
        gBypassedFrames.fetch_add(frames, std::memory_order_relaxed);
        gFailureCode.store(4, std::memory_order_relaxed);
        return 0;
    }

    // Multiple render threads must never enter the single-state spectral engine.
    // This is try-only: never wait, spin or lock the real-time audio thread.
    if (gRenderBusy.test_and_set(std::memory_order_acquire)) {
        gBypassedFrames.fetch_add(frames, std::memory_order_relaxed);
        return 0;
    }

    const float target =
        static_cast<float>(gTargetSemitonesMilli.load(std::memory_order_acquire)) / 1000.0f;

    if (std::fabs(target) < 0.01f) {
        gRenderBusy.clear(std::memory_order_release);
        gBypassedFrames.fetch_add(frames, std::memory_order_relaxed);
        return 0;
    }

    const uint64_t startTicks = mach_absolute_time();
    const float maxStep = std::max(0.015f, 0.12f * static_cast<float>(frames) / 480.0f);
    const float difference = target - gAppliedSemitones;
    if (std::fabs(difference) > 0.001f) {
        gAppliedSemitones += clampFloat(difference, -maxStep, maxStep);
        gStretch->setTransposeSemitones(
            gAppliedSemitones,
            static_cast<float>(kTonalityPreservationLimitHz / sampleRate));
    }

    bool processOK = true;
    try {
        // The input/output arrays are separate and sized for the entire accepted
        // render block. Do not mutate the caller's PCM until the full DSP pass ends.
        for (uint32_t i = 0; i < frames; ++i) {
            gInputScratch[i] = static_cast<float>(samples[i]) / 32768.0f;
        }

        float *inputChannels[1] = { gInputScratch };
        float *outputChannels[1] = { gOutputScratch };
        gStretch->process(inputChannels, static_cast<int>(frames),
                          outputChannels, static_cast<int>(frames));

        for (uint32_t i = 0; i < frames; ++i) {
            float value = gOutputScratch[i];
            if (!std::isfinite(value)) value = gInputScratch[i];
            gOutputScratch[i] = clampFloat(value, -0.999969f, 0.999969f);
        }
    } catch (...) {
        processOK = false;
    }

    const uint64_t elapsed = elapsedNanos(startTicks, mach_absolute_time());
    gLastProcessingNanos.store(elapsed, std::memory_order_relaxed);
    atomicMaxU64(gMaxProcessingNanos, elapsed);

    if (!processOK) {
        // Catch C++ exceptions before they can unwind through AudioUnitRender.
        // This path is a hard bypass for all future pitch callbacks.
        gFailureCode.store(5, std::memory_order_relaxed);
        gState.store(3, std::memory_order_release);
        gRenderBusy.clear(std::memory_order_release);
        gBypassedFrames.fetch_add(frames, std::memory_order_relaxed);
        return 0;
    }

    // Commit the complete processed block only after the engine has finished successfully.
    for (uint32_t i = 0; i < frames; ++i) {
        long converted = std::lrintf(gOutputScratch[i] * 32768.0f);
        if (converted > 32767) converted = 32767;
        if (converted < -32768) converted = -32768;
        samples[i] = static_cast<int16_t>(converted);
    }

    const uint64_t budgetNanos =
        (uint64_t)((double)frames * 1000000000.0 / sampleRate * kRenderBudgetFraction);
    if (budgetNanos > 0 && elapsed > budgetNanos) {
        const uint64_t slow = gSlowCalls.fetch_add(1, std::memory_order_relaxed) + 1;
        if (slow >= kSlowCallsBeforeTrip) {
            // Automatically fall back to untouched mic PCM if processing cannot
            // keep up with the device callback deadline.
            gFailureCode.store(6, std::memory_order_relaxed);
            gState.store(3, std::memory_order_release);
        }
    } else {
        gSlowCalls.store(0, std::memory_order_relaxed);
    }

    gProcessCalls.fetch_add(1, std::memory_order_relaxed);
    gProcessedFrames.fetch_add(frames, std::memory_order_relaxed);
    gRenderBusy.clear(std::memory_order_release);
    return 1;
}

extern "C" int DVA_PitchEngineIsReady(void) {
    return gState.load(std::memory_order_acquire) == 2 ? 1 : 0;
}
extern "C" int DVA_PitchEngineIsTripped(void) {
    return gState.load(std::memory_order_acquire) == 3 ? 1 : 0;
}
extern "C" int DVA_PitchEngineFailureCode(void) {
    return gFailureCode.load(std::memory_order_relaxed);
}
extern "C" uint64_t DVA_PitchEngineSlowCalls(void) {
    return gSlowCalls.load(std::memory_order_relaxed);
}
extern "C" uint64_t DVA_PitchEngineMaxProcessingNanos(void) {
    return gMaxProcessingNanos.load(std::memory_order_relaxed);
}
extern "C" int DVA_PitchEngineInputLatencySamples(void) {
    return gInputLatency;
}
extern "C" int DVA_PitchEngineOutputLatencySamples(void) {
    return gOutputLatency;
}
extern "C" uint64_t DVA_PitchEngineProcessCalls(void) {
    return gProcessCalls.load(std::memory_order_relaxed);
}
extern "C" uint64_t DVA_PitchEngineProcessedFrames(void) {
    return gProcessedFrames.load(std::memory_order_relaxed);
}
extern "C" uint64_t DVA_PitchEngineBypassedFrames(void) {
    return gBypassedFrames.load(std::memory_order_relaxed);
}
