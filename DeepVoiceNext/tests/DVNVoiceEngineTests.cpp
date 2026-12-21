#include "DVNVoiceEngine.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>

namespace {
constexpr int kSampleRate = 48000;
constexpr double kPi = 3.14159265358979323846;

double goertzelPower(const std::vector<float> &samples,
                     size_t start,
                     size_t count,
                     double frequency) {
    const double omega = 2.0 * kPi * frequency / kSampleRate;
    const double coefficient = 2.0 * std::cos(omega);
    double q1 = 0.0;
    double q2 = 0.0;
    const size_t end = std::min(samples.size(), start + count);
    for (size_t i = start; i < end; ++i) {
        const double q0 = static_cast<double>(samples[i]) +
                          coefficient * q1 - q2;
        q2 = q1;
        q1 = q0;
    }
    return q1 * q1 + q2 * q2 - coefficient * q1 * q2;
}

void makeVoicedSample(float *block, uint32_t frames, uint64_t offset) {
    for (uint32_t i = 0; i < frames; ++i) {
        const double t = static_cast<double>(offset + i) / kSampleRate;
        double value = 0.0;
        for (int harmonic = 1; harmonic <= 12; ++harmonic) {
            value += std::sin(2.0 * kPi * 120.0 * harmonic * t) /
                     static_cast<double>(harmonic);
        }
        value = value * 0.25 + 0.02 * std::sin(2.0 * kPi * 6100.0 * t);
        block[i] = static_cast<float>(value);
    }
}
} // namespace

int main() {
    DVNVoiceEngine *engine = DVN_CreateVoiceEngine(kSampleRate, 0.0f);
    if (!engine) {
        std::fprintf(stderr, "FAIL: engine creation/configuration/priming\n");
        return 1;
    }

    DVNVoiceEngineStats initial{};
    if (!DVN_GetVoiceEngineStats(engine, &initial) ||
        initial.total_latency_samples <= 0 ||
        initial.total_latency_samples > kSampleRate / 2) {
        std::fprintf(stderr, "FAIL: reported latency is invalid\n");
        DVN_DestroyVoiceEngine(engine);
        return 2;
    }

    constexpr uint32_t callbackSizes[] = {256, 511, 480, 960, 1024, 384, 768};
    float block[1024]{};
    std::vector<float> output;
    output.reserve(kSampleRate * 12 / 10);

    const uint64_t totalInputFrames = kSampleRate;
    uint64_t offset = 0;
    size_t callbackIndex = 0;
    bool changedPitch = false;

    while (offset < totalInputFrames) {
        const uint32_t requested = callbackSizes[
            callbackIndex++ % (sizeof(callbackSizes) / sizeof(callbackSizes[0]))];
        const uint32_t frames = static_cast<uint32_t>(
            std::min<uint64_t>(requested, totalInputFrames - offset));

        makeVoicedSample(block, frames, offset);

        if (!changedPitch && offset >= kSampleRate / 3) {
            if (!DVN_SetPitchSemitones(engine, 7.0f)) {
                std::fprintf(stderr, "FAIL: pitch control request\n");
                DVN_DestroyVoiceEngine(engine);
                return 3;
            }
            changedPitch = true;
        }

        if (!DVN_ProcessMonoFloat32(engine, block, frames)) {
            DVNVoiceEngineStats stats{};
            DVN_GetVoiceEngineStats(engine, &stats);
            std::fprintf(stderr,
                "FAIL: callback bypass at offset=%llu frames=%u fault=%d underruns=%llu\n",
                static_cast<unsigned long long>(offset), frames, stats.fault_code,
                static_cast<unsigned long long>(stats.output_underruns));
            DVN_DestroyVoiceEngine(engine);
            return 4;
        }

        output.insert(output.end(), block, block + frames);
        offset += frames;
    }

    DVNVoiceEngineStats stats{};
    if (!DVN_GetVoiceEngineStats(engine, &stats) ||
        stats.fault_code != 0 ||
        stats.output_underruns != 0 ||
        stats.processed_frames != totalInputFrames ||
        stats.process_callbacks == 0 ||
        stats.bypassed_callbacks != 0) {
        std::fprintf(stderr, "FAIL: counters/fault state inconsistent\n");
        DVN_DestroyVoiceEngine(engine);
        return 5;
    }

    const size_t analysisCount = kSampleRate / 3;
    const size_t analysisStart = output.size() - analysisCount;
    const double originalPower =
        goertzelPower(output, analysisStart, analysisCount, 120.0);
    const double shiftedPower =
        goertzelPower(output, analysisStart, analysisCount,
                      120.0 * std::pow(2.0, 7.0 / 12.0));

    // A voiced harmonic source should move its fundamental toward +7 semitones.
    // This is a coarse signal-level gate, not a subjective speech-quality score.
    if (!(shiftedPower > originalPower * 1.05)) {
        std::fprintf(stderr,
            "FAIL: pitch-shift energy did not move as expected (base=%.3e shifted=%.3e)\n",
            originalPower, shiftedPower);
        DVN_DestroyVoiceEngine(engine);
        return 6;
    }

    std::printf(
        "PASS: variable callbacks, full-buffer output, +7 semitone response; "
        "latency=%d samples (%0.2f ms), callbacks=%llu, frames=%llu\n",
        stats.total_latency_samples,
        1000.0 * static_cast<double>(stats.total_latency_samples) / kSampleRate,
        static_cast<unsigned long long>(stats.process_callbacks),
        static_cast<unsigned long long>(stats.processed_frames));

    DVN_DestroyVoiceEngine(engine);
    return 0;
}
