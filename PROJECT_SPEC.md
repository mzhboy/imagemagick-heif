# ImageMagick Static

## AI-Executable Repository Specification

> Document: `PROJECT_SPEC.md`
> 
> Project type: Automated static binary distribution builder
> 
> Primary platform: GitHub Actions
> 
> Upstream: ImageMagick
> 
> License: Preserve upstream notices on a best-effort basis; bundled dependencies retain their own licenses
> 
> Status: Initial engineering specification

---

# 1. Project Overview

## 1.1 Objective

Create a new independent GitHub repository that automatically tracks, builds, tests, and releases ImageMagick as portable, statically linked executable binaries.

The project must prioritize:

1. Single-file Linux executable distribution and portable Windows package distribution.
2. Static linking of ImageMagick and its third-party dependencies.
3. No debug information in release binaries.
4. Broad support for commonly used image formats.
5. Modern image codecs, including AVIF, HEIF/HEIC, JPEG XL, and WebP.
6. Common camera RAW formats.
7. ICC profile support and accurate color management.
8. Linux musl x86_64 and ARM64.
9. Windows x86_64 and ARM64.
10. Q8, Q16, and Q16-HDRI build variants.
11. Fully automated CI builds and releases.
12. Unique release tags for every build, including builds using identical upstream versions.
13. Fixed release asset filenames for automated download and updates.
14. Complete build provenance and dependency version tracking.

This repository is a build and distribution project, not an ImageMagick fork.

Do not modify ImageMagick source code unless a documented upstream limitation makes a patch necessary.

Prefer upstream-supported configuration options, build systems, and dependencies.

## 1.2 Project Name

Suggested repository name:

`imagemagick-static`

Suggested description:

`Automated static ImageMagick builds for Linux musl and Windows, with modern image codecs, RAW support, ICC color management, and reproducible CI releases.`

## 1.3 Primary Distribution Requirement

Linux deliverables are one executable file per target and Quantum configuration. Windows deliverables are portable archive packages per target and Quantum configuration; the archive format is not strongly prescribed, although `.7z` matches the official ImageMagick portable release.

Expected usage:

Linux:

bash

```
chmod +x magick
./magick input.avif output.webp
```

Windows:

powershell

```
7z x imagemagick-windows-x86_64-static-Q16.7z -oimagemagick-windows-x86_64-static-Q16
cd imagemagick-windows-x86_64-static-Q16
.\magick.exe input.avif output.webp
```

Use `Expand-Archive` instead when the chosen archive format is `.zip`.

The Windows package must be usable after extraction without an installer or Windows registry entries. It must contain at least `magick.exe`; it may also contain the official-style companion executables (`mogrify.exe`, `identify.exe`, `compare.exe`, `composite.exe`, `conjure.exe`, `montage.exe`, and `stream.exe`) and any runtime resource files permitted by Section 3.6. Package contents and checksums must be recorded in the release manifest.

The Linux executable and every executable in the Windows package should not require:

- Installing ImageMagick.
- Installing third-party codec libraries.
- Installing separate coder modules.
- Installing separate filter modules.
- A package manager.
- A specific working directory.
- An external ImageMagick configuration directory.
- A collection of DLLs or shared libraries.

The deliverable should work after being copied or extracted to another directory or another compatible machine.

The project must distinguish between:

- A statically linked executable.
- A self-contained Linux executable or Windows portable package.
- A deliverable that requires external data resources.
- A deliverable that depends on operating-system libraries.

Do not claim complete portability without testing these properties.

---

# 2. Target Platforms and Build Matrix

## 2.1 Required Platforms

Linux:

- x86_64, musl
- ARM64, musl

Windows:

- x86_64
- ARM64

Do not build Linux glibc distributions in the initial release matrix.

Do not build macOS distributions.

## 2.2 Quantum Configurations

Build all three ImageMagick configurations:

| Configuration | Quantum depth | HDRI |
| --- | --- | --- |
| Q8 | 8 | Disabled |
| Q16 | 16 | Disabled |
| Q16-HDRI | 16 | Enabled |

Each configuration must be built independently.

Do not reuse ImageMagick object files between Quantum configurations.

Dependencies may be reused only when their ABI and build options are compatible and this compatibility has been verified.

## 2.3 Complete Build Matrix

| Platform | Architecture | Q8 | Q16 | Q16-HDRI |
| --- | --- | --- | --- | --- |
| Linux musl | x86_64 | Required | Required | Required |
| Linux musl | ARM64 | Required | Required | Required |
| Windows | x86_64 | Required | Required | Required |
| Windows | ARM64 | Required | Required | Required |

Total: 12 release targets: six Linux executables and six Windows portable packages.

Each target must have its own:

- Build environment.
- Dependency prefix.
- Dependency build configuration.
- ImageMagick build.
- Verification report.
- Release artifact (Linux executable or Windows portable package).
- SHA256 checksum.

Do not silently skip failed targets.

A release must not be marked complete when a required target fails.

## 2.4 Architecture Portability

Avoid CPU-specific build flags.

Do not use:

bash

```bash
-march=native
```

Do not compile x86_64 binaries using instruction sets that are not guaranteed on the intended target population.

Prefer conservative architecture baselines.

For ARM64, avoid assumptions about optional CPU extensions unless explicitly documented.

The resulting binaries must be tested on compatible target architectures.

---

# 3. Portable Distribution and Static Linking Requirements

## 3.1 Static Dependency Policy

All third-party libraries required by the executable should be compiled statically.

The final executable must not require dynamically loaded third-party libraries.

Examples of dependencies that must be statically linked where supported:

- zlib
- zstd
- libbz2
- liblzma
- libjpeg-turbo
- libpng
- libtiff
- giflib
- libwebp
- libheif
- libde265
- x265
- libaom
- libjxl
- OpenJPEG
- OpenEXR
- Little CMS
- FreeType
- LibRaw, if integrated
- XML libraries
- Other required codec dependencies

Build dependencies from pinned source archives or verified Git commits.

Do not download arbitrary precompiled libraries from unverified sources.

## 3.2 ImageMagick Static Configuration

For Unix-like builds, investigate and use the upstream-supported configuration options for:

- Static libraries enabled.
- Shared libraries disabled.
- Coder modules disabled.
- Filter modules disabled.
- External dynamic module loading disabled.
- Unneeded programming language bindings disabled.

The intended configuration includes options equivalent to:

bash

```
--enable-static
--disable-shared
--without-modules
```

Verify that the selected ImageMagick release recognizes these options.

Do not assume that these three options alone produce a fully static executable.

Inspect the generated configuration summary and final linker command.

The Windows build must follow the actual ImageMagick Windows build system rather than blindly reusing Unix configure flags.

## 3.3 Coder Integration

ImageMagick supports modular coders and filters.

For a single-file Linux executable and for each executable in a Windows portable package, the required coder implementations must be linked into the executable rather than loaded from external module files.

Verify that:

bash

```bash
magick -list format
```

works without external coder directories.

Verify that no runtime module directory is required.

Verify that the following environment variables are not necessary for normal operation:

text

```
MAGICK_HOME
MAGICK_CONFIGURE_PATH
MAGICK_CODER_MODULE_PATH
MAGICK_FILTER_MODULE_PATH
```

If the build needs a custom configuration resource, integrate it into the executable or provide a documented fallback.

## 3.4 Linux musl Static Requirements

The Linux deliverables must be built against musl.

The intended final output is a statically linked ELF executable.

The final executable must not depend on:

- glibc.
- The system dynamic loader.
- External codec shared libraries.
- External ImageMagick shared libraries.
- Runtime-installed coder modules.

Verify using:

bash

```bash
file magick
readelf -l magick
readelf -d magick
```

Check for unexpected dynamic dependencies.

Use `ldd` only as an additional diagnostic, not as the sole proof of static linking.

The CI must fail if the final executable contains an unexpected dynamic dependency.

## 3.5 Windows Static Requirements

Use Visual Studio 2022 or a newer compatible toolchain.

Build the final executable with static CRT where supported:

text

```
/MT
```

All third-party dependencies should use compatible static libraries.

Check:

powershell

```
dumpbin /DEPENDENTS magick.exe
```

Every executable in the Windows package must not require third-party DLL files.

Windows system DLLs are acceptable where they are part of the supported Windows operating system.

The Windows release must be packaged as a portable archive. Do not bundle PDB files or third-party DLLs. Companion command-line executables may be independent copies or separately linked executables; Windows symbolic links are not required. `magick.exe` with subcommands (for example `magick.exe identify`) must always work even when companion executables are omitted.

## 3.6 Runtime Configuration

The Linux executable or Windows portable package should contain all required default ImageMagick configuration resources.

Avoid requiring:

- delegates.xml
- coder.xml
- policy.xml
- type.xml
- colors.xml
- external module directories

Where practical, compile required configuration into ImageMagick, integrate it using an upstream-supported mechanism, or include it in the Windows portable package. If a Windows package includes XML resources, they must not be required to load third-party DLLs or external delegates.

---

# 4. Image Format Support

## 4.1 General Requirements

Support as many commonly used image formats as practical.

Prioritize actual read and write support over the number of format names reported by ImageMagick.

Every format must have an explicit capability status:

