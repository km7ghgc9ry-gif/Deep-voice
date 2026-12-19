#!/usr/bin/env python3
"""Static safety checks for the isolated RemoteIO Mixer path."""

from pathlib import Path

source = Path("LiveContainerTrackProbe/DeltaAudioTrackProbe.m").read_text(encoding="utf-8")
guard = Path("LiveContainerTrackProbe/CaptureRouteGuard.h").read_text(encoding="utf-8")


def section(start: str, end: str) -> str:
    start_at = source.find(start)
    if start_at < 0:
        raise AssertionError(f"missing function marker: {start}")
    end_at = source.find(end, start_at + len(start))
    if end_at < 0:
        raise AssertionError(f"missing end marker after: {start}")
    return source[start_at:end_at]


remote_processor = section(
    "static void DVA_ApplyRemoteIOMixer(",
    "static OSStatus DVA_MonitoredAudioUnitRender("
)
render = section(
    "static OSStatus DVA_MonitoredAudioUnitRender(",
    "static BOOL DVA_InstallAudioUnitRenderMonitor("
)
general_processor = section(
    "static void DVA_ApplyDeepVoicePCM16(",
    "static void DVA_AtomicMaxU32("
)
remote_observer = section(
    "static void DVA_ObserveRemoteIOSetProperty(",
    "static void DVA_PublishCaptureUnitIfValidated("
)

assert "DVA_MixerDSPProcess(" in remote_processor
assert "DVA_MixerDSPProcessFloat32(" in remote_processor
for forbidden in ("DVA_PitchEngineProcess", "rnnoise_process_frame",
                  "DVA_ApplyDeepVoicePCM16", "AVAudioSession",
                  "NSUserDefaults", "malloc(", "calloc(", "realloc(",
                  "pthread_mutex", "dispatch_sync", "objc_msgSend"):
    assert forbidden not in remote_processor, f"RemoteIO Mixer processor contains {forbidden}"

assert "DVA_RemoteIOMixerUnit" in render
assert "DVA_ApplyRemoteIOMixer(unit, numberFrames, ioData)" in render
assert "return status;" in render
assert "DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO" in general_processor
assert "DVA_RemoteIOInputEnabledUnit" in remote_observer
assert "DVA_RemoteIOStreamFormatUnit" in remote_observer
assert "DVA_RemoteIOMixerFormatIsSupported" in remote_observer

# The global DSP capture gate must remain strict VPIO; RemoteIO is admitted only
# by the separate mixer route predicate.
assert "componentSubType == DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO" in guard
assert "if (componentSubType == DVA_CAPTURE_SUBTYPE_REMOTE_IO) return 1;" in guard
assert "voiceProcessingActive" in guard

print("PASS: RemoteIO can reach only the Mixer DSP after same-unit input/format validation.")
print("PASS: RemoteIO cannot enter Pitch or RNNoise; strict VPIO DSP gate is retained.")
