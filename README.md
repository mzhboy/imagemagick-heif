# ImageMagick Static

Build automation for portable ImageMagick executables with statically linked third-party dependencies.

The repository follows [PROJECT_SPEC.md](PROJECT_SPEC.md). The Linux musl and Windows x86_64/ARM64 build matrices are implemented, while release publication and remaining non-codec integrations such as SVG, fonts, and document delegates remain subsequent phases.

## Local commands

Validate the repository manifests and shell scripts with:

```bash
./scripts/validate.sh
```

Build a Linux musl static target inside the matching Alpine build image:

```bash
docker build -t imagemagick-linux-x86_64 -f docker/linux-musl-x86_64/Dockerfile .
docker run --rm -v "$PWD:$PWD" -w "$PWD" imagemagick-linux-x86_64 \
  ./scripts/imagemagick/build-linux-static.sh \
  --target-arch x86_64 \
  --quantum Q16 \
  --build-root "$PWD/tmp/build-linux-x86_64-Q16"
```

The script downloads and verifies the pinned archives in `manifests/dependencies.yml`, builds every third-party library statically, configures ImageMagick with `--enable-zero-configuration`, strips the executable, hides the dependency prefix, and runs static-link, debug-info, single-file, image-format, ICC, and RAW checks. See [docs/BUILDING.md](docs/BUILDING.md) for details.

## Current scope

- Linux musl x86_64 and ARM64 static Q8, Q16, and Q16-HDRI builds are implemented in `scripts/imagemagick/build-linux-static.sh` and exercised by the `Build Linux musl` CI matrix on native x86_64 and ARM64 runners.
- Windows x86_64 and ARM64 static Q8, Q16, and Q16-HDRI builds are implemented and exercised by the Windows CI matrix with isolated codec read/write checks.
- Linux targets statically link zlib, zstd, libjpeg-turbo, libpng, libtiff, libwebp, lcms2, Brotli, Highway, libde265, x265, libaom, libjxl, libheif, LibRaw, and OpenJPEG. The resulting executable requires no external ImageMagick modules or configuration files.
- Verified formats in the current Linux build are PNG, JPEG, TIFF, WebP, AVIF, HEIC, HEIF, GIF, JPEG XL, JP2, and J2K; genuine CC0 Canon DNG and Panasonic RW2 fixtures exercise read-only RAW decoding. RGB/CMYK ICC transformations are verified with Little CMS.
- Build reports include dependency provenance, `BUILDINFO.json`, `FORMATS.json`, `ICC.json`, `RAW.json`, debug-info results, and SHA-256 checksums.
- SVG, font/FreeType, PDF/PostScript, and other external-resource or document formats remain outside the single-file claim.

No release artifact is advertised as complete until it has passed the verification scripts against the actual binary.

## License

The automation in this repository is released under the MIT License. ImageMagick and every bundled dependency retain their own licenses. See `manifests/licenses.yml` for the dependency license inventory.