- Read.
- Write.
- Read and Write.
- Read-only.
- Write-only.
- Unsupported.
- Supported only with external resources.

The release manifest must report actual capabilities discovered by testing.

Do not claim that a format is supported simply because it appears in `magick -list format`.

## 4.2 Modern Image Formats

The following formats are mandatory priorities:

| Format | Dependency | Required capability |
| --- | --- | --- |
| AVIF | libheif + AV1 codec | Read / Write |
| HEIC | libheif + HEVC codecs | Read / Write |
| HEIF | libheif | Read / Write where supported |
| JXL | libjxl | Read / Write |
| WebP | libwebp | Read / Write |
| JPEG | libjpeg-turbo | Read / Write |
| JPEG 2000 | OpenJPEG | Read / Write |
| PNG | libpng + zlib | Read / Write |
| APNG | PNG support and appropriate animation implementation | Read / Write |
| TIFF | libtiff | Read / Write |
| GIF | giflib | Read / Write |

Also investigate:

- Animated WebP.
- Animated AVIF.
- Animated HEIF sequences.
- Alpha channel preservation.
- High bit-depth encoding.
- 10-bit and 12-bit images where supported.
- HDR metadata and color profiles.

## 4.3 HEIF and AVIF Special Requirements

The following repositories must be treated as important upstream references:

