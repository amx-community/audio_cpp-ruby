# Plan: precompiled platform gems

Today `gem install audio_cpp` builds libaudiocpp from source, which needs CMake and a compiler and takes minutes. Platform gems would ship the library prebuilt. Not implemented yet; this is the plan.

## Targets

- `x86_64-linux` (glibc): CPU backend, portable kernels with runtime dispatch (`ENGINE_ENABLE_CPU_ALL_VARIANTS=ON`, which builds the ggml CPU backend as per-ISA plugins loaded beside the library), so one gem serves AVX2, AVX-512 and AMX machines. Build on the oldest glibc we support (a manylinux-style container) so the library loads on older distributions.
- `arm64-darwin`: Metal with the embedded shader library, OpenMP off, deployment target 13.3.
- Later, if asked for: `aarch64-linux`, `x86_64-linux-musl`, a Vulkan variant.

## Pipeline (GitHub Actions)

1. A tag `v*` triggers a release workflow (actions pinned to full SHAs, `permissions: contents: read` for the build jobs).
2. One job per platform runs `rake compile` with `AUDIOCPP_NATIVE=0` and the full model set (the library is installed as CMake lays it out: the versioned file plus its SONAME / install-name symlinks; check that RubyGems keeps the symlinks, or ship the versioned name only), then `rake native:gem` (to be written): copies the gemspec, sets `spec.platform`, drops `spec.extensions`, adds `lib/audio_cpp/native/**` (library, CPU plugins, Silero VAD, `BUILD_INFO`) to `spec.files`, and builds `audio_cpp-<version>-<platform>.gem`.
3. Each platform gem is installed into a clean runner and the unit tests run against it (no compiler on the path, to prove nothing is built).
4. The `.gem` files are uploaded as workflow artifacts. Publishing stays manual: the maintainer downloads them, checks them and runs `gem push` with MFA. No RubyGems credentials live in CI.

The source gem (`ruby` platform) keeps building from source and stays the fallback for every other platform. `AUDIOCPP_LIB` keeps working with both.

## Open points

- Size: a full-model library is large; check it against RubyGems' gem size limit, and consider a smaller default model set for the binary gems.
- Licenses: the binary gems redistribute audio.cpp (Apache-2.0) and its vendored dependencies; include their license and NOTICE files in the gem.
- macOS signing/notarization is not needed for a dylib loaded by Ruby, but quarantine attributes on downloaded gems should be checked.
