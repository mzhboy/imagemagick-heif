# Dependencies

`manifests/dependencies.yml` is the source of truth for dependency versions, source archives, checksums, licenses, and static-linking intent.

Every archive is downloaded from a pinned URL and verified against its SHA-256 checksum before extraction. No prebuilt binary is treated as a dependency source.

The current Linux musl static builds integrate these pinned dependencies:

- zlib 1.4
- zstd 1.5.7
- libjpeg-turbo 3.2.2
- libpng 1.6.59
- libtiff 4.7.2
- libwebp 1.6.0
- lcms2 2.20, built as a static library without tools, tests, FastFloat, or threading plugins
- Brotli 1.2.1 and Highway 1.2.0, pinned to the dependency revisions used by libjxl 0.13.0
- libde265 1.1.3
- x265 4.4, built with multilib support for 8/10/12-bit HEVC
- libaom 3.15.3 from ImageMagick's aom commit `ba117e742558a0565672ab9fc675e78789070ba6`, built with the generic CPU target
- libjxl 0.13.0, built statically without tools, tests, plugins, SkCMS, or bundled codec sources; it uses the static Highway, Brotli, and lcms2 libraries
- libheif 1.23.7, built with plugin loading disabled and libde265, x265, and AOM compiled in
- LibRaw 0.22.3, built from the official release tarball with JPEG, zlib, and lcms2 support; the thread-safe `libraw_r` library is linked
- OpenJPEG 2.5.4, built as a static library with codec executables and tests disabled

The Linux build removes the unsupported `-lgcc_s` linker reference from the generated `x265.pc` after installation because musl does not provide a static `libgcc_s.a`. The generated `libraw_r.pc` is extended with `zlib` because the upstream autotools substitution overwrites its zlib requirement with lcms2 even though LibRaw references zlib's `uncompress` symbol. Libtool `.la` metadata from LibRaw is removed from the private prefix so ImageMagick links the static archives via pkg-config without stale cross-toolchain paths. No ImageMagick, x265, libheif, or other upstream source files are patched.

The Windows phase-2 build follows ImageMagick's maintained dependency build: it checks out the pinned `ImageMagick/Dependencies` revision, configures ImageMagick with `/static`, `/linkRuntime`, `/noOpenMP`, `/includeOptional`, and `/zeroConfigurationSupport`, and links the available libraries statically. The resulting Windows package reports built-in delegates for HEIC/HEIF, JPEG XL, JPEG 2000, Little CMS, LibRaw, and the other optional codecs from that dependency checkout.

The Windows build separately downloads and verifies the pinned x265 4.4 archive, builds the multilib `x265-static.lib` (8/10/12-bit) with the static MSVC runtime, and integrates it into libheif through `patches/windows/libheif-enable-static-x265.patch`. The Windows `magick.exe` is checked for third-party DLL dependencies, and the package includes only statically linked executables plus upstream license/notice files and an `sRGB.icc` profile when generated. The `tests/fixtures/raw` samples are verified through the Windows LibRaw integration as well as on Linux.

libheif is the dependency whose version is part of the release tag. Linux uses the pinned upstream libheif 1.23.7 source from `manifests/dependencies.yml`. Windows uses the `ImageMagick/heif` commit selected by the pinned `ImageMagick/Dependencies` revision. Because `ImageMagick/heif` has no version tags, `scripts/common/heif-version.py` reads `.ImageMagick/Config.txt` (`[VERSION]`) and cross-checks `CMakeLists.txt` (`project(libheif ... VERSION ...)`); the commit SHA and commit subject are also recorded as provenance. A release is rejected if the Windows and Linux libheif versions differ. x265 4.4 remains tracked separately as build provenance and is not part of the release tag.

GIF support is provided by ImageMagick's built-in coder in the current configuration and does not require an external giflib dependency.
