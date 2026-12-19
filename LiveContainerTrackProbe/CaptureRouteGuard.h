#ifndef DVA_CAPTURE_ROUTE_GUARD_H
#define DVA_CAPTURE_ROUTE_GUARD_H

#include <AudioToolbox/AudioToolbox.h>

// Apple Audio Unit component FourCC values from AUComponent.h.
// RemoteIO is declared only for iOS in Apple's headers, so using the exact
// FourCC values here keeps this pure predicate testable on macOS CI as well.
// Output='auou', RemoteIO='rioc', VoiceProcessingIO='vpio'.
#define DVA_CAPTURE_COMPONENT_TYPE_OUTPUT ((UInt32)0x61756f75u)
#define DVA_CAPTURE_SUBTYPE_REMOTE_IO ((UInt32)0x72696f63u)
#define DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO ((UInt32)0x7670696fu)

// AudioUnitRender itself has no Scope argument; the scope/element checks
// happen when observing AudioUnitSetProperty configuration.
static inline int DVA_CaptureRouteIsEligible(
    UInt32 componentType,
    UInt32 componentSubType,
    UInt32 renderBus,
    int microphoneInputEnabled) {
    const int supportedOutputUnit =
        componentType == DVA_CAPTURE_COMPONENT_TYPE_OUTPUT &&
        (componentSubType == DVA_CAPTURE_SUBTYPE_REMOTE_IO ||
         componentSubType == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO);

    return supportedOutputUnit && renderBus == 1 && microphoneInputEnabled != 0;
}

#endif
