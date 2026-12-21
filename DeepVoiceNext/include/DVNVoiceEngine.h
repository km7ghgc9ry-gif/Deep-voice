#ifndef DVN_VOICE_ENGINE_H
#define DVN_VOICE_ENGINE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct DVNVoiceEngine DVNVoiceEngine;

enum {
    DVN_VOICE_ENGINE_MAX_CALLBACK_FRAMES = 4096
};

typedef struct DVNVoiceEngineStats {
    uint32_t struct_size;
    int32_t input_latency_samples;
    int32_t output_latency_samples;
    int32_t total_latency_samples;
    int32_t fault_code;
    uint64_t process_callbacks;
    uint64_t processed_frames;
    uint64_t bypassed_callbacks;
    uint64_t output_underruns;
    uint64_t concurrent_bypasses;
} DVNVoiceEngineStats;

/* Create/configure/prime on a control thread, before starting audio capture.
 * The first prototype supports mono Float32 at 48 kHz only.
 * Returns NULL when configuration or priming fails.
 */
DVNVoiceEngine *DVN_CreateVoiceEngine(int32_t sample_rate,
                                      float initial_pitch_semitones);

/* Publish a pitch request from a control thread. The value is applied by the
 * render thread between feed() calls. Valid range is [-12, +12] semitones.
 */
int32_t DVN_SetPitchSemitones(DVNVoiceEngine *engine,
                              float pitch_semitones);

/* In-place mono Float32 processing. Returns 1 only when the entire callback
 * was transformed. Returns 0 on bypass/fault; in that case the input buffer
 * is left unchanged.
 *
 * Call from one serialized audio-render stream only. Never create or destroy
 * the engine from this function.
 */
int32_t DVN_ProcessMonoFloat32(DVNVoiceEngine *engine,
                               float *samples,
                               uint32_t frames);

/* Read counters on a control/diagnostics thread. */
int32_t DVN_GetVoiceEngineStats(const DVNVoiceEngine *engine,
                                DVNVoiceEngineStats *stats);

/* Call only after stopping the host audio callback. */
void DVN_DestroyVoiceEngine(DVNVoiceEngine *engine);

#ifdef __cplusplus
}
#endif

#endif
