#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFAudio/AVFAudio.h>
#import <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <math.h>
#include <stdint.h>
#include "fishhook.h"
#include "rnnoise.h"
#include "VoicePitchEngine.h"
#include "CaptureRouteGuard.h"
#include "VoiceMixerDSP.h"
#include "RNNoiseStreamAdapter.h"
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
@import ObjectiveC;
#import <stdlib.h>
#import <string.h>

@interface DVAActionTarget : NSObject
+ (instancetype)sharedTarget;
- (void)close:(UIButton *)sender;
- (void)refresh:(NSTimer *)timer;
- (void)toggleMinimize:(UIButton *)sender;
- (void)togglePitch:(UIButton *)sender;
- (void)toggleAutoClean:(UIButton *)sender;
- (void)toggleMixer:(UIButton *)sender;
- (void)mixerSliderChanged:(UISlider *)sender;
- (void)resetMixer:(UIButton *)sender;
- (void)sliderChanged:(UISlider *)sender;
- (void)selectPreset:(UIButton *)sender;
- (void)copyReport:(UIButton *)sender;
- (void)showVoiceTab:(UIButton *)sender;
- (void)movePanel:(UIPanGestureRecognizer *)gesture;
@end

static UIView *DVARootPanel;
static UILabel *DVAInfoLabel;
static UILabel *DVATitleLabel;
static UIButton *DVACopyButton;
static UIButton *DVAMinimizeButton;
static UIButton *DVACloseButton;
static UIButton *DVAPitchButton;
static UIButton *DVAAutoButton;
static UIScrollView *DVAControlScroll;
static UIScrollView *DVAMixerScroll;
static UIScrollView *DVACharacterScroll;
static UIButton *DVASettingsTabButton;
static UIButton *DVAMixerTabButton;
static UIButton *DVACharactersTabButton;
static BOOL DVACharactersTabSelected=NO,DVAMixerTabSelected=NO;
static UILabel *DVAValueLabels[6];
static UISlider *DVASliders[6];
static UILabel *DVAMixerValueLabels[8];
static UISlider *DVAMixerSliders[8];
static UIButton *DVAMixerEnableButton,*DVAMixerResetButton;
static UIButton *DVAPresetButtons[5];
static NSTimer *DVATimer;
static BOOL DVAMinimized = NO;

typedef OSStatus (*DVA_AudioUnitRenderFunction)(
    AudioUnit, AudioUnitRenderActionFlags *, const AudioTimeStamp *,
    UInt32, UInt32, AudioBufferList *);

typedef OSStatus (*DVA_AudioUnitSetPropertyFunction)(
    AudioUnit, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement,
    const void *, UInt32);

static DVA_AudioUnitRenderFunction DVA_OriginalAudioUnitRender = NULL;
static DVA_AudioUnitSetPropertyFunction DVA_OriginalAudioUnitSetProperty = NULL;

static _Atomic(uint64_t) DVA_RenderTotalCalls = 0;
static _Atomic(uint64_t) DVA_RenderBus1Calls = 0;
static _Atomic(uint64_t) DVA_RenderBus1Success = 0;
static _Atomic(uint64_t) DVA_RenderBus1Frames = 0;
static _Atomic(uint32_t) DVA_RenderBus1LastFrames = 0;
static _Atomic(uint64_t) DVA_RenderBus0Calls = 0;
static _Atomic(uint64_t) DVA_RenderBus0Success = 0;
static _Atomic(uint64_t) DVA_RenderOtherBusCalls = 0;
static _Atomic(uint64_t) DVA_RenderErrors = 0;
static _Atomic(int) DVA_RenderRebindResult = -999;
static _Atomic(int) DVA_RenderHookInstalled = 0;

static _Atomic(int) DVA_SetPropertyHookInstalled = 0;
static _Atomic(uint64_t) DVA_StreamFormatCaptureCount = 0;
static _Atomic(uintptr_t) DVA_StreamFormatUnit = 0;
static _Atomic(uintptr_t) DVA_CaptureInputEnabledUnit = 0;
static _Atomic(uintptr_t) DVA_CaptureUnit = 0;
static _Atomic(uint32_t) DVA_CaptureUnitSubtype = 0;
static _Atomic(uint64_t) DVA_CaptureUnitValidationCount = 0;
static _Atomic(uint64_t) DVA_CaptureUnitRejectedRenderCalls = 0;
static _Atomic(uint32_t) DVA_StreamFormatID = 0;
static _Atomic(uint32_t) DVA_StreamFormatFlags = 0;
static _Atomic(uint32_t) DVA_StreamBytesPerFrame = 0;
static _Atomic(uint32_t) DVA_StreamChannels = 0;
static _Atomic(uint32_t) DVA_StreamBitsPerChannel = 0;
static _Atomic(uint32_t) DVA_StreamFramesPerPacket = 0;
static _Atomic(uint64_t) DVA_StreamSampleRateBits = 0;

static _Atomic(uint64_t) DVA_FormatMatchedRenderCalls = 0;
static _Atomic(uint64_t) DVA_BufferInspectCalls = 0;
static _Atomic(uint64_t) DVA_BufferNoDataCalls = 0;
static _Atomic(uint64_t) DVA_BufferLayoutMismatchCalls = 0;
static _Atomic(uint64_t) DVA_PCM16AnalyzedBuffers = 0;
static _Atomic(uint64_t) DVA_PCM16AnalyzedSamples = 0;
static _Atomic(uint64_t) DVA_PCM16NonZeroBuffers = 0;
static _Atomic(uint64_t) DVA_PCM16QuietBuffers = 0;
static _Atomic(uint32_t) DVA_LastBufferCount = 0;
static _Atomic(uint32_t) DVA_LastBufferChannels = 0;
static _Atomic(uint32_t) DVA_LastBufferBytes = 0;
static _Atomic(uint32_t) DVA_LastRMSx10000 = 0;
static _Atomic(uint32_t) DVA_LastPeakx10000 = 0;
static _Atomic(uint32_t) DVA_MaxRMSx10000 = 0;
static _Atomic(uint32_t) DVA_MaxPeakx10000 = 0;
static _Atomic(int) DVA_DeepVoiceEnabled = 0;
static _Atomic(int) DVA_AutoCleanEnabled = 0;
static _Atomic(int) DVA_VoiceProcessingIODetected = 0;
static _Atomic(int) DVA_NativeAGCState = -1;
static _Atomic(int) DVA_NativeBypassState = -1;
static _Atomic(int) DVA_NativeBypassGetStatus = -999;
static _Atomic(int) DVA_NativeAGCGetStatus = -999;
static _Atomic(uintptr_t) DVA_VoiceProcessingUnit = 0;
static _Atomic(uint64_t) DVA_RemoteIOConfigEvents = 0;
static _Atomic(uint64_t) DVA_VoiceProcessingIOConfigEvents = 0;
static _Atomic(uint64_t) DVA_OtherIOConfigEvents = 0;

/* Independently verified RemoteIO microphone route for the Mixer only.
 * Pitch and RNNoise continue to require the strict active-VPIO route above.
 */
static _Atomic(uintptr_t) DVA_RemoteIOMixerUnit = 0;
static _Atomic(uintptr_t) DVA_RemoteIOInputEnabledUnit = 0;
static _Atomic(uintptr_t) DVA_RemoteIOStreamFormatUnit = 0;
static _Atomic(uint32_t) DVA_RemoteIOStreamFormatID = 0;
static _Atomic(uint32_t) DVA_RemoteIOStreamFormatFlags = 0;
static _Atomic(uint32_t) DVA_RemoteIOBytesPerFrame = 0;
static _Atomic(uint32_t) DVA_RemoteIOChannels = 0;
static _Atomic(uint32_t) DVA_RemoteIOBitsPerChannel = 0;
static _Atomic(uint64_t) DVA_RemoteIOSampleRateBits = 0;
static _Atomic(uint64_t) DVA_RemoteIOFormatCaptureCount = 0;
static _Atomic(uint64_t) DVA_RemoteIOMixerValidationCount = 0;
static _Atomic(uint64_t) DVA_RemoteIOMixerRenderCalls = 0;
static _Atomic(uint64_t) DVA_RemoteIOUnsupportedFormatEvents = 0;
static _Atomic(int) DVA_NativeAGCSetStatus = -999;
static _Atomic(uint32_t) DVA_PitchRatioX100000 = 86000;
static _Atomic(uint32_t) DVA_PitchStrengthX1000 = 1000;
static _Atomic(uint32_t) DVA_OutputGainX1000 = 1000;
static _Atomic(uint32_t) DVA_WarmthX1000 = 250;
static _Atomic(uint32_t) DVA_CompressorX1000 = 350;
static _Atomic(uint32_t) DVA_NoiseGateX1000 = 0;
static _Atomic(int) DVA_MixerEnabled=0;
static _Atomic(uint32_t) DVA_MixerInputGainX1000=1000,DVA_MixerBassGainX1000=1000,DVA_MixerMidGainX1000=1000,DVA_MixerTrebleGainX1000=1000;
static _Atomic(uint32_t) DVA_MixerCompressorX1000=0,DVA_MixerGateX1000=0,DVA_MixerOutputGainX1000=1000,DVA_MixerLimiterCeilingX10000=8913;
static DVA_MixerDSPState DVA_MixerState={0};
static uintptr_t DVA_MixerAudioUnit=0;
static _Atomic(uint64_t) DVA_MixerProcessedBuffers=0,DVA_MixerProcessedFrames=0,DVA_MixerLimitedSamples=0;
static _Atomic(uint64_t) DVA_MixerUnsupportedFormatBuffers=0;
static _Atomic(uint64_t) DVA_DSPClippedSamples = 0;
static _Atomic(uint64_t) DVA_GateAttenuatedFrames = 0;
static _Atomic(uint64_t) DVA_DeepVoiceProcessedBuffers = 0;
static _Atomic(uint64_t) DVA_DeepVoiceProcessedFrames = 0;

static uintptr_t DVA_CleanupAudioUnit = 0;
static double DVA_LowPassState = 0.0;
static double DVA_EnvelopeState = 0.0;
static double DVA_GateGainState = 1.0;
static double DVA_HighPassInputState = 0.0;
static double DVA_HighPassOutputState = 0.0;
static double DVA_AutoGainState = 1.0;
#define DVA_RNNOISE_FRAME_SIZE 480
static DenoiseState *DVA_RNNoiseState = NULL;
static _Atomic(int) DVA_RNNoiseReady = 0;
static _Atomic(uint64_t) DVA_RNNoiseFrames = 0;
static _Atomic(uint64_t) DVA_RNNoiseSkippedBuffers = 0;
static float DVA_RNNoiseInput[DVA_RNNOISE_FRAME_SIZE];
static float DVA_RNNoiseOutput[DVA_RNNOISE_FRAME_SIZE];
static int16_t DVA_RNNoisePreviousInput[DVA_RNNOISE_FRAME_SIZE];
static float DVA_RNNoisePreviousVAD = 0.0f;
static int DVA_RNNoiseHasPreviousFrame = 0;
static DVA_RNNoiseStream DVA_RNNoiseStreamState = {0};
static uintptr_t DVA_RNNoiseStreamUnit = 0;
static _Atomic(uint64_t) DVA_RNNoisePartialCallbacks = 0;
static _Atomic(uint64_t) DVA_RNNoiseQueueOverflows = 0;
static _Atomic(uint64_t) DVA_RNNoiseQueueUnderflows = 0;
static _Atomic(uint64_t) DVA_RNNoiseUnsupportedFormatBuffers = 0;
static _Atomic(uint32_t) DVA_RNNoisePendingSamples = 0;
static _Atomic(int) DVA_RNNoiseRecoveryRequired = 0;
static _Atomic(int) DVA_RNNoiseRecoveryAttempted = 0;
static _Atomic(int) DVA_RNNoiseRecoveryCompleted = 0;
static _Atomic(uint64_t) DVA_RNNoiseRecoveryEvents = 0;
static double DVA_RNNoiseStreamSampleRate = 0.0;
static atomic_flag DVA_DSPRenderBusy = ATOMIC_FLAG_INIT;
static _Atomic(uint64_t) DVA_DSPConcurrentBypasses = 0;
static _Atomic(uint32_t) DVA_DiagnosticsSampleCounter = 0;
static _Atomic(int) DVA_HookInstallState = 0; // 0=not installed, 1=installing, 2=ready, -1=failed

static void DVA_ResetRNNoiseStreamState(void) {
    DVA_RNNoiseStreamReset(&DVA_RNNoiseStreamState);
    memset(DVA_RNNoisePreviousInput, 0, sizeof(DVA_RNNoisePreviousInput));
    DVA_RNNoisePreviousVAD = 0.0f;
    DVA_RNNoiseHasPreviousFrame = 0;
    DVA_RNNoiseStreamUnit = 0;
    DVA_RNNoiseStreamSampleRate = 0.0;
    atomic_store_explicit(&DVA_RNNoisePendingSamples, 0, memory_order_relaxed);
}

/*
 * Realtime-safe request: stop RNNoise immediately without touching its model
 * or frame buffers. Full model reinitialization is deferred to the control
 * thread while it owns DVA_DSPRenderBusy.
 */
static void DVA_RequestRNNoiseRecovery(void) {
    int expected = 0;
    if (atomic_compare_exchange_strong_explicit(
            &DVA_RNNoiseRecoveryRequired, &expected, 1,
            memory_order_acq_rel, memory_order_relaxed)) {
        atomic_fetch_add_explicit(&DVA_RNNoiseRecoveryEvents, 1,
                                  memory_order_relaxed);
        atomic_store_explicit(&DVA_RNNoiseRecoveryAttempted, 0,
                              memory_order_relaxed);
    }
    atomic_store_explicit(&DVA_AutoCleanEnabled, 0, memory_order_release);
}

/* Only call from a control/UI thread. The flag prevents a race with render. */
static BOOL DVA_ResetRNNoisePipelineOnControlThread(BOOL resetModel) {
    if (atomic_flag_test_and_set_explicit(&DVA_DSPRenderBusy,
                                          memory_order_acquire)) return NO;

    BOOL ok = YES;
    if (resetModel) {
        ok = DVA_RNNoiseState != NULL &&
             rnnoise_init(DVA_RNNoiseState, NULL) == 0;
    }
    if (ok) {
        DVA_ResetRNNoiseStreamState();
        atomic_store_explicit(&DVA_RNNoiseRecoveryRequired, 0,
                              memory_order_release);
        atomic_store_explicit(&DVA_RNNoiseRecoveryAttempted, 0,
                              memory_order_relaxed);
    }
    atomic_flag_clear_explicit(&DVA_DSPRenderBusy, memory_order_release);
    return ok;
}

/* Timer-driven retry. A failed model init remains stopped until user retry. */
static void DVA_TryRecoverRNNoiseOnControlThread(void) {
    if (!atomic_load_explicit(&DVA_RNNoiseRecoveryRequired,
                              memory_order_acquire) ||
        atomic_load_explicit(&DVA_RNNoiseRecoveryAttempted,
                             memory_order_relaxed)) return;

    if (atomic_flag_test_and_set_explicit(&DVA_DSPRenderBusy,
                                          memory_order_acquire)) return;

    atomic_store_explicit(&DVA_RNNoiseRecoveryAttempted, 1,
                          memory_order_relaxed);
    const BOOL ok = DVA_RNNoiseState != NULL &&
                    rnnoise_init(DVA_RNNoiseState, NULL) == 0;
    if (ok) {
        DVA_ResetRNNoiseStreamState();
        atomic_store_explicit(&DVA_RNNoiseRecoveryRequired, 0,
                              memory_order_release);
        atomic_store_explicit(&DVA_RNNoiseRecoveryAttempted, 0,
                              memory_order_relaxed);
        atomic_store_explicit(&DVA_RNNoiseRecoveryCompleted, 1,
                              memory_order_release);
    }
    atomic_flag_clear_explicit(&DVA_DSPRenderBusy, memory_order_release);

    if (ok) {
        [[NSUserDefaults standardUserDefaults] setBool:NO
                                                 forKey:@"DVA.AutoClean.Enabled"];
    }
}

static int DVA_RNNoiseProcessStreamFrame(void *context,
                                         const int16_t *inputFrame,
                                         int16_t *outputFrame) {
    DenoiseState *state = (DenoiseState *)context;
    if (!state || !inputFrame || !outputFrame) return 0;

    for (UInt32 i = 0; i < DVA_RNNOISE_FRAME_SIZE; ++i) {
        DVA_RNNoiseInput[i] = (float)inputFrame[i];
    }

    float vadProbability = rnnoise_process_frame(
        state, DVA_RNNoiseOutput, DVA_RNNoiseInput);
    if (!isfinite(vadProbability)) vadProbability = 0.0f;
    if (vadProbability < 0.0f) vadProbability = 0.0f;
    if (vadProbability > 1.0f) vadProbability = 1.0f;

    /*
     * RNNoise's synthesis output corresponds to the previous 480-sample
     * frame. Blend against that matching dry frame, not the current input.
     * The first RNNoise output is its startup frame and is intentionally zero.
     */
    if (!DVA_RNNoiseHasPreviousFrame) {
        memset(outputFrame, 0, DVA_RNNOISE_FRAME_SIZE * sizeof(int16_t));
    } else {
        const float denoiseMix =
            0.38f + (1.0f - DVA_RNNoisePreviousVAD) * 0.12f;
        for (UInt32 i = 0; i < DVA_RNNOISE_FRAME_SIZE; ++i) {
            const double original = (double)DVA_RNNoisePreviousInput[i];
            double denoised = (double)DVA_RNNoiseOutput[i];
            if (!isfinite(denoised)) denoised = original;
            double value = original + (denoised - original) * (double)denoiseMix;
            if (value > 32767.0) value = 32767.0;
            if (value < -32768.0) value = -32768.0;
            outputFrame[i] = (int16_t)lrint(value);
        }
    }

    memcpy(DVA_RNNoisePreviousInput, inputFrame,
           DVA_RNNOISE_FRAME_SIZE * sizeof(int16_t));
    DVA_RNNoisePreviousVAD = vadProbability;
    DVA_RNNoiseHasPreviousFrame = 1;
    return 1;
}

