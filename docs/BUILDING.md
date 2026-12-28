# Building

The project builds third-party dependencies from pinned source archives and compiles ImageMagick against an isolated dependency prefix. Every archive checksum, dependency version, compiler choice, and verification result is recorded in the build reports.

## Linux

The release entry point is `scripts/imagemagick/build-linux-static.sh`. It builds all current Linux dependencies statically, builds ImageMagick with `--enable-zero-configuration`, strips debug information, hides the dependency prefix, and verifies the final executable before reporting success.

Run it in a native musl environment such as Alpine 3.22:

```bash
./scripts/imagemagick/build-linux-static.sh \
  --target-arch x86_64 \
  --quantum Q16 \
  --build-root "$PWD/tmp/build-linux-x86_64-Q16"
```

The repository provides matching Alpine images for local use:

```bash
docker build -t imagemagick-linux-x86_64 -f docker/linux-musl-x86_64/Dockerfile .
docker run --rm -v "$PWD:$PWD" -w "$PWD" imagemagick-linux-x86_64 \
  ./scripts/imagemagick/build-linux-static.sh \
  --target-arch x86_64 \
  --quantum Q16 \
  --build-root "$PWD/tmp/build-linux-x86_64-Q16"
```

Use `docker/linux-musl-arm64/Dockerfile` with `--platform linux/arm64` on an ARM64 host for the ARM64 target. The CI matrix runs ARM64 jobs natively on `ubuntu-24.04-arm`, so no emulation is required.

The script accepts these environment variables or equivalent CLI options:

- `TARGET_ARCH` / `--target-arch`: `x86_64` or `arm64`, with matching `x86_64-linux-musl` or `aarch64-linux-musl` triples.
- `QUANTUM` / `--quantum`: `Q8`, `Q16`, or `Q16-HDRI`.
- `IMAGEMAGICK_REF` / `--imagemagick-ref`: defaults to the pinned manifest ref. A different ref requires `IMAGEMAGICK_SOURCE_SHA256`; the script refuses unpinned downloads.
- `BUILD_ROOT`, `SOURCE_CACHE`, `ARTIFACT_DIRECTORY`, `REPORT_DIRECTORY`, and `PREFIX_DIRECTORY`: build layout overrides.
- `JOBS` / `--jobs`: parallel build jobs.
- `CC`, `CXX`, `AR`, `RANLIB`, and `STRIP`: compiler and binutils commands. A musl cross toolchain can be used by pointing these variables at the corresponding `x86_64-linux-musl-*` or `aarch64-linux-musl-*` tools.

All generated files, including `TMPDIR`, stay under `BUILD_ROOT`. The script writes `sources/`, `work/`, `tmp/`, `tools/`, `prefix/`, `artifacts/`, and `reports/` there. Release artifacts use the fixed name `imagemagick-linux-<arch>-musl-static-<quantum>` and are accompanied by `.sha256`, `BUILDINFO.json`, `FORMATS.json`, `ICC.json`, `RAW.json`, `debug-info-report.json`, `build-report.json`, configure logs, and link diagnostics.

The CI workflow `.github/workflows/build-linux.yml` builds all six Linux targets. Each job checks out on the Ubuntu host, runs the build in an `alpine:3.22` container matching the runner architecture, and uploads the artifact and reports with the fixed target name.

`scripts/imagemagick/build-linux.sh` is retained as a lower-level helper for compiling ImageMagick against an already-populated static prefix. It is not used by the release CI path.

## Runtime configuration

Linux builds use ImageMagick's upstream `--enable-zero-configuration` option. The executable does not load coder modules, filter modules, `delegates.xml`, `colors.xml`, `type.xml`, or an external `policy.xml`. Review [SECURITY.md](SECURITY.md) before processing untrusted input.

Current Linux builds link PNG, JPEG, TIFF, WebP, AVIF, HEIC, HEIF, GIF, JPEG XL, JP2, and J2K read/write support, plus read-only RAW decoding through LibRaw. Little CMS provides RGB and CMYK profile transformations. ICC transformation tests use the upstream Little CMS testbed profiles from the pinned source archive; those test profiles are not bundled into the executable or distributed as release profile assets. RAW tests decode the CC0 fixtures in `tests/fixtures/raw/` and verify that output PNG dimensions match the source. SVG, font/FreeType, PDF/PostScript, and other external-resource formats remain disabled.

## Windows

Windows uses a separate CMake and MSVC entry point because ImageMagick's Windows build system and runtime library settings differ from the Unix build.

The Windows phase-2 entry point downloads and verifies the pinned x265 source, builds `x265-static.lib` with the static MSVC runtime, and adds libheif's upstream `encoder_x265.cc` directly to the generated libheif project. The static library is registered through ImageMagick Configure's existing `Artifacts/pre-build-libs.txt` mechanism so only the application link step consumes it, and the solution-wide include paths remain untouched. The build fails if x265 is missing, the checksum is wrong, or HEIC, HEIF, and AVIF cannot each be written and read from an isolated directory. This is required because the ImageMagick-maintained Windows HEIF configuration does not include x265 by default.

The Windows workflow builds all six targets: x86_64 and ARM64, each with Q8, Q16, and Q16-HDRI. x86_64 targets run on `windows-2025`; ARM64 targets run natively on `windows-11-arm` so the generated executable is executed and verified on its target architecture. The script selects the Configure executable and Visual Studio host tools for the runner architecture while passing the target architecture separately to Configure and MSBuild.

The resulting binary is expected to report `rw+` for `AVIF`, `HEIC`, and `HEIF` in `magick -list format`. A line showing `r--` is a failed Windows codec build even when the compile job itself succeeds.

```powershell
.\scripts\imagemagick\configure-windows.ps1 -Source C:\src\ImageMagick -BuildDirectory build\windows-Q16 -Quantum Q16
.\scripts\imagemagick\build-windows.ps1 -BuildDirectory build\windows-Q16 -Prefix build\prefix

# ImageMagick's maintained Windows dependency checkout with static HEIC/HEIF encoding
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture x64 -Quantum Q16
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture ARM64 -Quantum Q16-HDRI
```
