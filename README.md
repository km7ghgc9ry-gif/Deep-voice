# Deep Voice for iOS

Experimental ARM64 audio-processing tweak for testing microphone capture in Roblox/Delta through LiveContainer.

## Current status

**v12 Element Fix is experimental and not yet validated on an iPhone.** It corrects the VoiceProcessingIO microphone-property element: bypass and AGC reads now use global scope, element 1, matching WebRTC's iOS input-bus usage. The hook also observes changes to the bypass property on element 1. In earlier builds, these properties were read/observed at element 0, which did not match WebRTC's source implementation.

DSP is allowed only for the exact VoiceProcessingIO instance whose microphone input is enabled, whose capture stream format has been observed, and whose bypass property read at input element 1 is confirmed as 0. RemoteIO, playback bus 0, bypassed voice processing, and unverified units remain untouched.

The report now includes OSStatus results for both bypass and AGC property reads, so an unavailable property is distinguishable from a successful read showing enabled/disabled state.

## Build

A push to main builds an iOS arm64 dynamic library, runs native pitch and capture-guard tests including the input-element invariant, verifies Mach-O architecture, and uploads:

- DeepVoice-ElementFix-v12.dylib
- DeepVoice-ElementFix-v12-Install.zip
- SHA256SUMS.txt

The Dylib is not an IPA and is not code-signed for a particular injection host.

## Important limits

- CI validates compilation and synthetic tests. It cannot certify behavior on iPhone 12 Pro, Roblox Voice Chat, or LiveContainer.
- Start with pitch off and cleanup off. First test one effect with the microphone closed before activation.
- RNNoise currently processes only supported 480-sample frame groupings; unsupported callback sizes are counted and skipped.
- WebRTC AEC requires a synchronized far-end render reference; this tweak does not own that stream and does not inject a second AEC.
- No character-voice conversion model is bundled. Pitch shifting alone does not provide full voice conversion.
- Do not use this experimental build in an active voice session until the real-device test has passed.

## Public-repository safety

Never add signing certificates, .p12 files, provisioning profiles, passwords, API keys, or personal logs to this repository. The build does not require signing secrets.