static void DVA_ApplyDeepVoicePCM16(AudioUnit unit,
                                   UInt32 outputBus,
                                   UInt32 numberFrames,
                                   AudioBufferList *ioData,
                                   OSStatus status) {
    const int deepEnabled =
        atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed);
    int autoClean =
        atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed);
    if (atomic_load_explicit(&DVA_RNNoiseRecoveryRequired, memory_order_acquire)) {
        autoClean = 0;
    }
    const int mixerEnabled =
        atomic_load_explicit(&DVA_MixerEnabled, memory_order_relaxed);

    if (status != noErr || outputBus != 1 || !ioData ||
        (!deepEnabled && !autoClean && !mixerEnabled)) return;

    uintptr_t configuredUnit =
        atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire);
    if (configuredUnit == 0 || configuredUnit != (uintptr_t)unit) return;
    if (atomic_load_explicit(&DVA_CaptureUnitSubtype, memory_order_acquire) !=
        DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO) return;

    const uint32_t formatID =
        atomic_load_explicit(&DVA_StreamFormatID, memory_order_relaxed);
    const uint32_t flags =
        atomic_load_explicit(&DVA_StreamFormatFlags, memory_order_relaxed);
    const uint32_t bytesPerFrame =
        atomic_load_explicit(&DVA_StreamBytesPerFrame, memory_order_relaxed);
    const uint32_t channels =
        atomic_load_explicit(&DVA_StreamChannels, memory_order_relaxed);
    const uint32_t bits =
        atomic_load_explicit(&DVA_StreamBitsPerChannel, memory_order_relaxed);

    uint64_t sampleRateBits =
        atomic_load_explicit(&DVA_StreamSampleRateBits, memory_order_relaxed);
    double streamSampleRate = 0.0;
    memcpy(&streamSampleRate, &sampleRateBits, sizeof(streamSampleRate));

    if (autoClean && DVA_RNNoiseStreamUnit != 0 &&
        (DVA_RNNoiseStreamUnit != (uintptr_t)unit ||
         fabs(streamSampleRate - DVA_RNNoiseStreamSampleRate) >= 0.5)) {
        DVA_RequestRNNoiseRecovery();
        autoClean = 0;
    }

    const BOOL isPCM16Mono =
        formatID == kAudioFormatLinearPCM &&
        (flags & kAudioFormatFlagIsSignedInteger) != 0 &&
        (flags & kAudioFormatFlagIsPacked) != 0 &&
        (flags & kAudioFormatFlagIsBigEndian) == 0 &&
        bits == 16 && bytesPerFrame == 2 && channels == 1;
    const BOOL isFloat32Mono =
        formatID == kAudioFormatLinearPCM &&
        (flags & kAudioFormatFlagIsFloat) != 0 &&
        (flags & kAudioFormatFlagIsPacked) != 0 &&
        (flags & kAudioFormatFlagIsBigEndian) == 0 &&
        bits == 32 && bytesPerFrame == 4 && channels == 1;

    // Core Audio hosts may expose mono microphone PCM as packed SInt16 or
    // packed Float32. The mixer supports both without changing capture identity.
    if (!isPCM16Mono) {
        if (autoClean) {
            atomic_fetch_add_explicit(&DVA_RNNoiseUnsupportedFormatBuffers, 1,
                                      memory_order_relaxed);
            DVA_RequestRNNoiseRecovery();
            autoClean = 0;
        }
        if (mixerEnabled && isFloat32Mono &&
            ioData->mNumberBuffers == 1 && numberFrames > 0) {
            AudioBuffer *floatBuffer = &ioData->mBuffers[0];
            if (floatBuffer->mData && floatBuffer->mNumberChannels == 1 &&
                (uint64_t)numberFrames * sizeof(float) ==
                    (uint64_t)floatBuffer->mDataByteSize) {
                if (DVA_MixerAudioUnit != (uintptr_t)unit) {
                    DVA_MixerDSPReset(&DVA_MixerState);
                    DVA_MixerAudioUnit = (uintptr_t)unit;
                }
                const double inputGain=(double)atomic_load_explicit(&DVA_MixerInputGainX1000,memory_order_relaxed)/1000.0;
                const double bassGain=(double)atomic_load_explicit(&DVA_MixerBassGainX1000,memory_order_relaxed)/1000.0;
                const double midGain=(double)atomic_load_explicit(&DVA_MixerMidGainX1000,memory_order_relaxed)/1000.0;
                const double trebleGain=(double)atomic_load_explicit(&DVA_MixerTrebleGainX1000,memory_order_relaxed)/1000.0;
                const double compressor=(double)atomic_load_explicit(&DVA_MixerCompressorX1000,memory_order_relaxed)/1000.0;
                const double gate=(double)atomic_load_explicit(&DVA_MixerGateX1000,memory_order_relaxed)/1000.0;
                const double outputGain=(double)atomic_load_explicit(&DVA_MixerOutputGainX1000,memory_order_relaxed)/1000.0;
                const double limiter=(double)atomic_load_explicit(&DVA_MixerLimiterCeilingX10000,memory_order_relaxed)/10000.0;
                const uint64_t limited=DVA_MixerDSPProcessFloat32(
                    (float *)floatBuffer->mData,numberFrames,streamSampleRate,
                    inputGain,bassGain,midGain,trebleGain,compressor,gate,
                    outputGain,limiter,&DVA_MixerState);
                atomic_fetch_add_explicit(&DVA_MixerProcessedBuffers,1,memory_order_relaxed);
                atomic_fetch_add_explicit(&DVA_MixerProcessedFrames,numberFrames,memory_order_relaxed);
                if(limited)atomic_fetch_add_explicit(&DVA_MixerLimitedSamples,limited,memory_order_relaxed);
                return;
            }
        }
        if (mixerEnabled) atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers,1,memory_order_relaxed);
        if (autoClean) atomic_fetch_add_explicit(&DVA_RNNoiseUnsupportedFormatBuffers,1,memory_order_relaxed);
        return;
    }

    if (ioData->mNumberBuffers != 1 || numberFrames == 0 || numberFrames > 4096) {
        if (mixerEnabled) atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers,1,memory_order_relaxed);
        if (autoClean) {
            atomic_fetch_add_explicit(&DVA_RNNoiseUnsupportedFormatBuffers,1,memory_order_relaxed);
            DVA_RequestRNNoiseRecovery();
        }
        return;
    }
    AudioBuffer *buffer = &ioData->mBuffers[0];
    if (!buffer->mData || buffer->mNumberChannels != 1 ||
        (uint64_t)numberFrames * 2u != (uint64_t)buffer->mDataByteSize) {
        if (mixerEnabled) atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers,1,memory_order_relaxed);
        if (autoClean) {
            atomic_fetch_add_explicit(&DVA_RNNoiseUnsupportedFormatBuffers,1,memory_order_relaxed);
            DVA_RequestRNNoiseRecovery();
        }
        return;
    }

    int16_t *samples = (int16_t *)buffer->mData;

    // Cleanup is an independent, opt-in stage. The default pitch-only path
    // leaves the captured PCM untouched before the pitch engine receives it.
    if (autoClean) {
        const int rnnoiseReady =
            atomic_load_explicit(&DVA_RNNoiseReady, memory_order_relaxed);
        const BOOL useRNNoise =
            rnnoiseReady && fabs(streamSampleRate - 48000.0) < 0.5;

        if (useRNNoise) {
            if (DVA_RNNoiseStreamUnit != (uintptr_t)unit) {
                DVA_ResetRNNoiseStreamState();
                DVA_RNNoiseStreamUnit = (uintptr_t)unit;
                DVA_RNNoiseStreamSampleRate = streamSampleRate;
            }
            if ((numberFrames % DVA_RNNOISE_FRAME_SIZE) != 0) {
                atomic_fetch_add_explicit(&DVA_RNNoisePartialCallbacks, 1,
                                          memory_order_relaxed);
            }

            const uint64_t oldOverflows = DVA_RNNoiseStreamState.queueOverflows;
            const uint64_t oldUnderflows = DVA_RNNoiseStreamState.queueUnderflows;
            const uint64_t completed = DVA_RNNoiseStreamProcess(
                &DVA_RNNoiseStreamState, samples, numberFrames,
                DVA_RNNoiseProcessStreamFrame, DVA_RNNoiseState);
            if (completed) {
                atomic_fetch_add_explicit(&DVA_RNNoiseFrames, completed,
                                          memory_order_relaxed);
            }
            if (DVA_RNNoiseStreamState.queueOverflows > oldOverflows) {
                atomic_fetch_add_explicit(&DVA_RNNoiseQueueOverflows,
                    DVA_RNNoiseStreamState.queueOverflows - oldOverflows,
                    memory_order_relaxed);
            }
            if (DVA_RNNoiseStreamState.queueUnderflows > oldUnderflows) {
                atomic_fetch_add_explicit(&DVA_RNNoiseQueueUnderflows,
                    DVA_RNNoiseStreamState.queueUnderflows - oldUnderflows,
                    memory_order_relaxed);
            }
            atomic_store_explicit(&DVA_RNNoisePendingSamples,
                                  DVA_RNNoiseStreamState.inputCount,
                                  memory_order_relaxed);
        } else {
            if (DVA_RNNoiseStreamUnit != 0) {
                DVA_ResetRNNoiseStreamState();
            }
            atomic_fetch_add_explicit(&DVA_RNNoiseSkippedBuffers, 1,
                                      memory_order_relaxed);
        }

        // With RNNoise enabled, the streaming processor supplies its own high-pass.
        // Otherwise the lightweight 85 Hz IIR below is used.
        // These are fixed-size state variables; this path performs no allocation,
        // Objective-C messaging, file I/O or explicit locking in the render callback.
        if (DVA_CleanupAudioUnit != (uintptr_t)unit) {
            DVA_LowPassState = 0.0;
            DVA_EnvelopeState = 0.0;
            DVA_GateGainState = 1.0;
            DVA_HighPassInputState = 0.0;
            DVA_HighPassOutputState = 0.0;
            DVA_AutoGainState = 1.0;
            DVA_CleanupAudioUnit = (uintptr_t)unit;
        }

        const double outputGain =
            (double)atomic_load_explicit(&DVA_OutputGainX1000, memory_order_relaxed) / 1000.0;
        const double warmth =
            (double)atomic_load_explicit(&DVA_WarmthX1000, memory_order_relaxed) / 1000.0;
        const double compressor =
            (double)atomic_load_explicit(&DVA_CompressorX1000, memory_order_relaxed) / 1000.0;
        const double gateAmount =
            (double)atomic_load_explicit(&DVA_NoiseGateX1000, memory_order_relaxed) / 1000.0;

        const double highPassAlpha = 0.9889; // approx. 85 Hz at 48 kHz
        const double lowPassAlpha = 0.98 - (0.35 * warmth);
        const double gateThreshold = 0.0015 + (0.006 * gateAmount);
        const double compressorThreshold = 0.42 - (0.10 * compressor);
        const double compressorRatio = 1.0 + (2.0 * compressor);

        double lowPassState = DVA_LowPassState;
        double envelope = DVA_EnvelopeState;
        double gateGain = DVA_GateGainState;
        double hpInput = DVA_HighPassInputState;
        double hpOutput = DVA_HighPassOutputState;
        uint64_t clippedThisBuffer = 0;
        uint64_t gateAttenuatedThisBuffer = 0;

        for (UInt32 i = 0; i < numberFrames; i++) {
            const double raw = (double)samples[i] / 32768.0;
            double clean = raw;

            if (!useRNNoise) {
                clean = highPassAlpha * (hpOutput + raw - hpInput);
                hpInput = raw;
                hpOutput = clean;
            }

            lowPassState += lowPassAlpha * (clean - lowPassState);
            clean += (lowPassState - clean) * warmth * 0.16;

            const double magnitude = fabs(clean);
            const double envCoeff = magnitude > envelope ? 0.028 : 0.00055;
            envelope += (magnitude - envelope) * envCoeff;

            double gateTarget = 1.0;
            if (gateAmount > 0.001 && envelope < gateThreshold) gateTarget = 0.38;
            const double gateCoeff = gateTarget > gateGain ? 0.0030 : 0.00045;
            gateGain += (gateTarget - gateGain) * gateCoeff;
            clean *= gateGain;

            // Do not add a second AGC: Roblox/VoiceProcessingIO may already own it.
            if (compressor > 0.001 && envelope > compressorThreshold) {
                const double compressedEnvelope =
                    compressorThreshold +
                    (envelope - compressorThreshold) / compressorRatio;
                const double reduction = compressedEnvelope / (envelope + 1e-9);
                clean *= reduction;
            }

            clean *= outputGain;
            if (clean > 0.98) {
                clean = 0.98;
                clippedThisBuffer++;
            } else if (clean < -0.98) {
                clean = -0.98;
                clippedThisBuffer++;
            }
            if (gateGain < 0.95) gateAttenuatedThisBuffer++;
            samples[i] = (int16_t)lrint(clean * 32767.0);
        }

        DVA_LowPassState = lowPassState;
        DVA_EnvelopeState = envelope;
        DVA_GateGainState = gateGain;
        DVA_HighPassInputState = hpInput;
        DVA_HighPassOutputState = hpOutput;

        if (clippedThisBuffer > 0) {
            atomic_fetch_add_explicit(&DVA_DSPClippedSamples, clippedThisBuffer, memory_order_relaxed);
        }
        if (gateAttenuatedThisBuffer > 0) {
            atomic_fetch_add_explicit(&DVA_GateAttenuatedFrames, gateAttenuatedThisBuffer, memory_order_relaxed);
        }
    }

    // New phase-vocoder engine runs after optional cleanup. It is configured
    // before capture, uses fixed buffers, and bypasses unsupported formats safely.
    if (deepEnabled) {
        DVA_PitchEngineProcessPCM16(samples, numberFrames, streamSampleRate);
    }

    if (mixerEnabled) {
        if (DVA_MixerAudioUnit != (uintptr_t)unit) {
            DVA_MixerDSPReset(&DVA_MixerState);
            DVA_MixerAudioUnit = (uintptr_t)unit;
        }
        const double inputGain=(double)atomic_load_explicit(&DVA_MixerInputGainX1000,memory_order_relaxed)/1000.0;
        const double bassGain=(double)atomic_load_explicit(&DVA_MixerBassGainX1000,memory_order_relaxed)/1000.0;
        const double midGain=(double)atomic_load_explicit(&DVA_MixerMidGainX1000,memory_order_relaxed)/1000.0;
        const double trebleGain=(double)atomic_load_explicit(&DVA_MixerTrebleGainX1000,memory_order_relaxed)/1000.0;
        const double compressor=(double)atomic_load_explicit(&DVA_MixerCompressorX1000,memory_order_relaxed)/1000.0;
        const double gate=(double)atomic_load_explicit(&DVA_MixerGateX1000,memory_order_relaxed)/1000.0;
        const double outputGain=(double)atomic_load_explicit(&DVA_MixerOutputGainX1000,memory_order_relaxed)/1000.0;
        const double limiter=(double)atomic_load_explicit(&DVA_MixerLimiterCeilingX10000,memory_order_relaxed)/10000.0;
        const uint64_t limited=DVA_MixerDSPProcess(samples,numberFrames,streamSampleRate,
            inputGain,bassGain,midGain,trebleGain,compressor,gate,outputGain,limiter,&DVA_MixerState);
        atomic_fetch_add_explicit(&DVA_MixerProcessedBuffers,1,memory_order_relaxed);
        atomic_fetch_add_explicit(&DVA_MixerProcessedFrames,numberFrames,memory_order_relaxed);
        if(limited)atomic_fetch_add_explicit(&DVA_MixerLimitedSamples,limited,memory_order_relaxed);
    }

    atomic_fetch_add_explicit(&DVA_DeepVoiceProcessedBuffers, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&DVA_DeepVoiceProcessedFrames, numberFrames, memory_order_relaxed);
}

static void DVA_AtomicMaxU32(_Atomic(uint32_t) *target, uint32_t value) {
    uint32_t previous = atomic_load_explicit(target, memory_order_relaxed);
    while (value > previous &&
           !atomic_compare_exchange_weak_explicit(
               target, &previous, value,
               memory_order_relaxed, memory_order_relaxed)) {
    }
}

static void DVA_InspectRenderedPCM16(AudioUnit unit,
                                     UInt32 outputBus,
                                     UInt32 numberFrames,
                                     AudioBufferList *ioData,
                                     OSStatus status) {
    if (status != noErr || outputBus != 1 || !ioData) return;

    uintptr_t configuredUnit =
        atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire);
    if (configuredUnit == 0 || configuredUnit != (uintptr_t)unit) return;

    atomic_fetch_add_explicit(&DVA_FormatMatchedRenderCalls, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&DVA_BufferInspectCalls, 1, memory_order_relaxed);

    uint32_t formatID =
        atomic_load_explicit(&DVA_StreamFormatID, memory_order_relaxed);
    uint32_t formatFlags =
        atomic_load_explicit(&DVA_StreamFormatFlags, memory_order_relaxed);
    uint32_t bytesPerFrame =
        atomic_load_explicit(&DVA_StreamBytesPerFrame, memory_order_relaxed);
    uint32_t channels =
        atomic_load_explicit(&DVA_StreamChannels, memory_order_relaxed);
    uint32_t bitsPerChannel =
        atomic_load_explicit(&DVA_StreamBitsPerChannel, memory_order_relaxed);

    uint32_t bufferCount = ioData->mNumberBuffers;
    atomic_store_explicit(&DVA_LastBufferCount, bufferCount, memory_order_relaxed);

    if (bufferCount != 1 || formatID != kAudioFormatLinearPCM ||
        (formatFlags & kAudioFormatFlagIsSignedInteger) == 0 ||
        (formatFlags & kAudioFormatFlagIsPacked) == 0 ||
        (formatFlags & kAudioFormatFlagIsBigEndian) != 0 ||
        bitsPerChannel != 16 || bytesPerFrame != 2 || channels != 1) {
        atomic_fetch_add_explicit(&DVA_BufferLayoutMismatchCalls, 1, memory_order_relaxed);
        return;
    }

    AudioBuffer *buffer = &ioData->mBuffers[0];
    atomic_store_explicit(&DVA_LastBufferChannels,
                          buffer->mNumberChannels, memory_order_relaxed);
    atomic_store_explicit(&DVA_LastBufferBytes,
                          buffer->mDataByteSize, memory_order_relaxed);

    if (!buffer->mData || buffer->mNumberChannels != 1 ||
        numberFrames == 0 ||
        (uint64_t)numberFrames * (uint64_t)bytesPerFrame !=
            (uint64_t)buffer->mDataByteSize) {
        atomic_fetch_add_explicit(&DVA_BufferNoDataCalls, 1, memory_order_relaxed);
        return;
    }

    const int16_t *samples = (const int16_t *)buffer->mData;
    uint64_t sampleCount = numberFrames;
    uint64_t sumSquares = 0;
    uint32_t peak = 0;

    for (uint64_t i = 0; i < sampleCount; i++) {
        int32_t sample = (int32_t)samples[i];
        uint32_t magnitude = (uint32_t)(sample < 0 ? -sample : sample);
        if (magnitude > peak) peak = magnitude;
        sumSquares += (uint64_t)(sample * sample);
    }

    double meanSquare = (double)sumSquares / (double)sampleCount;
    double rmsNormalized = sqrt(meanSquare) / 32768.0;
    double peakNormalized = (double)peak / 32768.0;

    uint32_t rmsScaled = (uint32_t)(rmsNormalized * 10000.0 + 0.5);
    uint32_t peakScaled = (uint32_t)(peakNormalized * 10000.0 + 0.5);

    atomic_fetch_add_explicit(&DVA_PCM16AnalyzedBuffers, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&DVA_PCM16AnalyzedSamples, sampleCount, memory_order_relaxed);
    if (peak > 0) {
        atomic_fetch_add_explicit(&DVA_PCM16NonZeroBuffers, 1, memory_order_relaxed);
    }
    if (rmsNormalized < 0.001) {
        atomic_fetch_add_explicit(&DVA_PCM16QuietBuffers, 1, memory_order_relaxed);
    }

    atomic_store_explicit(&DVA_LastRMSx10000, rmsScaled, memory_order_relaxed);
    atomic_store_explicit(&DVA_LastPeakx10000, peakScaled, memory_order_relaxed);
    DVA_AtomicMaxU32(&DVA_MaxRMSx10000, rmsScaled);
    DVA_AtomicMaxU32(&DVA_MaxPeakx10000, peakScaled);
}

static void DVA_InspectNativeVoiceProcessing(AudioUnit unit) {
    AudioComponent component = AudioComponentInstanceGetComponent(unit);
    if (!component) return;

    AudioComponentDescription description = {0};
    if (AudioComponentGetDescription(component, &description) != noErr) return;

    // Inspection only. Roblox/WebRTC owns VoiceProcessingIO configuration.
    // Changing bypass or AGC from an injected tweak can conflict with the
    // application's own acoustic echo canceller and audio processing module.
    if (description.componentSubType != kAudioUnitSubType_VoiceProcessingIO) {
        atomic_store_explicit(&DVA_VoiceProcessingUnit, 0, memory_order_release);
        atomic_store_explicit(&DVA_VoiceProcessingIODetected, 0, memory_order_relaxed);
        atomic_store_explicit(&DVA_NativeAGCState, -2, memory_order_relaxed);
        atomic_store_explicit(&DVA_NativeBypassState, -2, memory_order_relaxed);
        atomic_store_explicit(&DVA_NativeBypassGetStatus, -999, memory_order_relaxed);
        atomic_store_explicit(&DVA_NativeAGCGetStatus, -999, memory_order_relaxed);
        atomic_store_explicit(&DVA_NativeAGCSetStatus, -998, memory_order_relaxed);
        return;
    }

    atomic_store_explicit(&DVA_VoiceProcessingIODetected, 1, memory_order_relaxed);
    atomic_store_explicit(&DVA_VoiceProcessingUnit, (uintptr_t)unit, memory_order_release);

    UInt32 bypass = 0;
    UInt32 bypassSize = sizeof(bypass);
    OSStatus bypassStatus = AudioUnitGetProperty(
        unit,
        kAUVoiceIOProperty_BypassVoiceProcessing,
        kAudioUnitScope_Global,
        DVA_CAPTURE_VOICE_PROCESSING_INPUT_ELEMENT,
        &bypass,
        &bypassSize);
    atomic_store_explicit(
        &DVA_NativeBypassGetStatus, (int)bypassStatus, memory_order_relaxed);
    atomic_store_explicit(
        &DVA_NativeBypassState,
        bypassStatus == noErr ? (bypass ? 1 : 0) : -1,
        memory_order_relaxed);

    UInt32 agc = 0;
    UInt32 agcSize = sizeof(agc);
    OSStatus agcStatus = AudioUnitGetProperty(
        unit,
        kAUVoiceIOProperty_VoiceProcessingEnableAGC,
        kAudioUnitScope_Global,
        DVA_CAPTURE_VOICE_PROCESSING_INPUT_ELEMENT,
        &agc,
        &agcSize);
    atomic_store_explicit(
        &DVA_NativeAGCGetStatus, (int)agcStatus, memory_order_relaxed);
    atomic_store_explicit(
        &DVA_NativeAGCState,
        agcStatus == noErr ? (agc ? 1 : 0) : -1,
        memory_order_relaxed);

    // -998 means "not changed by this tweak"; this is deliberately read-only.
    atomic_store_explicit(&DVA_NativeAGCSetStatus, -998, memory_order_relaxed);
}
// AudioUnitRender has no AudioUnitScope parameter. Establish capture identity
// from the unit component plus its explicit microphone-input EnableIO setting
// and its microphone stream format before allowing any PCM mutation.
static BOOL DVA_GetSupportedIOUnitSubtype(AudioUnit unit, uint32_t *subtypeOut) {
    AudioComponent component = AudioComponentInstanceGetComponent(unit);
    if (!component) return NO;

    AudioComponentDescription description = {0};
    if (AudioComponentGetDescription(component, &description) != noErr) return NO;

    if (description.componentType != DVA_CAPTURE_COMPONENT_TYPE_OUTPUT) {
        atomic_fetch_add_explicit(&DVA_OtherIOConfigEvents, 1, memory_order_relaxed);
        return NO;
    }
    if (description.componentSubType == DVA_CAPTURE_SUBTYPE_REMOTE_IO) {
        atomic_fetch_add_explicit(&DVA_RemoteIOConfigEvents, 1, memory_order_relaxed);
        if (subtypeOut) *subtypeOut = description.componentSubType;
        return YES; // observation only; publication below grants Mixer-only access
    }
    if (description.componentSubType != DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO) {
        atomic_fetch_add_explicit(&DVA_OtherIOConfigEvents, 1, memory_order_relaxed);
        return NO;
    }

    atomic_fetch_add_explicit(&DVA_VoiceProcessingIOConfigEvents, 1, memory_order_relaxed);
    if (subtypeOut) *subtypeOut = description.componentSubType;
    return YES;
}

