#include "CaptureRouteGuard.h"
#include <stdio.h>

#define TEST_GENERIC_OUTPUT_SUBTYPE ((UInt32)0x67656e72u) // 'genr'
#define TEST_GENERATOR_COMPONENT_TYPE ((UInt32)0x6175676eu) // 'augn'

int main(void) {
    if (DVA_CAPTURE_VOICE_PROCESSING_INPUT_ELEMENT != 1u) {
        fprintf(stderr, "VoiceProcessingIO microphone input element must remain 1.\n");
        return 9;
    }
    if (!DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 1)) return 1;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 0)) return 2;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1, 1)) return 3;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 0, 1, 1)) return 4;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 0, 1)) return 5;
    if (DVA_CaptureRouteIsEligible(TEST_GENERATOR_COMPONENT_TYPE,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1, 1)) return 6;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            TEST_GENERIC_OUTPUT_SUBTYPE, 1, 1, 1)) return 7;
    if (DVA_CaptureRouteIsEligible(DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 2, 1, 1)) return 8;

    puts("PASS: capture guard accepts only active VoiceProcessingIO microphone input.");
    return 0;
}
