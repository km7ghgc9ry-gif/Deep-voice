#!/usr/bin/env python3
"""Static safety checks for the RNNoise realtime/control-thread boundary."""

from pathlib import Path
import sys

SOURCE = Path("LiveContainerTrackProbe/DeltaAudioTrackProbe.m")
text = SOURCE.read_text(encoding="utf-8")


def section(start: str, end: str) -> str:
    start_at = text.find(start)
    if start_at < 0:
        raise AssertionError(f"missing function marker: {start}")
    end_at = text.find(end, start_at + len(start))
    if end_at < 0:
        raise AssertionError(f"missing end marker after: {start}")
    return text[start_at:end_at]


processor = section(
    "static int DVA_RNNoiseProcessStreamFrame(",
    "static void DVA_ApplyDeepVoicePCM16("
)
apply_callback = section(
    "static void DVA_ApplyDeepVoicePCM16(",
    "static void DVA_AtomicMaxU32("
)
render_callback = section(
    "static OSStatus DVA_MonitoredAudioUnitRender(",
    "static BOOL DVA_InstallAudioUnitRenderMonitor("
)
recovery_request = section(
    "static void DVA_RequestRNNoiseRecovery(void)",
    "/* Only call from a control/UI thread."
)
control_reset = section(
    "static BOOL DVA_ResetRNNoisePipelineOnControlThread(",
    "/* Timer-driven retry."
)
control_retry = section(
    "static void DVA_TryRecoverRNNoiseOnControlThread(void)",
    "static int DVA_RNNoiseProcessStreamFrame("
)

# RNNoise model init/reset must never run in either realtime callback.
assert "rnnoise_init(" not in processor
assert "rnnoise_init(" not in apply_callback
assert "rnnoise_init(" not in render_callback
assert text.count("rnnoise_init(") == 2, "unexpected RNNoise init call site"

# The control thread must serialize model reinitialization against rendering.
for name, block in (("control reset", control_reset), ("control retry", control_retry)):
    assert "atomic_flag_test_and_set_explicit(&DVA_DSPRenderBusy" in block, name
    assert "atomic_flag_clear_explicit(&DVA_DSPRenderBusy" in block, name
    assert "rnnoise_init(" in block, name

# The realtime recovery request is atomic-only and fails closed immediately.
assert "atomic_store_explicit(&DVA_AutoCleanEnabled, 0" in recovery_request
for forbidden in ("rnnoise_init(", "rnnoise_create(", "DVA_ResetRNNoiseStreamState(",
                  "NSUserDefaults", "AVAudioSession", "malloc(", "free("):
    assert forbidden not in recovery_request, f"realtime recovery request contains {forbidden}"

# The AudioUnit render hook forwards the original call once and stays free of
# blocking, allocation, Objective-C and audio-session work.
assert render_callback.count("original(unit, actionFlags, timeStamp,") == 1
for forbidden in ("rnnoise_init(", "rnnoise_create(", "AVAudioSession",
                  "NSUserDefaults", "malloc(", "calloc(", "realloc(", "free(",
                  "pthread_mutex", "dispatch_sync", "objc_msgSend", "fopen("):
    assert forbidden not in render_callback, f"render callback contains {forbidden}"

# Keep the hard identity gate: exact validated VPIO input unit, bus 1 only.
assert "outputBus != 1" in apply_callback
assert "configuredUnit != (uintptr_t)unit" in apply_callback
assert "DVA_CAPTURE_SUBTYPE_VOICE_PROCESSING_IO" in apply_callback

# Keep audio-session configuration owned by Roblox/iOS. This project only reads
# the relevant state for diagnostics and never changes AVAudioSession policy.
for forbidden in ("setCategory:", "setMode:", "setActive:", "setPreferredInput:",
                  "setPrefersEchoCancelledInput:", "setVoiceProcessingEnabled:"):
    assert forbidden not in text, f"unexpected AVAudioSession mutation: {forbidden}"

assert "DVA_RNNoiseStreamResetRequested" not in text
assert "DVA_RNNoiseRecoveryRequired" in text
assert "DVA_RNNoiseRecoveryEvents" in text
assert "rnnoise_process_frame(" in processor

print("PASS: RNNoise model reset stays on guarded control thread.")
print("PASS: realtime callbacks contain no RNNoise initialization, allocation or blocking APIs.")
print("PASS: VPIO-only capture identity and bus-1 safety gate remain enforced.")
print("PASS: no AVAudioSession configuration is modified.")
