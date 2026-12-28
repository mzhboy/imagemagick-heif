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
- libde265 1.1.3
- x265 4.4, built with multilib support for 8/10/12-bit HEVC
- libaom 3.15.3 from ImageMagick's aom commit `ba117e742558a0565672ab9fc675e78789070ba6`, built with the generic CPU target
- libheif 1.23.7, built with plugin loading disabled and libde265, x265, and AOM compiled in

The Linux build removes the unsupported `-lgcc_s` linker reference from the generated `x265.pc` after installation because musl does not provide a static `libgcc_s.a`. No ImageMagick, x265, libheif, or other upstream source files are patched.

The Windows phase-2 build verifies the pinned x265 4.4 archive and links the resulting static library into libheif. Little CMS, JPEG XL, and LibRaw are recorded as planned dependencies until their exact source revisions and checksums are verified.

GIF support is provided by ImageMagick's built-in coder in the current configuration and does not require an external giflib dependency.
