# Building

The project builds third-party dependencies from pinned source archives and compiles ImageMagick against an isolated dependency prefix. Every archive checksum, dependency version, compiler choice, and verification result is recorded in the build reports.

## Requirements

### Linux

- Alpine 3.22 (or an equivalent musl environment) with `bash`, `autoconf`, `automake`, `libtool`, `make`, `cmake`, `pkgconf`, Python 3.12 or newer, `curl`, `file`, `binutils`, `git`, `perl`, `tar`, and `xz`.
- A native or cross musl compiler available through `CC`, `CXX`, `AR`, `RANLIB`, and `STRIP`.
- Disk space under the chosen `BUILD_ROOT`; all generated files, including `TMPDIR`, stay there.

### Windows

- Windows Server 2025 for x86_64 or Windows 11 ARM for ARM64.
- Visual Studio 2022 or newer with the C++ build tools and Windows SDK.
- CMake, Git, `curl.exe`, `tar.exe`, Python 3.12 or newer, and 7-Zip (`7z.exe`) on `PATH` (or in the standard Program Files location) for the default `.7z` package format.
- PowerShell 7 (`pwsh`).

Shared build, manifest, release, and verification tooling requires Python 3.12 or newer. The shared modules use Python 3.12 features such as `Path.walk` and PEP 695 type aliases, and avoid APIs unavailable in Python 3.12. Windows CI installs the latest stable Python available through `actions/setup-python` (currently 3.15.x) for the target architecture, while the shared code remains compatible with Python 3.12. Platform-specific Windows build orchestration remains in PowerShell.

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

All generated files, including `TMPDIR`, stay under `BUILD_ROOT`. The script writes `sources/`, `work/`, `tmp/`, `tools/`, `prefix/`, `artifacts/`, and `reports/` there. Release artifacts use the fixed name `imagemagick-linux-<arch>-musl-static-<quantum>` and are accompanied by `.sha256`, `BUILDINFO.json`, `RUNTIME.json`, `FORMATS.json`, `ICC.json`, `RAW.json`, `heif-source.json`, `debug-info-report.json`, `build-report.json`, configure logs, and link diagnostics.

The CI workflow `.github/workflows/build-linux.yml` builds all six Linux targets. Each job checks out on the Ubuntu host, runs the build in an `alpine:3.22` container matching the runner architecture, and uploads the artifact and reports with the fixed target name.

`scripts/imagemagick/build-linux.sh` is retained as a lower-level helper for compiling ImageMagick against an already-populated static prefix. It is not used by the release CI path.

### Linux verification

The build runs the following checks against the final stripped executable after moving the dependency prefix away:

- `verify-static-linux.sh`: ELF static-link and architecture checks.
- `verify-debug-info.sh`: no `.debug*` or `.gnu_debuglink` sections.
- `verify-single-file.sh`: execution from an empty directory with a clean environment.
- `verify-runtime.py`: shared runtime checks for reported Quantum configuration, zero-configuration mode, required delegates, advertised read/write formats, and `magick <subcommand>` execution.
- `verify-formats.py`: ImageMagick-generated source images for PNG, JPEG, TIFF, WebP, AVIF, HEIC, HEIF, GIF, JXL, JP2, J2K, and BMP, plus alpha, high-bit-depth, and animation round trips on supported formats.
- `verify-icc.sh`: Little CMS delegate and RGB/CMYK testbed profile transformations.
- `verify-raw.py`: identification and read-only decoding of the genuine CC0 RAW fixtures in `tests/fixtures/raw/`.

## Runtime configuration

Linux builds use ImageMagick's upstream `--enable-zero-configuration` option. The executable does not load coder modules, filter modules, `delegates.xml`, `colors.xml`, `type.xml`, or an external `policy.xml`. Review [SECURITY.md](SECURITY.md) before processing untrusted input.

## Windows

Windows uses a separate CMake and MSVC entry point because ImageMagick's Windows build system and runtime library settings differ from the Unix build.

The Windows phase-2 entry point remains PowerShell because it directly drives ImageMagick's Windows Configure/MSBuild build and MSVC dependency layout. It resolves the pinned ImageMagick ref and `ImageMagick/Dependencies` revision from `manifests/imagemagick.yml` when they are not passed explicitly; `Check upstream` updates those manifest values from the upstream ImageMagick configuration. It downloads and verifies the independently pinned x265 source, reads dependency versions through the shared Python manifest tooling, builds the multilib `x265-static.lib` (8/10/12-bit) with the static MSVC runtime, and adds libheif's upstream `encoder_x265.cc` directly to the generated libheif project. The static library is registered through ImageMagick Configure's existing `Artifacts/pre-build-libs.txt` mechanism so only the application link step consumes it, and the solution-wide include paths remain untouched. The build fails if x265 is missing, the checksum is wrong, or the packaged executables cannot run their format checks.

Because `ImageMagick/heif` does not publish version tags, the Windows build inspects the actual `ImageMagick/heif` checkout with the shared Python version helper. It reads `.ImageMagick/Config.txt` (`[VERSION]`), cross-checks `CMakeLists.txt` (`project(libheif ... VERSION ...)`), requires the result to match `manifests/dependencies.yml`, and records the source commit and commit subject in the build reports. Linux uses the same pinned ImageMagick/heif commit from `manifests/dependencies.yml`.