static BOOL DVA_RemoteIOMixerFormatIsSupported(UInt32 formatID,
                                                UInt32 flags,
                                                UInt32 bytesPerFrame,
                                                UInt32 channels,
                                                UInt32 bitsPerChannel,
                                                double sampleRate) {
    if (formatID != kAudioFormatLinearPCM || channels != 1 ||
        !isfinite(sampleRate) || sampleRate < 8000.0 || sampleRate > 192000.0) {
        return NO;
    }
    const BOOL pcm16 =
        (flags & kAudioFormatFlagIsSignedInteger) != 0 &&
        (flags & kAudioFormatFlagIsPacked) != 0 &&
        (flags & kAudioFormatFlagIsBigEndian) == 0 &&
        bitsPerChannel == 16 && bytesPerFrame == 2;
    const BOOL float32 =
        (flags & kAudioFormatFlagIsFloat) != 0 &&
        (flags & kAudioFormatFlagIsPacked) != 0 &&
        (flags & kAudioFormatFlagIsBigEndian) == 0 &&
        bitsPerChannel == 32 && bytesPerFrame == 4;
    return pcm16 || float32;
}

static void DVA_PublishRemoteIOMixerIfValidated(AudioUnit unit) {
    const uintptr_t address = (uintptr_t)unit;
    const uintptr_t enabledUnit =
        atomic_load_explicit(&DVA_RemoteIOInputEnabledUnit, memory_order_acquire);
    const uintptr_t formatUnit =
        atomic_load_explicit(&DVA_RemoteIOStreamFormatUnit, memory_order_acquire);
    uint64_t sampleRateBits =
        atomic_load_explicit(&DVA_RemoteIOSampleRateBits, memory_order_relaxed);
    double sampleRate = 0.0;
    memcpy(&sampleRate, &sampleRateBits, sizeof(sampleRate));

    const BOOL formatSupported = DVA_RemoteIOMixerFormatIsSupported(
        atomic_load_explicit(&DVA_RemoteIOStreamFormatID, memory_order_relaxed),
        atomic_load_explicit(&DVA_RemoteIOStreamFormatFlags, memory_order_relaxed),
        atomic_load_explicit(&DVA_RemoteIOBytesPerFrame, memory_order_relaxed),
        atomic_load_explicit(&DVA_RemoteIOChannels, memory_order_relaxed),
        atomic_load_explicit(&DVA_RemoteIOBitsPerChannel, memory_order_relaxed),
        sampleRate);

    const BOOL eligible =
        enabledUnit == address && formatUnit == address && formatSupported &&
        DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 1, 0);

    if (eligible) {
        const uintptr_t currentUnit =
            atomic_load_explicit(&DVA_RemoteIOMixerUnit, memory_order_acquire);
        if (currentUnit != address) {
            atomic_store_explicit(&DVA_MixerProcessedBuffers, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_MixerProcessedFrames, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_MixerLimitedSamples, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_MixerUnsupportedFormatBuffers, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_RemoteIOMixerRenderCalls, 0, memory_order_relaxed);
        }
        atomic_store_explicit(&DVA_RemoteIOMixerUnit, address, memory_order_release);
        atomic_fetch_add_explicit(&DVA_RemoteIOMixerValidationCount, 1,
                                  memory_order_relaxed);
    } else {
        uintptr_t expected = address;
        atomic_compare_exchange_strong_explicit(
            &DVA_RemoteIOMixerUnit, &expected, 0,
            memory_order_acq_rel, memory_order_acquire);
    }
}

static void DVA_ObserveRemoteIOSetProperty(AudioUnit unit,
                                          AudioUnitPropertyID propertyID,
                                          AudioUnitScope scope,
                                          AudioUnitElement element,
                                          const void *data,
                                          UInt32 dataSize) {
    const uintptr_t address = (uintptr_t)unit;
    if (propertyID == kAudioOutputUnitProperty_EnableIO &&
        scope == kAudioUnitScope_Input && element == 1 &&
        data && dataSize >= sizeof(UInt32)) {
        UInt32 enabled = 0;
        memcpy(&enabled, data, sizeof(enabled));
        atomic_store_explicit(&DVA_RemoteIOMixerUnit, 0, memory_order_release);
        if (enabled != 0) {
            /* A newly enabled input must be paired with a fresh stream-format
             * observation for this same unit; never reuse a stale format.
             */
            atomic_store_explicit(&DVA_RemoteIOStreamFormatUnit, 0,
                                  memory_order_release);
            atomic_store_explicit(&DVA_RemoteIOInputEnabledUnit,
                                  address, memory_order_release);
        } else {
            uintptr_t expected = address;
            atomic_compare_exchange_strong_explicit(
                &DVA_RemoteIOInputEnabledUnit, &expected, 0,
                memory_order_acq_rel, memory_order_acquire);
            expected = address;
            atomic_compare_exchange_strong_explicit(
                &DVA_RemoteIOStreamFormatUnit, &expected, 0,
                memory_order_acq_rel, memory_order_acquire);
        }
        DVA_PublishRemoteIOMixerIfValidated(unit);
        return;
    }

    if (propertyID == kAudioUnitProperty_StreamFormat &&
        scope == kAudioUnitScope_Output && element == 1) {
        atomic_store_explicit(&DVA_RemoteIOMixerUnit, 0, memory_order_release);
        atomic_store_explicit(&DVA_RemoteIOStreamFormatUnit, 0, memory_order_release);
        if (!data || dataSize < sizeof(AudioStreamBasicDescription)) return;

        AudioStreamBasicDescription format = {0};
        memcpy(&format, data, sizeof(format));
        uint64_t sampleRateBits = 0;
        memcpy(&sampleRateBits, &format.mSampleRate, sizeof(sampleRateBits));

        atomic_store_explicit(&DVA_RemoteIOStreamFormatID,
                              format.mFormatID, memory_order_relaxed);
        atomic_store_explicit(&DVA_RemoteIOStreamFormatFlags,
                              format.mFormatFlags, memory_order_relaxed);
        atomic_store_explicit(&DVA_RemoteIOBytesPerFrame,
                              format.mBytesPerFrame, memory_order_relaxed);
        atomic_store_explicit(&DVA_RemoteIOChannels,
                              format.mChannelsPerFrame, memory_order_relaxed);
        atomic_store_explicit(&DVA_RemoteIOBitsPerChannel,
                              format.mBitsPerChannel, memory_order_relaxed);
        atomic_store_explicit(&DVA_RemoteIOSampleRateBits,
                              sampleRateBits, memory_order_relaxed);
        atomic_store_explicit(&DVA_RemoteIOStreamFormatUnit,
                              address, memory_order_release);
        atomic_fetch_add_explicit(&DVA_RemoteIOFormatCaptureCount, 1,
                                  memory_order_relaxed);

        double sampleRate = 0.0;
        memcpy(&sampleRate, &sampleRateBits, sizeof(sampleRate));
        if (!DVA_RemoteIOMixerFormatIsSupported(
                format.mFormatID, format.mFormatFlags, format.mBytesPerFrame,
                format.mChannelsPerFrame, format.mBitsPerChannel, sampleRate)) {
            atomic_fetch_add_explicit(&DVA_RemoteIOUnsupportedFormatEvents, 1,
                                      memory_order_relaxed);
        }
        DVA_PublishRemoteIOMixerIfValidated(unit);
    }
}

static void DVA_PublishCaptureUnitIfValidated(AudioUnit unit, uint32_t subtype) {
    const uintptr_t address = (uintptr_t)unit;
    const uintptr_t enabledUnit =
        atomic_load_explicit(&DVA_CaptureInputEnabledUnit, memory_order_acquire);
    const uintptr_t formatUnit =
        atomic_load_explicit(&DVA_StreamFormatUnit, memory_order_acquire);
    const uintptr_t voiceProcessingUnit =
        atomic_load_explicit(&DVA_VoiceProcessingUnit, memory_order_acquire);
    const int bypassState =
        atomic_load_explicit(&DVA_NativeBypassState, memory_order_acquire);
    const int voiceProcessingActive =
        (voiceProcessingUnit == address && bypassState == 0);

    if (enabledUnit == address && formatUnit == address &&
        DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            subtype, 1, 1, voiceProcessingActive)) {
        const uintptr_t currentUnit =
            atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire);
        if (currentUnit != address) {
            atomic_store_explicit(&DVA_CaptureUnit, 0, memory_order_release);
            atomic_store_explicit(&DVA_MixerProcessedBuffers, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_MixerProcessedFrames, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_MixerLimitedSamples, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_MixerUnsupportedFormatBuffers, 0, memory_order_relaxed);
        }
        atomic_store_explicit(&DVA_CaptureUnitSubtype, subtype, memory_order_relaxed);
        atomic_store_explicit(&DVA_CaptureUnit, address, memory_order_release);
        atomic_fetch_add_explicit(&DVA_CaptureUnitValidationCount, 1,
                                  memory_order_relaxed);
    } else {
        // Fail closed unless this exact unit passes the route-specific input checks.
        atomic_store_explicit(&DVA_CaptureUnit, 0, memory_order_release);
        atomic_store_explicit(&DVA_CaptureUnitSubtype, 0, memory_order_relaxed);
    }
}

static OSStatus DVA_MonitoredAudioUnitSetProperty(
    AudioUnit unit,
    AudioUnitPropertyID propertyID,
    AudioUnitScope scope,
    AudioUnitElement element,
    const void *data,
    UInt32 dataSize) {
    DVA_AudioUnitSetPropertyFunction original = DVA_OriginalAudioUnitSetProperty;
    if (!original) return kAudio_ParamError;

    OSStatus status = original(unit, propertyID, scope, element, data, dataSize);
    if (status != noErr || !unit) return status;

    const BOOL relevantProperty =
        propertyID == kAudioOutputUnitProperty_EnableIO ||
        propertyID == kAudioUnitProperty_StreamFormat ||
        propertyID == kAUVoiceIOProperty_BypassVoiceProcessing;
    if (!relevantProperty) return status;

    uint32_t subtype = 0;
    const BOOL supportedIOUnit = DVA_GetSupportedIOUnitSubtype(unit, &subtype);
    if (!supportedIOUnit) return status;

    if (subtype == DVA_CAPTURE_SUBTYPE_REMOTE_IO) {
        DVA_ObserveRemoteIOSetProperty(unit, propertyID, scope, element,
                                        data, dataSize);
        return status; // RemoteIO is never published to Pitch or RNNoise.
    }

    // Re-read the same unit after any live voice-processing bypass change.
    if (propertyID == kAUVoiceIOProperty_BypassVoiceProcessing) {
        if (subtype == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO &&
            scope == kAudioUnitScope_Global &&
            element == DVA_CAPTURE_VOICE_PROCESSING_INPUT_ELEMENT) {
            DVA_InspectNativeVoiceProcessing(unit);
            DVA_PublishCaptureUnitIfValidated(unit, subtype);
        }
        return status;
    }

    // A unit is considered a microphone-capture candidate only when the
    // platform I/O unit reports input hardware enabled on input bus 1.
    if (propertyID == kAudioOutputUnitProperty_EnableIO &&
        scope == kAudioUnitScope_Input &&
        element == 1 &&
        data &&
        dataSize >= sizeof(UInt32)) {
        UInt32 enabled = 0;
        memcpy(&enabled, data, sizeof(enabled));

        if (enabled != 0) {
            atomic_store_explicit(&DVA_CaptureInputEnabledUnit,
                                  (uintptr_t)unit, memory_order_release);
            DVA_PublishCaptureUnitIfValidated(unit, subtype);
        } else {
            uintptr_t expected = (uintptr_t)unit;
            atomic_compare_exchange_strong_explicit(
                &DVA_CaptureInputEnabledUnit, &expected, 0,
                memory_order_acq_rel, memory_order_acquire);
            if (atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire) ==
                (uintptr_t)unit) {
                atomic_store_explicit(&DVA_CaptureUnit, 0, memory_order_release);
                atomic_store_explicit(&DVA_CaptureUnitSubtype, 0, memory_order_relaxed);
            }
        }
    }

    // For RemoteIO / VoiceProcessingIO the microphone's captured stream is
    // exposed on output scope, element 1. This is configuration metadata,
    // not a Scope argument to AudioUnitRender.
    if (propertyID == kAudioUnitProperty_StreamFormat &&
        scope == kAudioUnitScope_Output &&
        element == 1 &&
        data &&
        dataSize >= sizeof(AudioStreamBasicDescription)) {
        const AudioStreamBasicDescription *format =
            (const AudioStreamBasicDescription *)data;

        if (format->mFormatID == kAudioFormatLinearPCM &&
            format->mChannelsPerFrame > 0) {
            uint64_t sampleRateBits = 0;
            memcpy(&sampleRateBits, &format->mSampleRate, sizeof(sampleRateBits));

            atomic_store_explicit(&DVA_StreamFormatID,
                                  format->mFormatID, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamFormatFlags,
                                  format->mFormatFlags, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamBytesPerFrame,
                                  format->mBytesPerFrame, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamChannels,
                                  format->mChannelsPerFrame, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamBitsPerChannel,
                                  format->mBitsPerChannel, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamFramesPerPacket,
                                  format->mFramesPerPacket, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamSampleRateBits,
                                  sampleRateBits, memory_order_relaxed);
            atomic_store_explicit(&DVA_StreamFormatUnit,
                                  (uintptr_t)unit, memory_order_release);
            atomic_fetch_add_explicit(&DVA_StreamFormatCaptureCount, 1,
                                      memory_order_relaxed);

            if (subtype == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO) {
                DVA_InspectNativeVoiceProcessing(unit);
            }
            DVA_PublishCaptureUnitIfValidated(unit, subtype);
        }
    }

    return status;
}


static void DVA_ApplyRemoteIOMixer(AudioUnit unit,
                                  UInt32 numberFrames,
                                  AudioBufferList *ioData) {
    if (!ioData || ioData->mNumberBuffers != 1 ||
        numberFrames == 0 || numberFrames > 4096) {
        atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers, 1,
                                  memory_order_relaxed);
        return;
    }

    const uint32_t formatID =
        atomic_load_explicit(&DVA_RemoteIOStreamFormatID, memory_order_relaxed);
    const uint32_t flags =
        atomic_load_explicit(&DVA_RemoteIOStreamFormatFlags, memory_order_relaxed);
    const uint32_t bytesPerFrame =
        atomic_load_explicit(&DVA_RemoteIOBytesPerFrame, memory_order_relaxed);
    const uint32_t channels =
        atomic_load_explicit(&DVA_RemoteIOChannels, memory_order_relaxed);
    const uint32_t bits =
        atomic_load_explicit(&DVA_RemoteIOBitsPerChannel, memory_order_relaxed);
    uint64_t sampleRateBits =
        atomic_load_explicit(&DVA_RemoteIOSampleRateBits, memory_order_relaxed);
    double sampleRate = 0.0;
    memcpy(&sampleRate, &sampleRateBits, sizeof(sampleRate));

    if (!DVA_RemoteIOMixerFormatIsSupported(formatID, flags, bytesPerFrame,
                                             channels, bits, sampleRate)) {
        atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers, 1,
                                  memory_order_relaxed);
        return;
    }

    AudioBuffer *buffer = &ioData->mBuffers[0];
    if (!buffer->mData || buffer->mNumberChannels != 1) {
        atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers, 1,
                                  memory_order_relaxed);
        return;
    }

    const BOOL pcm16 =
        (flags & kAudioFormatFlagIsSignedInteger) != 0 &&
        bits == 16 && bytesPerFrame == 2;
    const UInt32 expectedBytes = numberFrames * (pcm16 ? 2u : 4u);
    if ((uint64_t)expectedBytes != (uint64_t)buffer->mDataByteSize) {
        atomic_fetch_add_explicit(&DVA_MixerUnsupportedFormatBuffers, 1,
                                  memory_order_relaxed);
        return;
    }

    if (DVA_MixerAudioUnit != (uintptr_t)unit) {
        DVA_MixerDSPReset(&DVA_MixerState);
        DVA_MixerAudioUnit = (uintptr_t)unit;
    }

    const double inputGain =
        (double)atomic_load_explicit(&DVA_MixerInputGainX1000, memory_order_relaxed) / 1000.0;
    const double bassGain =
        (double)atomic_load_explicit(&DVA_MixerBassGainX1000, memory_order_relaxed) / 1000.0;
    const double midGain =
        (double)atomic_load_explicit(&DVA_MixerMidGainX1000, memory_order_relaxed) / 1000.0;
    const double trebleGain =
        (double)atomic_load_explicit(&DVA_MixerTrebleGainX1000, memory_order_relaxed) / 1000.0;
    const double compressor =
        (double)atomic_load_explicit(&DVA_MixerCompressorX1000, memory_order_relaxed) / 1000.0;
    const double gate =
        (double)atomic_load_explicit(&DVA_MixerGateX1000, memory_order_relaxed) / 1000.0;
    const double outputGain =
        (double)atomic_load_explicit(&DVA_MixerOutputGainX1000, memory_order_relaxed) / 1000.0;
    const double limiter =
        (double)atomic_load_explicit(&DVA_MixerLimiterCeilingX10000, memory_order_relaxed) / 10000.0;

    uint64_t limited = 0;
    if (pcm16) {
        limited = DVA_MixerDSPProcess((int16_t *)buffer->mData, numberFrames,
            sampleRate, inputGain, bassGain, midGain, trebleGain, compressor,
            gate, outputGain, limiter, &DVA_MixerState);
    } else {
        limited = DVA_MixerDSPProcessFloat32((float *)buffer->mData, numberFrames,
            sampleRate, inputGain, bassGain, midGain, trebleGain, compressor,
            gate, outputGain, limiter, &DVA_MixerState);
    }

    atomic_fetch_add_explicit(&DVA_MixerProcessedBuffers, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&DVA_MixerProcessedFrames, numberFrames, memory_order_relaxed);
    if (limited) {
        atomic_fetch_add_explicit(&DVA_MixerLimitedSamples, limited,
                                  memory_order_relaxed);
    }
}

static OSStatus DVA_MonitoredAudioUnitRender(
    AudioUnit unit,
    AudioUnitRenderActionFlags *actionFlags,
    const AudioTimeStamp *timeStamp,
    UInt32 outputBus,
    UInt32 numberFrames,
    AudioBufferList *ioData) {
    DVA_AudioUnitRenderFunction original = DVA_OriginalAudioUnitRender;
    if (!original) return kAudio_ParamError;

    // Always invoke the original Core Audio function exactly once and with
    // the caller's original arguments. The guard never redirects render data.
    OSStatus status = original(unit, actionFlags, timeStamp,
                               outputBus, numberFrames, ioData);
    if (status != noErr) {
        atomic_fetch_add_explicit(&DVA_RenderErrors, 1, memory_order_relaxed);
        if (atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed)) {
            DVA_RequestRNNoiseRecovery();
        }
        return status;
    }

    atomic_fetch_add_explicit(&DVA_RenderTotalCalls, 1, memory_order_relaxed);

    // For I/O units, bus 0 is playback hardware. It is counted and returned
    // untouched. Other buses are also pass-through.
    if (outputBus == 0) {
        atomic_fetch_add_explicit(&DVA_RenderBus0Calls, 1, memory_order_relaxed);
        atomic_fetch_add_explicit(&DVA_RenderBus0Success, 1, memory_order_relaxed);
        return status;
    }
    if (outputBus != 1) {
        atomic_fetch_add_explicit(&DVA_RenderOtherBusCalls, 1, memory_order_relaxed);
        return status;
    }

    atomic_fetch_add_explicit(&DVA_RenderBus1Calls, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&DVA_RenderBus1Success, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&DVA_RenderBus1Frames, numberFrames, memory_order_relaxed);
    atomic_store_explicit(&DVA_RenderBus1LastFrames, numberFrames, memory_order_relaxed);

    // RemoteIO is a separately verified Mixer-only path. It cannot enter the
    // pitch/RNNoise pipeline, whose capture identity remains strict active VPIO.
    const uintptr_t remoteMixerUnit =
        atomic_load_explicit(&DVA_RemoteIOMixerUnit, memory_order_acquire);
    if (remoteMixerUnit != 0 && remoteMixerUnit == (uintptr_t)unit) {
        atomic_fetch_add_explicit(&DVA_RemoteIOMixerRenderCalls, 1,
                                  memory_order_relaxed);
        if (!atomic_load_explicit(&DVA_MixerEnabled, memory_order_relaxed)) {
            return status;
        }
        if (atomic_flag_test_and_set_explicit(&DVA_DSPRenderBusy,
                                              memory_order_acquire)) {
            atomic_fetch_add_explicit(&DVA_DSPConcurrentBypasses, 1,
                                      memory_order_relaxed);
            return status;
        }
        DVA_ApplyRemoteIOMixer(unit, numberFrames, ioData);
        atomic_flag_clear_explicit(&DVA_DSPRenderBusy, memory_order_release);
        return status;
    }

    // Hard capture identity check. Pitch and RNNoise remain limited to the exact
    // VoiceProcessingIO instance with a positively confirmed active processor.
    const uintptr_t captureUnit =
        atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire);
    if (captureUnit == 0 || captureUnit != (uintptr_t)unit) {
        atomic_fetch_add_explicit(&DVA_CaptureUnitRejectedRenderCalls, 1,
                                  memory_order_relaxed);
        return status;
    }

    // No DSP or buffer inspection unless a control was explicitly enabled.
    const int deepEnabled =
        atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed);
    const int autoClean =
        atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed);
    const int mixerEnabled =
        atomic_load_explicit(&DVA_MixerEnabled, memory_order_relaxed);
    if (!deepEnabled && !autoClean && !mixerEnabled) return status;

    // Shared RNNoise/STFT state is single-instance. Never wait if Core Audio
    // unexpectedly invokes two capture callbacks concurrently.
    if (atomic_flag_test_and_set_explicit(&DVA_DSPRenderBusy, memory_order_acquire)) {
        atomic_fetch_add_explicit(&DVA_DSPConcurrentBypasses, 1, memory_order_relaxed);
        if (autoClean &&
            atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_acquire)) {
            DVA_RequestRNNoiseRecovery();
        }
        return status;
    }

    // Diagnostics are sampled sparingly, not on every real-time callback.
    const uint32_t sampleIndex =
        atomic_fetch_add_explicit(&DVA_DiagnosticsSampleCounter, 1, memory_order_relaxed);
    if ((sampleIndex & 63u) == 0u) {
        DVA_InspectRenderedPCM16(unit, outputBus, numberFrames, ioData, status);
    }

    DVA_ApplyDeepVoicePCM16(unit, outputBus, numberFrames, ioData, status);
    atomic_flag_clear_explicit(&DVA_DSPRenderBusy, memory_order_release);
    return status;
}

