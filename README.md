# Deep Voice for iOS

Experimental ARM64 audio-processing tweak for testing microphone capture in Roblox/Delta through LiveContainer.

## Current status

**v11 Early Capture Observer is experimental and not yet validated on an iPhone.** It installs passive AudioUnitRender and AudioUnitSetProperty observers in the dylib constructor, before Roblox/WebRTC normally configures its audio unit. No DSP is enabled at load. Processing remains disabled until the user explicitly enables an effect.

DSP is allowed only for the exact VoiceProcessingIO instance whose microphone input is enabled, whose capture stream format has been observed, and whose kAUVoiceIOProperty_BypassVoiceProcessing value is confirmed as 0. RemoteIO, playback bus 0, bypassed voice processing, and unverified units remain untouched.

The diagnostic report counts observed RemoteIO and VoiceProcessingIO setup events. This distinguishes a late observer from a route where Roblox actually uses RemoteIO. If only RemoteIO is observed, effects remain blocked; they are not forced onto an unverified path.

The v11 profile migration turns both effects off and sets a restrained -0.6 semitone target (slider -1.0, strength 60%). The previous v7 profile is preserved under the legacy restore preset.

## Build

A push to main builds an iOS arm64 dynamic library with the GitHub-hosted macos-26 runner, runs native pitch and VPIO capture-guard tests, verifies Mach-O architecture, and uploads:

- DeepVoice-EarlyObserver-v11.dylib
- DeepVoice-EarlyObserver-v11-Install.zip
- SHA256SUMS.txt

The Dylib is not an IPA and is not code-signed for a particular injection host.

## Important limits

- CI validates compilation and synthetic tests. It cannot certify behavior on an iPhone 12 Pro, Roblox Voice Chat, or LiveContainer.
- Start with both effects disabled. Test pitch alone first; keep RNNoise off until pitch behavior is confirmed.
- RNNoise currently processes only supported 480-sample frame groupings; unsupported callback sizes are counted and skipped.
- WebRTC AEC requires a synchronized far-end render reference; this tweak does not own that stream and does not inject a second AEC.
- No character-voice conversion model is bundled. Pitch shifting alone does not provide full voice conversion.
- Do not use this experimental build in an active voice session until the real-device test has passed.

## Public-repository safety

Never add signing certificates, .p12 files, provisioning profiles, passwords, API keys, or personal logs to this repository. The build does not require signing secrets.
