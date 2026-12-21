#ifndef DVA_RNNOISE_STREAM_ADAPTER_H
#define DVA_RNNOISE_STREAM_ADAPTER_H

#include <stdint.h>
#include <string.h>

/*
 * RNNoise consumes 480-sample frames at 48 kHz. Its synthesis path returns
 * the preceding frame, so this adapter adds one 480-sample assembly frame
 * and preserves that synthesis latency. Total input-to-output latency is
 * 960 samples (20 ms) at 48 kHz.
 *
 * All memory is caller-owned and fixed-size. There is no allocation, locking,
 * I/O or Objective-C work in DVA_RNNoiseStreamProcess().
 */
#define DVA_RNNOISE_STREAM_FRAME_SIZE 480u
#define DVA_RNNOISE_STREAM_INITIAL_DELAY 480u
#define DVA_RNNOISE_STREAM_OUTPUT_CAPACITY 1024u
#define DVA_RNNOISE_STREAM_TOTAL_LATENCY_SAMPLES 960u

typedef int (*DVA_RNNoiseStreamFrameProcessor)(
    void *context,
    const int16_t *inputFrame,
    int16_t *outputFrame);

typedef struct {
    int16_t inputFrame[DVA_RNNOISE_STREAM_FRAME_SIZE];
    int16_t processedFrame[DVA_RNNOISE_STREAM_FRAME_SIZE];
    int16_t outputQueue[DVA_RNNOISE_STREAM_OUTPUT_CAPACITY];
    uint32_t inputCount;
    uint32_t outputRead;
    uint32_t outputWrite;
    uint32_t outputCount;
    uint32_t maximumOutputCount;
    uint64_t processedFrames;
    uint64_t queueOverflows;
    uint64_t queueUnderflows;
} DVA_RNNoiseStream;

/* Reset pipeline contents but preserve lifetime counters. */
static inline void DVA_RNNoiseStreamReset(DVA_RNNoiseStream *stream) {
    if (!stream) return;
    stream->inputCount = 0;
    stream->outputRead = 0;
    stream->outputWrite = DVA_RNNOISE_STREAM_INITIAL_DELAY;
    stream->outputCount = DVA_RNNOISE_STREAM_INITIAL_DELAY;
    stream->maximumOutputCount = DVA_RNNOISE_STREAM_INITIAL_DELAY;
    for (uint32_t i = 0; i < DVA_RNNOISE_STREAM_INITIAL_DELAY; ++i) {
        stream->outputQueue[i] = 0;
    }
}

static inline void DVA_RNNoiseStreamInit(DVA_RNNoiseStream *stream) {
    if (!stream) return;
    memset(stream, 0, sizeof(*stream));
    DVA_RNNoiseStreamReset(stream);
}

/*
 * Process arbitrary callback sizes in place. The processor is called only
 * after a complete 480-sample frame has been assembled. A failed processor
 * falls back to the raw frame, preserving stream length and frame cadence.
 */
static inline uint64_t DVA_RNNoiseStreamProcess(
    DVA_RNNoiseStream *stream,
    int16_t *samples,
    uint32_t sampleCount,
    DVA_RNNoiseStreamFrameProcessor processor,
    void *context) {
    if (!stream || !samples || sampleCount == 0 || !processor) return 0;

    uint64_t processedThisCall = 0;
    for (uint32_t i = 0; i < sampleCount; ++i) {
        stream->inputFrame[stream->inputCount++] = samples[i];

        if (stream->inputCount == DVA_RNNOISE_STREAM_FRAME_SIZE) {
            const int ok = processor(context, stream->inputFrame, stream->processedFrame);
            if (!ok) {
                memcpy(stream->processedFrame, stream->inputFrame,
                       sizeof(stream->processedFrame));
            }

            if (stream->outputCount + DVA_RNNOISE_STREAM_FRAME_SIZE >
                DVA_RNNOISE_STREAM_OUTPUT_CAPACITY) {
                /* Impossible in normal operation; fail closed and resynchronize. */
                stream->queueOverflows++;
                DVA_RNNoiseStreamReset(stream);
            }

            for (uint32_t j = 0; j < DVA_RNNOISE_STREAM_FRAME_SIZE; ++j) {
                stream->outputQueue[stream->outputWrite] = stream->processedFrame[j];
                stream->outputWrite =
                    (stream->outputWrite + 1u) % DVA_RNNOISE_STREAM_OUTPUT_CAPACITY;
                stream->outputCount++;
            }

            if (stream->outputCount > stream->maximumOutputCount) {
                stream->maximumOutputCount = stream->outputCount;
            }
            stream->inputCount = 0;
            stream->processedFrames++;
            processedThisCall++;
        }

        if (stream->outputCount > 0) {
            samples[i] = stream->outputQueue[stream->outputRead];
            stream->outputRead =
                (stream->outputRead + 1u) % DVA_RNNOISE_STREAM_OUTPUT_CAPACITY;
            stream->outputCount--;
        } else {
            /* Keep the callback length stable if an invariant is ever broken. */
            samples[i] = 0;
            stream->queueUnderflows++;
        }
    }

    return processedThisCall;
}

#endif
