# ImageMagick with HEIF encoding

GitHub Actions builds ImageMagick with HEIC/HEIF encoding through libheif and x265. It checks the latest official ImageMagick release daily, on pushes to `main`, and on manual runs. A completed release for the same upstream version and build commit is reused.

## Release packages

Every target provides Q8, Q16, and Q16-HDRI builds. Each variant has a static CLI archive and a separate shared runtime archive, accompanied by SHA-256 checksums. One complete release contains 36 archives and 36 checksum files.

| Platform | Architecture | C library | Build environment |
| --- | --- | --- | --- |
| Linux | x86_64 | glibc | Ubuntu 22.04 |
| Linux | arm64 | glibc | Ubuntu 24.04 |
| Linux | x86_64 | musl | Alpine 3.23 |
| Linux | arm64 | musl | Alpine 3.23 |
| Windows | x86_64 | UCRT | Windows Server 2022, MSYS2 UCRT64 |
| Windows | arm64 | UCRT | Windows 11 ARM, MSYS2 CLANGARM64 |

Package names include the upstream version, quantum configuration, operating system, architecture, Linux C library, and package type. Static packages end in `-static.tar.gz`.

```text
ImageMagick-7.1.2-39-Q8-linux-x86_64-glibc-static.tar.gz
ImageMagick-7.1.2-39-Q16-linux-arm64-musl-shared-runtime.tar.gz
ImageMagick-7.1.2-39-Q16-HDRI-windows-x86_64-static.tar.gz
ImageMagick-7.1.2-39-Q16-windows-arm64-shared-runtime.tar.gz
```

Q8 uses 8-bit quantum depth. Q16 uses 16-bit quantum depth. Q16-HDRI enables floating-point pixel storage with 16-bit quantum depth. HEIC encoding is available in every variant. The bundled x265 encoder includes 8-bit, 10-bit, and 12-bit implementations.

The static CLI links ImageMagick, its codecs, and compiler runtimes statically. On Linux it also links the C library statically, and CI rejects an ELF interpreter or shared-library dependency. Windows static executables use Windows system DLLs and the Universal C Runtime.

The shared runtime includes MagickCore, MagickWand, the CLI, and their non-system runtime libraries. Image format handlers are compiled into MagickCore. Each package includes XML configuration, locale data, the sRGB profile, license notices, and `RUNTIME.txt` with runtime requirements. Built-in delegates support HEIC, JPEG, PNG, TIFF, WebP, and zlib compression. External programs and fonts are required for operations that use them.

## Linux usage

Download an archive and its matching checksum file from [Releases](../../releases). Extract into a writable directory and keep the package directories together.

```sh
sha256sum -c ImageMagick-7.1.2-39-Q16-linux-x86_64-glibc-static.tar.gz.sha256
mkdir -p "$HOME/opt"
tar -xzf ImageMagick-7.1.2-39-Q16-linux-x86_64-glibc-static.tar.gz -C "$HOME/opt"
export MAGICK_HOME="$HOME/opt/ImageMagick-7.1.2-39-Q16-linux-x86_64-glibc-static"
export MAGICK_CONFIGURE_PATH="$MAGICK_HOME/etc/ImageMagick-7"
"$MAGICK_HOME/bin/magick" -version
"$MAGICK_HOME/bin/magick" input.jpg output.heic
"$MAGICK_HOME/bin/magick" output.heic output.png
```

Shared packages require a matching host C library and loader. The glibc x86_64 baseline is Ubuntu 22.04 with glibc 2.35, and the arm64 baseline is Ubuntu 24.04 with glibc 2.39. The musl shared packages target Alpine 3.23. Compiler runtimes are bundled, and relative library search paths allow relocation. Static CLI packages run without installing codec libraries.

## Python bindings

Use a shared runtime package matching Python's architecture and C library. Set these variables before importing a binding such as Wand. `WAND_MAGICK_LIBRARY_SUFFIX` selects the package's quantum ABI.

```sh
export MAGICK_HOME=/opt/ImageMagick-7.1.2-39-Q16-linux-x86_64-glibc-shared-runtime
export MAGICK_CONFIGURE_PATH="$MAGICK_HOME/etc/ImageMagick-7"
export LD_LIBRARY_PATH="$MAGICK_HOME/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export WAND_MAGICK_LIBRARY_SUFFIX=-7.Q16
python3 - <<'PY'
from wand.image import Image

with Image(filename="input.jpg") as image:
    image.format = "heic"
    image.save(filename="output.heic")
PY
```

For Q8 use `-7.Q8`, and for Q16-HDRI use `-7.Q16HDRI`. Bindings can also load `lib/libMagickWand-7.*.so` directly through `ctypes`. CI uses `ctypes` to create, write, and read a HEIC image through the packaged MagickWand library for every shared variant.

## Windows usage

Extract the archive with a tool supporting `.tar.gz`, preserving its directories. The `bin` directory contains `magick.exe`, configuration XML, and DLLs for shared packages. Windows requires the Universal C Runtime. ARM64 builds require Windows on ARM and ARM64 bindings.

```powershell
$env:MAGICK_HOME = 'C:\ImageMagick-7.1.2-39-Q16-windows-x86_64-shared-runtime'
$env:MAGICK_CONFIGURE_PATH = Join-Path $env:MAGICK_HOME 'bin'
$env:PATH = (Join-Path $env:MAGICK_HOME 'bin') + ';' + $env:PATH
& (Join-Path $env:MAGICK_HOME 'bin\magick.exe') input.jpg output.heic
```

For Python `ctypes`, retain the handle returned by `os.add_dll_directory()` while using the DLL, and load the packaged `bin/libMagickWand-7.*.dll`. Windows packages use the MinGW DLL naming convention. Bindings that expect upstream Visual C++ DLL names need an explicit library path or loader configuration.

## Build and publication

The workflow resolves the upstream version and source checksum once. Six native platform jobs build their codec dependencies from the versions and SHA-256 values in [dependencies.lock.json](scripts/dependencies.lock.json), then build both package types for all three quantum variants. All executable files and shared libraries are stripped before archiving. Linux musl builds run in Alpine containers on native x86_64 or arm64 runners.

CI extracts and verifies all six archives from each job. It checks quantum depth, runtime configuration, JPEG/PNG/TIFF/WebP/HEIC round trips, and MagickWand loading through Python. Linux archives are also tested in fresh runtime containers. Windows tests remove the MSYS2 directories from the executable search path.

The publishing job requires all six targets to succeed and validates the complete asset set and its checksums. Assets are uploaded to a draft release, and the release becomes public after upload validation. An interrupted upload can be retried. Pull requests build and verify their artifacts.

Release tags retain the upstream version, x265 version, upstream publication timestamp, and build commit.

```text
7.1.2-39_heif+x265-4.1_20261225T204056Z_abcdef0
```

See [RELEASE_WORKFLOW.md](RELEASE_WORKFLOW.md) for the job structure. Local `tmp/` and `sample/` directories are ignored.

## Licenses

ImageMagick and each bundled dependency retain their own license terms. Every archive includes their license notices, compiler runtime license texts, and the acknowledgement that this software is based in part on the work of the Independent JPEG Group. x265 is distributed under GPL terms or a separate commercial license. The dependency lockfile records the corresponding upstream source locations.

Compiler runtime license texts come from GCC 15.2.0, LLVM 21.1.0, glibc 2.39, and musl 1.2.5 and are stored under `scripts/licenses/` for inclusion in the relevant packages.