static BOOL DVA_InstallAudioUnitRenderMonitor(void) {
    if (atomic_load_explicit(&DVA_HookInstallState, memory_order_acquire) == 2) return YES;
    int expected = 0;
    if (!atomic_compare_exchange_strong_explicit(
            &DVA_HookInstallState, &expected, 1,
            memory_order_acq_rel, memory_order_acquire)) {
        return expected == 2;
    }

    struct rebinding bindings[2] = {
        {
            "AudioUnitRender",
            (void *)DVA_MonitoredAudioUnitRender,
            (void **)&DVA_OriginalAudioUnitRender
        },
        {
            "AudioUnitSetProperty",
            (void *)DVA_MonitoredAudioUnitSetProperty,
            (void **)&DVA_OriginalAudioUnitSetProperty
        }
    };

    const int result = rebind_symbols(bindings, 2);
    atomic_store_explicit(&DVA_RenderRebindResult, result, memory_order_relaxed);

    const BOOL renderReady = DVA_OriginalAudioUnitRender != NULL;
    const BOOL propertyReady = DVA_OriginalAudioUnitSetProperty != NULL;
    atomic_store_explicit(&DVA_RenderHookInstalled, renderReady, memory_order_relaxed);
    atomic_store_explicit(&DVA_SetPropertyHookInstalled, propertyReady, memory_order_relaxed);

    const BOOL ready = (result >= 0) && renderReady && propertyReady;
    atomic_store_explicit(&DVA_HookInstallState, ready ? 2 : -1, memory_order_release);
    return ready;
}

static BOOL DVA_EnsurePitchEngineReady(void) {
    return DVA_PitchEngineIsReady() || DVA_PitchEngineInitialize(48000.0);
}

static BOOL DVA_EnsureRNNoiseReady(void) {
    if (atomic_load_explicit(&DVA_RNNoiseReady, memory_order_acquire)) return YES;
    if (!DVA_RNNoiseState) DVA_RNNoiseState = rnnoise_create(NULL);
    const BOOL ready = DVA_RNNoiseState != NULL;
    atomic_store_explicit(&DVA_RNNoiseReady, ready ? 1 : 0, memory_order_release);
    return ready;
}

// Called by a user action on the control thread. Any model reset takes the
// same nonblocking render guard as the audio callback before touching state.
static BOOL DVA_PrepareAudioEffect(BOOL needsPitch, BOOL needsCleanup) {
    if (needsPitch && !DVA_EnsurePitchEngineReady()) return NO;
    if (needsCleanup) {
        if (!DVA_EnsureRNNoiseReady()) return NO;
        const BOOL alreadyReady =
            atomic_load_explicit(&DVA_RNNoiseReady, memory_order_acquire) != 0;
        if (!DVA_ResetRNNoisePipelineOnControlThread(alreadyReady)) return NO;
    }
    return DVA_InstallAudioUnitRenderMonitor();
}

static NSString *DVA_AudioUnitRenderActivityReport(void) {
    int renderInstalled =
        atomic_load_explicit(&DVA_RenderHookInstalled, memory_order_relaxed);
    int setPropertyInstalled =
        atomic_load_explicit(&DVA_SetPropertyHookInstalled, memory_order_relaxed);
    int bindResult =
        atomic_load_explicit(&DVA_RenderRebindResult, memory_order_relaxed);

    uint64_t total = atomic_load_explicit(&DVA_RenderTotalCalls, memory_order_relaxed);
    uint64_t bus1 = atomic_load_explicit(&DVA_RenderBus1Calls, memory_order_relaxed);
    uint64_t bus1OK = atomic_load_explicit(&DVA_RenderBus1Success, memory_order_relaxed);
    uint64_t bus1Frames = atomic_load_explicit(&DVA_RenderBus1Frames, memory_order_relaxed);
    uint32_t bus1Last = atomic_load_explicit(&DVA_RenderBus1LastFrames, memory_order_relaxed);
    uint64_t bus0 = atomic_load_explicit(&DVA_RenderBus0Calls, memory_order_relaxed);
    uint64_t bus0OK = atomic_load_explicit(&DVA_RenderBus0Success, memory_order_relaxed);
    uint64_t other = atomic_load_explicit(&DVA_RenderOtherBusCalls, memory_order_relaxed);
    uint64_t errors = atomic_load_explicit(&DVA_RenderErrors, memory_order_relaxed);
    uintptr_t captureUnit = atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire);
    uintptr_t inputEnabledUnit = atomic_load_explicit(&DVA_CaptureInputEnabledUnit, memory_order_relaxed);
    uintptr_t remoteMixerUnit = atomic_load_explicit(&DVA_RemoteIOMixerUnit, memory_order_acquire);
    uintptr_t remoteInputEnabledUnit = atomic_load_explicit(&DVA_RemoteIOInputEnabledUnit, memory_order_acquire);
    uintptr_t remoteFormatUnit = atomic_load_explicit(&DVA_RemoteIOStreamFormatUnit, memory_order_acquire);
    uint32_t captureSubtype = atomic_load_explicit(&DVA_CaptureUnitSubtype, memory_order_relaxed);
    uint64_t captureValidations = atomic_load_explicit(&DVA_CaptureUnitValidationCount, memory_order_relaxed);
    uint64_t remoteValidations = atomic_load_explicit(&DVA_RemoteIOMixerValidationCount, memory_order_relaxed);
    uint64_t remoteRenderCalls = atomic_load_explicit(&DVA_RemoteIOMixerRenderCalls, memory_order_relaxed);
    uint64_t remoteUnsupportedFormats = atomic_load_explicit(&DVA_RemoteIOUnsupportedFormatEvents, memory_order_relaxed);
    uint64_t captureRejected = atomic_load_explicit(&DVA_CaptureUnitRejectedRenderCalls, memory_order_relaxed);
    uint64_t remoteConfigEvents =
        atomic_load_explicit(&DVA_RemoteIOConfigEvents, memory_order_relaxed);
    uint64_t vpioConfigEvents =
        atomic_load_explicit(&DVA_VoiceProcessingIOConfigEvents, memory_order_relaxed);
    uint64_t otherConfigEvents =
        atomic_load_explicit(&DVA_OtherIOConfigEvents, memory_order_relaxed);

    uint64_t formatCaptures =
        atomic_load_explicit(&DVA_StreamFormatCaptureCount, memory_order_relaxed);
    uint32_t formatID =
        atomic_load_explicit(&DVA_StreamFormatID, memory_order_relaxed);
    uint32_t formatFlags =
        atomic_load_explicit(&DVA_StreamFormatFlags, memory_order_relaxed);
    uint32_t bytesPerFrame =
        atomic_load_explicit(&DVA_StreamBytesPerFrame, memory_order_relaxed);
    uint32_t channels =
        atomic_load_explicit(&DVA_StreamChannels, memory_order_relaxed);
    uint32_t bitsPerChannel =
        atomic_load_explicit(&DVA_StreamBitsPerChannel, memory_order_relaxed);
    uint32_t framesPerPacket =
        atomic_load_explicit(&DVA_StreamFramesPerPacket, memory_order_relaxed);
    uint64_t sampleRateBits =
        atomic_load_explicit(&DVA_StreamSampleRateBits, memory_order_relaxed);
    double sampleRate = 0.0;
    memcpy(&sampleRate, &sampleRateBits, sizeof(sampleRate));

    /* Prefer the isolated RemoteIO format when reporting a verified mic path. */
    if (remoteFormatUnit != 0 && remoteFormatUnit == remoteInputEnabledUnit) {
        formatCaptures = atomic_load_explicit(&DVA_RemoteIOFormatCaptureCount, memory_order_relaxed);
        formatID = atomic_load_explicit(&DVA_RemoteIOStreamFormatID, memory_order_relaxed);
        formatFlags = atomic_load_explicit(&DVA_RemoteIOStreamFormatFlags, memory_order_relaxed);
        bytesPerFrame = atomic_load_explicit(&DVA_RemoteIOBytesPerFrame, memory_order_relaxed);
        channels = atomic_load_explicit(&DVA_RemoteIOChannels, memory_order_relaxed);
        bitsPerChannel = atomic_load_explicit(&DVA_RemoteIOBitsPerChannel, memory_order_relaxed);
        sampleRateBits = atomic_load_explicit(&DVA_RemoteIOSampleRateBits, memory_order_relaxed);
        memcpy(&sampleRate, &sampleRateBits, sizeof(sampleRate));
    }

    NSString *captureStatus = captureUnit ? @"VPIO validated" :
        (remoteMixerUnit ? @"RemoteIO mixer-only validated" : @"not validated");
    uint32_t displayedSubtype = captureUnit ? captureSubtype :
        (remoteMixerUnit ? DVA_CAPTURE_SUBTYPE_REMOTE_IO : captureSubtype);
    NSString *remoteMixerStatus = remoteMixerUnit
        ? @"validated: Mixer only; AEC not guaranteed"
        : @"not validated";
    NSString *remoteFormatStatus = (remoteFormatUnit != 0 &&
        remoteFormatUnit == remoteInputEnabledUnit)
        ? @"captured" : @"not captured";

    BOOL signedPCM = (formatFlags & kAudioFormatFlagIsSignedInteger) != 0;
    BOOL packedPCM = (formatFlags & kAudioFormatFlagIsPacked) != 0;
    BOOL bigEndian = (formatFlags & kAudioFormatFlagIsBigEndian) != 0;
    NSString *formatName = @"not captured";
    if (formatCaptures > 0) {
        if (formatID == kAudioFormatLinearPCM && signedPCM && packedPCM &&
            bitsPerChannel == 16 && channels == 1 && bytesPerFrame == 2 &&
            !bigEndian) {
            formatName = @"Linear PCM, signed 16-bit, packed, mono, little-endian";
        } else if (formatID == kAudioFormatLinearPCM) {
            formatName = [NSString stringWithFormat:
                @"Linear PCM (flags=0x%08x, bits=%u, channels=%u, bytes/frame=%u)",
                formatFlags, bitsPerChannel, channels, bytesPerFrame];
        } else {
            formatName = [NSString stringWithFormat:@"format ID=0x%08x", formatID];
        }
    }

    uint64_t matchedRenders =
        atomic_load_explicit(&DVA_FormatMatchedRenderCalls, memory_order_relaxed);
    uint64_t inspected =
        atomic_load_explicit(&DVA_BufferInspectCalls, memory_order_relaxed);
    uint64_t noData =
        atomic_load_explicit(&DVA_BufferNoDataCalls, memory_order_relaxed);
    uint64_t layoutMismatch =
        atomic_load_explicit(&DVA_BufferLayoutMismatchCalls, memory_order_relaxed);
    uint64_t analyzed =
        atomic_load_explicit(&DVA_PCM16AnalyzedBuffers, memory_order_relaxed);
    uint64_t analyzedSamples =
        atomic_load_explicit(&DVA_PCM16AnalyzedSamples, memory_order_relaxed);
    uint64_t nonZero =
        atomic_load_explicit(&DVA_PCM16NonZeroBuffers, memory_order_relaxed);
    uint64_t quiet =
        atomic_load_explicit(&DVA_PCM16QuietBuffers, memory_order_relaxed);
    uint32_t bufferCount =
        atomic_load_explicit(&DVA_LastBufferCount, memory_order_relaxed);
    uint32_t bufferChannels =
        atomic_load_explicit(&DVA_LastBufferChannels, memory_order_relaxed);
    uint32_t bufferBytes =
        atomic_load_explicit(&DVA_LastBufferBytes, memory_order_relaxed);
    uint32_t lastRMS =
        atomic_load_explicit(&DVA_LastRMSx10000, memory_order_relaxed);
    uint32_t lastPeak =
        atomic_load_explicit(&DVA_LastPeakx10000, memory_order_relaxed);
    uint32_t maxRMS =
        atomic_load_explicit(&DVA_MaxRMSx10000, memory_order_relaxed);
    uint32_t maxPeak =
        atomic_load_explicit(&DVA_MaxPeakx10000, memory_order_relaxed);
    int deepVoiceEnabled =
        atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed);
    uint64_t deepVoiceBuffers =
        atomic_load_explicit(&DVA_DeepVoiceProcessedBuffers, memory_order_relaxed);
    uint64_t deepVoiceFrames =
        atomic_load_explicit(&DVA_DeepVoiceProcessedFrames, memory_order_relaxed);
    double pitchRatio =
        (double)atomic_load_explicit(&DVA_PitchRatioX100000, memory_order_relaxed) / 100000.0;
    double wetMix =
        (double)atomic_load_explicit(&DVA_PitchStrengthX1000, memory_order_relaxed) / 1000.0;
    double outputGain =
        (double)atomic_load_explicit(&DVA_OutputGainX1000, memory_order_relaxed) / 1000.0;
    double warmth =
        (double)atomic_load_explicit(&DVA_WarmthX1000, memory_order_relaxed) / 1000.0;
    double compressor =
        (double)atomic_load_explicit(&DVA_CompressorX1000, memory_order_relaxed) / 1000.0;
    double gateAmount =
        (double)atomic_load_explicit(&DVA_NoiseGateX1000, memory_order_relaxed) / 1000.0;
    uint64_t clipped =
        atomic_load_explicit(&DVA_DSPClippedSamples, memory_order_relaxed);
    uint64_t gateAttenuated =
        atomic_load_explicit(&DVA_GateAttenuatedFrames, memory_order_relaxed);
    int vpioDetected =
        atomic_load_explicit(&DVA_VoiceProcessingIODetected, memory_order_relaxed);
    int nativeAGC =
        atomic_load_explicit(&DVA_NativeAGCState, memory_order_relaxed);
    int nativeBypass =
        atomic_load_explicit(&DVA_NativeBypassState, memory_order_relaxed);
    int nativeBypassGetStatus =
        atomic_load_explicit(&DVA_NativeBypassGetStatus, memory_order_relaxed);
    int nativeAGCGetStatus =
        atomic_load_explicit(&DVA_NativeAGCGetStatus, memory_order_relaxed);
    int nativeAGCSetStatus =
        atomic_load_explicit(&DVA_NativeAGCSetStatus, memory_order_relaxed);
    int pitchEngineReady = DVA_PitchEngineIsReady();
    int pitchInputLatency = DVA_PitchEngineInputLatencySamples();
    int pitchOutputLatency = DVA_PitchEngineOutputLatencySamples();
    uint64_t pitchEngineCalls = DVA_PitchEngineProcessCalls();
    uint64_t pitchEngineFrames = DVA_PitchEngineProcessedFrames();
    uint64_t pitchEngineBypassed = DVA_PitchEngineBypassedFrames();
    uint64_t pitchEngineSlowCalls = DVA_PitchEngineSlowCalls();
    uint64_t pitchEngineMaxNanos = DVA_PitchEngineMaxProcessingNanos();
    int pitchEngineTripped = DVA_PitchEngineIsTripped();
    int pitchEngineFailure = DVA_PitchEngineFailureCode();
    uint64_t concurrentBypasses =
        atomic_load_explicit(&DVA_DSPConcurrentBypasses, memory_order_relaxed);
    int autoClean =
        atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed);
    int rnnoiseReady =
        atomic_load_explicit(&DVA_RNNoiseReady, memory_order_relaxed);
    uint64_t rnnoiseFrames =
        atomic_load_explicit(&DVA_RNNoiseFrames, memory_order_relaxed);
    uint64_t rnnoiseSkipped =
        atomic_load_explicit(&DVA_RNNoiseSkippedBuffers, memory_order_relaxed);
    uint64_t rnnoisePartialCallbacks =
        atomic_load_explicit(&DVA_RNNoisePartialCallbacks, memory_order_relaxed);
    uint64_t rnnoiseQueueOverflows =
        atomic_load_explicit(&DVA_RNNoiseQueueOverflows, memory_order_relaxed);
    uint64_t rnnoiseQueueUnderflows =
        atomic_load_explicit(&DVA_RNNoiseQueueUnderflows, memory_order_relaxed);
    uint64_t rnnoiseUnsupportedFormats =
        atomic_load_explicit(&DVA_RNNoiseUnsupportedFormatBuffers, memory_order_relaxed);
    uint32_t rnnoisePendingSamples =
        atomic_load_explicit(&DVA_RNNoisePendingSamples, memory_order_relaxed);
    uint64_t rnnoiseRecoveryEvents =
        atomic_load_explicit(&DVA_RNNoiseRecoveryEvents, memory_order_relaxed);
    int rnnoiseRecoveryRequired =
        atomic_load_explicit(&DVA_RNNoiseRecoveryRequired, memory_order_relaxed);
    int rnnoiseRecoveryAttempted =
        atomic_load_explicit(&DVA_RNNoiseRecoveryAttempted, memory_order_relaxed);

    return [NSString stringWithFormat:
        @"مراقبة قراءة الصوت: %@ | إعداد الصوت: %@ | نتيجة الربط=%d\n"
         "أحداث إعداد الوحدات: RemoteIO=%llu | VoiceProcessingIO=%llu | أخرى=%llu\n"
         "إجمالي استدعاءات القراءة: %llu\n"
         "قناة الإدخال 1: %llu، الناجح: %llu، الإطارات: %llu، آخر دفعة: %u\n"
         "قناة الإخراج 0: %llu، الناجح: %llu\n"
         "قنوات أخرى: %llu | أخطاء القراءة: %llu\n"
         "حارس الالتقاط: %@ | subtype=0x%08x | input-enabled=%@ | تحقق=%llu | استدعاءات bus1 المرفوضة=%llu\n"
         "مسار Mixer RemoteIO: %@ | الصيغة=%@ | callbacks=%llu | صيغ غير مدعومة=%llu\n"
         "مرات ضبط صيغة الصوت: %llu\n"
         "الصيغة: %@ | المعدل: %.0f Hz | الإطارات/الحزمة: %u\n"
         "دفعات الإدخال المطابقة: %llu\n"
         "الدفعات المفحوصة: %llu | عدد المخازن: %u | القنوات: %u | البايتات: %u\n"
         "دفعات PCM16 المحللة: %llu | العينات: %llu\n"
         "دفعات غير صامتة: %llu | شبه صامتة: %llu\n"
         "RMS: الأخير=%.4f، الأعلى=%.4f | الذروة: الأخيرة=%.4f، الأعلى=%.4f\n"
         "تعديل الطبقة: %@ | دفعات المعالجة: %llu | الإطارات: %llu\n"
         "محرك التخشين: %@ | التأخير الداخلي: دخل=%d، خرج=%d عينة | دفعات=%llu | معالجة=%llu | تجاوز=%llu إطار\n"
         "حماية الأداء: قاطع=%@، سبب=%d، استدعاءات بطيئة=%llu، أقصى زمن=%llu us، تجاوزات التزامن=%llu\n"
         "الإعدادات: نسبة الطبقة=%.3f، قوة خفض الطبقة=%.2f، الخرج=%.2f، الدفء=%.2f، الضغط=%.2f، خفض الضجيج=%.2f\n"
         "الحماية: تجاوز السقف=%llu، إطارات خفض الضجيج=%llu\n"
         "مزج Dry/Wet: غير مطبق؛ خرج تغيير الطبقة متأخر، لذلك مزجه بالصوت الآني قد يصنع صدى/تمشيط.\n"
         "التنقية: %@ | RNNoise: %@ | إطارات RNNoise: %llu | callbacks جزئية مجمعة: %llu | عينات معلقة: %u | latency=20ms | تجاوزات FIFO=%llu/%llu | تجاوز معدل/صيغة=%llu\n"
         "استعادة RNNoise: مرات=%llu | مطلوبة=%@ | محاولة=%@\n"
         "وحدة VoiceProcessingIO: %@ | AGC النظام: %@ | تجاوز المعالجة: %@ | قراءة Bypass=%d | قراءة AGC=%d | نتيجة ضبط AGC=%d\n"
         "RNNoise يجمّع callbacks المتغيرة إلى إطارات 480 عينة؛ التأخير الكلي المتوقع 20ms.",
        renderInstalled ? @"installed" : @"not installed",
        setPropertyInstalled ? @"installed" : @"not installed",
        bindResult,
        (unsigned long long)remoteConfigEvents,
        (unsigned long long)vpioConfigEvents,
        (unsigned long long)otherConfigEvents,
        (unsigned long long)total,
        (unsigned long long)bus1,
        (unsigned long long)bus1OK,
        (unsigned long long)bus1Frames,
        bus1Last,
        (unsigned long long)bus0,
        (unsigned long long)bus0OK,
        (unsigned long long)other,
        (unsigned long long)errors,
        captureStatus,
        displayedSubtype,
        (inputEnabledUnit || remoteInputEnabledUnit) ? @"yes" : @"no",
        (unsigned long long)(captureValidations + remoteValidations),
        (unsigned long long)captureRejected,
        remoteMixerStatus,
        remoteFormatStatus,
        (unsigned long long)remoteRenderCalls,
        (unsigned long long)remoteUnsupportedFormats,
        (unsigned long long)formatCaptures,
        formatName,
        sampleRate,
        framesPerPacket,
        (unsigned long long)matchedRenders,
        (unsigned long long)inspected,
        bufferCount,
        bufferChannels,
        bufferBytes,
        (unsigned long long)analyzed,
        (unsigned long long)analyzedSamples,
        (unsigned long long)nonZero,
        (unsigned long long)quiet,
        (double)lastRMS / 10000.0,
        (double)maxRMS / 10000.0,
        (double)lastPeak / 10000.0,
        (double)maxPeak / 10000.0,
        deepVoiceEnabled ? @"ON" : @"OFF",
        (unsigned long long)deepVoiceBuffers,
        (unsigned long long)deepVoiceFrames,
        pitchEngineReady ? @"جاهز" : @"غير جاهز",
        pitchInputLatency,
        pitchOutputLatency,
        (unsigned long long)pitchEngineCalls,
        (unsigned long long)pitchEngineFrames,
        (unsigned long long)pitchEngineBypassed,
        pitchEngineTripped ? @"مفعّل" : @"جاهز",
        pitchEngineFailure,
        (unsigned long long)pitchEngineSlowCalls,
        (unsigned long long)(pitchEngineMaxNanos / 1000),
        (unsigned long long)concurrentBypasses,
        pitchRatio,
        wetMix,
        outputGain,
        warmth,
        compressor,
        gateAmount,
        (unsigned long long)clipped,
        (unsigned long long)gateAttenuated,
        autoClean ? @"تعمل" : @"متوقفة",
        rnnoiseReady ? @"جاهز" : @"غير متاح",
        (unsigned long long)rnnoiseFrames,
        (unsigned long long)rnnoisePartialCallbacks,
        rnnoisePendingSamples,
        (unsigned long long)rnnoiseQueueOverflows,
        (unsigned long long)rnnoiseQueueUnderflows,
        (unsigned long long)(rnnoiseSkipped + rnnoiseUnsupportedFormats),
        (unsigned long long)rnnoiseRecoveryEvents,
        rnnoiseRecoveryRequired ? @"نعم" : @"لا",
        rnnoiseRecoveryAttempted ? @"نعم" : @"لا",
        vpioDetected ? @"نعم" : (nativeAGC == -2 ? @"لا" : @"غير معروف"),
        nativeAGC == 1 ? @"يعمل" : (nativeAGC == 0 ? @"متوقف" : @"غير معروف"),
        nativeBypass == 1 ? @"نعم" : (nativeBypass == 0 ? @"لا" : @"غير معروف"),
        nativeBypassGetStatus,
        nativeAGCGetStatus,
        nativeAGCSetStatus];
}

