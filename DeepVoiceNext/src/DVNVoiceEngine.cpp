#include "DVNVoiceEngine.h"
#include "pbshift/pbshift.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <new>

namespace {
constexpr int32_t kRequiredSampleRate = 48000;
constexpr uint32_t kPrimeBlockFrames = 256;
constexpr int32_t kMinLatencySamples = 1;
constexpr int32_t kMaxLatencySamples = kRequiredSampleRate;

struct RenderFlagGuard {
    std::atomic_flag &flag;
    ~RenderFlagGuard() {
        flag.clear(std::memory_order_release);
    }
};

static int32_t clampPitchMilli(float semitones) {
    if (!std::isfinite(semitones)) return 0;
    const float clamped = std::max(-12.0f, std::min(12.0f, semitones));
    return static_cast<int32_t>(std::lround(clamped * 1000.0f));
}
} // namespace

struct DVNVoiceEngine {
    pbshift::Stretcher stretcher;

    alignas(64) float output[DVN_VOICE_ENGINE_MAX_CALLBACK_FRAMES]{};
    alignas(64) float silence[kPrimeBlockFrames]{};

    std::atomic<bool> ready{false};
    std::atomic<int32_t> faultCode{0};
    std::atomic<int32_t> requestedPitchMilli{0};
    std::atomic_flag renderBusy = ATOMIC_FLAG_INIT;

    int32_t appliedPitchMilli = 0; // audio-render thread only
    int32_t inputLatency = 0;
    int32_t outputLatency = 0;

    std::atomic<uint64_t> processCallbacks{0};
    std::atomic<uint64_t> processedFrames{0};
    std::atomic<uint64_t> bypassedCallbacks{0};
    std::atomic<uint64_t> outputUnderruns{0};
    std::atomic<uint64_t> concurrentBypasses{0};
};

extern "C" DVNVoiceEngine *DVN_CreateVoiceEngine(
    int32_t sample_rate,
    float initial_pitch_semitones) {
    if (sample_rate != kRequiredSampleRate ||
        !std::isfinite(initial_pitch_semitones)) {
        return nullptr;
    }

    DVNVoiceEngine *engine = nullptr;
    try {
        engine = new (std::nothrow) DVNVoiceEngine();
        if (!engine) return nullptr;

        pbshift::Config config;
        config.sampleRate = kRequiredSampleRate;
        config.channels = 1;
        config.mode = pbshift::Config::Mode::Voice;
        config.tier = pbshift::Config::Tier::Live;

        engine->stretcher.configure(config);
        engine->stretcher.setTimeStretch(1.0);
        engine->stretcher.setFormantPreserve(false);

        engine->appliedPitchMilli = clampPitchMilli(initial_pitch_semitones);
        engine->requestedPitchMilli.store(engine->appliedPitchMilli,
                                          std::memory_order_relaxed);
        engine->stretcher.setPitchSemitones(
            static_cast<double>(engine->appliedPitchMilli) / 1000.0);

        engine->inputLatency = engine->stretcher.inputLatency();
        engine->outputLatency = engine->stretcher.outputLatency();
        const int64_t totalLatency =
            static_cast<int64_t>(engine->inputLatency) +
            static_cast<int64_t>(engine->outputLatency);

        if (engine->inputLatency < 0 || engine->outputLatency < 0 ||
            totalLatency < kMinLatencySamples ||
            totalLatency > kMaxLatencySamples) {
            delete engine;
            return nullptr;
        }

        // Prime exactly the upstream-reported insert latency with silence.
        // This is performed before audio capture starts, never in render().
        const float *inputChannels[1] = {engine->silence};
        int32_t remaining = static_cast<int32_t>(totalLatency);
        while (remaining > 0) {
            const int32_t count = std::min<int32_t>(
                remaining, static_cast<int32_t>(kPrimeBlockFrames));
            engine->stretcher.feed(inputChannels, count);
            remaining -= count;
        }

        engine->ready.store(true, std::memory_order_release);
        return engine;
    } catch (...) {
        delete engine;
        return nullptr;
    }
}

