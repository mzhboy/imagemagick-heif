# Release workflow

The workflow uses one preparation job, independent platform build jobs, and one publishing job.

## Jobs

- `prepare-release` determines the upstream ImageMagick version, the Ubuntu x265 version, the upstream release timestamp, and the release tag.
- `build-linux-release-x86_64` builds the full Linux x86_64 glibc release bundle with Q8, Q16, and Q16-HDRI static CLI and shared runtime packages.
- `build-linux-glibc` builds CI artifacts for Linux x86_64, x86, and arm64 with glibc.
- `build-linux-musl` builds CI artifacts for Linux x86_64, x86, and arm64 with musl.
- `build-windows` builds CI artifacts for Windows x86_64, x86, and arm64.
- `publish-release` waits for every platform job, downloads all artifacts, and publishes them to one GitHub Release.

## Release tag

Release tags use this format:

```text
<imagemagick-version>_heif+x265-<x265-version>_<upstream-timestamp>_<commit>
```

For example:

```text
7.1.2-39_heif+x265-3.5_20261225T120000Z_abcdef0
```

## Artifact naming

Every artifact includes the operating system, architecture, and libc where applicable. Examples include:

```text
ImageMagick-7.1.2-39-Q16-static-cli-linux-x86_64-glibc.tar.gz
ImageMagick-7.1.2-39-Q8-ci-linux-arm64-musl.tar.gz
ImageMagick-7.1.2-39-Q8-ci-windows-arm64.tar.gz
```

 Windows packages use a portable root layout with `magick.exe`, XML configuration, `sRGB.icc`, and license files.

The Linux x86_64 glibc release bundle is the source of the official runtime release assets. The other matrix artifacts are uploaded to the same release after all build jobs succeed.
