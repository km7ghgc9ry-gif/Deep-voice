# Deep Voice for iOS

Experimental ARM64 audio-processing tweak for testing microphone capture in Roblox/Delta through LiveContainer.

## Current status

**v9 Capture Guard is experimental.** It only attempts DSP after validating the exact `RemoteIO` or `VoiceProcessingIO` unit, input enablement on input bus 1, and the capture stream format for that same unit. Bus 0 and unverified units are passed through unchanged. If validation cannot be established, the effects stay bypassed.

This is a defensive routing check, not proof that every echo source is eliminated. Acoustic feedback from the iPhone speaker still requires the operating system voice-processing path or headphones. CI does not claim to validate a live iPhone/Roblox session.

## Build

The workflow is `.github/workflows/build-livecontainer-track-probe.yml`.

A push to `main` or a manual run builds an iOS **arm64** dynamic library with the GitHub-hosted `macos-26` runner, runs native pitch and capture-route tests, verifies the Mach-O architecture, and uploads:

- `DeepVoice-CaptureGuard-v9.dylib` (the raw dynamic library)
- `DeepVoice-CaptureGuard-v9-Install.zip` (library, notices, and install notes)
- `SHA256SUMS.txt`

Find the outputs under **Actions → latest successful run → Artifacts**. The Dylib is not an IPA and is not code-signed for a particular injection host.

## Important limits

- CI validates compilation and synthetic tests. It cannot certify behavior on an iPhone 12 Pro, in Roblox Voice Chat, or in LiveContainer.
- Start with both effects disabled. To test an effect, close the Roblox microphone, enable only one effect, then reopen the microphone.
- RNNoise currently processes only supported 480-sample frame groupings; unsupported callback sizes are counted and skipped.
- No child/female character-voice model is bundled. Pitch shifting alone does not provide full voice conversion.
- Do not use this experimental build in an active voice session until the real-device test has passed.

## Public-repository safety

Never add signing certificates, `.p12` files, provisioning profiles, passwords, API keys, or personal logs to this repository. The build does not require signing secrets.

## Third-party notices

Licenses and pinned upstream references for RNNoise, fishhook, Signalsmith Stretch, and Signalsmith Linear are kept with the relevant source files.