extern "C" int32_t DVN_SetPitchSemitones(DVNVoiceEngine *engine,
                                          float pitch_semitones) {
    if (!engine || !std::isfinite(pitch_semitones)) return 0;
    engine->requestedPitchMilli.store(clampPitchMilli(pitch_semitones),
                                      std::memory_order_release);
    return 1;
}

extern "C" int32_t DVN_ProcessMonoFloat32(DVNVoiceEngine *engine,
                                           float *samples,
                                           uint32_t frames) {
    if (!engine || !samples || frames == 0) return 0;

    if (engine->renderBusy.test_and_set(std::memory_order_acquire)) {
        engine->concurrentBypasses.fetch_add(1, std::memory_order_relaxed);
        engine->bypassedCallbacks.fetch_add(1, std::memory_order_relaxed);
        return 0;
    }
    RenderFlagGuard guard{engine->renderBusy};

    if (!engine->ready.load(std::memory_order_acquire) ||
        engine->faultCode.load(std::memory_order_acquire) != 0) {
        engine->bypassedCallbacks.fetch_add(1, std::memory_order_relaxed);
        return 0;
    }

    if (frames > DVN_VOICE_ENGINE_MAX_CALLBACK_FRAMES) {
        engine->faultCode.store(2, std::memory_order_release);
        engine->bypassedCallbacks.fetch_add(1, std::memory_order_relaxed);
        return 0;
    }

    const int32_t requestedPitch =
        engine->requestedPitchMilli.load(std::memory_order_acquire);
    if (requestedPitch != engine->appliedPitchMilli) {
        engine->stretcher.setPitchSemitones(
            static_cast<double>(requestedPitch) / 1000.0);
        engine->appliedPitchMilli = requestedPitch;
    }

    const float *inputChannels[1] = {samples};
    float *outputChannels[1] = {engine->output};

    engine->stretcher.feed(inputChannels, static_cast<int>(frames));
    const int written =
        engine->stretcher.read(outputChannels, static_cast<int>(frames));

    if (written != static_cast<int>(frames)) {
        engine->faultCode.store(1, std::memory_order_release);
        engine->outputUnderruns.fetch_add(1, std::memory_order_relaxed);
        engine->bypassedCallbacks.fetch_add(1, std::memory_order_relaxed);
        return 0; // original input remains untouched; subsequent calls fail closed
    }

    std::memcpy(samples, engine->output, sizeof(float) * frames);
    engine->processCallbacks.fetch_add(1, std::memory_order_relaxed);
    engine->processedFrames.fetch_add(frames, std::memory_order_relaxed);
    return 1;
}

extern "C" int32_t DVN_GetVoiceEngineStats(
    const DVNVoiceEngine *engine,
    DVNVoiceEngineStats *stats) {
    if (!engine || !stats) return 0;

    stats->struct_size = static_cast<uint32_t>(sizeof(*stats));
    stats->input_latency_samples = engine->inputLatency;
    stats->output_latency_samples = engine->outputLatency;
    stats->total_latency_samples =
        engine->inputLatency + engine->outputLatency;
    stats->fault_code = engine->faultCode.load(std::memory_order_relaxed);
    stats->process_callbacks =
        engine->processCallbacks.load(std::memory_order_relaxed);
    stats->processed_frames =
        engine->processedFrames.load(std::memory_order_relaxed);
    stats->bypassed_callbacks =
        engine->bypassedCallbacks.load(std::memory_order_relaxed);
    stats->output_underruns =
        engine->outputUnderruns.load(std::memory_order_relaxed);
    stats->concurrent_bypasses =
        engine->concurrentBypasses.load(std::memory_order_relaxed);
    return 1;
}

extern "C" void DVN_DestroyVoiceEngine(DVNVoiceEngine *engine) {
    // The caller must stop the Core Audio callback before destroying the engine.
    if (!engine) return;
    engine->ready.store(false, std::memory_order_release);
    delete engine;
}
