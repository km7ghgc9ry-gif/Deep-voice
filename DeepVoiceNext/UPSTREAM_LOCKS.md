# Locked upstream sources

The experiment uses exact commit IDs, not floating branches.

| Component | Repository | Commit | License / notice |
|---|---|---|---|
| pbshift | https://github.com/pbtechlab/pbshift | fe4314bae720c844a0d009e94cf330c7772b82f1 | MIT |
| pffft | https://github.com/marton78/pffft | c136dfb36314058c8e2fcbca5cd5a113b083ea26 | BSD-like; preserve upstream notices |
| Signalsmith Linear | https://github.com/Signalsmith-Audio/linear | de55e6a50ffcf6f8f43f649692d94691c7025151 | MIT |

The pbshift repository documents these as build dependencies and keeps them outside its Git tree. Its CMake file adds -mavx to pffft for non-MSVC builds. This experiment removes only that flag in the temporary CI checkout, because ARM64 iOS does not implement AVX. No upstream source repository is modified.

The pbshift THIRD_PARTY_NOTICES.md, its LICENSE, and pffft's LICENSE.txt are included in the release archive. Do not remove these notices when redistributing the archive.
