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

    /* Reset restores the fixed initial delay and clears any partial frame. */
    DVA_RNNoiseStreamReset(&stream);
    assert(stream.inputCount == 0);
    assert(stream.outputCount == DVA_RNNOISE_STREAM_INITIAL_DELAY);
    assert(stream.queueOverflows == 0 && stream.queueUnderflows == 0);

    puts("PASS: irregular callback sizes, exact sample continuity, 480-sample framing, 20ms latency, and safe reset.");
    return 0;
}
