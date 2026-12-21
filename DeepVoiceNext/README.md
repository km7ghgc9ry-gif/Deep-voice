# Deep Voice Next — experimental native voice engine

This directory starts a clean, independently testable processing engine. It does **not** replace or delete the existing v17 tweak.

## Current scope

- Native C ABI around the upstream pbshift C++17 streaming engine.
- Mono, 48 kHz, planar Float32 processing.
- Voice mode, Live tier, pitch-only insert (timeStretch = 1.0).
- Fixed-size scratch storage and a pre-primed latency queue.
- Variable host callback sizes up to 4096 frames.
- Sticky fail-closed behavior on output underflow, oversized callbacks, unsupported sample rates, or invalid setup.
- Control-thread creation/destruction and atomic pitch requests.
- Host regression tests and an iOS ARM64 static-library build.

## What this is not

This is an engine SDK prototype. The workflow emits a Mach-O ARM64 dynamic library named `DeepVoiceNext-Engine.dylib`, but it exports only the `DVN_*` C API. It has no constructor, Roblox hooks, UI, or automatic microphone processing, so loading it alone does not change voice. The current Roblox bridge still supplies mono PCM16 from a validated VPIO capture route; an integration adapter must convert that buffer to Float32, call this engine, and convert back. That bridge is deliberately not enabled until the standalone engine passes CI and real-device testing.

It is not a system-wide virtual microphone. An ordinary iOS app or Dylib cannot publish a microphone input for every unrelated app.

## Why pbshift

The Voice mode is documented as a causal streaming pitch engine. The upstream project reports about 46 ms input latency at 48 kHz and says the Voice path allocates its fixed working buffers during configure(), not on the audio thread. Those are upstream claims, not measurements on this iPhone. The adapter obtains the actual inputLatency() and outputLatency() values from the built engine and primes with silence before processing. See the upstream README and examples/realtime_insert.cpp.

Upstream source is pinned in UPSTREAM_LOCKS.md. The iOS build removes the upstream CMake -mavx flag; AVX is not an iPhone ARM64 instruction set. The resulting build must pass the ARM64 compile/link gate before this candidate can be considered for integration.

## Real-time contract

DVN_ProcessMonoFloat32() is intended for one serialized audio-render stream:
- no heap allocation, file/network I/O, Objective-C, locks, or waits in the adapter's process function;
- the Stretcher is configured and primed before rendering begins;
- callback sizes from 1 to 4096 samples are accepted;
- output is written only after the engine returns the full requested callback size;
- any underflow trips a sticky fault and leaves the current input buffer unchanged (pass-through);
- create and destroy only on the control thread, after the audio callback has stopped;
- one DVNVoiceEngine instance per stream.

The upstream engine's internal real-time guarantee is a dependency assumption and is not proven by scanning this wrapper. Keep the native upstream tests and benchmark gates enabled.

## Echo cancellation boundary

This module does not claim to cancel acoustic echo. WebRTC APM's echo canceller requires both the capture stream and a synchronized reverse/render reference stream. The present Roblox bridge has not validated a usable render-reference tap. Until that exists, do not enable AEC by guessing or by processing the microphone alone.

## Build

See .github/workflows/build-deep-voice-next.yml. It:
1. checks out exact upstream commits;
2. builds and runs upstream native CTest gates on macOS;
3. tests this adapter with irregular callbacks and pitch-shifted synthetic speech;
4. compiles the adapter and static dependencies for arm64-apple-ios15.0;
5. uploads an experimental SDK archive with license notices.

A green workflow means source tests and ARM64 compilation passed. It does not certify the subjective quality, thermal behavior, latency under Roblox load, or microphone routing on a physical iPhone.
