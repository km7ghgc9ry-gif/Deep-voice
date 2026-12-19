#ifndef DVA_VOICE_PITCH_ENGINE_H
#define DVA_VOICE_PITCH_ENGINE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Initialize once before audio capture starts. This allocates all DSP memory.
int DVA_PitchEngineInitialize(double sampleRate);

// Thread-safe control: the requested shift is applied gradually on the render thread.
void DVA_PitchEngineSetSemitones(float semitones);

// In-place mono signed PCM16 processing. Returns 1 when processed; 0 means unchanged.
int DVA_PitchEngineProcessPCM16(int16_t *samples, uint32_t frames, double sampleRate);

int DVA_PitchEngineIsReady(void);
int DVA_PitchEngineIsTripped(void);
int DVA_PitchEngineFailureCode(void);
uint64_t DVA_PitchEngineSlowCalls(void);
uint64_t DVA_PitchEngineMaxProcessingNanos(void);
int DVA_PitchEngineInputLatencySamples(void);
int DVA_PitchEngineOutputLatencySamples(void);
uint64_t DVA_PitchEngineProcessCalls(void);
uint64_t DVA_PitchEngineProcessedFrames(void);
uint64_t DVA_PitchEngineBypassedFrames(void);

#ifdef __cplusplus
}
#endif

#endif
