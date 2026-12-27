# Release workflow

## Jobs

1. `prepare` queries the latest official ImageMagick release once, resolves its source archive and SHA-256 checksum, and computes the release tag. It skips builds when the same tag already has all 72 expected assets and is published. A pull request always builds.
2. `build-linux` runs four native targets covering x86_64 and arm64 with glibc and musl. musl builds use Alpine containers launched from the host runner, so artifact upload runs on the host.
3. `build-windows` runs native Windows x86_64 and arm64 builds using MSYS2 UCRT64 and CLANGARM64.
4. `publish` requires every platform build to succeed. It checks all asset names and checksums, creates or resumes a draft release, uploads the 72 runtime assets, checks uploaded sizes, and publishes the release.

Each platform job builds codec dependencies once and reuses them for Q8, Q16, and Q16-HDRI. Each quantum variant produces a static CLI and shared runtime package. Native runners execute every architecture's smoke checks.

## Artifact contract

Archives follow this naming pattern. The C library identifier applies to Linux.

```text
ImageMagick-<version>-<quantum>-<platform>-<architecture>[-<libc>]-static.tar.gz
ImageMagick-<version>-<quantum>-<platform>-<architecture>[-<libc>]-shared-runtime.tar.gz
```

Every archive has a matching `.sha256` file. Six targets, three quantum variants, and two package types yield 36 archives and 36 checksum files.

Archives contain a versioned top-level directory with runtime binaries, shared libraries where applicable, configuration, locale data, color profiles, license notices, and runtime instructions. Source archives, headers, static library archives, libtool metadata, pkg-config files, development scripts, and general documentation are excluded.

## Verification

- Dependency source downloads use pinned versions and SHA-256 values from `scripts/dependencies.lock.json`.
- Static Linux executables must have no ELF interpreter or `DT_NEEDED` entries.
- Static Windows executables may import Windows system DLLs and UCRT APIs.
- Shared packages recursively bundle non-system runtime libraries. Linux uses relative runtime library search paths.
- Strip failures fail the build.
- Packages are extracted to a new directory containing spaces before runtime checks.
- Every variant verifies quantum depth, packaged policy configuration, and image encoding and decoding for HEIC, JPEG, PNG, TIFF, and WebP.
- Every shared variant loads MagickWand from Python and performs HEIC encoding and decoding through its C API.
- Linux runs the extracted package checks again in a fresh runtime container. Windows restricts the executable search path during checks.

## Scheduling and retries

The workflow runs daily, on pushes to `main`, on pull requests, and through manual dispatch. Build and publish jobs receive the same immutable upstream selection from `prepare`. The release tag includes the upstream version, pinned x265 version, upstream publication timestamp, and seven-character repository commit hash.

```text
<imagemagick-version>_heif+x265-<x265-version>_<upstream-timestamp>_<commit>
```

A published release is reused only when every required asset is present with a nonzero size. Missing assets or an interrupted draft upload cause the workflow to rebuild and resume publication. GitHub API failures other than an absent release fail preparation. Concurrent runs are queued to keep publication serialized.

The workflow grants write access to repository contents only to the publishing job. Pull request runs upload workflow artifacts after successful verification.
