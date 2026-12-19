# Deep Voice for iOS

Experimental ARM64 audio-processing tweak for testing microphone capture in Roblox/Delta through LiveContainer.

## Current status

**v10 Natural Capture Guard is experimental and not yet validated on an iPhone.** DSP is allowed only for the exact VoiceProcessingIO instance whose microphone input is enabled, whose capture stream format has been observed, and whose kAUVoiceIOProperty_BypassVoiceProcessing value is confirmed as 0 (voice processing active). Plain RemoteIO, playback bus 0, bypassed voice processing, and unverified units remain untouched.

This is deliberately fail-closed. If Roblox does not expose a verifiable active VoiceProcessingIO instance after the hook is installed, the tweak will pass the microphone through unchanged rather than risk another distorted/echoing route. The guard does not implement a second acoustic echo canceller. Apple documents Voice Processing I/O as the path that supplies voice-chat processing such as echo cancellation and noise suppression.

The new profile migration resets pitch shift, cleanup, warmth, compression, and gating to neutral/off by default. Previous v6 settings are preserved under the legacy restore preset.

## Build

The workflow is .github/workflows/build-livecontainer-track-probe.yml.

A push to main builds an iOS arm64 dynamic library with the GitHub-hosted macos-26 runner, runs native pitch and VPIO capture-guard tests, verifies the Mach-O architecture, and uploads:

- DeepVoice-NaturalCapture-v10.dylib (the raw dynamic library)
- DeepVoice-NaturalCapture-v10-Install.zip (library, notices, and install notes)
- SHA256SUMS.txt

Find the outputs under Actions → latest successful run → Artifacts. The Dylib is not an IPA and is not code-signed for a particular injection host.

## Important limits

- CI validates compilation and synthetic tests. It cannot certify behavior on an iPhone 12 Pro, Roblox Voice Chat, or LiveContainer.
- Start with both effects disabled. The new defaults preserve the original voice; pitch change and RNNoise remain opt-in.
- RNNoise currently processes only supported 480-sample frame groupings; unsupported callback sizes are counted and skipped.
- WebRTC AEC requires a synchronized far-end render reference; this tweak does not own that stream and does not inject a second AEC.
- No character-voice conversion model is bundled. Pitch shifting alone does not provide full voice conversion.
- Do not use this experimental build in an active voice session until the real-device test has passed.

## Public-repository safety

Never add signing certificates, .p12 files, provisioning profiles, passwords, API keys, or personal logs to this repository. The build does not require signing secrets.

## Third-party notices

Licenses and pinned upstream references for RNNoise, fishhook, Signalsmith Stretch, and Signalsmith Linear are kept with the relevant source files.
