#include "RNNoiseStreamAdapter.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define TOTAL_SAMPLES 6113u

typedef struct {
    int16_t previous[DVA_RNNOISE_STREAM_FRAME_SIZE];
    uint64_t calls;
    int havePrevious;
} FakeRNNoise;

static int fake_delayed_denoiser(void *context,
                                 const int16_t *input,
                                 int16_t *output) {
    FakeRNNoise *state = (FakeRNNoise *)context;
    assert(state != NULL && input != NULL && output != NULL);

    if (!state->havePrevious) {
        memset(output, 0, DVA_RNNOISE_STREAM_FRAME_SIZE * sizeof(int16_t));
    } else {
        for (uint32_t i = 0; i < DVA_RNNOISE_STREAM_FRAME_SIZE; ++i) {
            output[i] = (int16_t)(state->previous[i] / 2);
        }
    }

    memcpy(state->previous, input,
           DVA_RNNOISE_STREAM_FRAME_SIZE * sizeof(int16_t));
    state->havePrevious = 1;
    state->calls++;
    return 1;
}

static int processor_failure(void *context,
                             const int16_t *input,
                             int16_t *output) {
    (void)context;
    (void)input;
    (void)output;
    return 0;
}

static int16_t input_sample(uint32_t index) {
    return (int16_t)((int32_t)((index * 37u) % 20001u) - 10000);
}

int main(void) {
    static const uint32_t callbackSizes[] = {128, 256, 512, 240, 1024, 1536, 4096, 64};
    int16_t original[TOTAL_SAMPLES];
    int16_t output[TOTAL_SAMPLES];
    DVA_RNNoiseStream stream;
    FakeRNNoise fake = {0};

    DVA_RNNoiseStreamInit(&stream);
    for (uint32_t i = 0; i < TOTAL_SAMPLES; ++i) {
        original[i] = input_sample(i);
    }

    uint32_t offset = 0;
    uint32_t callbackIndex = 0;
    uint64_t callbacks = 0;
    uint64_t partialCallbacks = 0;
    uint64_t completedFrames = 0;

    while (offset < TOTAL_SAMPLES) {
        const uint32_t request = callbackSizes[callbackIndex++ %
            (sizeof(callbackSizes) / sizeof(callbackSizes[0]))];
        uint32_t count = request;
        if (count > TOTAL_SAMPLES - offset) count = TOTAL_SAMPLES - offset;

        int16_t block[4096];
        assert(count <= sizeof(block) / sizeof(block[0]));
        memcpy(block, &original[offset], count * sizeof(int16_t));

        if ((count % DVA_RNNOISE_STREAM_FRAME_SIZE) != 0) partialCallbacks++;
        completedFrames += DVA_RNNoiseStreamProcess(
            &stream, block, count, fake_delayed_denoiser, &fake);
        memcpy(&output[offset], block, count * sizeof(int16_t));

        offset += count;
        callbacks++;
    }

    const uint64_t expectedFrames =
        TOTAL_SAMPLES / DVA_RNNOISE_STREAM_FRAME_SIZE;
    const uint32_t expectedPending =
        TOTAL_SAMPLES % DVA_RNNOISE_STREAM_FRAME_SIZE;

    assert(offset == TOTAL_SAMPLES);
    assert(callbacks > 1 && partialCallbacks > 0);
    assert(completedFrames == expectedFrames);
    assert(fake.calls == expectedFrames);
    assert(stream.processedFrames == expectedFrames);
    assert(stream.inputCount == expectedPending);
    assert(stream.queueOverflows == 0);
    assert(stream.queueUnderflows == 0);
    assert(stream.maximumOutputCount <= 481u);

    /* First 20 ms are expected startup latency: 10 ms assembly + 10 ms RNNoise. */
    for (uint32_t i = 0; i < DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES; ++i) {
        assert(output[i] == 0);
    }

    /* Every subsequent output sample is aligned to input 960 samples earlier. */
    for (uint32_t i = DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES;
         i < TOTAL_SAMPLES; ++i) {
        const int16_t expected = (int16_t)(original[
            i - DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES] / 2);
        assert(output[i] == expected);
    }

    /*
     * Reset must discard a partial frame and the prior model's delayed audio.
     * Run a fresh stream after reset and verify the initial delay/alignment
     * are identical and there is no sample leakage from the preceding stream.
     */
    DVA_RNNoiseStreamReset(&stream);
    memset(&fake, 0, sizeof(fake));
    assert(stream.inputCount == 0);
    assert(stream.outputCount == DVA_RNNOISE_STREAM_INITIAL_DELAY);
    assert(stream.queueOverflows == 0 && stream.queueUnderflows == 0);

    int16_t resetInput[1920];
    int16_t resetOutput[1920];
    for (uint32_t i = 0; i < 1920; ++i) resetInput[i] = input_sample(i + 9000u);
    const uint32_t resetChunks[] = {160, 320, 640, 800};
    uint32_t resetOffset = 0;
    uint32_t resetChunkIndex = 0;
    while (resetOffset < 1920) {
        uint32_t count = resetChunks[resetChunkIndex++];
        if (count > 1920u - resetOffset) count = 1920u - resetOffset;
        int16_t block[800];
        memcpy(block, &resetInput[resetOffset], count * sizeof(int16_t));
        DVA_RNNoiseStreamProcess(&stream, block, count,
                                 fake_delayed_denoiser, &fake);
        memcpy(&resetOutput[resetOffset], block, count * sizeof(int16_t));
        resetOffset += count;
    }
    for (uint32_t i = 0; i < DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES; ++i) {
        assert(resetOutput[i] == 0);
    }
    for (uint32_t i = DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES;
         i < 1920u; ++i) {
        assert(resetOutput[i] ==
               (int16_t)(resetInput[i - DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES] / 2));
    }

    /*
     * A processor failure must fall back to the raw complete frame and keep
     * sample cadence stable rather than emitting stale/uninitialized memory.
     */
    DVA_RNNoiseStreamInit(&stream);
    int16_t failureInput[1440];
    int16_t failureOutput[1440];
    for (uint32_t i = 0; i < 1440; ++i) failureInput[i] = input_sample(i + 18000u);
    DVA_RNNoiseStreamProcess(&stream, failureInput, 1440,
                             processor_failure, NULL);
    memcpy(failureOutput, failureInput, sizeof(failureOutput));
    /* Failure fallback is a raw, frame-assembled passthrough (480 samples). */
    for (uint32_t i = 0; i < DVA_RNNOISE_STREAM_INITIAL_DELAY; ++i) {
        assert(failureOutput[i] == 0);
    }
    for (uint32_t i = DVA_RNNOISE_STREAM_INITIAL_DELAY; i < 1440u; ++i) {
        assert(failureOutput[i] ==
               input_sample(i - DVA_RNNOISE_STREAM_INITIAL_DELAY + 18000u));
    }
    assert(stream.queueOverflows == 0 && stream.queueUnderflows == 0);

    puts("PASS: irregular callbacks, frame alignment, 20ms latency, clean reset, and processor-failure fallback.");
    return 0;
}