static NSString *DVA_SafeString(id value) {
    if (!value || value == [NSNull null]) return @"-";
    return [value description] ?: @"-";
}

static NSString *DVA_PortList(NSArray<AVAudioSessionPortDescription *> *ports) {
    if (ports.count == 0) return @"none";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (AVAudioSessionPortDescription *port in ports) {
        NSString *name = port.portName ?: @"?";
        NSString *type = port.portType ?: @"?";
        [parts addObject:[NSString stringWithFormat:@"%@ (%@)", name, type]];
    }
    return [parts componentsJoinedByString:@", "];
}

static NSString *DVA_LoadedAudioImages(void) {
    NSMutableArray<NSString *> *matches = [NSMutableArray array];
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count && matches.count < 8; i++) {
        const char *raw = _dyld_get_image_name(i);
        if (!raw) continue;
        NSString *path = [NSString stringWithUTF8String:raw];
        NSString *lower = path.lowercaseString;
        if ([lower containsString:@"webrtc"] ||
            [lower containsString:@"rtc"] ||
            [lower containsString:@"opus"] ||
            [lower containsString:@"voice"] ||
            [lower containsString:@"audio"] ||
            [lower containsString:@"roblox"] ||
            [lower containsString:@"rbx"]) {
            NSString *last = path.lastPathComponent ?: path;
            if (![matches containsObject:last]) [matches addObject:last];
        }
    }
    return matches.count ? [matches componentsJoinedByString:@", "] : @"no obvious audio module names";
}


static BOOL DVA_MatchesAudioSymbol(const char *symbol) {
    if (!symbol || !symbol[0]) return NO;
    NSString *name = [[NSString stringWithUTF8String:symbol] lowercaseString];
    NSArray<NSString *> *needles = @[
        @"audiodeviceios",
        @"ondeliverrecordeddata",
        @"fineaudiobuffer",
        @"deliverrecordeddata",
        @"voiceprocessing",
        @"registeraudiocallback",
        @"recordeddataisavailable",
        @"audiodevicebuffer",
        @"startrecording",
        @"microphone",
        @"captureaudio",
        @"audiocapture",
        @"voiceengine",
        @"rtcaudio",
        @"audiotrack",
        @"audiotracksink",
        @"addsink",
        @"ondata",
        @"recordaudio"
    ];
    for (NSString *needle in needles) {
        if ([name containsString:needle]) return YES;
    }
    return NO;
}

static NSString *DVA_WebRTCSymbolReport(void) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    BOOL foundWebRTC = NO;
    BOOL foundSymbolTable = NO;
    NSUInteger totalMatches = 0;

    uint32_t imageCount = _dyld_image_count();
    for (uint32_t imageIndex = 0; imageIndex < imageCount; imageIndex++) {
        const char *imageNameRaw = _dyld_get_image_name(imageIndex);
        if (!imageNameRaw) continue;

        NSString *imageName =
            [[NSString stringWithUTF8String:imageNameRaw] lowercaseString];
        if (![imageName containsString:@"libwebrtc"]) continue;

        foundWebRTC = YES;

        const struct mach_header *header = _dyld_get_image_header(imageIndex);
        if (!header || header->magic != MH_MAGIC_64) {
            [lines addObject:@"libwebrtc: image found; unsupported/non-64-bit header"];
            continue;
        }

        const struct mach_header_64 *header64 =
            (const struct mach_header_64 *)header;

        const uint8_t *commandCursor = (const uint8_t *)(header64 + 1);
        const uint8_t *commandsEnd = commandCursor + header64->sizeofcmds;
        const struct segment_command_64 *linkedit = NULL;
        const struct symtab_command *symtab = NULL;
        BOOL malformedCommands = NO;

        for (uint32_t commandIndex = 0; commandIndex < header64->ncmds; commandIndex++) {
            if (commandCursor > commandsEnd ||
                (size_t)(commandsEnd - commandCursor) < sizeof(struct load_command)) {
                malformedCommands = YES;
                break;
            }

            const struct load_command *command =
                (const struct load_command *)commandCursor;

            if (command->cmdsize < sizeof(struct load_command) ||
                command->cmdsize > (size_t)(commandsEnd - commandCursor)) {
                malformedCommands = YES;
                break;
            }

            if (command->cmd == LC_SEGMENT_64 &&
                command->cmdsize >= sizeof(struct segment_command_64)) {
                const struct segment_command_64 *segment =
                    (const struct segment_command_64 *)command;

                if (strncmp(segment->segname, SEG_LINKEDIT,
                            sizeof(segment->segname)) == 0) {
                    linkedit = segment;
                }
            } else if (command->cmd == LC_SYMTAB &&
                       command->cmdsize >= sizeof(struct symtab_command)) {
                symtab = (const struct symtab_command *)command;
            }

            commandCursor += command->cmdsize;
        }

        if (malformedCommands) {
            [lines addObject:@"libwebrtc: malformed load-command table; scan skipped"];
            continue;
        }

        if (!linkedit || !symtab || symtab->nsyms == 0 || symtab->strsize == 0) {
            [lines addObject:@"libwebrtc: symbol table not exposed in loaded image"];
            continue;
        }

        // LC_SYMTAB offsets are file offsets from the beginning of the Mach-O,
        // not offsets relative to the beginning of __LINKEDIT.
        const uint64_t linkeditFileStart = linkedit->fileoff;
        if (linkedit->filesize > UINT64_MAX - linkeditFileStart) {
            [lines addObject:@"libwebrtc: __LINKEDIT file range overflow; scan skipped"];
            continue;
        }
        const uint64_t linkeditFileEnd = linkeditFileStart + linkedit->filesize;

        const uint64_t symbolBytes =
            (uint64_t)symtab->nsyms * (uint64_t)sizeof(struct nlist_64);
        const uint64_t symbolStart = symtab->symoff;
        const uint64_t stringStart = symtab->stroff;
        const uint64_t stringBytes = symtab->strsize;

        if (symbolStart < linkeditFileStart ||
            stringStart < linkeditFileStart ||
            symbolStart > linkeditFileEnd ||
            stringStart > linkeditFileEnd ||
            symbolBytes > linkeditFileEnd - symbolStart ||
            stringBytes > linkeditFileEnd - stringStart) {
            [lines addObject:[NSString stringWithFormat:
                @"libwebrtc: LC_SYMTAB ranges outside __LINKEDIT "
                 "(linkedit=%llx..%llx symoff=%llx nsyms=%u stroff=%llx strsize=%u)",
                (unsigned long long)linkeditFileStart,
                (unsigned long long)linkeditFileEnd,
                (unsigned long long)symbolStart,
                symtab->nsyms,
                (unsigned long long)stringStart,
                symtab->strsize]];
            continue;
        }

        const uint64_t symbolDelta = symbolStart - linkeditFileStart;
        const uint64_t stringDelta = stringStart - linkeditFileStart;

        if (symbolDelta > linkedit->vmsize ||
            stringDelta > linkedit->vmsize ||
            symbolBytes > linkedit->vmsize - symbolDelta ||
            stringBytes > linkedit->vmsize - stringDelta) {
            [lines addObject:@"libwebrtc: symbol data exceeds __LINKEDIT mapped size; scan skipped"];
            continue;
        }

        const intptr_t slide = _dyld_get_image_vmaddr_slide(imageIndex);
        const uintptr_t linkeditRuntimeStart =
            (uintptr_t)((intptr_t)linkedit->vmaddr + slide);

        if (symbolDelta > UINTPTR_MAX - linkeditRuntimeStart ||
            stringDelta > UINTPTR_MAX - linkeditRuntimeStart) {
            [lines addObject:@"libwebrtc: runtime address overflow; scan skipped"];
            continue;
        }

        const uintptr_t symbolAddress = linkeditRuntimeStart + (uintptr_t)symbolDelta;
        const uintptr_t stringAddress = linkeditRuntimeStart + (uintptr_t)stringDelta;

        if (symbolBytes > UINTPTR_MAX - symbolAddress ||
            stringBytes > UINTPTR_MAX - stringAddress) {
            [lines addObject:@"libwebrtc: runtime symbol range overflow; scan skipped"];
            continue;
        }

        const struct nlist_64 *symbols = (const struct nlist_64 *)symbolAddress;
        const char *strings = (const char *)stringAddress;

        foundSymbolTable = YES;
        NSMutableArray<NSString *> *matches = [NSMutableArray array];
        NSUInteger imageMatches = 0;

        for (uint32_t symbolIndex = 0; symbolIndex < symtab->nsyms; symbolIndex++) {
            const struct nlist_64 *symbol = &symbols[symbolIndex];
            const uint8_t type = symbol->n_type & N_TYPE;

            if (!(symbol->n_type & N_EXT) ||
                (type != N_SECT && type != N_ABS) ||
                symbol->n_un.n_strx == 0 ||
                symbol->n_un.n_strx >= symtab->strsize) {
                continue;
            }

            const char *name = strings + symbol->n_un.n_strx;
            const size_t remaining = symtab->strsize - symbol->n_un.n_strx;
            if (!memchr(name, '\0', remaining)) continue;

            if (DVA_MatchesAudioSymbol(name)) {
                imageMatches++;
                totalMatches++;
                if (matches.count < 12) {
                    [matches addObject:[NSString stringWithUTF8String:name]];
                }
            }
        }

        if (imageMatches > 0) {
            [lines addObject:[NSString stringWithFormat:
                @"libwebrtc symbol matches: %lu",
                (unsigned long)imageMatches]];
            [lines addObjectsFromArray:matches];
        } else {
            [lines addObject:@"libwebrtc: symbol table readable; no matching exported names"];
        }
    }

    if (!foundWebRTC) return @"WebRTC image: not found";
    if (!foundSymbolTable && lines.count == 0) return @"WebRTC symbol table: unavailable";
    if (totalMatches == 0 && foundSymbolTable) {
        [lines addObject:@"Note: exported-name scan only; stripped/local symbols may not appear."];
    }
    return [lines componentsJoinedByString:@"\n"];
}



static BOOL DVA_ReadULEB128(const uint8_t *bytes,
                            size_t length,
                            size_t *cursor,
                            uint64_t *value) {
    uint64_t result = 0;
    unsigned int shift = 0;

    while (*cursor < length && shift < 64) {
        uint8_t byte = bytes[(*cursor)++];
        uint64_t payload = (uint64_t)(byte & 0x7f);

        if (shift == 63 && payload > 1) return NO;
        result |= payload << shift;

        if ((byte & 0x80) == 0) {
            *value = result;
            return YES;
        }

        shift += 7;
    }

    return NO;
}

static BOOL DVA_WalkExportTrieNode(const uint8_t *bytes,
                                   size_t length,
                                   uint64_t nodeOffset,
                                   NSMutableString *prefix,
                                   NSMutableArray<NSString *> *matches,
                                   NSMutableSet<NSNumber *> *visited,
                                   NSUInteger *nodeCount,
                                   NSUInteger depth) {
    if (nodeOffset >= length || depth > 128 || *nodeCount >= 100000) return NO;

    NSNumber *nodeKey = @(nodeOffset);
    if ([visited containsObject:nodeKey]) return YES;
    [visited addObject:nodeKey];
    (*nodeCount)++;

    size_t cursor = (size_t)nodeOffset;
    uint64_t terminalSize = 0;
    if (!DVA_ReadULEB128(bytes, length, &cursor, &terminalSize)) return NO;
    if (terminalSize > length - cursor) return NO;

    if (terminalSize > 0 && prefix.length > 0 &&
        DVA_MatchesAudioSymbol(prefix.UTF8String)) {
        if (matches.count < 24) [matches addObject:[prefix copy]];
    }

    cursor += (size_t)terminalSize;
    if (cursor >= length) return NO;

    uint8_t childCount = bytes[cursor++];

    for (uint8_t childIndex = 0; childIndex < childCount; childIndex++) {
        if (cursor >= length) return NO;

        const uint8_t *edgeStart = bytes + cursor;
        const uint8_t *edgeEnd = memchr(edgeStart, '\0', length - cursor);
        if (!edgeEnd) return NO;

        size_t edgeLength = (size_t)(edgeEnd - edgeStart);
        if (edgeLength > 1024 || prefix.length + edgeLength > 2048) return NO;

        NSString *edge = [[NSString alloc] initWithBytes:edgeStart
                                                 length:edgeLength
                                               encoding:NSUTF8StringEncoding];
        if (!edge) return NO;
        cursor += edgeLength + 1;

        uint64_t childOffset = 0;
        if (!DVA_ReadULEB128(bytes, length, &cursor, &childOffset)) return NO;
        if (childOffset >= length) return NO;

        NSUInteger originalLength = prefix.length;
        [prefix appendString:edge];

        BOOL childOK = DVA_WalkExportTrieNode(bytes,
                                              length,
                                              childOffset,
                                              prefix,
                                              matches,
                                              visited,
                                              nodeCount,
                                              depth + 1);
        [prefix deleteCharactersInRange:NSMakeRange(originalLength,
                                                     prefix.length - originalLength)];
        if (!childOK) return NO;
    }

    return YES;
}

static NSString *DVA_ExportTrieReport(void) {
    NSMutableArray<NSString *> *reportLines = [NSMutableArray array];
    NSUInteger imagesScanned = 0;

    uint32_t imageCount = _dyld_image_count();
    for (uint32_t imageIndex = 0; imageIndex < imageCount; imageIndex++) {
        const char *imageNameRaw = _dyld_get_image_name(imageIndex);
        if (!imageNameRaw) continue;

        NSString *path = [[NSString stringWithUTF8String:imageNameRaw] lowercaseString];
        BOOL targetImage = [path containsString:@"libwebrtc"] ||
                           [path containsString:@"robloxlib"] ||
                           [[path lastPathComponent] isEqualToString:@"roblox"];
        if (!targetImage) continue;

        const struct mach_header *header = _dyld_get_image_header(imageIndex);
        if (!header || header->magic != MH_MAGIC_64) continue;

        const struct mach_header_64 *header64 = (const struct mach_header_64 *)header;
        const uint8_t *commandCursor = (const uint8_t *)(header64 + 1);
        const uint8_t *commandsEnd = commandCursor + header64->sizeofcmds;

        const struct segment_command_64 *linkedit = NULL;
        uint32_t exportOffset = 0;
        uint32_t exportSize = 0;
        BOOL malformed = NO;

        for (uint32_t commandIndex = 0; commandIndex < header64->ncmds; commandIndex++) {
            if (commandCursor > commandsEnd ||
                (size_t)(commandsEnd - commandCursor) < sizeof(struct load_command)) {
                malformed = YES;
                break;
            }

            const struct load_command *command = (const struct load_command *)commandCursor;
            if (command->cmdsize < sizeof(struct load_command) ||
                command->cmdsize > (size_t)(commandsEnd - commandCursor)) {
                malformed = YES;
                break;
            }

            if (command->cmd == LC_SEGMENT_64 &&
                command->cmdsize >= sizeof(struct segment_command_64)) {
                const struct segment_command_64 *segment =
                    (const struct segment_command_64 *)command;
                if (strncmp(segment->segname, SEG_LINKEDIT,
                            sizeof(segment->segname)) == 0) {
                    linkedit = segment;
                }
            } else if (command->cmd == LC_DYLD_EXPORTS_TRIE &&
                       command->cmdsize >= sizeof(struct linkedit_data_command)) {
                const struct linkedit_data_command *trieCommand =
                    (const struct linkedit_data_command *)command;
                exportOffset = trieCommand->dataoff;
                exportSize = trieCommand->datasize;
            } else if ((command->cmd == LC_DYLD_INFO ||
                        command->cmd == LC_DYLD_INFO_ONLY) &&
                       command->cmdsize >= sizeof(struct dyld_info_command)) {
                const struct dyld_info_command *info =
                    (const struct dyld_info_command *)command;
                if (exportSize == 0) {
                    exportOffset = info->export_off;
                    exportSize = info->export_size;
                }
            }

            commandCursor += command->cmdsize;
        }

        if (malformed || !linkedit || exportSize == 0) {
            [reportLines addObject:[NSString stringWithFormat:
                @"%@: export trie unavailable",
                path.lastPathComponent ?: @"image"]];
            continue;
        }

        uint64_t fileStart = linkedit->fileoff;
        uint64_t fileSize = linkedit->filesize;
        uint64_t delta = (uint64_t)exportOffset;
        uint64_t size = (uint64_t)exportSize;

        if (delta < fileStart || delta - fileStart > fileSize ||
            size > fileSize - (delta - fileStart)) {
            [reportLines addObject:[NSString stringWithFormat:
                @"%@: export trie outside __LINKEDIT",
                path.lastPathComponent ?: @"image"]];
            continue;
        }

        uint64_t runtimeDelta = delta - fileStart;
        if (runtimeDelta > linkedit->vmsize ||
            size > linkedit->vmsize - runtimeDelta) {
            [reportLines addObject:[NSString stringWithFormat:
                @"%@: export trie exceeds mapped __LINKEDIT",
                path.lastPathComponent ?: @"image"]];
            continue;
        }

        intptr_t slide = _dyld_get_image_vmaddr_slide(imageIndex);
        uintptr_t linkeditRuntime = (uintptr_t)((intptr_t)linkedit->vmaddr + slide);
        if (runtimeDelta > UINTPTR_MAX - linkeditRuntime) continue;

        const uint8_t *trieBytes =
            (const uint8_t *)(linkeditRuntime + (uintptr_t)runtimeDelta);

        NSMutableArray<NSString *> *matches = [NSMutableArray array];
        NSMutableSet<NSNumber *> *visited = [NSMutableSet set];
        NSMutableString *prefix = [NSMutableString string];
        NSUInteger nodeCount = 0;

        BOOL parsed = DVA_WalkExportTrieNode(trieBytes,
                                             (size_t)size,
                                             0,
                                             prefix,
                                             matches,
                                             visited,
                                             &nodeCount,
                                             0);
        imagesScanned++;

        NSString *imageShortName = path.lastPathComponent ?: @"image";
        if (!parsed) {
            [reportLines addObject:[NSString stringWithFormat:
                @"%@: export trie parse stopped (nodes=%lu)",
                imageShortName, (unsigned long)nodeCount]];
        } else if (matches.count == 0) {
            [reportLines addObject:[NSString stringWithFormat:
                @"%@: export trie parsed (%lu nodes), no audio-name matches",
                imageShortName, (unsigned long)nodeCount]];
        } else {
            [reportLines addObject:[NSString stringWithFormat:
                @"%@: export trie matches:",
                imageShortName]];
            [reportLines addObjectsFromArray:matches];
        }
    }

    if (imagesScanned == 0 && reportLines.count == 0) {
        return @"No target Mach-O export trie was available";
    }
    return [reportLines componentsJoinedByString:@"\n"];
}

