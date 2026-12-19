#include "CaptureRouteGuard.h"
#include <stdio.h>

// These are other Apple Audio Unit FourCC values used only for negative tests.
#define TEST_GENERIC_OUTPUT_SUBTYPE ((UInt32)0x67656e72u) // 'genr'
#define TEST_GENERATOR_COMPONENT_TYPE ((UInt32)0x6175676eu) // 'augn'

int main(void) {
    if (!DVA_CaptureRouteIsEligible(
            DVA_CAPTURE_COMPONENT_TYPE_OUTPUT, DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1)) {
        fprintf(stderr, "RemoteIO microphone input should be accepted.\n");
        return 1;
    }
    if (!DVA_CaptureRouteIsEligible(
            DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO, 1, 1)) {
        fprintf(stderr, "VoiceProcessingIO microphone input should be accepted.\n");
        return 2;
    }
    if (DVA_CaptureRouteIsEligible(
            DVA_CAPTURE_COMPONENT_TYPE_OUTPUT, TEST_GENERIC_OUTPUT_SUBTYPE, 1, 1)) {
        fprintf(stderr, "Generic output must not be treated as microphone capture.\n");
        return 3;
    }
    if (DVA_CaptureRouteIsEligible(
            DVA_CAPTURE_COMPONENT_TYPE_OUTPUT, DVA_CAPTURE_SUBTYPE_REMOTE_IO, 0, 1)) {
        fprintf(stderr, "Playback bus 0 must never be treated as mic capture.\n");
        return 4;
    }
    if (DVA_CaptureRouteIsEligible(
            DVA_CAPTURE_COMPONENT_TYPE_OUTPUT, DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 0)) {
        fprintf(stderr, "Input-disabled I/O unit must fail closed.\n");
        return 5;
    }
    if (DVA_CaptureRouteIsEligible(
            TEST_GENERATOR_COMPONENT_TYPE, DVA_CAPTURE_SUBTYPE_REMOTE_IO, 1, 1)) {
        fprintf(stderr, "Non-output component type must fail closed.\n");
        return 6;
    }
    if (DVA_CaptureRouteIsEligible(
            DVA_CAPTURE_COMPONENT_TYPE_OUTPUT,
            DVA_CAPTURE_SUBTYPE_REMOTE_IO, 2, 1)) {
        fprintf(stderr, "Unknown render buses must fail closed.\n");
        return 7;
    }

    puts("PASS: capture route predicate rejects playback and unknown units.");
    return 0;
}
