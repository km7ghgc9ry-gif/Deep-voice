#include "VoicePitchEngine.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <chrono>
#include <cstdlib>
#include <new>
#include <vector>

static std::atomic<bool> gTrackAllocations{false};
static std::atomic<uint64_t> gAllocations{0};

void *operator new(std::size_t size) {
    if (gTrackAllocations.load(std::memory_order_relaxed)) {
        gAllocations.fetch_add(1, std::memory_order_relaxed);
    }
    if (void *ptr = std::malloc(size)) return ptr;
    throw std::bad_alloc();
}
void *operator new[](std::size_t size) {
    if (gTrackAllocations.load(std::memory_order_relaxed)) {
        gAllocations.fetch_add(1, std::memory_order_relaxed);
    }
    if (void *ptr = std::malloc(size)) return ptr;
    throw std::bad_alloc();
}
void operator delete(void *ptr) noexcept { std::free(ptr); }
void operator delete[](void *ptr) noexcept { std::free(ptr); }
#if defined(__cpp_sized_deallocation)
void operator delete(void *ptr, std::size_t) noexcept { std::free(ptr); }
void operator delete[](void *ptr, std::size_t) noexcept { std::free(ptr); }
#endif

int main() {
    constexpr double sampleRate = 48000.0;
    constexpr int framesPerCall = 480;
    constexpr int totalFrames = 96000;
    constexpr double inputFrequency = 220.0;
    constexpr float amplitude = 0.18f;

    if (DVA_PitchEngineIsReady()) {
        std::fprintf(stderr, "Pitch engine was not lazy at process start.\n");
        return 1;
    }
    int16_t beforeInit[framesPerCall];
    for (int i = 0; i < framesPerCall; ++i) beforeInit[i] = 2345;
    if (DVA_PitchEngineProcessPCM16(beforeInit, framesPerCall, sampleRate) != 0) {
        std::fprintf(stderr, "Uninitialized engine unexpectedly processed audio.\n");
        return 2;
    }
    for (int i = 0; i < framesPerCall; ++i) {
        if (beforeInit[i] != 2345) {
            std::fprintf(stderr, "Uninitialized bypass modified input.\n");
            return 3;
        }
    }

    if (!DVA_PitchEngineInitialize(sampleRate) || !DVA_PitchEngineIsReady()) {
        std::fprintf(stderr, "Pitch engine initialization failed.\n");
        return 4;
    }

    const int inputLatency = DVA_PitchEngineInputLatencySamples();
    const int outputLatency = DVA_PitchEngineOutputLatencySamples();
    if (inputLatency <= 0 || outputLatency <= 0) {
        std::fprintf(stderr, "Invalid reported latency: input=%d output=%d\n",
                     inputLatency, outputLatency);
        return 2;
    }

    DVA_PitchEngineSetSemitones(-3.0f);
    std::vector<int16_t> rendered(totalFrames);

    gAllocations.store(0, std::memory_order_relaxed);
    const auto benchmarkStart = std::chrono::steady_clock::now();
    gTrackAllocations.store(true, std::memory_order_release);
    // Exercise irregular Core Audio callback sizes, not only ideal 10 ms blocks.
    // The phase-vocoder state must remain continuous across all supported sizes.
    constexpr uint32_t callbackSizes[] = {128, 256, 480, 512, 960, 240, 1024, 1536};
    int offset = 0;
    size_t callbackIndex = 0;
    while (offset < totalFrames) {
        const uint32_t requested = callbackSizes[callbackIndex++ %
            (sizeof(callbackSizes) / sizeof(callbackSizes[0]))];
        const uint32_t frames = static_cast<uint32_t>(
            std::min<int>(static_cast<int>(requested), totalFrames - offset));
        int16_t block[4096];
        for (uint32_t i = 0; i < frames; ++i) {
            const int sampleIndex = offset + static_cast<int>(i);
            const double phase = 2.0 * 3.14159265358979323846 *
                inputFrequency * static_cast<double>(sampleIndex) / sampleRate;
            block[i] = static_cast<int16_t>(std::lrint(
                amplitude * 32767.0 * std::sin(phase)));
        }

        if (!DVA_PitchEngineProcessPCM16(block, frames, sampleRate)) {
            gTrackAllocations.store(false, std::memory_order_release);
            std::fprintf(stderr, "Pitch processing bypassed callback size %u.\\n", frames);
            return 3;
        }
        for (uint32_t i = 0; i < frames; ++i) {
            rendered[offset + static_cast<int>(i)] = block[i];
        }
        offset += static_cast<int>(frames);
    }
    gTrackAllocations.store(false, std::memory_order_release);
    const auto benchmarkEnd = std::chrono::steady_clock::now();
    const double elapsedSeconds =
        std::chrono::duration<double>(benchmarkEnd - benchmarkStart).count();
    const double realtimeFactor =
        elapsedSeconds / (static_cast<double>(totalFrames) / sampleRate);

    const uint64_t allocations = gAllocations.load(std::memory_order_relaxed);
    if (allocations != 0) {
        std::fprintf(stderr, "Real-time processing allocated %llu times.\n",
                     static_cast<unsigned long long>(allocations));
        return 4;
    }

    const int start = 30000;
    const int end = 90000;
    int risingCrossings = 0;
    for (int i = start + 1; i < end; ++i) {
        if (rendered[i - 1] <= 0 && rendered[i] > 0) ++risingCrossings;
    }
    const double measuredFrequency =
        static_cast<double>(risingCrossings) * sampleRate /
        static_cast<double>(end - start);

    double sumSquares = 0.0;
    int peak = 0;
    for (int i = start; i < end; ++i) {
        const double value = static_cast<double>(rendered[i]);
        sumSquares += value * value;
        const int magnitude = std::abs(static_cast<int>(rendered[i]));
        if (magnitude > peak) peak = magnitude;
    }
    const double rms = std::sqrt(sumSquares / static_cast<double>(end - start));
    if (measuredFrequency < 178.0 || measuredFrequency > 193.0) {
        std::fprintf(stderr, "Pitch ratio test failed: measured %.2f Hz, expected near 185 Hz.\n",
                     measuredFrequency);
        return 5;
    }
    if (rms < 500.0 || rms > 12000.0 || peak >= 32760) {
        std::fprintf(stderr, "Audio level test failed: RMS=%.1f peak=%d.\n", rms, peak);
        return 6;
    }

    // Oversized render blocks are rejected before touching the caller's PCM.
    int16_t oversized[4097];
    for (int i = 0; i < 4097; ++i) oversized[i] = 4321;
    if (DVA_PitchEngineProcessPCM16(oversized, 4097, sampleRate) != 0) {
        std::fprintf(stderr, "Oversized render block was unexpectedly processed.\n");
        return 7;
    }
    for (int i = 0; i < 4097; ++i) {
        if (oversized[i] != 4321) {
            std::fprintf(stderr, "Oversized-block bypass modified input.\n");
            return 8;
        }
    }

    if (DVA_PitchEngineIsTripped()) {
        std::fprintf(stderr, "Realtime watchdog tripped during nominal benchmark.\n");
        return 9;
    }

    // Unsupported sample rates must bypass without mutating the user's signal.
    int16_t unsupported[framesPerCall];
    for (int i = 0; i < framesPerCall; ++i) unsupported[i] = 1234;
    if (DVA_PitchEngineProcessPCM16(unsupported, framesPerCall, 44100.0) != 0) {
        std::fprintf(stderr, "Unsupported sample rate was unexpectedly processed.\n");
        return 7;
    }
    for (int i = 0; i < framesPerCall; ++i) {
        if (unsupported[i] != 1234) {
            std::fprintf(stderr, "Unsupported-rate bypass modified input.\n");
            return 8;
        }
    }

    std::printf(
        "PASS: pitch=%.2f Hz, RMS=%.1f, peak=%d, allocations=%llu, latency=%d+%d samples, realtime-factor=%.3f, max-callback=%llu us, slow-calls=%llu.\n",
        measuredFrequency, rms, peak,
        static_cast<unsigned long long>(allocations),
        inputLatency, outputLatency, realtimeFactor,
        static_cast<unsigned long long>(DVA_PitchEngineMaxProcessingNanos() / 1000),
        static_cast<unsigned long long>(DVA_PitchEngineSlowCalls()));
    return 0;
}
