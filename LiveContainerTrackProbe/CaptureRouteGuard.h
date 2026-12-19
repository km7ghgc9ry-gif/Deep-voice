#ifndef DVA_CAPTURE_ROUTE_GUARD_H
#define DVA_CAPTURE_ROUTE_GUARD_H

#include <AudioToolbox/AudioToolbox.h>

// Pure routing predicate shared by the tweak and native CI tests.
// AudioUnitRender itself has no Scope argument; the scope/element checks
// happen when observing AudioUnitSetProperty configuration.
static inline int DVA_CaptureRouteIsEligible(
    UInt32 componentType,
    UInt32 componentSubType,
    UInt32 renderBus,
    int microphoneInputEnabled) {
    const int supportedOutputUnit =
        componentType == kAudioUnitType_Output &&
        (componentSubType == kAudioUnitSubType_RemoteIO ||
         componentSubType == kAudioUnitSubType_VoiceProcessingIO);

    return supportedOutputUnit && renderBus == 1 && microphoneInputEnabled != 0;
}

#endif
