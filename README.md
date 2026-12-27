# ImageMagick with HEIF encoding

This repository builds Linux x86_64 ImageMagick binaries with HEIF/HEIC encoding enabled. GitHub Actions checks the official ImageMagick releases daily and publishes packages when a new upstream release appears.

## Available packages

Each GitHub Release contains three `.tar.gz` archives and a matching `.sha256` checksum file for each archive:

- `Q8` uses 8-bit quantum depth.
- `Q16` uses 16-bit quantum depth.
- `Q16-HDRI` uses 16-bit quantum depth with HDRI enabled.

Package names identify the upstream ImageMagick version, quantum configuration, Linux platform, architecture, and C library. The current build target is `linux-x86_64-glibc`. macOS packages are not currently built.

## Install

Download and extract the archive for your desired variant from the [Releases](../../releases) page. The archive installs under `/usr`, so extract it at the filesystem root to place the files in their expected locations:

```sh
sudo tar -xzf ImageMagick-*-Q16-linux-x86_64-glibc.tar.gz -C /
```

The binaries were built on Ubuntu 22.04 and require glibc and the runtime libraries used by the build, including libheif. On Debian or Ubuntu, install the HEIF runtime package with:

```sh
sudo apt-get install libheif1
```

Check the installation and HEIC encoder with:

```sh
magick -version
magick -list format | grep HEIC
magick input.jpg output.heic
```

The HEVC encoder included by the system's libheif may be subject to its own licensing terms.

## Build workflow

The workflow checks the latest official ImageMagick GitHub release when changes are pushed to `main`, once per day, or when started manually from the GitHub Actions tab. It skips versions that already have a corresponding release in this repository. Builds run on an Ubuntu 22.04 x86_64 runner and verify that ImageMagick reports HEIC format support and can encode a small HEIC image before packaging.

## License

ImageMagick is distributed under its own license. See the upstream [ImageMagick repository](https://github.com/ImageMagick/ImageMagick) for source and license information. This repository contains the automation and packaging instructions for the published binaries.
