#ifndef DVA_CAPTURE_ROUTE_GUARD_H
#define DVA_CAPTURE_ROUTE_GUARD_H

#include <AudioToolbox/AudioToolbox.h>

// Safety policy: injected DSP is allowed only on an Audio Unit whose
// VoiceProcessingIO uplink has been positively observed as active. A verified
// RemoteIO bus-1 capture is microphone input, but it does not establish AEC;
// speaker audio can therefore be re-captured acoustically and must pass through.
#define DVA_CAPTURE_COMPONENT_TYPE_OUTPUT ((UInt32)0x61756f75u)
#define DVA_CAPTURE_SUBTYPE_REMOTE_IO ((UInt32)0x72696f63u)
#define DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO ((UInt32)0x7670696fu)
#define DVA_CAPTURE_VOICE_PROCESSING_INPUT_ELEMENT ((UInt32)1u)

static inline int DVA_CaptureRouteIsEligible(
    UInt32 componentType,
    UInt32 componentSubType,
    UInt32 renderBus,
    int microphoneInputEnabled,
    int voiceProcessingActive) {
    return componentType == DVA_CAPTURE_COMPONENT_TYPE_OUTPUT &&
           componentSubType == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO &&
           renderBus == 1 &&
           microphoneInputEnabled != 0 &&
           voiceProcessingActive != 0;
}

/* Mixer policy is intentionally wider than the pitch/RNNoise policy.
 * Verified RemoteIO may run EQ/gain/comp/gate/limiter only; it does not imply AEC.
 */
static inline int DVA_MixerCaptureRouteIsEligible(
    UInt32 componentType,
    UInt32 componentSubType,
    UInt32 renderBus,
    int microphoneInputEnabled,
    int streamFormatSupported,
    int voiceProcessingActive) {
    if (componentType != DVA_CAPTURE_COMPONENT_TYPE_OUTPUT ||
        renderBus != 1 || microphoneInputEnabled == 0 ||
        streamFormatSupported == 0) return 0;
    if (componentSubType == DVA_CAPTURE_SUBTYPE_REMOTE_IO) return 1;
    if (componentSubType == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO)
        return voiceProcessingActive != 0;
    return 0;
}

#endif