static NSString *DVA_ObjectiveCRuntimeReport(void) {
    unsigned int classCount = 0;
    Class *classes = objc_copyClassList(&classCount);
    if (!classes || classCount == 0) {
        if (classes) free(classes);
        return @"No Objective-C classes enumerated";
    }

    NSArray<NSString *> *classNeedles = @[
        @"rtcaudio", @"webrtc", @"rtc", @"audiodevice",
        @"audiounit", @"voice", @"microphone"
    ];
    NSArray<NSString *> *methodNeedles = @[
        @"record", @"audio", @"voice", @"microphone",
        @"capture", @"input", @"deliver"
    ];

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSUInteger matchedClasses = 0;

    for (unsigned int index = 0; index < classCount && matchedClasses < 24; index++) {
        Class cls = classes[index];
        const char *rawName = class_getName(cls);
        if (!rawName) continue;

        NSString *className = [NSString stringWithUTF8String:rawName];
        NSString *lowerClassName = className.lowercaseString;
        BOOL classMatched = NO;

        for (NSString *needle in classNeedles) {
            if ([lowerClassName containsString:needle]) {
                classMatched = YES;
                break;
            }
        }

        if (!classMatched) continue;

        matchedClasses++;
        unsigned int methodCount = 0;
        Method *methods = class_copyMethodList(cls, &methodCount);
        NSMutableArray<NSString *> *methodNames = [NSMutableArray array];

        for (unsigned int methodIndex = 0; methodIndex < methodCount; methodIndex++) {
            SEL selector = method_getName(methods[methodIndex]);
            const char *selectorName = sel_getName(selector);
            if (!selectorName) continue;

            NSString *methodName = [NSString stringWithUTF8String:selectorName];
            NSString *lowerMethodName = methodName.lowercaseString;

            for (NSString *needle in methodNeedles) {
                if ([lowerMethodName containsString:needle]) {
                    if (methodNames.count < 8) [methodNames addObject:methodName];
                    break;
                }
            }
        }

        if (methods) free(methods);

        if (methodNames.count) {
            [lines addObject:[NSString stringWithFormat:@"%@: %@",
                              className,
                              [methodNames componentsJoinedByString:@", "]]];
        } else {
            [lines addObject:className];
        }
    }

    free(classes);

    if (matchedClasses == 0) {
        return [NSString stringWithFormat:
            @"No matching Objective-C audio/RTC classes (total classes=%u)",
            classCount];
    }

    [lines insertObject:[NSString stringWithFormat:
        @"Matching classes: %lu / %u",
        (unsigned long)matchedClasses, classCount] atIndex:0];

    return [lines componentsJoinedByString:@"\n"];
}

static NSString *DVA_BuildReport(void) {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    AVAudioSessionRouteDescription *route = session.currentRoute;

    NSString *echoCancelledInput = @"غير متاح في SDK";
    if (@available(iOS 18.2, *)) {
        echoCancelledInput = [NSString stringWithFormat:@"متاح=%@ | مفعّل=%@",
            session.isEchoCancelledInputAvailable ? @"نعم" : @"لا",
            session.isEchoCancelledInputEnabled ? @"نعم" : @"لا"];
    }

    NSString *permission = @"unknown";
    switch (session.recordPermission) {
        case AVAudioSessionRecordPermissionGranted: permission = @"مسموح"; break;
        case AVAudioSessionRecordPermissionDenied: permission = @"مرفوض"; break;
        case AVAudioSessionRecordPermissionUndetermined: permission = @"لم يُطلب"; break;
    }

    static NSString *loadedAudioImages = nil;
    static NSString *webrtcSymbols = nil;
    static NSString *exportTrie = nil;
    static NSString *objcClasses = nil;
    static dispatch_once_t staticReportOnce;
    dispatch_once(&staticReportOnce, ^{
        loadedAudioImages = DVA_LoadedAudioImages();
        webrtcSymbols = DVA_WebRTCSymbolReport();
        exportTrie = DVA_ExportTrieReport();
        objcClasses = DVA_ObjectiveCRuntimeReport();
    });

    NSString *baseReport = [NSString stringWithFormat:
        @"معالج الصوت DELTA\n"
         "إذن الميكروفون: %@\n"
         "فئة الصوت: %@\n"
         "وضع الصوت: %@\n"
         "إلغاء الصدى المدمج (قراءة فقط): %@\n"
         "مدخل الصوت: %@\n"
         "مخرج الصوت: %@\n"
         "المداخل المتاحة: %@\n"
         "معدل العينات: %.0f Hz\n"
         "قنوات الإدخال: %lu\n"
         "وحدات الصوت المحمّلة: %@\n"
         "نشاط الصوت ومستويات العينات:\n%@\n"
         "رموز WebRTC:\n%@\n"
         "فهرس الرموز:\n%@\n"
         "أصناف الصوت:\n%@\n\n"
         "تكلم خمس ثوانٍ ثم اضغط نسخ.\n"
         "تشخيص فقط: لا يتم حفظ تسجيل صوتي.",
        permission,
        DVA_SafeString(session.category),
        DVA_SafeString(session.mode),
        echoCancelledInput,
        DVA_PortList(route.inputs),
        DVA_PortList(route.outputs),
        DVA_PortList(session.availableInputs),
        session.sampleRate,
        (unsigned long)session.inputNumberOfChannels,
        loadedAudioImages,
        DVA_AudioUnitRenderActivityReport(),
        webrtcSymbols,
        exportTrie,
        objcClasses
    ];
    return [baseReport stringByAppendingFormat:
        @"\nMixer=%@ | input=%u | bass=%u | mid=%u | treble=%u | compressor=%u | gate=%u | output=%u | ceiling=%u\n"
         "Mixer callbacks=%llu | frames=%llu | limited samples=%llu | unsupported format/layout=%llu",
        atomic_load_explicit(&DVA_MixerEnabled,memory_order_relaxed)?@"ON":@"OFF",
        atomic_load_explicit(&DVA_MixerInputGainX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerBassGainX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerMidGainX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerTrebleGainX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerCompressorX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerGateX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerOutputGainX1000,memory_order_relaxed),
        atomic_load_explicit(&DVA_MixerLimiterCeilingX10000,memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&DVA_MixerProcessedBuffers,memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&DVA_MixerProcessedFrames,memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&DVA_MixerLimitedSamples,memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&DVA_MixerUnsupportedFormatBuffers,memory_order_relaxed)];
}

static UIWindow *DVA_KeyWindow(void) {
    UIApplication *app = UIApplication.sharedApplication;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]] ||
                scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window.isKeyWindow) return window;
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return app.keyWindow;
#pragma clang diagnostic pop
}

static void DVA_UpdateMixerButton(void) {
    if (!DVAMixerEnableButton) return;
    const int on = atomic_load_explicit(&DVA_MixerEnabled, memory_order_relaxed);
    const uintptr_t unit = atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire);
    const uint32_t subtype = atomic_load_explicit(&DVA_CaptureUnitSubtype, memory_order_relaxed);
    const uint64_t callbacks = atomic_load_explicit(&DVA_MixerProcessedBuffers, memory_order_relaxed);
    const uint64_t remoteEvents = atomic_load_explicit(&DVA_RemoteIOConfigEvents, memory_order_relaxed);
    const uint64_t vpioEvents = atomic_load_explicit(&DVA_VoiceProcessingIOConfigEvents, memory_order_relaxed);
    const uintptr_t remoteMixerUnit =
        atomic_load_explicit(&DVA_RemoteIOMixerUnit, memory_order_acquire);
    const uint64_t remoteRenderCalls =
        atomic_load_explicit(&DVA_RemoteIOMixerRenderCalls, memory_order_relaxed);

    NSString *title = @"تشغيل المكسر";
    UIColor *color = UIColor.systemYellowColor;
    if (on) {
        if (unit && subtype == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO && callbacks > 0) {
            title = @"المكسر يعالج ✓";
            color = UIColor.systemGreenColor;
        } else if (remoteMixerUnit != 0 && remoteRenderCalls > 0 && callbacks > 0) {
            title = @"Mixer يعمل عبر RemoteIO بلا AEC";
            color = UIColor.systemOrangeColor;
        } else if (remoteMixerUnit != 0) {
            title = @"RemoteIO موثّق: Mixer فقط";
            color = UIColor.systemOrangeColor;
        } else if (!unit && remoteEvents > 0 && vpioEvents == 0) {
            title = @"RemoteIO: بانتظار تحقق المايك والصيغة";
            color = UIColor.systemOrangeColor;
        } else if (unit && subtype == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO) {
            title = @"VPIO: بانتظار عينات";
        } else {
            title = @"مفعّل: بانتظار VPIO";
        }
    }
    [DVAMixerEnableButton setTitle:title forState:UIControlStateNormal];
    [DVAMixerEnableButton setTitleColor:color forState:UIControlStateNormal];
}
static void DVA_Update(void) {
    DVA_TryRecoverRNNoiseOnControlThread();
    if (!DVAInfoLabel || !DVARootPanel || DVARootPanel.hidden || DVAMinimized) return;
    int enabled = atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed);
    int autoClean = atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed);
    DVA_UpdateMixerButton();
    if (DVA_PitchEngineIsTripped() && enabled) {
        enabled = 0;
        atomic_store_explicit(&DVA_DeepVoiceEnabled, 0, memory_order_relaxed);
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
    }
    uint64_t processed = atomic_load_explicit(&DVA_DeepVoiceProcessedBuffers, memory_order_relaxed);
    [DVAPitchButton setTitle:(enabled ? @"تعديل الطبقة ✓" : @"تعديل الطبقة") forState:UIControlStateNormal];
    [DVAPitchButton setTitleColor:(enabled ? UIColor.systemGreenColor : UIColor.systemYellowColor) forState:UIControlStateNormal];
    [DVAAutoButton setTitle:(autoClean ? @"تنقية ✓" : @"تنقية") forState:UIControlStateNormal];
    [DVAAutoButton setTitleColor:(autoClean ? UIColor.systemGreenColor : UIColor.systemYellowColor) forState:UIControlStateNormal];
    const int latencySamples =
        DVA_PitchEngineInputLatencySamples() + DVA_PitchEngineOutputLatencySamples();
    const int latencyMs = latencySamples > 0 ? (latencySamples * 1000) / 48000 : 0;
    if (atomic_load_explicit(&DVA_RNNoiseRecoveryRequired, memory_order_acquire)) {
        const BOOL failed =
            atomic_load_explicit(&DVA_RNNoiseRecoveryAttempted, memory_order_relaxed) != 0;
        DVAInfoLabel.text = failed
            ? @"أوقفت التنقية بعد انقطاع الصوت وتعذرت إعادة تهيئة RNNoise. جرّب إعادة تفعيلها بعد إغلاق المايك."
            : @"أوقفت التنقية احترازياً بعد انقطاع/تغيّر مسار الصوت. يجري تأمين وإعادة تهيئة المسار.";
    } else if (DVA_PitchEngineIsTripped()) {
        DVAInfoLabel.text = @"حماية الأداء: أوقفت تعديل الطبقة تلقائياً";
    } else if (!atomic_load_explicit(&DVA_RenderHookInstalled, memory_order_relaxed)) {
        DVAInfoLabel.text = @"وضع آمن: لا اعتراض لمسار المايك";
    } else if (atomic_load_explicit(&DVA_CaptureUnit, memory_order_acquire) == 0) {
        const uint64_t remoteEvents =
            atomic_load_explicit(&DVA_RemoteIOConfigEvents, memory_order_relaxed);
        const uint64_t vpioEvents =
            atomic_load_explicit(&DVA_VoiceProcessingIOConfigEvents, memory_order_relaxed);
        const uintptr_t remoteMixerUnit =
            atomic_load_explicit(&DVA_RemoteIOMixerUnit, memory_order_acquire);
        const int bypassState =
            atomic_load_explicit(&DVA_NativeBypassState, memory_order_relaxed);
        if (remoteMixerUnit != 0) {
            DVAInfoLabel.text = @"RemoteIO موثّقة للمكسر فقط؛ AEC غير مضمون، والتخشين والتنقية محجوبان.";
        } else if (vpioEvents == 0 && remoteEvents > 0) {
            DVAInfoLabel.text = @"RemoteIO مرصودة؛ المكسر ينتظر توثيق EnableIO وصيغة المايك. التخشين والتنقية محجوبان.";
        } else if (vpioEvents == 0) {
            DVAInfoLabel.text = @"المراقبة مفعلة؛ بانتظار وحدة VoiceProcessingIO";
        } else if (bypassState != 0) {
            DVAInfoLabel.text = @"VoiceProcessingIO مرصودة لكن معالجة Apple غير نشطة؛ المؤثرات محجوبة";
        } else {
            DVAInfoLabel.text = @"VoiceProcessingIO مرصودة؛ بانتظار تهيئة مدخل المايك";
        }
    } else {
        const uint64_t mixerCallbacks =
            atomic_load_explicit(&DVA_MixerProcessedBuffers, memory_order_relaxed);
        DVAInfoLabel.text = [NSString stringWithFormat:
            @"VPIO نشطة | تنقية %@ | طبقة %@ | المكسر %@ | %llu | %dms",
            autoClean ? @"تعمل" : @"متوقفة",
            enabled ? @"يعمل" : @"متوقف",
            (!atomic_load_explicit(&DVA_MixerEnabled, memory_order_relaxed) ? @"متوقف" : (mixerCallbacks > 0 ? @"يعالج" : @"بانتظار عينات")),
            (unsigned long long)processed,
            latencyMs];
    }
    if (atomic_exchange_explicit(&DVA_RNNoiseRecoveryCompleted, 0, memory_order_acq_rel)) {
        DVAInfoLabel.text = @"أُعيدت تهيئة RNNoise بأمان. التنقية متوقفة، فعّلها يدوياً بعد استقرار المايك.";
    }
}

static UIButton *DVA_Button(NSString *title, CGRect frame, UIColor *color, CGFloat fontSize) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = frame;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:fontSize];
    button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    button.layer.cornerRadius = 6.0;
    button.accessibilityLabel = title;
    return button;
}

static void DVA_UpdateTabButtons(void) {
    const BOOL settingsOn=!DVACharactersTabSelected&&!DVAMixerTabSelected;
    if(DVASettingsTabButton){[DVASettingsTabButton setTitleColor:(settingsOn?UIColor.systemTealColor:UIColor.whiteColor) forState:UIControlStateNormal];DVASettingsTabButton.backgroundColor=[UIColor colorWithWhite:1 alpha:(settingsOn?.18:.06)];}
    if(DVAMixerTabButton){[DVAMixerTabButton setTitleColor:(DVAMixerTabSelected?UIColor.systemTealColor:UIColor.whiteColor) forState:UIControlStateNormal];DVAMixerTabButton.backgroundColor=[UIColor colorWithWhite:1 alpha:(DVAMixerTabSelected?.18:.06)];}
    if(DVACharactersTabButton){[DVACharactersTabButton setTitleColor:(DVACharactersTabSelected?UIColor.systemTealColor:UIColor.whiteColor) forState:UIControlStateNormal];DVACharactersTabButton.backgroundColor=[UIColor colorWithWhite:1 alpha:(DVACharactersTabSelected?.18:.06)];}
}

static float DVA_ClampSlider(float value, float minimum, float maximum) {
    return fminf(maximum, fmaxf(minimum, value));
}

static void DVA_StoreControlSettings(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:(atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed) != 0)
               forKey:@"DVA.DeepVoice.Enabled"];
    [defaults setBool:(atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed) != 0)
               forKey:@"DVA.AutoClean.Enabled"];
    [defaults setFloat:DVASliders[0] ? DVASliders[0].value : 0.0f forKey:@"DVA.DeepVoice.Pitch"];
    [defaults setFloat:DVASliders[1] ? DVASliders[1].value : 0.0f forKey:@"DVA.DeepVoice.Mix"];
    [defaults setFloat:DVASliders[2] ? DVASliders[2].value : 0.0f forKey:@"DVA.DeepVoice.Warmth"];
    [defaults setFloat:DVASliders[3] ? DVASliders[3].value : 100.0f forKey:@"DVA.DeepVoice.Output"];
    [defaults setFloat:DVASliders[4] ? DVASliders[4].value : 0.0f forKey:@"DVA.DeepVoice.Compressor"];
    [defaults setFloat:DVASliders[5] ? DVASliders[5].value : 0.0f forKey:@"DVA.DeepVoice.Gate"];
}

static void DVA_ApplySliderValues(float pitch,
                                  float mix,
                                  float warmth,
                                  float output,
                                  float compressor,
                                  float gate) {
    pitch = DVA_ClampSlider(pitch, -1.5f, 1.0f);
    mix = DVA_ClampSlider(mix, 0.0f, 100.0f);
    warmth = DVA_ClampSlider(warmth, 0.0f, 100.0f);
    output = DVA_ClampSlider(output, 50.0f, 150.0f);
    compressor = DVA_ClampSlider(compressor, 0.0f, 100.0f);
    gate = DVA_ClampSlider(gate, 0.0f, 100.0f);

    double ratio = pow(2.0, (double)pitch / 12.0);
    // "mix" is a strength multiplier for the semitone shift, not a dry/wet crossfade.
    // The phase-vocoder output is delayed; naive dry/wet blending would create combing/echo.
    DVA_PitchEngineSetSemitones(pitch * (mix / 100.0f));
    atomic_store_explicit(&DVA_PitchRatioX100000, (uint32_t)(ratio * 100000.0 + 0.5), memory_order_relaxed);
    atomic_store_explicit(&DVA_PitchStrengthX1000, (uint32_t)(mix * 10.0 + 0.5), memory_order_relaxed);
    atomic_store_explicit(&DVA_WarmthX1000, (uint32_t)(warmth * 10.0 + 0.5), memory_order_relaxed);
    atomic_store_explicit(&DVA_OutputGainX1000, (uint32_t)(output * 10.0 + 0.5), memory_order_relaxed);
    atomic_store_explicit(&DVA_CompressorX1000, (uint32_t)(compressor * 10.0 + 0.5), memory_order_relaxed);
    atomic_store_explicit(&DVA_NoiseGateX1000, (uint32_t)(gate * 10.0 + 0.5), memory_order_relaxed);

    if (DVASliders[0]) DVASliders[0].value = pitch;
    if (DVASliders[1]) DVASliders[1].value = mix;
    if (DVASliders[2]) DVASliders[2].value = warmth;
    if (DVASliders[3]) DVASliders[3].value = output;
    if (DVASliders[4]) DVASliders[4].value = compressor;
    if (DVASliders[5]) DVASliders[5].value = gate;

    NSArray<NSString *> *values = @[
        [NSString stringWithFormat:@"خفض الطبقة: %+.1f semitones", pitch],
        [NSString stringWithFormat:@"قوة خفض الطبقة: %.0f%%", mix],
        [NSString stringWithFormat:@"دفء الصوت: %.0f%%", warmth],
        [NSString stringWithFormat:@"مستوى الصوت: %.0f%%", output],
        [NSString stringWithFormat:@"ضغط الصوت: %.0f%%", compressor],
        [NSString stringWithFormat:@"خفض الضجيج: %.0f%%", gate]
    ];
    for (NSUInteger i = 0; i < 6; i++) {
        if (DVAValueLabels[i]) DVAValueLabels[i].text = values[i];
    }
    DVA_StoreControlSettings();
}

static UISlider *DVA_CreateSliderRow(UIScrollView *scroll,
                                     NSUInteger index,
                                     NSString *title,
                                     float minimum,
                                     float maximum,
                                     float initial,
                                     CGFloat y) {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(12.0, y, scroll.bounds.size.width - 24.0, 20.0)];
    label.text = title;
    label.textColor = UIColor.whiteColor;
    label.textAlignment = NSTextAlignmentRight;
    label.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium];
    [scroll addSubview:label];
    DVAValueLabels[index] = label;

    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(10.0, y + 18.0, scroll.bounds.size.width - 20.0, 26.0)];
    slider.minimumValue = minimum;
    slider.maximumValue = maximum;
    slider.value = initial;
    slider.tag = (NSInteger)index + 1;
    slider.minimumTrackTintColor = UIColor.systemTealColor;
    slider.maximumTrackTintColor = [UIColor colorWithWhite:0.50 alpha:0.7];
    [slider addTarget:[DVAActionTarget sharedTarget]
               action:@selector(sliderChanged:)
     forControlEvents:UIControlEventValueChanged];
    [scroll addSubview:slider];
    DVASliders[index] = slider;
    return slider;
}

