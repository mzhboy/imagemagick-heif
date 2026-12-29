# Dependencies

`manifests/dependencies.yml` is the source of truth for dependency versions, source archives, checksums, licenses, and static-linking intent.

Every archive is downloaded from a pinned URL and verified against its SHA-256 checksum before extraction. No prebuilt binary is treated as a dependency source.

ImageMagick pins its dependency source revisions through its own build configuration:

- The ImageMagick source tag's `.github/build/shared/download-dependencies.sh` pins the `ImageMagick/Dependencies` release tag (with `.github/build/windows/download-dependencies.sh` as a fallback when present).
- `.github/build/windows/download-configure.sh` pins the `ImageMagick/Configure` release tag.
- Resolving the Dependencies release tag to its commit and reading `clone-dependencies.sh` gives the source commit for each dependency.
- Each dependency's `.ImageMagick/Config.txt` records its version and metadata. `libheif` is additionally cross-checked against `CMakeLists.txt`.

The `Check upstream` workflow resolves this chain automatically when a new ImageMagick 7.x release appears. Both Linux and Windows builds use those exact dependency source commits from GitHub archive URLs; Windows additionally records the resolved `ImageMagick/Dependencies` commit and Configure release in its provenance. Linux and Windows therefore build the same libheif revision.

The Linux static builds integrate the resolved dependencies: zlib, zstd, libjpeg-turbo, libpng, libtiff, libwebp, lcms2, Brotli, Highway, libde265, x265, libaom, libjxl, libheif, LibRaw, and OpenJPEG. libaom is built with the generic CPU target; lcms2 is static without tools, tests, FastFloat, or threading plugins; libjxl uses the static Highway, Brotli, and lcms2 libraries; libheif is built with plugin loading disabled and libde265, x265, and AOM compiled in; LibRaw links the thread-safe `libraw_r` library with JPEG, zlib, and lcms2 support.

x265 is not pinned by `ImageMagick/Dependencies`, so it remains independently pinned in `manifests/dependencies.yml` and is built with multilib support for 8/10/12-bit HEVC.

The Linux build removes the unsupported `-lgcc_s` linker reference from the generated `x265.pc` after installation because musl does not provide a static `libgcc_s.a`. It runs `autoreconf -fi` for LibRaw when the ImageMagick-pinned source checkout has no generated `configure` script. The generated `libraw_r.pc` is extended with `zlib` because the upstream autotools substitution overwrites its zlib requirement with lcms2 even though LibRaw references zlib's `uncompress` symbol. Libtool `.la` metadata from LibRaw is removed from the private prefix so ImageMagick links the static archives via pkg-config without stale cross-toolchain paths. No ImageMagick, x265, libheif, or other upstream source files are patched.

The Windows phase-2 build follows ImageMagick's maintained dependency build: it checks out the `ImageMagick/Dependencies` revision recorded in `manifests/imagemagick.yml` (resolved from the ImageMagick configuration during upstream updates), configures ImageMagick with `/static`, `/linkRuntime`, `/noOpenMP`, `/includeOptional`, and `/zeroConfigurationSupport`, and links the available libraries statically. The resulting Windows package reports built-in delegates for HEIC/HEIF, JPEG XL, JPEG 2000, Little CMS, LibRaw, and the other optional codecs from that dependency checkout.

The Windows build separately downloads and verifies the independently pinned x265 archive, builds the multilib `x265-static.lib` (8/10/12-bit) with the static MSVC runtime, and integrates it into libheif through `patches/windows/libheif-enable-static-x265.patch`. The Windows `magick.exe` is checked for third-party DLL dependencies, and the package includes only statically linked executables plus upstream license/notice files and an `sRGB.icc` profile when generated. The `tests/fixtures/raw` samples are verified through the Windows LibRaw integration as well as on Linux.

libheif is the dependency whose version is part of the release tag. Both Linux and Windows use the `ImageMagick/heif` commit selected by the ImageMagick-configured `ImageMagick/Dependencies` revision. Because `ImageMagick/heif` has no version tags, `scripts/common/heif-version.py` reads `.ImageMagick/Config.txt` (`[VERSION]`) and cross-checks `CMakeLists.txt` (`project(libheif ... VERSION ...)`); the commit SHA and commit subject are also recorded as provenance. A release is rejected if the Windows and Linux libheif versions differ. x265 remains independently pinned and is tracked as build provenance, not as part of the release tag.

GIF support is provided by ImageMagick's built-in coder in the current configuration and does not require an external giflib dependency.