- [https://github.com/ImageMagick/heif](https://github.com/ImageMagick/heif)
- [https://github.com/ImageMagick/Dependencies](https://github.com/ImageMagick/Dependencies)

The first repository provides ImageMagick-maintained libheif build configuration and patches.

The second repository contains ImageMagick's Windows dependency management and build infrastructure.

Do not assume that the ImageMagick-maintained libheif repository is automatically the correct source tree for every platform.

Investigate its actual purpose, patches, source revisions, and supported build targets.

Use a platform-aware strategy:

1. Linux builds should use an appropriately pinned libheif upstream source and apply relevant ImageMagick-maintained patches where applicable.
2. Windows builds should closely follow the ImageMagick-maintained HEIF build configuration.
3. Do not mix incompatible libheif versions and codec configurations.
4. Keep all patch files in this repository.
5. Record the exact source commit and patch hashes.

### HEIF Build Mode

Prefer:

text

```
release-noplugins
```

or an equivalent CMake configuration that compiles required codecs into libheif without runtime plugin loading.

Do not distribute dynamic libheif codec plugins.

Explicitly configure the desired codecs.

### HEVC

Preferred initial configuration:

- Decoder: libde265.
- Encoder: x265.

libheif version is explicitly part of the release identity and must be tracked consistently across platforms. x265 version must also be tracked as dependency provenance, but it is not part of the release tag.

`ImageMagick/heif` does not publish version tags. When the Windows build uses that repository, determine its libheif version from build metadata such as `.ImageMagick/Config.txt` (`[VERSION]`) and cross-check it against `CMakeLists.txt` (`project(libheif ... VERSION ...)`). Commit subjects such as `Updated libheif to <version>` are useful provenance, but must not be the only version source. The Windows and Linux libheif versions must match for a release.

~~Document the GPL licensing implications of distributing x265-linked binaries.~~

Evaluate Kvazaar as an alternative encoder, but do not silently replace x265 without recording the change.

### AV1

Preferred initial configuration:

- Decoder: dav1d.
- Encoder: SVT-AV1.

Optionally evaluate:

- libaom for decoding.
- libaom for encoding.

Additional codecs must be added only after static linking, portability, and format tests pass. Update the dependency/license inventory on a best-effort basis.

Do not confuse x265 with an AV1 encoder. x265 is used for HEVC, not AV1.

### HEIF Acceptance Tests

Test separately:

- AVIF decoding.
- AVIF encoding.
- HEIC decoding.
- HEIC encoding.
- Alpha channel.
- Multiple images.
- High bit-depth images.
- Embedded ICC profiles.
- EXIF metadata.
- XMP metadata.

A successful AVIF test does not prove HEIC support, and vice versa.

## 4.4 Legacy and Common Image Formats

Prioritize the following:

| Category | Formats |
| --- | --- |
| Bitmap | BMP, BMP2, BMP3 |
| ~~Portable bitmap~~ | ~~PBM, PGM, PPM, PNM~~ |
| ~~Netpbm~~ | ~~PAM~~ |
| GIF | GIF |
| JPEG | JPG, JPEG |
| PNG | PNG |
| TIFF | TIFF, TIF, BigTIFF where available |
| Icon | ICO, CUR |
| ~~Apple~~ | ~~ICNS~~ |
| ~~TGA~~ | ~~TGA~~ |
| ~~PCX~~ | ~~PCX~~ |
| Photoshop | PSD, PSB where supported |
| ~~Sun Raster~~ | ~~RAS~~ |
| SGI | SGI, RGB, RGBA |
| ~~Utah Raster~~ | ~~RLA, RLB~~ |
| ~~OpenEXR~~ | ~~EXR~~ |
| Radiance | HDR |
| Flexible Image Transport | FITS |
| Medical | DCM |
| Document | PDF, PS, EPS where secure and practical |
| Vector | SVG |
| ~~X Window~~ | ~~XBM, XPM~~ |
| ~~Other~~ | ~~MIFF, MNG where supported~~ |

For formats requiring external interpreters or applications, such as PDF and PostScript, prefer a native or statically integrated implementation if practical.

Do not add Ghostscript or other external executables as hidden runtime dependencies.

## 4.5 RAW Camera Formats

RAW support is an important project requirement.

Prioritize commonly used camera RAW formats:

| Manufacturer / Standard | Extensions |
| --- | --- |
| Canon | CR2, CR3, CRW |
| Nikon | NEF, NRW |
| Sony | ARW, SRF, SR2 |
| Adobe | DNG |
| Fujifilm | RAF |
| Olympus / OM System | ORF |
| Panasonic | RW2 |
| Pentax | PEF |
| Samsung | SRW |
| Hasselblad | 3FR, FFF |
| Phase One | IIQ |
| Kodak | DCR, KDC |

Investigate:

- LibRaw.
- dcraw-compatible decoding.
- ImageMagick's native RAW coder support.
- Existing RAW delegate integration.

Important implementation constraint:

LibRaw is not automatically a drop-in ImageMagick coder merely because it is statically compiled.

The AI agent must determine how the selected ImageMagick release actually integrates RAW decoding.

Do not assume that building LibRaw alone enables every RAW format.

If ImageMagick requires an external `dcraw` executable for a particular format, that format does not satisfy the single-file requirement.

Preferred solutions:

1. Use an existing upstream-supported static integration.
2. Use a compatible native ImageMagick coder.
3. If necessary, implement a small, documented upstream-compatible integration patch.

LibRaw is the primary RAW implementation. If LibRaw is statically linked and representative genuine RAW files decode successfully, other camera models supported by that LibRaw build are normally expected to work as well. Release priority is decoding correctness for the bundled representative samples, not exhaustive testing of every manufacturer or camera model. Untested formats and cameras must be reported as best-effort rather than guaranteed.

RAW acceptance tests must use at least one genuine sample file from an appropriately licensed public test dataset. ImageMagick-generated PNG files cannot substitute for actual camera RAW files. Additional camera manufacturers and models are best-effort coverage that can be added after release if a real-world issue is reported.

## 4.6 RAW Processing Capabilities (Best Effort)

The release-blocking RAW check is that genuine RAW input can be identified and decoded through the statically linked LibRaw path into a valid image with the expected dimensions. Deeper processing checks are useful but best effort and must not delay a release. When supported by the bundled LibRaw build, they can be verified opportunistically:

- Bayer sensor decoding.
- Embedded preview extraction.
- Camera white balance.
- Embedded color profile handling.
- 16-bit output.
- Highlight recovery where supported.
- Metadata preservation.
- Correct orientation.
- Different camera manufacturers.

Broader camera coverage, embedded preview extraction, white-balance fidelity, highlight recovery, metadata preservation, and orientation can be validated after release when real-world files become available. Do not block a release solely because every manufacturer or advanced processing feature has not been tested.

RAW decoding and RAW encoding are separate capabilities.

Do not claim RAW writing unless the format genuinely supports it.

---

# 5. ICC Profiles and Color Management

## 5.1 Mandatory Dependency

Use:

**Little CMS 2 (lcms2)**

Compile it statically.

Verify that ImageMagick detects and enables Little CMS.

The build must provide working ICC profile operations.

## 5.2 Required Color Management Features

The final executable must support:

- Reading embedded ICC profiles.
- Preserving embedded ICC profiles.
- Attaching ICC profiles.
- Removing ICC profiles.
- Converting between ICC profiles.
- RGB to CMYK conversion.
- CMYK to RGB conversion.
- sRGB conversion.
- Display P3 conversion.
- Adobe RGB conversion.
- ProPhoto RGB conversion where profiles are available.
- Grayscale profile conversion.
- 16-bit profile transformations.
- HDRI profile transformations where supported.

Support common colorspaces:

- sRGB
- RGB
- Linear RGB
- Display P3
- Adobe RGB
- ProPhoto RGB
- CMYK
- Gray
- Lab
- XYZ


## 5.2 ICC Profile and Little CMS Integration — Revised Specification
### 5.2.1 Little CMS Dependency

Use Little CMS 2 (lcms2) as the ICC color management engine.

Official repositories:

https://github.com/ImageMagick/lcms
https://github.com/mm2/Little-CMS

Prefer the ImageMagick-maintained repository for Windows builds, subject to source revision and compatibility verification.

For Linux musl builds, evaluate the upstream Little CMS repository and compare it against ImageMagick/lcms.

All platforms must use compatible, pinned Little CMS versions.

Build Little CMS statically.

Required build properties:

```text
Static library: ON
Shared library: OFF
Tools: OFF
Tests: OFF in release builds
FastFloat plugin: OFF
Threaded plugin: OFF
Debug information: OFF
```

Do not require external Little CMS plugins at runtime.

Verify that ImageMagick detects LCMS and reports it in:

```bash
magick -version
```

The Delegates list must include:

```text
lcms
```
### 5.2.2 ICC Profiles Are Separate from Little CMS

Little CMS is a color management engine.

It does not provide a universal CMYK profile.

Do not assume that compiling Little CMS automatically provides:

- CMYK.icc
- sRGB.icc
- AdobeRGB.icc
- DisplayP3.icc
- Printing profiles

ICC profiles are independent data resources.

The project must manage profile sources, licenses, checksums, and distribution separately.

### 5.2.3 Profile Management

Create:

```text
profiles/
  manifest.yml
  rgb/
  cmyk/
  LICENSES/
```

Evaluate the following profiles:

RGB:

- sRGB
- Display P3
- Adobe RGB (1998)
- eciRGB v2

CMYK:

- PSO Coated v3 / FOGRA51
- ISO Coated v2 / FOGRA39
- US Web Coated SWOP
- eciCMYK v2 / FOGRA53
- PSO Uncoated v3 / FOGRA52

Do not treat any CMYK profile as a universal CMYK profile.

Do not invent ICC profile files.

Download profiles only from their legitimate publishers and verify redistribution permissions.

Suggested sources:

https://www.eci.org/en/downloads
https://www.color.org/
https://www.color.org/srgbprofiles.xalter

### 5.2.4 Single-File Policy

The executable must support embedded ICC profile reading and profile conversion without requiring a profile installation directory.

Explicit external ICC profiles must remain supported through ordinary file paths.

Bundling selected standard profiles into the executable may be implemented as an optional enhancement.

Do not make all ICC operations depend on bundled CMYK profiles.

If selected profiles are embedded, document their source, checksum, and redistribution license.

### 5.2.5 ICC Functional Tests

Test the following:

- ICC profile detection.
- Embedded profile preservation.
- RGB profile assignment.
- RGB-to-RGB conversion.
- RGB-to-CMYK conversion.
- CMYK-to-RGB conversion.
- CMYK-to-CMYK conversion.
- Rendering intents.
- Black point compensation.
- 16-bit transformations.
- HDRI transformations where supported.

Test with valid profiles from the project fixtures.

Use actual profile conversion, not only metadata inspection.

Test both images with existing profiles and images without embedded profiles.

Never assign an arbitrary CMYK profile to an image with an unknown CMYK origin.

### 5.2.6 ImageMagick Profile Conversion Rules

For an untagged RGB image:

```bash
magick input.png \
  -profile profiles/rgb/sRGB.icc \
  -profile profiles/cmyk/PSOcoated_v3.icc \
  output.tif
```

For an RGB image that already contains a valid ICC profile:

```bash
magick input.jpg \
  -profile profiles/cmyk/PSOcoated_v3.icc \
  output.tif
```

For a CMYK image with an embedded valid CMYK profile:

```bash
magick input.tif \
  -profile profiles/rgb/sRGB.icc \
  output.jpg
```

Do not apply an additional source profile to an image that already has the correct embedded profile.

### 5.2.7 Capability Reporting

Generate an ICC verification report for each platform and Quantum variant.

Example:

```json
{
  "lcms": {
    "enabled": true,
    "static_linked": true
  },
  "icc": {
    "embedded_profile_read": true,
    "profile_preservation": true,
    "rgb_to_rgb": true,
    "rgb_to_cmyk": true,
    "cmyk_to_rgb": true,
    "rendering_intents": true,
    "high_precision_transform": true
  },
  "profiles": {
    "bundled": [],
    "external_profiles_supported": true
  }
}
```

Populate the report using actual tests.

Do not claim a color transformation is successful simply because the command exits with status zero. Verify output profile, colorspace, channel structure, and expected color behavior.


## 5.3 ICC Resource Strategy

A single executable and arbitrary ICC profile conversion are different requirements.

ICC conversion requires access to the relevant input and output profiles.

The project must support two scenarios:

### Scenario A: Embedded ICC Profiles

When an input image already contains an ICC profile, ImageMagick must be able to read and use it without an external profile directory.

### Scenario B: Explicit ICC Profiles

The user may provide an ICC profile file:

bash

```
magick input.png \
  -profile input.icc \
  -profile output.icc \
  output.png
```

External profile files are legitimate input data and do not violate the single-executable requirement.

### Scenario C: Common Built-in Profiles

Investigate embedding commonly used profiles into the executable or an upstream-supported built-in resource mechanism.

At minimum, investigate:

- sRGB.
- Display P3.
- Adobe RGB.
- Generic CMYK profile, only if a suitable licensed profile is available.

Do not invent or generate inaccurate ICC profile data.

Any bundled profile must include its source and license.

If embedding profiles requires a custom ImageMagick patch, keep it isolated and document why the patch is needed.

## 5.4 ICC Tests

The CI must test actual transformations.

Example:

```bash
magick -size 128x128 gradient:red-blue \
  -depth 16 \
  test-rgb.tiff
```

Apply profiles:

```bash
magick test-rgb.tiff \
  -profile profiles/sRGB.icc \
  test-srgb.tiff
```

Convert to another profile:

```bash
magick test-srgb.tiff \
  -profile profiles/DisplayP3.icc \
  test-p3.tiff
```

Convert to CMYK:

```bash
magick test-srgb.tiff \
  -profile profiles/CMYK.icc \
  test-cmyk.tiff
```

Convert back:

```bash
magick test-cmyk.tiff \
  -profile profiles/sRGB.icc \
  test-roundtrip.tiff
```

The exact profile assignment and conversion sequence must be validated.

Do not blindly attach a profile to an image that already contains a different profile.

Verify:

```bash
magick identify -verbose test-srgb.tiff
```

Check:

- ICC profile presence.
- Output colorspace.
- Channel count.
- Bit depth.
- Successful conversion.
- No unexpected loss of embedded profile data.

Pixel equality is not required for lossy or color-space transformations.

Use appropriate color difference metrics and tolerances.


---

# 6. Dependency Management

## 6.1 General Policy

Maintain a centralized dependency manifest.

Do not scatter dependency versions across shell scripts and GitHub Actions YAML.

Every dependency entry must include:

- Name.
- Upstream repository.
- Version.
- Exact Git commit where applicable.
- Source archive URL where applicable.
- SHA256 checksum.
- License identifier.
- Build system.
- Required build options.
- Dependencies.
- Platform support.
- Static linking status.
- Patch list.

Example:

```yaml
dependencies:
  x265:
    repository: https://github.com/videolan/x265
    version: "PINNED_VERSION"
    commit: "PINNED_COMMIT"
    license: GPL-2.0-or-later
    static: true

  libheif:
    repository: https://github.com/strukturag/libheif
    version: "PINNED_VERSION"
    commit: "PINNED_COMMIT"
    static: true
    plugins: false

  libjxl:
    repository: https://github.com/libjxl/libjxl
    version: "PINNED_VERSION"
    commit: "PINNED_COMMIT"
    static: true

  libwebp:
    repository: https://chromium.googlesource.com/webm/libwebp
    version: "PINNED_VERSION"
    commit: "PINNED_COMMIT"
    static: true

  lcms2:
    repository: https://github.com/mm2/Little-CMS
    version: "PINNED_VERSION"
    commit: "PINNED_COMMIT"
    static: true
```

The values above are placeholders, not actual versions.

The AI agent must populate valid, tested versions before creating a release.

## 6.2 Core Dependency Inventory

The initial dependency investigation must cover:

### Image and Compression

- zlib
- zstd
- bzip2
- xz / liblzma
- libjpeg-turbo
- libpng
- libtiff
- giflib
- libwebp
- libopenjp2

### Modern Codecs

- libheif
- libde265
- x265
- libaom
- libjxl
- dav1d (optional)

### Color and Fonts

- lcms2
- freetype
- fontconfig, if needed
- required font dependencies

### RAW

- LibRaw
- relevant RAW decoder dependencies

### Vector and Documents

- librsvg
- libxml2
- Cairo, if required
- Ghostscript only if a fully self-contained implementation can be achieved and security implications are acceptable

### High Dynamic Range

- OpenEXR
- Imath

### Other ImageMagick Features

- liblqr
- libzip
- other optional libraries that provide commonly used functionality.

Do not enable every optional dependency automatically.

Prioritize features that can be fully statically linked and tested.

## 6.3 Dependency Build Order

The dependency graph must be generated and respected.

An initial suggested order:

1. zlib
2. zstd
3. bzip2
4. liblzma
5. libjpeg-turbo
6. libpng
7. giflib
8. lcms2
9. FreeType and font dependencies
10. libtiff
11. OpenJPEG
12. libwebp
13. libde265
14. x265
15. libaom
16. libjxl
17. OpenEXR and Imath
18. libheif
19. LibRaw and RAW integration
20. Other optional dependencies
21. ImageMagick

Adjust this order according to actual dependency requirements.

Build all dependencies into an isolated prefix.

Example:

text

```
build/
  sources/
  toolchain/
  prefix/
  dependencies/
  imagemagick/
  artifacts/
  reports/
```

Do not install build dependencies into the host system.

## 6.4 Static Dependency Verification

For each dependency:

- Verify the static archive exists.
- Verify the archive architecture.
- Verify the expected features are enabled.
- Verify no unexpected shared libraries are installed.
- Record the final link inputs.

For example:

bash

```bash
find "$PREFIX" -type f \
  \( -name '*.a' -o -name '*.so' -o -name '*.so.*' \)
```

The final release build must not silently use a shared library from the host system.

---

# 7. Official ImageMagick Repository Integration

## 7.1 Main Upstream

Repository:

https://github.com/ImageMagick/ImageMagick

Track official stable releases by default.

Support an explicit tag or commit override for development and testing.

The selected source revision must be recorded in the build manifest.

Do not automatically build an arbitrary development branch as a stable release.

## 7.2 ImageMagick/heif

Repository:

[https://github.com/ImageMagick/heif](https://github.com/ImageMagick/heif)

Treat this repository as a first-class upstream dependency reference.

The AI agent must inspect:

- README.
- Build scripts.
- CMake configuration.
- Patch files.
- Dependency versions.
- Supported codecs.
- Windows-specific modifications.
- Plugin configuration.
- Release history.

The purpose is to identify ImageMagick-maintained modifications that improve HEIF compatibility in ImageMagick builds.

Do not assume that this repository should replace the upstream libheif source on all platforms.

Create a dedicated integration directory:

text

```
patches/
  heif/
    README.md
    linux/
    windows/
```

Only apply patches that are relevant to the selected upstream version.

Record patch hashes.

## 7.3 ImageMagick/Dependencies

Repository:

[https://github.com/ImageMagick/Dependencies](https://github.com/ImageMagick/Dependencies)

This repository is a key reference for Windows dependencies.

The AI agent must inspect:

- Dependency clone scripts.
- Version and commit selection.
- Windows build scripts.
- Configure tooling.
- Visual Studio integration.
- Static library configuration.
- ARM64 build support.
- ImageMagick-specific dependency patches.

Use it as the primary reference for understanding ImageMagick's official Windows dependency preparation.

Do not blindly copy its complete dependency build system.

Adapt its dependency versions and build configuration to this repository's requirements.

The ImageMagick source tag is the authority for dependency updates:

- Read `.github/build/shared/download-dependencies.sh` in the ImageMagick tag to find the pinned `ImageMagick/Dependencies` release tag. Use `.github/build/windows/download-dependencies.sh` as a fallback when the upstream layout uses it.
- Read `.github/build/windows/download-configure.sh` to find the pinned `ImageMagick/Configure` release tag.
- Resolve the Dependencies release tag to its commit, read `clone-dependencies.sh`, and use the dependency source commits pinned there.
- Read `.ImageMagick/Config.txt` from each dependency commit for the version and metadata, and cross-check libheif against `CMakeLists.txt`.

Both Linux and Windows builds must use the same resolved dependency source commits. Do not consume prebuilt dependency artifacts. Dependencies that ImageMagick does not pin, such as x265, remain independently pinned in `manifests/dependencies.yml`.

## 7.4 Upstream Maintenance Rules

For each ImageMagick upgrade:

1. Inspect upstream release notes.
2. Inspect dependency changes.
3. Inspect changes to coder and delegate configuration.
4. Inspect official Windows dependency changes.
5. Inspect HEIF-specific changes.
6. Revalidate all build patches.
7. Rebuild every required platform.
8. Run the full format test suite.
9. Compare the previous and new format capability reports.

Never assume that an old patch remains compatible with a new ImageMagick version.

---

# 8. Repository Structure

Create the following structure:

text

```
imagemagick-static/
│
├── .github/
│   ├── workflows/
│   │   ├── check-upstream.yml
│   │   ├── update-dependencies.yml
│   │   ├── build-linux.yml
│   │   ├── build-windows.yml
│   │   ├── test-artifacts.yml
│   │   ├── release.yml
│   │   └── cleanup-prereleases.yml
│   │
│   ├── ISSUE_TEMPLATE/
│   └── pull_request_template.md
│
├── manifests/
│   ├── imagemagick.yml
│   ├── dependencies.yml
│   ├── platforms.yml
│   ├── formats.yml
│   ├── licenses.yml
│   └── build-options.yml
│
├── scripts/
│   ├── common/
│   │   ├── __init__.py
│   │   ├── files.py
│   │   ├── manifests.py
│   │   ├── heif-version.py
│   │   ├── dependency-manifest.py
│   │   ├── logging.sh
│   │   ├── download.sh
│   │   ├── verify-checksum.sh
│   │   ├── version.sh
│   │   └── generate-build-info.py
│   │
│   ├── dependencies/
│   │   ├── build-all.sh
│   │   ├── build-libheif.sh
│   │   ├── build-x265.sh
│   │   ├── build-libjxl.sh
│   │   ├── build-libwebp.sh
│   │   ├── build-libraw.sh
│   │   └── ...
│   │
│   ├── imagemagick/
│   │   ├── configure-linux.sh
│   │   ├── build-linux.sh
│   │   ├── build-windows-phase2.ps1
│   │   └── install-resources.sh
│   │
│   ├── verify/
│   │   ├── __init__.py
│   │   ├── imagemagick.py
│   │   ├── verify-static-linux.sh
│   │   ├── verify-windows-artifacts.ps1
│   │   ├── verify-debug-info.sh
│   │   ├── verify-modules.sh
│   │   ├── verify-formats.py
│   │   ├── verify-codecs.py
│   │   ├── verify-runtime.py
│   │   ├── verify-icc.sh
│   │   ├── verify-raw.py
│   │   └── verify-single-file.sh
│   │
│   ├── release/
│   │   ├── generate-release-tag.sh
│   │   ├── package.sh
│   │   ├── generate-manifest.py
│   │   ├── generate-checksums.sh
│   │   ├── generate-sbom.sh
│   │   └── publish.sh
│   │
│   └── update/
│       ├── check-imagemagick.sh
│       ├── check-x265.sh
│       └── check-dependencies.sh
│
├── patches/
│   ├── imagemagick/
│   ├── heif/
│   ├── windows/
│   └── dependencies/
│
├── profiles/
│   ├── README.md
│   └── LICENSES/
│
├── tests/
│   ├── formats/
│   │   ├── modern/
│   │   ├── legacy/
│   │   ├── raw/
│   │   └── documents/
│   │
│   ├── icc/
│   ├── metadata/
│   ├── animation/
│   ├── alpha/
│   ├── high-bit-depth/
│   ├── hdr/
│   ├── portability/
│   └── fixtures/
│
├── docker/
│   ├── linux-musl-x86_64/
│   └── linux-musl-arm64/
│
├── docs/
│   ├── BUILDING.md
│   ├── DEPENDENCIES.md
│   ├── FORMATS.md
│   ├── RAW.md
│   ├── ICC.md
│   ├── RELEASES.md
│   ├── SECURITY.md
│   └── LICENSES.md
│
├── .gitignore
├── .gitattributes
├── LICENSE
├── README.md
├── PROJECT_SPEC.md
└── SECURITY.md
```

The directory structure can evolve, but dependency manifests, tests, release scripts, and platform build scripts must remain clearly separated.

---

# 9. Build Configuration and Toolchains

## 9.1 Linux musl

Use a controlled musl build environment.

Preferred approaches:

- Alpine-based build containers.
- Pinned musl cross-compilation toolchains.
- Native ARM64 Linux runners where available.

Do not assume that a container running on x86_64 automatically produces ARM64 binaries.

The build system must explicitly identify:

text

```
BUILD_ARCH
TARGET_ARCH
TARGET_OS
TARGET_LIBC
TARGET_TRIPLE
```

Example target identities:

text

```
x86_64-linux-musl
aarch64-linux-musl
```

Use a pinned compiler and linker.

Record:

- Compiler version.
- Linker version.
- musl version.
- CMake version.
- Ninja or Make version.
- Rust version if required.
- Python version. Shared build, manifest, release, and verification tooling requires Python 3.12 or newer.

## 9.2 Windows

Use:

- Windows Server runner.
- Visual Studio 2022 or newer.
- CMake.
- Ninja or MSBuild.
- PowerShell.
- Python 3.12 or newer.
- Git.

Target architectures:

text

```
x64
ARM64
```

Platform-specific Windows build orchestration may remain in PowerShell, but cross-platform verification, manifest, checksum, archive, and report logic must be implemented in shared Python 3.12+ modules. CI should install the latest stable supported Python with `actions/setup-python` for the target architecture (currently Python 3.15.x) while keeping the shared code compatible with Python 3.12. Record the actual Python version in build provenance.

Use a separate build tree for each architecture and Quantum configuration.

Static CRT should be preferred where supported.

Do not mix libraries built with incompatible CRT settings.

## 9.3 Compiler Flags

Release builds must not contain debug information.

Linux initial flags:

bash

```
CFLAGS="-O2 -g0"
CXXFLAGS="-O2 -g0"
```

Use appropriate release optimization.

Avoid architecture-specific native tuning.

Use deterministic build options where supported.

Windows:

- Release configuration.
- No PDB distribution.
- No debug runtime.
- Static CRT where supported.

The AI agent must inspect every dependency's actual build system.

Do not assume all projects interpret the same compiler flags identically.

## 9.4 Link-Time Optimization

LTO may be evaluated after a working static build exists.

It is optional.

Prioritize:

1. Correct static linkage.
2. Format support.
3. Architecture compatibility.
4. Reliable builds.
5. Reproducibility.

Only enable LTO when all dependencies and linkers support the selected configuration.

---

# 10. ImageMagick Build Variants

Build three separate variants:

text

```
Q8
Q16
Q16-HDRI
```

Each variant must have independent:

- ImageMagick configure settings.
- Object files.
- Static ImageMagick libraries.
- Final linker invocation.
- Test results.

Verify each build:

bash

```
magick -version
magick identify -version
```

Inspect the configuration output for:

- Quantum depth.
- HDRI enabled or disabled.
- Delegate support.
- Coder support.
- Module support.
- Static build configuration.

Do not infer Quantum configuration solely from the asset filename.

The generated BUILDINFO must record the actual compiled configuration.

---

# 11. CI Architecture

## 11.1 Workflow Design

Use separate GitHub Actions workflows.

### check-upstream.yml

Responsibilities:

- Check the latest stable ImageMagick release in the 7.x series, ignoring drafts, prereleases, and non-7.x tags.
- Exit without starting a build when the manifest already tracks that version or a newer 7.x version.
- Resolve the dependency configuration from the selected ImageMagick tag:
  - Read the pinned ImageMagick/Dependencies release from the upstream download-dependencies script.
  - Read the pinned ImageMagick/Configure release from the upstream download-configure script.
  - Resolve the Dependencies release to a commit and parse `clone-dependencies.sh`.
  - Read `.ImageMagick/Config.txt` for each pinned dependency version and cross-check libheif against `CMakeLists.txt`.
- Keep x265 independently pinned because ImageMagick/Dependencies does not pin it.
- Update the ImageMagick and dependency manifests with the resolved versions, source commits, source URLs, checksums, and Windows dependency revision.
- Validate the updated repository, commit the manifest updates to `main`, and dispatch `release.yml` with `release_type=stable` and `publish=true`.
- Generate an update report or job summary. Fail without publishing if upstream resolution, checksum calculation, or manifest validation fails.

Trigger:

- Daily schedule.
- Manual dispatch.

### update-dependencies.yml

Responsibilities:

- Validate dependency manifests.
- Verify download checksums.
- Update selected dependency versions.
- Validate patches.
- Open a pull request.

Never update all dependencies automatically without testing their compatibility.

### build-linux.yml

Build:

- x86_64 musl.
- ARM64 musl.
- Q8.
- Q16.
- Q16-HDRI.

### build-windows.yml

Build:

- x86_64.
- ARM64.
- Q8.
- Q16.
- Q16-HDRI.

Install Python 3.12+ for the runner architecture and use the shared Python verification and manifest tooling. Platform-specific Windows build steps may remain PowerShell.

### test-artifacts.yml

Test all built binaries.

This workflow must operate on the actual uploaded build artifacts, not merely the intermediate build directories.

Use the shared Python verification modules for common runtime, format, and RAW checks. Platform wrappers may remain native shell or PowerShell.

### release.yml

Responsibilities:

- Generate unique release tag.
- Validate that Linux and Windows report the same libheif version and use it in the tag and manifest.
- Verify required build matrix completion.
- Verify all test results.
- Generate build manifest.
- Generate SHA256 checksums.
- Generate SBOM.
- Publish GitHub Release.
- Upload fixed-name assets.

## 11.2 Manual Build Inputs

Support manual builds using:

yaml

```
on:
  workflow_dispatch:
    inputs:
      imagemagick_ref:
        description: ImageMagick upstream tag or commit
        required: true
        type: string

      release_type:
        description: Release classification
        required: true
        type: choice
        options:
          - prerelease
          - stable

      force_build:
        description: Rebuild even if upstream versions are unchanged
        required: true
        type: boolean
        default: true

      publish:
        description: Publish a GitHub Release
        required: true
        type: boolean
        default: true
```

The default workflow must be capable of rebuilding the same upstream ImageMagick and libheif versions multiple times.

A previous successful build must never prevent a new CI build.

The scheduled upstream check must not start a new build when no newer upstream 7.x release exists. Explicit manual builds and releases, however, must rebuild the requested versions even when those versions have been built before.

The release workflow must reject an ImageMagick ref or source SHA-256 that differs from the pinned manifest, because its dependencies and release tag are derived from that manifest. Unpinned development overrides are supported only by the direct build workflows.

## 11.3 CI Build Identity

Every CI execution must have an independent build identity.

Do not use only the ImageMagick version as a cache key or release identifier.

Do not skip an explicitly requested build because the upstream tag has not changed. Only the scheduled upstream detector may skip work when no newer upstream 7.x release exists.

Do not overwrite existing release assets.

Use GitHub Actions run metadata to identify each build.

---

# 12. Release Tag Specification

## 12.1 Required Tag Fields

Every release tag must include:

1. ImageMagick upstream version tag.
2. libheif version.
3. GitHub Actions run number.
4. GitHub Actions run attempt.
5. GitHub Actions run ID.
6. UTC timestamp.

Recommended format:

text

```
im-<IM_VERSION>_libheif-<LIBHEIF_VERSION>_run-<RUN_NUMBER>-<RUN_ATTEMPT>_id-<RUN_ID>_at-<TIMESTAMP>
```

Example:

text

```
im-7.1.2-39_libheif-1.23.7_run-128-1_id-123456789_at-20261228T063300Z
```

The versions in this example are illustrative.

The real values must come from the actual source checkouts and workflow environment.

The Linux libheif version comes from the pinned `libheif.version` in `manifests/dependencies.yml`. The Windows libheif version comes from the actual `ImageMagick/heif` source checkout selected by the pinned `ImageMagick/Dependencies` revision. Because `ImageMagick/heif` does not publish version tags, read `.ImageMagick/Config.txt` (`[VERSION]`) and cross-check `CMakeLists.txt` (`project(libheif ... VERSION ...)`). Record the source commit and commit subject as provenance. If the Linux and Windows libheif versions differ, the release must fail rather than publishing a tag that obscures the mismatch.

x265 version remains recorded in dependency manifests, build reports, the manifest, and the SBOM as dependency provenance, but it is not part of the release tag.

## 12.2 Tag Generation

Use:

text

```
GITHUB_RUN_NUMBER
GITHUB_RUN_ATTEMPT
GITHUB_RUN_ID
```

Use a UTC timestamp:

text

```
YYYYMMDDTHHMMSSZ
```

The tag generator must validate all fields.

The tag must be unique even when:

- ImageMagick is unchanged.
- libheif is unchanged.
- The same source commit is rebuilt.
- A previous CI run failed.
- A workflow is manually rerun.
- Multiple test builds occur on the same day.

`GITHUB_RUN_ID` provides the additional run identity.

`GITHUB_RUN_ATTEMPT` distinguishes workflow reruns.

The timestamp provides human-readable build time.

## 12.3 Release Immutability

Do not reuse an existing tag.

Do not force-update release tags.

If a release fails after tag creation, either complete that release or create a new build identity.

Do not silently replace binaries associated with a previous release.

---

# 13. Fixed Release Asset Names

Asset filenames must not contain:

- ImageMagick version.
- libheif version.
- x265 version.
- CI run number.
- Timestamp.
- Git commit.

These values belong in the release tag and build metadata.

All binary asset filenames must include `static`.

## 13.1 Linux Assets

text

```
imagemagick-linux-x86_64-musl-static-Q8
imagemagick-linux-x86_64-musl-static-Q16
imagemagick-linux-x86_64-musl-static-Q16-HDRI

imagemagick-linux-arm64-musl-static-Q8
imagemagick-linux-arm64-musl-static-Q16
imagemagick-linux-arm64-musl-static-Q16-HDRI
```

These are executable assets, not compressed directories.

They must be directly downloadable and executable.

## 13.2 Windows Assets

text

```
imagemagick-windows-x86_64-static-Q8.<archive>
imagemagick-windows-x86_64-static-Q16.<archive>
imagemagick-windows-x86_64-static-Q16-HDRI.<archive>

imagemagick-windows-arm64-static-Q8.<archive>
imagemagick-windows-arm64-static-Q16.<archive>
imagemagick-windows-arm64-static-Q16-HDRI.<archive>
```

The Windows deliverables must be **packaged**. The archive format is not strongly prescribed: `.7z` is recommended because the official ImageMagick Windows portable release uses `.7z`, but `.zip` or another widely supported archive format is acceptable. Use one consistent format for all six Windows packages in a release, record the chosen format in `manifest.json`, and keep the fixed filename stem unchanged.

Each Windows package must contain at least `magick.exe` and may include companion command-line executables and runtime resources. For reference, the official ImageMagick Windows portable package is a `.7z` archive containing `magick.exe`, `compare.exe`, `composite.exe`, `conjure.exe`, `identify.exe`, `mogrify.exe`, `montage.exe`, and `stream.exe`, together with XML configuration files, `sRGB.icc`, license/notice files, and the changelog. Those official executables are distinct PE files (not symbolic links or hard links) with different hashes and embedded PDB paths, all built from the same `utilities/magick.c` dispatcher; at runtime ImageMagick selects the command from `argv[0]`. The official documentation also treats `magick <subcommand>` and a symlink/alias invocation as equivalent, so companion executables are optional as long as `magick.exe <subcommand>` works.

## 13.3 Metadata Assets

Additional release assets:

text

```
manifest.json
SHA256SUMS
BUILDINFO.json
SBOM.spdx.json
FORMATS.json
```

These filenames must also remain stable.

## 13.4 Asset Naming Rules

Never append version numbers to binary asset names.

Development and stable releases must use the same platform/Quantum filename stems and record the Windows archive format in the manifest.

Development and stable releases are distinguished by release tags and prerelease metadata.

The same filename stem must always refer to the same platform and Quantum configuration. The archive extension chosen for Windows packages must remain stable within a release and be recorded in the manifest.

Do not publish multiple incompatible packages under one filename stem in the same release.

---

# 14. Release Manifest

Generate a machine-readable `manifest.json`.

Example:

json

```
{
  "project": "imagemagick-static",
  "schema_version": 1,
  "imagemagick": {
    "version": "7.1.2-39",
    "git_commit": "COMMIT"
  },
  "libheif": {
    "version": "1.23.7",
    "git_commit": "COMMIT"
  },
  "x265": {
    "version": "4.1",
    "git_commit": "COMMIT"
  },
  "release": {
    "tag": "im-7.1.2-39_libheif-1.23.7_run-128-1_id-123456789_at-20261228T063300Z",
    "run_number": 128,
    "run_attempt": 1,
    "run_id": "123456789",
    "timestamp": "2026-12-28T06:33:00Z",
    "prerelease": true
  },
  "artifacts": {
    "linux-x86_64-musl-static-Q16": {
      "filename": "imagemagick-linux-x86_64-musl-static-Q16",
      "binary": "magick",
      "quantum_depth": 16,
      "hdri": false,
      "libc": "musl",
      "static_linked": true,
      "debug_info": false,
      "tested": true,
      "sha256": "HASH"
    }
  }
}
```

The actual manifest must include all 12 build targets.

Do not copy example values into real releases.

The manifest must report actual verification results.

## 14.1 Dependency Provenance

Include:

- All dependency versions.
- All source commits.
- Source archive checksums.
- Patch hashes.
- Compiler versions.
- Linker versions.
- Build system versions.
- Build flags.
- Platform identifiers.
- Quantum configuration.
- HDRI configuration.
- Feature configuration.
- Test report references.

## 14.2 Format Capabilities

Include actual per-artifact format support.

Example:

json

```
{
  "formats": {
    "AVIF": {
      "read": true,
      "write": true,
      "tested": true
    },
    "HEIC": {
      "read": true,
      "write": true,
      "tested": true
    },
    "JXL": {
      "read": true,
      "write": true,
      "tested": true
    },
    "WEBP": {
      "read": true,
      "write": true,
      "tested": true
    },
    "CR3": {
      "read": false,
      "write": false,
      "tested": false
    }
  }
}
```

This is an illustrative schema.

Actual results must be discovered from the built binary and test suite.

Do not use one global format matrix for all platforms unless every platform has passed the same tests.

---

# 15. ImageMagick-Based Test Image Generation

## 15.1 General Testing Strategy

Generate test images with the ImageMagick executable itself whenever possible. Use built-in generators such as `xc:`, `gradient:`, `pattern:`, `canvas:`, `-size`, `-draw`, `-depth`, and `-define` to create the source image for each test, then encode, identify, and decode it back through the target format.

This avoids maintaining large collections of synthetic fixture files and makes each test reproduce the exact image properties it needs (alpha, multi-frame, bit depth, colorspace, or dynamic range).

Use external sample files only when ImageMagick cannot synthesize a meaningful input, especially genuine camera RAW files, real-world regression samples, or independent codec interoperability checks.

All generated files must be created during CI execution.

## 15.2 Basic Image Generation

Create a gradient:

bash

```
magick -size 256x256 gradient:red-blue test-gradient.png
```

Create a solid color:

bash

```
magick -size 256x256 xc:red test-solid.png
```

Create a transparent image:

bash

```
magick -size 256x256 xc:none \
  -fill red \
  -draw "circle 128,128 128,32" \
  test-alpha.png
```

Create a checkerboard:

bash

```
magick -size 256x256 pattern:checkerboard test-checker.png
```

Create a 16-bit image:

bash

```
magick -size 256x256 gradient:black-white \
  -depth 16 \
  test-16bit.tiff
```

Create a multi-frame image:

bash

```
magick \
  -delay 10 -size 128x128 xc:red \
  -delay 10 -size 128x128 xc:green \
  -delay 10 -size 128x128 xc:blue \
  test-animation.gif
```

Create a high dynamic range image when HDRI is enabled:

bash

```
magick -size 256x256 \
  gradient:black-white \
  -evaluate multiply 2.0 \
  -define quantum:format=floating-point \
  test-hdr.miff
```

The generated alpha, 16-bit, multi-frame, and high-dynamic-range images should be reused for the alpha, high-bit-depth, animation, and HDRI acceptance tests. Encode them to each supported target format rather than checking in dedicated test images.

Verify the generated files before using them as test input.

## 15.3 Modern Format Encoding Tests

Test:

bash

```
magick test-gradient.png test.avif
magick test.avif test-avif.png

magick test-gradient.png test.heic
magick test.heic test-heic.png

magick test-gradient.png test.jxl
magick test.jxl test-jxl.png

magick test-gradient.png test.webp
magick test.webp test-webp.png
```

Each test must verify:

1. The encoding command succeeds.
2. The output file exists.
3. The output is not empty.
4. ImageMagick can identify the output.
5. ImageMagick can decode the output.
6. The decoded dimensions match the original.
7. The decoded channel structure is valid.
8. Pixel differences are within appropriate tolerances.

For lossy formats, exact pixel equality is not required.

For lossless formats, test lossless encoding options and compare decoded pixels.

Do not assume the default encoder settings are lossless.

## 15.4 Independent Codec Verification

ImageMagick's own identify/decode round trip is the primary acceptance check because the release integrates the codecs directly and generated round-trip tests are quick to run in every CI job. Independent codec checks are optional secondary diagnostics.

Where practical, verify selected output files with the corresponding independent codec implementation:

Examples:

- AVIF with libheif utilities.
- HEIC with libheif utilities.
- JXL with libjxl utilities.
- WebP with libwebp utilities.

These tools are test dependencies only and their absence must not block a release.

They must not become runtime requirements of the released executable.

---


# 17. ICC Testing

The CI must verify Little CMS functionality on every build target.

Test:

- ICC profile extraction.
- ICC profile preservation.
- ICC profile attachment.
- RGB to RGB conversion.
- RGB to CMYK conversion.
- CMYK to RGB conversion.
- Embedded profile decoding.
- 16-bit color profile transformation.
- HDRI profile transformation where supported.

Use valid licensed ICC profiles.

The profile test suite must not depend on an undeclared host-installed ICC directory.

If standard profiles are external resources, include them in the test fixtures and record their provenance.

The release executable must still be able to process embedded ICC profiles without relying on the test fixture directory.

---

# 18. Format Capability Verification

Run:

bash

```
magick -list format
```

Capture the output.

Generate a structured format report.

Before running round-trip checks, generate representative source images with ImageMagick itself (solid color, gradient, checkerboard, transparent/alpha, 16-bit, multi-frame, and HDRI where applicable). Do not rely on a checked-in collection of synthetic images for ordinary format acceptance.

For each target:

1. Discover available coders.
2. Parse read/write flags.
3. Compare against the required format manifest.
4. Run actual encoding tests.
5. Run actual decoding tests.
6. Record failures.
7. Generate FORMATS.json.

Do not mark a format as fully supported until both the relevant tests and capability checks pass.

The CI must distinguish:

- Coder unavailable.
- Decoder unavailable.
- Encoder unavailable.
- External delegate required.
- Dynamic plugin required.
- Encoding failure.
- Decoding failure.
- Metadata failure.

A format can be read-only or write-only.

Report these capabilities accurately.

---

# 19. No Debug Information Verification

## 19.1 Linux

Compile using release flags and no debug information.

Initial configuration:

bash

```
-g0
```

After linking, strip debug information where appropriate:

bash

```
strip --strip-debug magick
```

Verify:

bash

```
readelf -S magick
```

Fail if unexpected debug sections exist:

text

```
.debug_info
.debug_abbrev
.debug_line
.debug_str
.debug_loc
.zdebug_*
```

Do not remove information required for normal program operation.

## 19.2 Windows

Build in Release mode.

Do not publish PDB files.

Verify the final executable has no external PDB requirement.

Check that no PDB files are present in the portable package. The package may contain companion executables and runtime resources, but each executable must be statically linked against third-party libraries and must not require external PDBs.

## 19.3 Debug Information Acceptance

The CI must generate:

text

```
debug-info-report.json
```

Example:

json

```
{
  "debug_info_present": false,
  "pdb_present": false,
  "passed": true
}
```

The result must be based on inspection of the final executable.

---

# 20. Portable Distribution Verification

The release artifact must be tested outside its build directory. Linux uses the single-file executable directly; Windows uses the extracted portable package.

For each target:

1. Copy the Linux executable, or extract the Windows package, into an empty directory.
2. Remove access to the build dependency prefix.
3. Remove build-time environment variables.
4. Ensure external module directories are unavailable.
5. Ensure external codec libraries are unavailable.
6. Execute `magick -version` (or `magick.exe -version` on Windows).
7. Execute `magick -list format` (or `magick.exe -list format` on Windows).
8. Generate an image.
9. Read and write representative formats.
10. Test ICC operations.

Linux:

bash

```
mkdir isolated-test
cp magick isolated-test/
cd isolated-test

env -i PATH=/usr/bin:/bin ./magick -version
```

The test environment must not accidentally expose build-time libraries.

Windows:

Extract the portable package into a clean directory without dependency DLL directories in PATH. Run `magick.exe` and verify that any packaged companion executables also run without missing DLLs or external configuration. Confirm that `magick.exe <subcommand>` works as an equivalent invocation.

The test must be performed on a compatible Windows machine or runner.

If the Linux executable requires an external configuration or runtime library, fail the single-file acceptance test. If the Windows package requires an external configuration or runtime library not included in the package, document it and fail the portable-package acceptance test.

---

# 21. Security and Policy

Follow the official ImageMagick security model rather than imposing a stricter custom policy for build releases. Upstream ImageMagick is intentionally open by default ("everything allowed unless denied") so that it works in containers, batch pipelines, and controlled build environments. The project must document the actual default policy and how users can tighten it for their deployment.

Expected behavior:

- Use the selected upstream ImageMagick default policy. Linux single-file builds may use upstream `--enable-zero-configuration` with its built-in open policy; Windows portable packages may include upstream XML resources such as `policy.xml` when matching the official portable layout.
- Keep the policy aligned with upstream unless a build-specific change is necessary, and document any deviation.
- Do not enable arbitrary external delegate executables or shell commands beyond what the statically integrated build requires. External delegates such as Ghostscript, FFmpeg, `rsvg-convert`, or `dcraw` remain disabled or absent when they are not statically integrated.
- Respect upstream policy precedence when an external configuration is supported. Do not design a mechanism that lets a less-trusted policy loosen a system policy.
- Security hardening for untrusted input is a deployment responsibility. Documentation should state that the default open policy is intended for trusted/controlled environments and that untrusted input requires an appropriate restrictive policy or sandbox.

An embedded restrictive policy, a security review gate, or support for an external override is not required for a release when the chosen build mode follows the official upstream behavior and the resulting default is clearly documented.

---

# 22. License Inventory and Notices (Best Effort)

This repository is a build and distribution toolchain. License handling should be useful and transparent, but it must not become an overly strict gate that blocks building or publishing a release.

Best-effort expectations:

- Maintain `manifests/licenses.yml` with dependency names, versions, license identifiers, and source URLs for traceability.
- Include upstream `LICENSE`, `NOTICE`, and similar files in Windows portable packages when they are available and practical. For Linux single-file releases, record notices in repository metadata and release assets where possible.
- Generate an SPDX SBOM with best-effort package information. Missing optional fields or an empty package list do not block a release.
- Document that bundled dependencies such as x265, libde265, libheif, and LibRaw have their own upstream license terms and may impose obligations on distributors. Do not claim that all dependencies are permissive.
- A formal legal review, source-offer workflow, or complete copyright audit is not required for the initial release. Revisit notices and licensing on a best-effort basis when dependencies change.

If a licensing concern is discovered after release, document it and address it in a follow-up build rather than withholding an otherwise working release indefinitely.

---

# 23. Build Reproducibility and Caching

## 23.1 Dependency Cache Keys

Cache keys must include:

text

```
Operating system
Architecture
libc
Compiler version
Linker version
ImageMagick version
Dependency manifest hash
Patch hash
Build options
Quantum configuration
HDRI configuration
```

Do not share incompatible caches between:

- x86_64 and ARM64.
- Different libc environments.
- Windows and Linux.
- Different compiler ABIs.
- Different codec configurations.

## 23.2 Reproducible Builds

Use:

- Pinned source revisions.
- Verified checksums.
- Fixed compiler versions.
- Fixed build options.
- Stable source archives.
- Deterministic build timestamps where supported.
- Consistent build environments.

Record all build inputs.

A unique release tag does not imply bit-for-bit reproducibility.

The project must separately measure reproducibility by building identical inputs twice and comparing output hashes.

Do not claim reproducible builds until this test passes.

## 23.3 Cache Safety

Caches are optimization only.

A missing or corrupted cache must not prevent a clean build.

Never trust an unverified dependency cache as a substitute for source integrity checks.

---

# 24. Release Pipeline

A release may only be published when all required jobs pass.

Required release gates:

- All 12 targets built.
- All 12 target artifacts pass static-link verification, including every executable shipped in each Windows package.
- All 12 target artifacts pass no-debug verification, including every executable shipped in each Windows package.
- All six Linux executables pass single-file verification and all six Windows packages pass extracted portable-package verification.
- Required format tests pass.
- ICC tests pass.
- At least one representative genuine RAW fixture decodes through the statically linked LibRaw path; untested camera/model coverage is recorded as best-effort.
- Linux and Windows use the same ImageMagick-configured dependency source commits and libheif version; x265 remains independently pinned.
- SHA256 files generated.
- SBOM generated.
- BUILDINFO generated.
- FORMATS.json generated.
- Manifest validated.

License inventory and notices are recorded on a best-effort basis. They are informational metadata and do not block release publication.

Development builds should use GitHub prereleases.

Stable releases should be published as non-prerelease GitHub Releases.

Both must use the same platform/Quantum filename stems and record the Windows archive format in the manifest.

Both must receive unique tags.

Do not use the upstream ImageMagick tag directly as the release tag.

---

# 25. Failure Handling

CI must fail explicitly when:

- An upstream source cannot be downloaded.
- A checksum does not match.
- A patch does not apply.
- A dependency does not build.
- A required static library is missing.
- An unexpected shared dependency is found.
- An expected coder is missing.
- A mandatory codec cannot encode.
- A mandatory codec cannot decode.
- An ICC transformation fails.
- A required representative RAW fixture cannot be decoded.
- Debug information remains.
- A runtime module is required.
- An external codec executable is required.
- An artifact fails its clean-directory test.
- A required platform fails.

Do not convert failures into warnings merely to produce a release.

Optional formats may fail without blocking a release only when their optional status is explicitly documented in the manifest.

---

# 26. Documentation Requirements

Generate the following documentation:

## README.md

Include:

- Project purpose.
- Supported platforms.
- Download instructions.
- Asset naming.
- Usage examples.
- Format support summary.
- Quantum variants.
- Static-linking explanation.
- ICC support.
- RAW support.
- Known limitations.
- License information.

## BUILDING.md

Include:

- Local build requirements.
- Linux build instructions.
- Windows build instructions.
- Dependency setup.
- Build commands.
- Testing commands.
- Troubleshooting.

## DEPENDENCIES.md

Include:

- Dependency list.
- Versions.
- Source repositories.
- Build options.
- Licenses.
- Integration notes.

## FORMATS.md

Include:

- Supported formats.
- Read/write capability.
- Codec dependencies.
- Platform-specific differences.
- Known limitations.

## RAW.md

Include:

- RAW implementation strategy.
- Supported camera formats.
- Decoder integration.
- Test sample provenance.
- Limitations.

## ICC.md

Include:

- Little CMS integration.
- Embedded profiles.
- External profile usage.
- Profile conversion examples.
- Built-in profile policy.

## RELEASES.md

Include:

- Release tag format.
- Fixed asset names.
- Development release behavior.
- Stable release behavior.
- Manifest schema.
- SHA256 verification.

## SECURITY.md

Include:

- Vulnerability reporting.
- Security update process.
- ImageMagick policy.
- Dependency updates.
- Release verification.

---

# 27. Acceptance Criteria

The project is considered complete only when all required criteria are met.

## 27.1 Build

- [ ] Linux x86_64 musl builds.
- [ ] Linux ARM64 musl builds.
- [ ] Windows x86_64 builds.
- [ ] Windows ARM64 builds.
- [ ] Q8 builds.
- [ ] Q16 builds.
- [ ] Q16-HDRI builds.
- [ ] All 12 target artifacts are generated: six Linux executables and six Windows portable packages.

## 27.2 Static Linking

- [ ] ImageMagick libraries are statically linked.
- [ ] Required third-party libraries are statically linked.
- [ ] No unexpected shared library dependencies.
- [ ] No external coder modules.
- [ ] No external codec plugins.
- [ ] No external delegate executables.
- [ ] Linux musl executable is fully static.
- [ ] Windows executable has no third-party DLL dependencies.

## 27.3 Binary Quality

- [ ] No debug information.
- [ ] No PDB files in release assets.
- [ ] Release optimization enabled.
- [ ] Architecture compatibility tested.
- [ ] Linux single-file operation and Windows extracted-package operation tested.
- [ ] Clean-directory operation tested.

## 27.4 Image Formats

- [ ] JPEG, PNG, GIF, TIFF, WebP, AVIF, HEIC, HEIF, JPEG XL, and JPEG 2000 read/write tests pass using ImageMagick-generated source images, with actual per-target results recorded in `FORMATS.json`.
- [ ] Ordinary format tests generate their source images with ImageMagick itself (solid, gradient, checkerboard, alpha, 16-bit, multi-frame) instead of relying on external synthetic fixtures.
- [ ] Representative common/legacy bitmap formats such as BMP are tested with generated images; exhaustive legacy coverage is best-effort.
- [ ] Animation, alpha, and high-bit-depth tests use ImageMagick-generated multi-frame, transparent, and depth-specific inputs on supported formats.
- [ ] Unsupported or optional formats are recorded accurately in `FORMATS.json`; a missing optional format does not block a release.

## 27.5 RAW

- [ ] LibRaw integration evaluated.
- [ ] Actual RAW decoder integration established.
- [ ] Representative genuine RAW fixture(s) tested (for example DNG and one camera-vendor RAW when available).
- [ ] Broader manufacturer and camera-model coverage tracked as best-effort follow-up, not a release blocker.
- [ ] No external RAW executable required.
- [ ] RAW capability report generated.

## 27.6 Color Management

- [ ] Little CMS statically integrated.
- [ ] Embedded ICC profiles readable.
- [ ] ICC profile preservation tested.
- [ ] RGB conversion tested.
- [ ] CMYK conversion tested.
- [ ] 16-bit conversion tested.
- [ ] HDRI conversion tested where supported.
- [ ] Profile resource strategy documented.

## 27.7 Release

- [ ] Unique tag generated for every build.
- [ ] Tag includes ImageMagick version.
- [ ] Tag includes libheif version.
- [ ] Tag includes Actions run number.
- [ ] Tag includes Actions run attempt.
- [ ] Tag includes Actions run ID.
- [ ] Tag includes UTC timestamp.
- [ ] Asset filename stems fixed; the Windows archive extension is stable within a release and recorded in the manifest.
- [ ] Asset filenames include static.
- [ ] 12 target assets published: six Linux executables and six Windows portable packages.
- [ ] manifest.json published.
- [ ] SHA256SUMS published.
- [ ] BUILDINFO.json published.
- [ ] SBOM.spdx.json published with best-effort package information.
- [ ] FORMATS.json published.

---

# 28. Implementation Plan for AI Coding Agents

The AI agent must implement the repository incrementally.

Do not attempt to create all 12 fully working binaries in a single unverified implementation step.

Use the following phases.

## Phase 1: Repository Foundation

Create:

- Directory structure.
- README.md.
- PROJECT_SPEC.md.
- Dependency manifests.
- Platform manifests.
- Format manifests.
- Release manifest schema.
- GitHub Actions skeleton.

Deliverable:

A structurally complete repository with validated manifests.

## Phase 2: Linux x86_64 musl Q16

Implement the first working target.

Build:

- Static dependencies.
- Static ImageMagick.
- Built-in coders.
- No debug information.

Validate:

- Single-file execution.
- Static ELF.
- JPEG.
- PNG.
- TIFF.
- WebP.

Deliverable:

A working Linux x86_64 musl Q16 executable.

## Phase 3: Modern Codec Integration

Add:

- libheif.
- libde265.
- x265.
- AOM.
- libjxl.
- WebP.

Validate AVIF, HEIC, JXL, and WebP read/write.

Deliverable:

A tested modern codec build.

## Phase 4: ICC Integration

Add Little CMS.

Implement:

- Embedded ICC reading.
- RGB profile conversion.
- CMYK conversion.
- 16-bit tests.
- Profile metadata verification.

Deliverable:

A tested color-managed binary.

## Phase 5: RAW Integration

Investigate and implement actual RAW decoding.

Build the necessary static dependencies.

Verify at least one genuine RAW fixture through the statically linked LibRaw path.

Deliverable:

A documented RAW support summary distinguishing tested samples from best-effort camera coverage.

Complete this phase when LibRaw is statically linked and representative genuine RAW file(s) decode successfully. Broader manufacturer coverage is a post-release best-effort activity.

## Phase 6: Linux ARM64 musl

Port the complete dependency graph.

Use native ARM64 runners where practical.

Verify architecture and portability.

Deliverable:

Linux ARM64 musl binaries.

## Phase 7: Windows x86_64

Use the ImageMagick-maintained Windows dependency build infrastructure as a reference.

Implement static dependency compilation.

Integrate HEIF modifications where applicable.

Verify:

- Static CRT.
- Static codec dependencies.
- No PDB.
- No third-party DLL dependencies.

Deliverable:

Windows x86_64 portable packages.

## Phase 8: Windows ARM64

Validate every dependency for ARM64.

Do not assume x86_64 support implies ARM64 support.

Fix or explicitly document incompatible optional dependencies.

Deliverable:

Windows ARM64 portable packages.

## Phase 9: Quantum Matrix

Complete:

- Q8.
- Q16.
- Q16-HDRI.

Run all required tests independently.

Deliverable:

All 12 verified targets.

## Phase 10: Automated Releases

Implement:

- Unique release tags.
- Fixed asset names.
- Prerelease publishing.
- Stable release publishing.
- SHA256.
- SBOM.
- BUILDINFO.
- FORMATS.json.
- manifest.json.

Test multiple builds using exactly the same upstream ImageMagick and libheif versions.

Deliverable:

A complete automated release system.

---

# 29. Instructions to the AI Coding Agent

The following instructions are mandatory.

1. Read this entire specification before modifying the repository.
2. Inspect the current official ImageMagick source and documentation.
3. Inspect ImageMagick/heif.
4. Inspect ImageMagick/Dependencies.
5. Identify all relevant official build scripts and patches.
6. Do not invent dependency versions, commits, checksums, or configuration options.
7. Verify every upstream repository and build option.
8. Pin all dependencies.
9. Do not use unverified prebuilt binaries.
10. Do not silently introduce dynamic dependencies.
11. Do not silently introduce external runtime executables.
12. Do not claim format support without actual read/write tests.
13. Do not claim RAW support without decoding real RAW files; label untested camera coverage as best-effort.
14. Do not claim ICC support merely because Little CMS compiled.
15. Do not claim Linux single-file portability or Windows portable-package operation without isolated execution tests.
16. Do not publish a release if a required build target failed.
17. Do not skip an explicitly requested build because the upstream version has not changed; only the scheduled upstream detector may exit without building when no newer 7.x release exists.
18. Keep release asset filename stems fixed and the Windows archive format stable within a release.
19. Include `static` in every Linux executable filename and Windows package filename stem.
20. Preserve all release provenance.
21. Keep build scripts idempotent.
22. Prefer small, isolated patches over maintaining a fork.
23. Keep platform-specific build implementations in their natural toolchains where upstream build systems differ, and share cross-platform verification, manifest, checksum, archive, and report logic in Python 3.12+.
24. Follow upstream ImageMagick security defaults, document any deviation, and avoid adding unnecessary external delegate execution.
25. Do not claim that all image formats are supported when only a subset is tested.
26. Keep all build logs and test reports available as CI artifacts.
27. Update documentation whenever actual platform or format support changes.
28. If an upstream dependency cannot be statically integrated, explain the limitation and propose alternatives instead of hiding it.
29. Prefer ImageMagick-generated test images (`xc:`, `gradient:`, `pattern:`, `-draw`, `-depth`, `-define`) for format, animation, alpha, high-bit-depth, and ICC round trips; use external fixtures only for genuine camera RAW data, real-world regressions, or cases ImageMagick cannot synthesize.

## Required AI Progress Reporting

After each implementation phase, report:

text

```
Phase:
Completed:
Files created:
Files modified:
Dependencies added:
Build targets:
Tests executed:
Tests passed:
Tests failed:
Known limitations:
Next steps:
```

Do not report a phase as complete if its acceptance criteria have not been met.

---

# 30. Final Project Definition

The final repository must provide a dependable automated ImageMagick static distribution.

Its core promise is:

**One executable per Linux target and one portable package per Windows target, no debug information, no third-party runtime installation, broad image format support, RAW decoding, ICC color management, and fully traceable automated releases.**

Required release matrix:

text

```
Linux x86_64 musl:
  Q8
  Q16
  Q16-HDRI

Linux ARM64 musl:
  Q8
  Q16
  Q16-HDRI

Windows x86_64:
  Q8
  Q16
  Q16-HDRI

Windows ARM64:
  Q8
  Q16
  Q16-HDRI
```

Every release must contain 12 target assets with fixed filename stems: six Linux executables and six Windows portable packages.

Every release tag must identify:

text

```
ImageMagick version
libheif version
GitHub Actions run number
GitHub Actions run attempt
GitHub Actions run ID
UTC timestamp
```

The same upstream source versions must be buildable and releasable repeatedly.

The project must prioritize verified functionality, static linking, portability, and long-term maintainability over merely producing a successful compiler exit code.

**A build is successful only when the resulting executable or portable package has passed the complete verification process.**
