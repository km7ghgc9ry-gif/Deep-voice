Third-party DSP source attribution

Signalsmith Stretch
Repository: https://github.com/Signalsmith-Audio/signalsmith-stretch
Pinned upstream commit: 88061fd4eda56a2353c5d65c74aa3f4ccf76f9da
Vendored header: signalsmith-stretch.h
License: MIT (see SIGNALSMITH-STRETCH-MIT.txt)

Signalsmith Linear
Repository: https://github.com/Signalsmith-Audio/linear
Pinned upstream commit: 7bb1c8f36794d6980080ce817c91f8da8fe56a66
Vendored headers: signalsmith-linear/stft.h, fft.h, platform/fft-accelerate.h
License: MIT (see SIGNALSMITH-LINEAR-MIT.txt)

The upstream headers are vendored at pinned revisions so builds do not download
mutable third-party code during the workflow. The processing engine is configured
for mono 48 kHz PCM16, 2048-sample analysis blocks, 480-sample intervals and
split computation. Input/output algorithm latency is queried at runtime.

No claim of studio-quality or artifact-free speech is made without device testing.
