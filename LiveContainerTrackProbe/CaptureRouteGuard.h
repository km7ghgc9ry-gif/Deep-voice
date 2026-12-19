#ifndef DVA_CAPTURE_ROUTE_GUARD_H
#define DVA_CAPTURE_ROUTE_GUARD_H

#include <AudioToolbox/AudioToolbox.h>

// RemoteIO is retained only for an explicit negative test. Only
// VoiceProcessingIO with active system voice processing is eligible.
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
    const int supportedVoiceProcessingUnit =
        componentType == DVA_CAPTURE_COMPONENT_TYPE_OUTPUT &&
        componentSubType == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO;

    return supportedVoiceProcessingUnit &&
           renderBus == 1 &&
           microphoneInputEnabled != 0 &&
           voiceProcessingActive != 0;
}

#endif