static UISlider *DVA_CreateMixerSliderRow(UIScrollView *scroll,NSUInteger i,NSString *title,float min,float max,float initial,CGFloat y){
 UILabel *label=[[UILabel alloc]initWithFrame:CGRectMake(12,y,scroll.bounds.size.width-24,18)];
 label.text=title;label.textColor=UIColor.whiteColor;label.textAlignment=NSTextAlignmentRight;
 label.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];[scroll addSubview:label];DVAMixerValueLabels[i]=label;
 UISlider *slider=[[UISlider alloc]initWithFrame:CGRectMake(10,y+17,scroll.bounds.size.width-20,25)];
 slider.minimumValue=min;slider.maximumValue=max;slider.value=initial;slider.tag=(NSInteger)i;
 slider.minimumTrackTintColor=UIColor.systemTealColor;slider.maximumTrackTintColor=[UIColor colorWithWhite:.5 alpha:.7];
 [slider addTarget:[DVAActionTarget sharedTarget] action:@selector(mixerSliderChanged:) forControlEvents:UIControlEventValueChanged];
 [scroll addSubview:slider];DVAMixerSliders[i]=slider;return slider;
}
static void DVA_ApplyMixerValues(float ip,float bdb,float mdb,float tdb,float comp,float gate,float op,float ldb){
 ip=DVA_ClampSlider(ip,50,125);bdb=DVA_ClampSlider(bdb,-3,3);mdb=DVA_ClampSlider(mdb,-3,3);tdb=DVA_ClampSlider(tdb,-3,3);
 comp=DVA_ClampSlider(comp,0,100);gate=DVA_ClampSlider(gate,0,100);op=DVA_ClampSlider(op,50,200);ldb=DVA_ClampSlider(ldb,-12,-1);
 const double in=ip/100.0,b=pow(10,(double)bdb/20.0),m=pow(10,(double)mdb/20.0),t=pow(10,(double)tdb/20.0),out=op/100.0,lim=pow(10,(double)ldb/20.0);
 atomic_store_explicit(&DVA_MixerInputGainX1000,(uint32_t)lrint(in*1000),memory_order_release);
 atomic_store_explicit(&DVA_MixerBassGainX1000,(uint32_t)lrint(b*1000),memory_order_release);
 atomic_store_explicit(&DVA_MixerMidGainX1000,(uint32_t)lrint(m*1000),memory_order_release);
 atomic_store_explicit(&DVA_MixerTrebleGainX1000,(uint32_t)lrint(t*1000),memory_order_release);
 atomic_store_explicit(&DVA_MixerCompressorX1000,(uint32_t)lrint(comp*10),memory_order_release);
 atomic_store_explicit(&DVA_MixerGateX1000,(uint32_t)lrint(gate*10),memory_order_release);
 atomic_store_explicit(&DVA_MixerOutputGainX1000,(uint32_t)lrint(out*1000),memory_order_release);
 atomic_store_explicit(&DVA_MixerLimiterCeilingX10000,(uint32_t)lrint(lim*10000),memory_order_release);
 float v[8]={ip,bdb,mdb,tdb,comp,gate,op,ldb};
 NSArray<NSString*> *txt=@[
 [NSString stringWithFormat:@"تضخيم المدخل: %.0f%%",v[0]],[NSString stringWithFormat:@"Bass: %+.1f dB",v[1]],
 [NSString stringWithFormat:@"Mid: %+.1f dB",v[2]],[NSString stringWithFormat:@"Treble: %+.1f dB",v[3]],
 [NSString stringWithFormat:@"Compressor: %.0f%%",v[4]],[NSString stringWithFormat:@"Gate: %.0f%%",v[5]],
 [NSString stringWithFormat:@"مستوى الخرج: %.0f%%",v[6]],[NSString stringWithFormat:@"Limiter: %.1f dB",v[7]]];
 for(NSUInteger i=0;i<8;i++){if(DVAMixerSliders[i])DVAMixerSliders[i].value=v[i];if(DVAMixerValueLabels[i])DVAMixerValueLabels[i].text=txt[i];}
 NSUserDefaults *d=[NSUserDefaults standardUserDefaults];
 [d setFloat:ip forKey:@"DVA.Mixer.InputGain"];[d setFloat:bdb forKey:@"DVA.Mixer.BassDB"];
 [d setFloat:mdb forKey:@"DVA.Mixer.MidDB"];[d setFloat:tdb forKey:@"DVA.Mixer.TrebleDB"];
 [d setFloat:comp forKey:@"DVA.Mixer.Compressor"];[d setFloat:gate forKey:@"DVA.Mixer.Gate"];
 [d setFloat:op forKey:@"DVA.Mixer.Output"];[d setFloat:ldb forKey:@"DVA.Mixer.LimiterDB"];
}
static void DVA_LoadMixerSettings(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    float ip = [d objectForKey:@"DVA.Mixer.InputGain"] ? [d floatForKey:@"DVA.Mixer.InputGain"] : 100.0f;
    float b = [d objectForKey:@"DVA.Mixer.BassDB"] ? [d floatForKey:@"DVA.Mixer.BassDB"] : 0.0f;
    float m = [d objectForKey:@"DVA.Mixer.MidDB"] ? [d floatForKey:@"DVA.Mixer.MidDB"] : 0.0f;
    float t = [d objectForKey:@"DVA.Mixer.TrebleDB"] ? [d floatForKey:@"DVA.Mixer.TrebleDB"] : 0.0f;
    float c = [d objectForKey:@"DVA.Mixer.Compressor"] ? [d floatForKey:@"DVA.Mixer.Compressor"] : 0.0f;
    float g = [d objectForKey:@"DVA.Mixer.Gate"] ? [d floatForKey:@"DVA.Mixer.Gate"] : 0.0f;
    float o = [d objectForKey:@"DVA.Mixer.Output"] ? [d floatForKey:@"DVA.Mixer.Output"] : 100.0f;
    float l = [d objectForKey:@"DVA.Mixer.LimiterDB"] ? [d floatForKey:@"DVA.Mixer.LimiterDB"] : -1.0f;

    if ([d integerForKey:@"DVA.Mixer.ProfileVersion"] < 1) {
        [d setFloat:ip forKey:@"DVA.Mixer.Legacy.InputGain"];
        [d setFloat:b forKey:@"DVA.Mixer.Legacy.BassDB"];
        [d setFloat:m forKey:@"DVA.Mixer.Legacy.MidDB"];
        [d setFloat:t forKey:@"DVA.Mixer.Legacy.TrebleDB"];
        [d setFloat:c forKey:@"DVA.Mixer.Legacy.Compressor"];
        [d setFloat:g forKey:@"DVA.Mixer.Legacy.Gate"];
        [d setFloat:o forKey:@"DVA.Mixer.Legacy.Output"];
        [d setFloat:l forKey:@"DVA.Mixer.Legacy.LimiterDB"];
        ip = 100.0f; b = 0.0f; m = 0.0f; t = 0.0f;
        c = 0.0f; g = 0.0f; o = 100.0f; l = -1.0f;
        [d setInteger:1 forKey:@"DVA.Mixer.ProfileVersion"];
    }

    DVA_ApplyMixerValues(ip, b, m, t, c, g, o, l);
    atomic_store_explicit(&DVA_MixerEnabled, 0, memory_order_release);
}
static void DVA_LoadControlSettings(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL enabled = [defaults objectForKey:@"DVA.DeepVoice.Enabled"]
        ? [defaults boolForKey:@"DVA.DeepVoice.Enabled"] : NO;
    BOOL autoClean = [defaults objectForKey:@"DVA.AutoClean.Enabled"]
        ? [defaults boolForKey:@"DVA.AutoClean.Enabled"] : NO;

    const BOOL hasSavedControls =
        [defaults objectForKey:@"DVA.DeepVoice.Pitch"] != nil ||
        [defaults objectForKey:@"DVA.DeepVoice.Mix"] != nil ||
        [defaults objectForKey:@"DVA.DeepVoice.Warmth"] != nil ||
        [defaults objectForKey:@"DVA.DeepVoice.Output"] != nil ||
        [defaults objectForKey:@"DVA.DeepVoice.Compressor"] != nil ||
        [defaults objectForKey:@"DVA.DeepVoice.Gate"] != nil;

    float pitch = [defaults objectForKey:@"DVA.DeepVoice.Pitch"] ? [defaults floatForKey:@"DVA.DeepVoice.Pitch"] : 0.0f;
    float mix = [defaults objectForKey:@"DVA.DeepVoice.Mix"] ? [defaults floatForKey:@"DVA.DeepVoice.Mix"] : 0.0f;
    float warmth = [defaults objectForKey:@"DVA.DeepVoice.Warmth"] ? [defaults floatForKey:@"DVA.DeepVoice.Warmth"] : 0.0f;
    float output = [defaults objectForKey:@"DVA.DeepVoice.Output"] ? [defaults floatForKey:@"DVA.DeepVoice.Output"] : 100.0f;
    float compressor = [defaults objectForKey:@"DVA.DeepVoice.Compressor"] ? [defaults floatForKey:@"DVA.DeepVoice.Compressor"] : 0.0f;
    float gate = [defaults objectForKey:@"DVA.DeepVoice.Gate"] ? [defaults floatForKey:@"DVA.DeepVoice.Gate"] : 0.0f;

    NSInteger profileVersion = [defaults integerForKey:@"DVA.AudioProfile.Version"];
    if (profileVersion < 2) {
        if (hasSavedControls) {
            [defaults setFloat:pitch forKey:@"DVA.LegacyV1.Pitch"];
            [defaults setFloat:mix forKey:@"DVA.LegacyV1.Mix"];
            [defaults setFloat:warmth forKey:@"DVA.LegacyV1.Warmth"];
            [defaults setFloat:output forKey:@"DVA.LegacyV1.Output"];
            [defaults setFloat:compressor forKey:@"DVA.LegacyV1.Compressor"];
            [defaults setFloat:gate forKey:@"DVA.LegacyV1.Gate"];
            [defaults setBool:enabled forKey:@"DVA.LegacyV1.DeepVoice.Enabled"];
            [defaults setBool:autoClean forKey:@"DVA.LegacyV1.AutoClean.Enabled"];

            pitch = DVA_ClampSlider(pitch * 0.5f, -2.0f, 1.0f);
            warmth = DVA_ClampSlider(warmth * 0.35f, 0.0f, 100.0f);
            compressor = DVA_ClampSlider(compressor * 0.5f, 0.0f, 100.0f);
            gate = DVA_ClampSlider(gate * 0.45f, 0.0f, 100.0f);
        }
        [defaults setInteger:2 forKey:@"DVA.AudioProfile.Version"];
        profileVersion = 2;
    }

    if (profileVersion < 3) {
        [defaults setFloat:pitch forKey:@"DVA.LegacyV2.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV2.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV2.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV2.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV2.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV2.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV2.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV2.AutoClean.Enabled"];

        enabled = NO;
        pitch = 0.0f;
        mix = 0.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 10.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setInteger:3 forKey:@"DVA.AudioProfile.Version"];
        profileVersion = 3;
    }

    if (profileVersion < 4) {
        // Preserve the exact v3 profile, including cleanup and deep-voice toggles.
        [defaults setFloat:pitch forKey:@"DVA.LegacyV3.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV3.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV3.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV3.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV3.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV3.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV3.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV3.AutoClean.Enabled"];

        // Safe passthrough: no second denoiser, no local AGC, no pitch DSP.
        enabled = NO;
        autoClean = NO;
        pitch = 0.0f;
        mix = 0.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 0.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
        [defaults setInteger:4 forKey:@"DVA.AudioProfile.Version"];
    }

    if (profileVersion < 5) {
        // Preserve the v4 user profile before the new pitch engine replaces the
        // experimental ring-buffer shifter.
        [defaults setFloat:pitch forKey:@"DVA.LegacyV4.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV4.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV4.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV4.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV4.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV4.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV4.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV4.AutoClean.Enabled"];

        // New release always starts in a safe, no-effect state.
        enabled = NO;
        autoClean = NO;
        pitch = -2.5f;
        mix = 100.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 0.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
        [defaults setInteger:5 forKey:@"DVA.AudioProfile.Version"];
    }

    if (profileVersion < 6) {
        // Keep the complete v5 profile available through the legacy restore preset.
        [defaults setFloat:pitch forKey:@"DVA.LegacyV5.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV5.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV5.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV5.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV5.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV5.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV5.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV5.AutoClean.Enabled"];

        // New default is intentionally subtle; the effect still starts disabled.
        enabled = NO;
        autoClean = NO;
        pitch = -2.0f;
        mix = 80.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 0.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
        [defaults setInteger:6 forKey:@"DVA.AudioProfile.Version"];
    }

    if (profileVersion < 7) {
        // Preserve the v6 profile, then make the user's natural voice the default.
        [defaults setFloat:pitch forKey:@"DVA.LegacyV6.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV6.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV6.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV6.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV6.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV6.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV6.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV6.AutoClean.Enabled"];

        enabled = NO;
        autoClean = NO;
        pitch = 0.0f;
        mix = 0.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 0.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
        [defaults setInteger:7 forKey:@"DVA.AudioProfile.Version"];
    }

    if (profileVersion < 8) {
        [defaults setFloat:pitch forKey:@"DVA.LegacyV7.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV7.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV7.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV7.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV7.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV7.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV7.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV7.AutoClean.Enabled"];

        enabled = NO;
        autoClean = NO;
        pitch = -1.0f;
        mix = 60.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 0.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
        [defaults setInteger:8 forKey:@"DVA.AudioProfile.Version"];
    }

    if (profileVersion < 9) {
        // Preserve the v8 settings, then start from natural, unprocessed speech.
        [defaults setFloat:pitch forKey:@"DVA.LegacyV8.Pitch"];
        [defaults setFloat:mix forKey:@"DVA.LegacyV8.Mix"];
        [defaults setFloat:warmth forKey:@"DVA.LegacyV8.Warmth"];
        [defaults setFloat:output forKey:@"DVA.LegacyV8.Output"];
        [defaults setFloat:compressor forKey:@"DVA.LegacyV8.Compressor"];
        [defaults setFloat:gate forKey:@"DVA.LegacyV8.Gate"];
        [defaults setBool:enabled forKey:@"DVA.LegacyV8.DeepVoice.Enabled"];
        [defaults setBool:autoClean forKey:@"DVA.LegacyV8.AutoClean.Enabled"];

        enabled = NO;
        autoClean = NO;
        pitch = 0.0f;
        mix = 0.0f;
        warmth = 0.0f;
        output = 100.0f;
        compressor = 0.0f;
        gate = 0.0f;
        [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
        [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
        [defaults setInteger:9 forKey:@"DVA.AudioProfile.Version"];
        profileVersion = 9;
    }

    // Never auto-reactivate an injected audio hook or DSP effect on a later launch.
    // Keep the last choices for diagnostics, but make every startup pass-through.
    [defaults setBool:enabled forKey:@"DVA.LastSession.DeepVoice.Enabled"];
    [defaults setBool:autoClean forKey:@"DVA.LastSession.AutoClean.Enabled"];
    enabled = NO;
    autoClean = NO;
    [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
    [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];

    atomic_store_explicit(&DVA_DeepVoiceEnabled, 0, memory_order_relaxed);
    atomic_store_explicit(&DVA_AutoCleanEnabled, 0, memory_order_relaxed);
    DVA_ApplySliderValues(pitch, mix, warmth, output, compressor, gate);
}
static BOOL DVA_SetPreset(NSUInteger preset) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (preset == 0 || preset == 1 || preset == 3) {
        if (!DVA_PrepareAudioEffect(YES, NO)) return NO;
    }

    switch (preset) {
        case 0: // Moderate pitch shift.
            atomic_store_explicit(&DVA_DeepVoiceEnabled, 1, memory_order_relaxed);
            [defaults setBool:YES forKey:@"DVA.DeepVoice.Enabled"];
            DVA_ApplySliderValues(-1.0f, 80.0f, 0.0f, 100.0f, 0.0f, 0.0f);
            break;
        case 1: // Subtle pitch shift.
            atomic_store_explicit(&DVA_DeepVoiceEnabled, 1, memory_order_relaxed);
            [defaults setBool:YES forKey:@"DVA.DeepVoice.Enabled"];
            DVA_ApplySliderValues(-0.5f, 70.0f, 0.0f, 100.0f, 0.0f, 0.0f);
            break;
        case 2: // Natural safe passthrough.
            atomic_store_explicit(&DVA_DeepVoiceEnabled, 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_AutoCleanEnabled, 0, memory_order_relaxed);
            [defaults setBool:NO forKey:@"DVA.DeepVoice.Enabled"];
            [defaults setBool:NO forKey:@"DVA.AutoClean.Enabled"];
            DVA_ApplySliderValues(0.0f, 0.0f, 0.0f, 100.0f, 0.0f, 0.0f);
            break;
        case 3: // Stronger pitch shift, still within the guarded range.
            atomic_store_explicit(&DVA_DeepVoiceEnabled, 1, memory_order_relaxed);
            [defaults setBool:YES forKey:@"DVA.DeepVoice.Enabled"];
            DVA_ApplySliderValues(-1.5f, 85.0f, 0.0f, 100.0f, 0.0f, 0.0f);
            break;
        case 4: { // Restore a saved profile, but only after safe initialization.
            NSString *prefix = @"DVA.LegacyV1.";
            if ([defaults objectForKey:@"DVA.LegacyV2.Pitch"]) prefix = @"DVA.LegacyV2.";
            if ([defaults objectForKey:@"DVA.LegacyV3.Pitch"]) prefix = @"DVA.LegacyV3.";
            if ([defaults objectForKey:@"DVA.LegacyV4.Pitch"]) prefix = @"DVA.LegacyV4.";
            if ([defaults objectForKey:@"DVA.LegacyV5.Pitch"]) prefix = @"DVA.LegacyV5.";
            if ([defaults objectForKey:@"DVA.LegacyV6.Pitch"]) prefix = @"DVA.LegacyV6.";
            if ([defaults objectForKey:@"DVA.LegacyV7.Pitch"]) prefix = @"DVA.LegacyV7.";
            if ([defaults objectForKey:@"DVA.LegacyV8.Pitch"]) prefix = @"DVA.LegacyV8.";
            NSString *pitchKey = [prefix stringByAppendingString:@"Pitch"];
            if (![defaults objectForKey:pitchKey]) return NO;
            BOOL oldDeep = [defaults boolForKey:[prefix stringByAppendingString:@"DeepVoice.Enabled"]];
            BOOL oldClean = [defaults boolForKey:[prefix stringByAppendingString:@"AutoClean.Enabled"]];
            if ((oldDeep || oldClean) &&
                !DVA_PrepareAudioEffect(oldDeep, oldClean)) return NO;
            atomic_store_explicit(&DVA_DeepVoiceEnabled, oldDeep ? 1 : 0, memory_order_relaxed);
            atomic_store_explicit(&DVA_AutoCleanEnabled, oldClean ? 1 : 0, memory_order_relaxed);
            [defaults setBool:oldDeep forKey:@"DVA.DeepVoice.Enabled"];
            [defaults setBool:oldClean forKey:@"DVA.AutoClean.Enabled"];
            DVA_ApplySliderValues(
                [defaults floatForKey:[prefix stringByAppendingString:@"Pitch"]],
                [defaults floatForKey:[prefix stringByAppendingString:@"Mix"]],
                [defaults floatForKey:[prefix stringByAppendingString:@"Warmth"]],
                [defaults floatForKey:[prefix stringByAppendingString:@"Output"]],
                [defaults floatForKey:[prefix stringByAppendingString:@"Compressor"]],
                [defaults floatForKey:[prefix stringByAppendingString:@"Gate"]]);
            break;
        }
        default:
            return NO;
    }
    return YES;
}

static void DVA_SetMinimized(BOOL minimized, BOOL animated) {
    if (!DVARootPanel) return;
    DVAMinimized = minimized;

    CGFloat targetHeight = minimized ? 36.0 : 360.0;
    CGRect frame = DVARootPanel.frame;
    frame.size.height = targetHeight;

    DVACopyButton.hidden = minimized;
    DVAPitchButton.hidden = minimized;
    DVAAutoButton.hidden = minimized;
    DVAInfoLabel.hidden = minimized;
    DVAControlScroll.hidden = minimized || DVACharactersTabSelected || DVAMixerTabSelected;
    DVAMixerScroll.hidden = minimized || !DVAMixerTabSelected;
    DVACharacterScroll.hidden = minimized || !DVACharactersTabSelected;
    if (DVASettingsTabButton) DVASettingsTabButton.hidden = minimized;
    if (DVAMixerTabButton) DVAMixerTabButton.hidden = minimized;
    if (DVACharactersTabButton) DVACharactersTabButton.hidden = minimized;
    [DVAMinimizeButton setTitle:(minimized ? @"+" : @"−") forState:UIControlStateNormal];
    DVAMinimizeButton.accessibilityLabel = minimized ? @"Expand panel" : @"Minimize panel";

    void (^changes)(void) = ^{
        DVARootPanel.frame = frame;
        [DVARootPanel layoutIfNeeded];
    };

    if (animated) {
        [UIView animateWithDuration:0.18
                              delay:0
                            options:UIViewAnimationOptionCurveEaseInOut
                         animations:changes
                         completion:nil];
    } else {
        changes();
    }
}

static void DVA_ClosePanel(void) {
    if (DVATimer) {
        [DVATimer invalidate];
        DVATimer = nil;
    }
    [DVARootPanel removeFromSuperview];
    DVARootPanel = nil;
    DVAInfoLabel = nil;
    DVATitleLabel = nil;
    DVACopyButton = nil;
    DVAMinimizeButton = nil;
    DVACloseButton = nil;
    DVAPitchButton = nil;
    DVAAutoButton = nil;
    DVAControlScroll=nil;DVAMixerScroll=nil;DVACharacterScroll=nil;
    DVASettingsTabButton=nil;DVAMixerTabButton=nil;DVACharactersTabButton=nil;
    DVAMixerEnableButton=nil;DVAMixerResetButton=nil;
    for(NSUInteger i=0;i<6;i++){DVAValueLabels[i]=nil;DVASliders[i]=nil;}
    for(NSUInteger i=0;i<8;i++){DVAMixerValueLabels[i]=nil;DVAMixerSliders[i]=nil;}
    for(NSUInteger i=0;i<5;i++)DVAPresetButtons[i]=nil;
    DVAMinimized = NO;
}

static void DVA_ShowPanel(void) {
    if (DVARootPanel) {
        DVA_Update();
        return;
    }

    UIWindow *window = DVA_KeyWindow();
    if (!window) return;

    CGFloat width = MIN(window.bounds.size.width - 16.0, 300.0);
    CGFloat startY = MAX(window.safeAreaInsets.top + 10.0, 70.0);
    CGFloat availableHeight = window.bounds.size.height - startY - window.safeAreaInsets.bottom - 8.0;
    CGFloat height = MIN(360.0, MAX(250.0, availableHeight));

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((window.bounds.size.width - width) / 2.0, startY, width, height)];
    panel.backgroundColor = [UIColor colorWithWhite:0.035 alpha:0.96];
    panel.layer.cornerRadius = 12.0;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithWhite:0.72 alpha:0.72].CGColor;
    panel.clipsToBounds = YES;

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 36.0)];
    header.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.98];
    [panel addSubview:header];

    CGFloat closeX = width - 32.0;
    CGFloat minimizeX = width - 62.0;
    CGFloat copyX = width - 82.0;
    CGFloat autoX = 58.0;
    CGFloat deepX = 160.0;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(8.0, 6.0, 48.0, 24.0)];
    title.text = @"الصوت";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont boldSystemFontOfSize:12.0];
    title.userInteractionEnabled = YES;
    [header addSubview:title];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc]
        initWithTarget:[DVAActionTarget sharedTarget]
        action:@selector(movePanel:)];
    [title addGestureRecognizer:pan];

    UIButton *autoButton = DVA_Button(@"تنقية ✓", CGRectMake(autoX, 4.0, 96.0, 28.0),
                                      UIColor.systemGreenColor, 10.0);
    [autoButton addTarget:[DVAActionTarget sharedTarget]
                   action:@selector(toggleAutoClean:)
         forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:autoButton];

    UIButton *pitch = DVA_Button(@"تعديل الطبقة", CGRectMake(deepX, 4.0, 68.0, 28.0),
                                 UIColor.systemYellowColor, 10.0);
    [pitch addTarget:[DVAActionTarget sharedTarget]
              action:@selector(togglePitch:)
    forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:pitch];

    UIButton *copy = DVA_Button(@"نسخ", CGRectMake(copyX, 39.0, 72.0, 22.0),
                                UIColor.systemTealColor, 10.0);
    [copy addTarget:[DVAActionTarget sharedTarget]
             action:@selector(copyReport:)
   forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:copy];

    UIButton *minimize = DVA_Button(@"−", CGRectMake(minimizeX, 4.0, 26.0, 28.0),
                                    UIColor.whiteColor, 18.0);
    [minimize addTarget:[DVAActionTarget sharedTarget]
                 action:@selector(toggleMinimize:)
       forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:minimize];

    UIButton *close = DVA_Button(@"×", CGRectMake(closeX, 4.0, 26.0, 28.0),
                                 UIColor.systemRedColor, 20.0);
    [close addTarget:[DVAActionTarget sharedTarget]
              action:@selector(close:)
    forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:close];

    UILabel *info = [[UILabel alloc] initWithFrame:CGRectMake(8.0, 39.0, width - 96.0, 22.0)];
    info.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    info.font = [UIFont systemFontOfSize:9.5 weight:UIFontWeightMedium];
    info.numberOfLines = 1;
    info.textAlignment = NSTextAlignmentRight;
    info.adjustsFontSizeToFitWidth = YES;
    info.minimumScaleFactor = 0.75;
    [panel addSubview:info];

    const CGFloat tabWidth=(width-28.0)/3.0;
    UIButton *settingsTab=DVA_Button(@"إعدادات",CGRectMake(6,64,tabWidth,27),UIColor.systemTealColor,10);
    settingsTab.tag=0;
    [settingsTab addTarget:[DVAActionTarget sharedTarget] action:@selector(showVoiceTab:) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:settingsTab];
    UIButton *mixerTab=DVA_Button(@"مكسر",CGRectMake(10+tabWidth,64,tabWidth,27),UIColor.whiteColor,10);
    mixerTab.tag=1;
    [mixerTab addTarget:[DVAActionTarget sharedTarget] action:@selector(showVoiceTab:) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:mixerTab];
    UIButton *charactersTab=DVA_Button(@"أصوات الشخصيات",CGRectMake(14+2*tabWidth,64,tabWidth,27),UIColor.whiteColor,9);
    charactersTab.tag=2;
    [charactersTab addTarget:[DVAActionTarget sharedTarget] action:@selector(showVoiceTab:) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:charactersTab];

    CGRect contentFrame = CGRectMake(5.0, 96.0, width - 10.0, height - 102.0);
    UIScrollView *controls = [[UIScrollView alloc] initWithFrame:contentFrame];
    controls.backgroundColor = UIColor.clearColor;
    controls.alwaysBounceVertical = YES;
    controls.showsVerticalScrollIndicator = YES;
    [panel addSubview:controls];

    UIScrollView *characters = [[UIScrollView alloc] initWithFrame:contentFrame];
    characters.backgroundColor = UIColor.clearColor;
    characters.alwaysBounceVertical = YES;
    characters.showsVerticalScrollIndicator = YES;
    [panel addSubview:characters];

    UIScrollView *mixer=[[UIScrollView alloc]initWithFrame:contentFrame];
    mixer.backgroundColor=UIColor.clearColor;mixer.alwaysBounceVertical=YES;mixer.showsVerticalScrollIndicator=YES;
    [panel addSubview:mixer];
    UILabel *mt=[[UILabel alloc]initWithFrame:CGRectMake(8,3,mixer.bounds.size.width-16,18)];
    mt.text=@"المكسر الصوتي";mt.textColor=UIColor.whiteColor;mt.font=[UIFont boldSystemFontOfSize:11];mt.textAlignment=NSTextAlignmentRight;[mixer addSubview:mt];
    UIButton *enable=DVA_Button(@"تشغيل المكسر",CGRectMake(8,25,(mixer.bounds.size.width-24)*.62,27),UIColor.systemYellowColor,10);
    [enable addTarget:[DVAActionTarget sharedTarget] action:@selector(toggleMixer:) forControlEvents:UIControlEventTouchUpInside];[mixer addSubview:enable];
    UIButton *reset=DVA_Button(@"إعادة الضبط",CGRectMake(16+(mixer.bounds.size.width-24)*.62,25,(mixer.bounds.size.width-24)*.38,27),UIColor.whiteColor,10);
    [reset addTarget:[DVAActionTarget sharedTarget] action:@selector(resetMixer:) forControlEvents:UIControlEventTouchUpInside];[mixer addSubview:reset];
    UILabel *note=[[UILabel alloc]initWithFrame:CGRectMake(8,54,mixer.bounds.size.width-16,25)];
    note.text=@"Input • EQ • Compressor • Gate • Limiter ناعم | بلا صدى";note.textColor=[UIColor colorWithWhite:.78 alpha:1];
    note.font=[UIFont systemFontOfSize:8.5];note.textAlignment=NSTextAlignmentRight;note.adjustsFontSizeToFitWidth=YES;note.minimumScaleFactor=.75;[mixer addSubview:note];
    DVA_CreateMixerSliderRow(mixer,0,@"تضخيم المايك (Input Gain)",50,125,100,82);
    DVA_CreateMixerSliderRow(mixer,1,@"الجهير Bass",-3,3,0,126);
    DVA_CreateMixerSliderRow(mixer,2,@"الوسط Mid",-3,3,0,170);
    DVA_CreateMixerSliderRow(mixer,3,@"الحدة Treble",-3,3,0,214);
    DVA_CreateMixerSliderRow(mixer,4,@"ضغط الصوت Compressor",0,100,0,258);
    DVA_CreateMixerSliderRow(mixer,5,@"بوابة الضوضاء Gate",0,100,0,302);
    DVA_CreateMixerSliderRow(mixer,6,@"مستوى الخرج Output",50,200,100,346);
    DVA_CreateMixerSliderRow(mixer,7,@"سقف الحماية Limiter",-12,-1,-1,390);
    mixer.contentSize=CGSizeMake(mixer.bounds.size.width,438);
    UILabel *catalogueTitle = [[UILabel alloc] initWithFrame:
        CGRectMake(8.0, 4.0, characters.bounds.size.width - 16.0, 22.0)];
    catalogueTitle.text = @"أصوات الشخصيات";
    catalogueTitle.textColor = UIColor.whiteColor;
    catalogueTitle.font = [UIFont boldSystemFontOfSize:12.0];
    catalogueTitle.textAlignment = NSTextAlignmentRight;
    [characters addSubview:catalogueTitle];

    UILabel *catalogueNote = [[UILabel alloc] initWithFrame:
        CGRectMake(8.0, 34.0, characters.bounds.size.width - 16.0, 104.0)];
    catalogueNote.text = @"لا توجد حالياً نماذج تحويل صوت محلية مدمجة. اسم الشخصية وحده لا يصنع صوتها: يلزم نموذج عصبي مدرّب على عيّنة صوت مرخّصة لكل شخصية، ثم اختباره على iPhone قبل ربطه بميكروفون Roblox. لن تفتح هذه الخانة مواقع خارجية ولن تعرض أزراراً توهمك أن التحويل يعمل.";
    catalogueNote.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    catalogueNote.font = [UIFont systemFontOfSize:10.0];
    catalogueNote.textAlignment = NSTextAlignmentRight;
    catalogueNote.numberOfLines = 0;
    catalogueNote.adjustsFontSizeToFitWidth = YES;
    catalogueNote.minimumScaleFactor = 0.82;
    [characters addSubview:catalogueNote];

    UILabel *engineStatus = [[UILabel alloc] initWithFrame:
        CGRectMake(8.0, 146.0, characters.bounds.size.width - 16.0, 48.0)];
    const int pitchEngineReady = DVA_PitchEngineIsReady();
    const int pitchLatencySamples =
        DVA_PitchEngineInputLatencySamples() + DVA_PitchEngineOutputLatencySamples();
    const int pitchLatencyMs = pitchLatencySamples > 0
        ? (pitchLatencySamples * 1000) / 48000 : 0;
    engineStatus.text = @"الميكروفون يبدأ بوضع آمن دون اعتراض.\nلتعديل الطبقة: أغلق المايك، فعّل المؤثر، ثم افتحه.";
    engineStatus.textColor = UIColor.systemYellowColor;
    engineStatus.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightMedium];
    engineStatus.textAlignment = NSTextAlignmentRight;
    engineStatus.numberOfLines = 2;
    [characters addSubview:engineStatus];
    characters.contentSize = CGSizeMake(characters.bounds.size.width, 202.0);

    UILabel *presetTitle = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 4.0, width - 32.0, 20.0)];
    presetTitle.text = @"أوضاع جاهزة";
    presetTitle.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    presetTitle.font = [UIFont boldSystemFontOfSize:10.0];
    presetTitle.textAlignment = NSTextAlignmentRight;
    [controls addSubview:presetTitle];

    NSArray<NSString *> *presetNames = @[@"عميق", @"إذاعي", @"طبيعي", @"قوي", @"سابق"];
    CGFloat presetWidth = (controls.bounds.size.width - 36.0) / 5.0;
    NSUserDefaults *profileDefaults = [NSUserDefaults standardUserDefaults];
    BOOL hasLegacyProfile = [profileDefaults objectForKey:@"DVA.LegacyV3.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV7.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV6.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV5.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV4.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV3.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV2.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV1.Pitch"] != nil;
    for (NSUInteger i = 0; i < 5; i++) {
        UIButton *preset = DVA_Button(presetNames[i],
            CGRectMake(8.0 + i * (presetWidth + 4.0), 26.0, presetWidth, 30.0),
            i == 2 ? UIColor.systemTealColor : UIColor.whiteColor, 9.0);
        if (i == 4 && !hasLegacyProfile) {
            preset.enabled = NO;
            preset.alpha = 0.35;
        }
        preset.tag = (NSInteger)i;
        [preset addTarget:[DVAActionTarget sharedTarget]
                   action:@selector(selectPreset:)
         forControlEvents:UIControlEventTouchUpInside];
        [controls addSubview:preset];
        DVAPresetButtons[i] = preset;
    }

    DVA_CreateSliderRow(controls, 0, @"خفض الطبقة", -1.5f, 1.0f, 0.0f, 62.0);
    DVA_CreateSliderRow(controls, 1, @"قوة خفض الطبقة", 0.0f, 100.0f, 0.0f, 106.0);
    DVA_CreateSliderRow(controls, 2, @"دفء الصوت", 0.0f, 100.0f, 0.0f, 150.0);
    DVA_CreateSliderRow(controls, 3, @"مستوى الصوت", 50.0f, 150.0f, 100.0f, 194.0);
    DVA_CreateSliderRow(controls, 4, @"ضغط الصوت", 0.0f, 100.0f, 0.0f, 238.0);
    DVA_CreateSliderRow(controls, 5, @"خفض الضجيج بين الكلام", 0.0f, 100.0f, 0.0f, 282.0);
    controls.contentSize = CGSizeMake(controls.bounds.size.width, 330.0);
    DVA_LoadControlSettings();DVA_LoadMixerSettings();
    DVASettingsTabButton=settingsTab;DVAMixerTabButton=mixerTab;DVACharactersTabButton=charactersTab;
    DVAControlScroll=controls;DVAMixerScroll=mixer;DVACharacterScroll=characters;
    DVAMixerEnableButton=enable;DVAMixerResetButton=reset;
    NSUserDefaults *tabD=[NSUserDefaults standardUserDefaults];
    DVACharactersTabSelected=[tabD boolForKey:@"DVA.SelectedTab.Characters"];
    DVAMixerTabSelected=!DVACharactersTabSelected&&[tabD boolForKey:@"DVA.SelectedTab.Mixer"];
    DVA_UpdateTabButtons();
    controls.hidden=DVACharactersTabSelected||DVAMixerTabSelected;
    mixer.hidden=!DVAMixerTabSelected;characters.hidden=!DVACharactersTabSelected;

    BOOL legacyProfileAvailable = [profileDefaults objectForKey:@"DVA.LegacyV8.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV3.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV7.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV6.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV5.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV4.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV3.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV2.Pitch"] != nil ||
        [profileDefaults objectForKey:@"DVA.LegacyV1.Pitch"] != nil;
    DVAPresetButtons[4].enabled = legacyProfileAvailable;
    DVAPresetButtons[4].alpha = legacyProfileAvailable ? 1.0 : 0.35;

    DVARootPanel = panel;
    DVAInfoLabel = info;
    DVAAutoButton = autoButton;
    DVATitleLabel = title;
    DVACopyButton = copy;
    DVAPitchButton = pitch;
    int dspEnabled = atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed);
    [pitch setTitle:(dspEnabled ? @"تعديل الطبقة ✓" : @"تعديل الطبقة") forState:UIControlStateNormal];
    [pitch setTitleColor:(dspEnabled ? UIColor.systemGreenColor : UIColor.systemYellowColor) forState:UIControlStateNormal];
    DVAMinimizeButton = minimize;
    DVACloseButton = close;
    DVAMinimized = NO;

    [window addSubview:panel];
    [window bringSubviewToFront:panel];

    DVA_UpdateMixerButton();
    DVA_Update();
    DVATimer = [NSTimer scheduledTimerWithTimeInterval:1.5
                                                target:[DVAActionTarget sharedTarget]
                                              selector:@selector(refresh:)
                                              userInfo:nil
                                               repeats:YES];
}

