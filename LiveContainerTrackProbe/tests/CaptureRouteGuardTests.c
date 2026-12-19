#include "CaptureRouteGuard.h"
#include <stdio.h>

#define TEST_GENERIC_OUTPUT_SUBTYPE ((UInt32)0x67656e72u) // 'genr'
#define TEST_GENERATOR_COMPONENT_TYPE ((UInt32)0x6175676eu) // 'augn'

int main(void) {
    if (DVA_CAPTURE_VOICE_PROCESSING_INPUT_ELEMENT != 1u) {
        fprintf(stderr, "VoiceProcessingIO microphone input element must remain bus 1.\n");
        return 9;
    }

    // Only the positively verified, active VoiceProcessingIO uplink is mutable.
    if (!DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 1)) return 1;

    // Fail closed if Apple's processing state or mic input is not confirmed.
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 0)) return 2;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 0, 1)) return 3;

    // RemoteIO is always pass-through, even with a verified bus-1 microphone.
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 0)) return 4;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 1)) return 5;

    // Wrong buses, non-output components and unknown subtypes are rejected.
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 0, 1, 1)) return 6;
    if (DVA_CaptureRouteIsEligible(TEST_GENERATOR_COMPONENT_TYPE,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 1)) return 7;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            TEST_GENERIC_OUTPUT_SUBTYPE, 1, 1, 1)) return 8;

    // Mixer-only RemoteIO admission requires the same-unit mic enable and a
    // positively observed, supported stream format. It does not require AEC.
    if (!DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 1, 0)) return 10;
    if (DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 0, 1, 0)) return 11;
    if (DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 0, 0)) return 12;
    if (DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 0, 1, 1, 0)) return 13;
    if (DVA_MixerCaptureRouteIsEligible(TEST_GENERIC_OUTPUT_SUBTYPE,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 1, 0)) return 14;
    if (DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            TEST_GENERIC_OUTPUT_SUBTYPE, 1, 1, 1, 0)) return 15;
    if (!DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 1, 1)) return 16;
    if (DVA_MixerCaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 1, 0)) return 17;

    puts("PASS: Pitch/RNNoise remain active-VPIO-only; Mixer accepts only verified RemoteIO or active VPIO.");
    return 0;
}
