#ifndef DVA_CAPTURE_ROUTE_GUARD_H
#define DVA_CAPTURE_ROUTE_GUARD_H

#include <AudioToolbox/AudioToolbox.h>

// RemoteIO is eligible only after its exact unit is observed with microphone
// input enabled and its mic stream format configured on bus 1. RemoteIO does
// not itself prove that voice-specific echo cancellation is active.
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
    const int correctComponent =
        componentType == DVA_CAPTURE_COMPONENT_TYPE_OUTPUT;
    const int verifiedRemoteIOMic =
        componentSubType == DVA_CAPTURE_SUBTYPE_REMOTE_IO;
    const int activeVoiceProcessingMic =
        componentSubType == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO &&
        voiceProcessingActive != 0;

    return correctComponent &&
           (verifiedRemoteIOMic || activeVoiceProcessingMic) &&
           renderBus == 1 &&
           microphoneInputEnabled != 0;
}

#endif