The Windows workflow builds all six targets: x86_64 and ARM64, each with Q8, Q16, and Q16-HDRI. x86_64 targets run on `windows-2025`; ARM64 targets run natively on `windows-11-arm` so the generated executables are executed and verified on their target architecture. The script selects the Configure executable and Visual Studio host tools for the runner architecture while passing the target architecture separately to Configure and MSBuild.

```powershell
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture x64 -Quantum Q16
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture ARM64 -Quantum Q16-HDRI

# Optional alternative archive format; a release must use one format for all six packages.
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture x64 -Quantum Q16 -ArchiveFormat zip
```

The build creates a fixed-name portable package under `build\phase2-windows\artifacts`:

```text
imagemagick-windows-x86_64-static-Q16.7z
imagemagick-windows-x86_64-static-Q8.7z
imagemagick-windows-x86_64-static-Q16-HDRI.7z
imagemagick-windows-arm64-static-Q16.7z
```

The package root contains every `*.exe` produced by the ImageMagick build (at minimum `magick.exe`, plus generated companion tools such as `identify.exe`, `compare.exe`, `composite.exe`, `conjure.exe`, `mogrify.exe`, `montage.exe`, and `stream.exe`), `LICENSE.txt`, `NOTICE.txt` when available, and `sRGB.icc` when generated. Companion executables are independent PE files, not symlinks or hard links. PDB files and DLLs are excluded.

The Windows package is built with `/zeroConfigurationSupport`, so XML configuration files are compiled in and are not required in the archive. The built-in ImageMagick open policy behavior is documented in [SECURITY.md](SECURITY.md).

### Windows verification

The build extracts the package into a clean directory and verifies:

- `magick.exe` exists at the package root and every packaged executable runs `-version` without missing DLLs or external configuration.
- `magick.exe <subcommand>` works (`magick.exe identify` is tested).
- `scripts/verify/verify-runtime.py` checks the expected Quantum configuration, zero-configuration mode, the `heic`, `jxl`, `lcms`, `raw`, and `jp2` delegates, advertised read/write support for PNG, JPEG, TIFF, WebP, AVIF, HEIC, HEIF, GIF, JXL, JP2, J2K, and BMP, and `magick.exe identify`.
- `scripts/verify/verify-formats.py` runs generated-image format, alpha, high-bit-depth, and animation tests and writes `FORMATS.json`.
- `scripts/verify/verify-raw.py` decodes the genuine CC0 RAW fixtures and writes `RAW.json`.
- `sRGB.icc` profile attachment/removal is exercised when the build produces that profile; the `lcms` delegate is always required.
- `dumpbin /DEPENDENTS` reports no third-party DLL dependencies for every packaged executable, and `dumpbin /HEADERS` confirms the target PE machine type.
- The package contains no `.dll` or `.pdb` files. `phase2-report.json` records the archive format, SHA-256, member hashes, companion executables, libheif provenance, Python version, and test results; `RUNTIME.json`, `FORMATS.json`, `RAW.json`, and `heif-source.json` are uploaded with the reports.

`scripts/imagemagick/build-windows-phase2.ps1` is the supported Windows build entry point, and `scripts/verify/verify-windows-artifacts.ps1` is the Windows artifact re-test entry point. Unused early Windows helper scripts were removed. Shared runtime, format, RAW, manifest, checksum, and report logic is implemented in Python under `scripts/common` and `scripts/verify`.

## Testing commands

Repository validation:

```bash
./scripts/validate.sh
```

Verify an already-built Linux executable without rebuilding:

```bash
mkdir -p "$PWD/tmp/verify"
TMPDIR="$PWD/tmp/verify" \
  python3 scripts/verify/verify-formats.py \
  tmp/build-linux-x86_64-Q16/artifacts/imagemagick-linux-x86_64-musl-static-Q16 \
  --work-directory "$PWD/tmp/verify" \
  --output "$PWD/tmp/verify/FORMATS.json"
```

The same verifier runs on a Windows `magick.exe`. Set `--work-directory` to a directory on a drive with enough free space; the repository-local `tmp/` convention is recommended for local runs.

## Troubleshooting

- **Local disk or `/tmp` pressure:** set `BUILD_ROOT` and `TMPDIR` to a directory under `./tmp` on the same filesystem. Do not leave large Docker/build caches in the system temp directory.
- **Checksum mismatch:** delete the cached archive under `SOURCE_CACHE` and rerun; the build refuses to proceed with a mismatched pinned archive.
- **x265/libheif failure on Windows:** inspect `build/phase2-windows/reports` and the CMake/MSBuild output. The build requires the pinned x265 archive and the libheif patch under `patches/windows/` to apply cleanly.
- **7-Zip unavailable:** install 7-Zip or pass `-ArchiveFormat zip` for a local build. Release packages must all use the same archive format.
- **Windows verification failure:** inspect `FORMATS.json`, `RAW.json`, `formats-verification.txt`, `raw-verification.txt`, `dependents-*.txt`, and `phase2-report.json` under `build/phase2-windows/reports`.