@implementation DVAActionTarget
+ (instancetype)sharedTarget {
    static DVAActionTarget *target;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ target = [DVAActionTarget new]; });
    return target;
}
- (void)close:(UIButton *)sender {
    DVA_ClosePanel();
}
- (void)refresh:(NSTimer *)timer {
    DVA_Update();
}
- (void)toggleMinimize:(UIButton *)sender {
    DVA_SetMinimized(!DVAMinimized, YES);
}
- (void)togglePitch:(UIButton *)sender {
    int wasEnabled = atomic_load_explicit(&DVA_DeepVoiceEnabled, memory_order_relaxed);
    int enabled = wasEnabled ? 0 : 1;

    if (enabled && !DVA_PrepareAudioEffect(YES, NO)) {
        DVAInfoLabel.text = @"تعذر تجهيز محرك التخشين؛ بقي المايك بوضع آمن.";
        return;
    }

    atomic_store_explicit(&DVA_DeepVoiceEnabled, enabled, memory_order_release);
    [[NSUserDefaults standardUserDefaults] setBool:(enabled != 0) forKey:@"DVA.DeepVoice.Enabled"];
    [sender setTitle:(enabled ? @"تعديل الطبقة ✓" : @"تعديل الطبقة") forState:UIControlStateNormal];
    [sender setTitleColor:(enabled ? UIColor.systemGreenColor : UIColor.systemYellowColor)
                 forState:UIControlStateNormal];
    DVA_Update();
}
- (void)toggleAutoClean:(UIButton *)sender {
    int wasEnabled = atomic_load_explicit(&DVA_AutoCleanEnabled, memory_order_relaxed);
    int enabled = wasEnabled ? 0 : 1;

    if (enabled && !DVA_PrepareAudioEffect(NO, YES)) {
        DVAInfoLabel.text = @"تعذر تجهيز التنقية؛ بقي المايك بوضع آمن.";
        return;
    }

    atomic_store_explicit(&DVA_AutoCleanEnabled, enabled, memory_order_release);
    [[NSUserDefaults standardUserDefaults] setBool:(enabled != 0) forKey:@"DVA.AutoClean.Enabled"];
    DVA_Update();
}

- (void)copyReport:(UIButton *)sender {
    NSString *report = DVA_BuildReport();
    UIPasteboard.generalPasteboard.string = report;
    [sender setTitle:@"تم" forState:UIControlStateNormal];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (DVACopyButton == sender && DVARootPanel && !DVAMinimized) {
            [sender setTitle:@"نسخ" forState:UIControlStateNormal];
        }
    });
}
- (void)sliderChanged:(UISlider *)sender {
    float pitch = DVASliders[0] ? DVASliders[0].value : -2.6f;
    float mix = DVASliders[1] ? DVASliders[1].value : 100.0f;
    float warmth = DVASliders[2] ? DVASliders[2].value : 25.0f;
    float output = DVASliders[3] ? DVASliders[3].value : 100.0f;
    float compressor = DVASliders[4] ? DVASliders[4].value : 35.0f;
    float gate = DVASliders[5] ? DVASliders[5].value : 0.0f;
    DVA_ApplySliderValues(pitch, mix, warmth, output, compressor, gate);
    DVA_Update();
}
- (void)toggleMixer:(UIButton *)sender {
    int was=atomic_load_explicit(&DVA_MixerEnabled,memory_order_relaxed),on=was?0:1;
    if(on&&!DVA_PrepareAudioEffect(NO,NO)){if(DVAInfoLabel)DVAInfoLabel.text=@"تعذر تجهيز مراقبة الصوت؛ بقي المكسر متوقفاً.";return;}
    atomic_store_explicit(&DVA_MixerEnabled,on,memory_order_release);DVA_UpdateMixerButton();DVA_Update();
}
- (void)mixerSliderChanged:(UISlider *)sender {
    float v[8]={100,0,0,0,0,0,100,-1};for(NSUInteger i=0;i<8;i++)if(DVAMixerSliders[i])v[i]=DVAMixerSliders[i].value;
    DVA_ApplyMixerValues(v[0],v[1],v[2],v[3],v[4],v[5],v[6],v[7]);DVA_Update();
}
- (void)resetMixer:(UIButton *)sender {DVA_ApplyMixerValues(100,0,0,0,0,0,100,-1);DVA_Update();}
- (void)selectPreset:(UIButton *)sender {
    if (!DVA_SetPreset((NSUInteger)sender.tag)) {
        DVAInfoLabel.text = @"تعذر تجهيز المؤثر؛ لم يتم تشغيله.";
        return;
    }
    DVA_Update();
}
- (void)showVoiceTab:(UIButton *)sender {
    DVACharactersTabSelected=(sender.tag==2);DVAMixerTabSelected=(sender.tag==1);
    NSUserDefaults *d=[NSUserDefaults standardUserDefaults];
    [d setBool:DVACharactersTabSelected forKey:@"DVA.SelectedTab.Characters"];
    [d setBool:DVAMixerTabSelected forKey:@"DVA.SelectedTab.Mixer"];
    if(!DVAMinimized){DVAControlScroll.hidden=DVACharactersTabSelected||DVAMixerTabSelected;DVAMixerScroll.hidden=!DVAMixerTabSelected;DVACharacterScroll.hidden=!DVACharactersTabSelected;}
    DVA_UpdateTabButtons();DVA_UpdateMixerButton();
}
- (void)movePanel:(UIPanGestureRecognizer *)gesture {
    UIView *panel = gesture.view.superview.superview;
    UIWindow *window = panel.window;
    if (!panel || !window) return;

    CGPoint delta = [gesture translationInView:window];
    CGRect frame = panel.frame;
    frame.origin.x += delta.x;
    frame.origin.y += delta.y;

    CGFloat minX = 4.0;
    CGFloat maxX = MAX(minX, window.bounds.size.width - frame.size.width - 4.0);
    CGFloat minY = MAX(4.0, window.safeAreaInsets.top);
    CGFloat maxY = MAX(minY, window.bounds.size.height - frame.size.height - window.safeAreaInsets.bottom - 4.0);

    frame.origin.x = MIN(MAX(frame.origin.x, minX), maxX);
    frame.origin.y = MIN(MAX(frame.origin.y, minY), maxY);
    panel.frame = frame;
    [gesture setTranslation:CGPointZero inView:window];
}
@end

static void DVA_TryShow(int remaining) {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        DVA_ShowPanel();
        if (DVARootPanel) return;
    }
    if (remaining > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            DVA_TryShow(remaining - 1);
        });
    } else {
        NSLog(@"[DeltaAudioTrackProbe] Could not find active key window.");
    }
}

__attribute__((constructor))
static void DeltaAudioTrackProbeEntry(void) {
    // Install passive route observers before Roblox/WebRTC configures its AudioUnit.
    // DSP remains disabled; no pitch engine is created and RNNoise is not allocated.
    const BOOL observerReady = DVA_InstallAudioUnitRenderMonitor();
    NSLog(@"[DeltaArabicVoice] Early audio observer %@; microphone remains untouched until an effect is explicitly enabled.",
          observerReady ? @"installed" : @"failed");
    dispatch_async(dispatch_get_main_queue(), ^{
        DVA_TryShow(12);
    });
}
