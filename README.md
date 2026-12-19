# Deep Voice | iOS voice processing

Experimental ARM64 Dylib for microphone processing inside Delta/LiveContainer.

## v13 Mixer
Dedicated Mixer tab with input gain (50–200%), three-band Bass/Mid/Treble EQ (-6 to +6 dB), compressor strength, soft gate, output gain (50–200%), and soft peak limiter (-12 to -1 dB ceiling). Defaults are neutral. Parameter values persist, but the mixer is disabled at every launch. No reverb, echo, delay, chorus, or room simulation is included.

## Capture safety
The v12 VoiceProcessingIO capture guard is retained. DSP is still restricted to the same validated VPIO microphone capture instance. RemoteIO, playback bus 0, bypassed VPIO, and unknown routes remain unchanged. The tweak does not replace Roblox's audio session, native AGC, or system echo cancellation.

## Tests and limits
Native DSP tests cover unity, input gain, all EQ bands, compression, soft gate, and peak limiting. The real-time mixer uses fixed state and avoids allocation, locks, Objective-C calls, and I/O in the render callback. CI does not certify subjective speech quality or live Roblox stability on iPhone. Keep the known-good v12 Dylib for rollback and test the mixer alone first.

The package is a Dylib, not an IPA, and contains no signing certificate. Do not commit certificates, P12 files, passwords, or API keys to this public repository.
