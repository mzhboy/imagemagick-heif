# ImageMagick with HEIF encoding

This repository builds Linux x86_64 ImageMagick binaries with HEIF/HEIC encoding enabled. GitHub Actions checks the official ImageMagick releases daily and publishes packages when a new upstream release appears.

## Available packages

Each build published to a GitHub Release contains six `.tar.gz` archives and a matching `.sha256` checksum file for each archive:

- `*-static-cli-*` contains a stripped, statically linked ImageMagick CLI and the ImageMagick configuration it needs. ImageMagick's own libraries are linked into the executable.
- `*-shared-runtime-*` contains stripped shared ImageMagick libraries, coder modules, the `magick` runtime, and configuration files for applications such as Python bindings.
- `Q8` uses 8-bit quantum depth.
- `Q16` uses 16-bit quantum depth.
- `Q16-HDRI` uses 16-bit quantum depth with HDRI enabled.

Package names identify the upstream ImageMagick version, quantum configuration, Linux platform, architecture, and C library. The GitHub Release tag records the x265 version, upstream release timestamp, and 7-character build commit hash in the form `7.1.2-39_heif+x265-3.5_20261225T120000Z_abcdef0`. The release packages target `linux-x86_64-glibc`. CI also builds Linux `x86_64`, `x86`, and `arm64` variants with both glibc and musl, plus Windows `x86_64` and `arm64` variants. CI packages are available as workflow artifacts. macOS packages are not currently built.

## Install

Download and extract the archive for your desired variant from the [Releases](../../releases) page. The archive installs under `/usr`, so extract it at the filesystem root to place the files in their expected locations:

```sh
sudo tar -xzf ImageMagick-*-Q16-shared-runtime-linux-x86_64-glibc.tar.gz -C /
```

The binaries were built on Ubuntu 22.04 and require glibc and the external runtime libraries used by the build. The shared runtime package keeps ImageMagick's shared libraries and coder modules together, while system libraries such as libheif, libde265, libx265, libjpeg, libpng, libtiff, libwebp, and zlib remain external. On Debian or Ubuntu, install the common runtime dependencies with:

```sh
sudo apt-get install libheif1 libde265-0 libx265-199 libjpeg-turbo8 libpng16-16 libtiff6 libwebp7 zlib1g
```

 Windows packages use a portable root layout with `magick.exe`, XML configuration, `sRGB.icc`, and license files. The exact package names can differ across distributions. Use the distribution's packages providing the corresponding shared libraries and ensure that glibc is compatible with Ubuntu 22.04.

To use the shared runtime from a non-system location, point the dynamic linker and ImageMagick at the extracted directories:

```sh
export IMAGEMAGICK_ROOT=/opt/imagemagick
export LD_LIBRARY_PATH="$IMAGEMAGICK_ROOT/usr/lib:$IMAGEMAGICK_ROOT/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export MAGICK_CONFIGURE_PATH="$IMAGEMAGICK_ROOT/usr/etc/ImageMagick-7"
export MAGICK_CODER_MODULE_PATH="$(find "$IMAGEMAGICK_ROOT/usr/lib" -type d -path '*/modules-*/coders' -print -quit)"
"$IMAGEMAGICK_ROOT/usr/bin/magick" -version
```

The static CLI package only needs the external delegate libraries required by the enabled formats and glibc. Its ImageMagick libraries are compiled into `usr/bin/magick`, and the executable plus configuration files are stripped before packaging.

Check the installation and HEIC encoder with:

```sh
magick -version
magick -list format | grep HEIC
magick input.jpg output.heic
```

The HEVC encoder included by the system's libheif may be subject to its own licensing terms.

## Build workflow

The workflow checks the latest official ImageMagick GitHub release when changes are pushed to `main`, once per day, or when started manually from the GitHub Actions tab. The Ubuntu 22.04 x86_64 job produces static CLI and shared runtime release artifacts for each quantum variant, strips generated ELF executables and shared libraries, and verifies HEIC support before packaging. Separate CI matrices build Linux glibc and musl variants for `x86_64`, `x86`, and `arm64`, and Windows x86_64 and arm64 variants through MSYS2. Every CI matrix item performs a HEIF encoding check and uploads an architecture-specific artifact. macOS runners are excluded.

## License

ImageMagick is distributed under its own license. See the upstream [ImageMagick repository](https://github.com/ImageMagick/ImageMagick) for source and license information. This repository contains the automation and packaging instructions for the published binaries.
