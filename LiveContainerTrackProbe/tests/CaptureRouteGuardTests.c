#include "CaptureRouteGuard.h"
#include <stdio.h>

int main(void) {
    if (!DVA_CaptureRouteIsEligible(
            kAudioUnitType_Output, kAudioUnitSubType_RemoteIO, 1, 1)) {
        fprintf(stderr, "RemoteIO microphone input should be accepted.\n");
        return 1;
    }
    if (!DVA_CaptureRouteIsEligible(
            kAudioUnitType_Output, kAudioUnitSubType_VoiceProcessingIO, 1, 1)) {
        fprintf(stderr, "VoiceProcessingIO microphone input should be accepted.\n");
        return 2;
    }
    if (DVA_CaptureRouteIsEligible(
            kAudioUnitType_Output, kAudioUnitSubType_GenericOutput, 1, 1)) {
        fprintf(stderr, "Generic output must not be treated as microphone capture.\n");
        return 3;
    }
    if (DVA_CaptureRouteIsEligible(
            kAudioUnitType_Output, kAudioUnitSubType_RemoteIO, 0, 1)) {
        fprintf(stderr, "Playback bus 0 must never be treated as mic capture.\n");
        return 4;
    }
    if (DVA_CaptureRouteIsEligible(
            kAudioUnitType_Output, kAudioUnitSubType_RemoteIO, 1, 0)) {
        fprintf(stderr, "Input-disabled I/O unit must fail closed.\n");
        return 5;
    }
    if (DVA_CaptureRouteIsEligible(
            kAudioUnitType_Generator, kAudioUnitSubType_RemoteIO, 1, 1)) {
        fprintf(stderr, "Non-output component type must fail closed.\n");
        return 6;
    }
    puts("PASS: capture route predicate rejects playback and unknown units.");
    return 0;
}
