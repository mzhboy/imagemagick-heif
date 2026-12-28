# RAW support

LibRaw 0.22.3 is statically linked through the thread-safe `libraw_r` library with JPEG, zlib, and lcms2 support. ImageMagick's native `DNG`/RAW coder uses LibRaw, and both the Linux and Windows builds report the `raw` delegate.

## Decoder integration

- Linux builds compile LibRaw from the pinned official release tarball with the static dependencies in `manifests/dependencies.yml`.
- Windows builds use ImageMagick's maintained Windows dependency build, which provides LibRaw as a static dependency, and report the same `raw` delegate in `magick -version`.
- No external `dcraw` or other RAW executable is required at runtime.

## Verification

RAW support is reported only after genuine camera RAW fixtures are identified and decoded through the statically linked LibRaw path. PNG files renamed with a RAW extension do not count as fixtures. The repository includes two CC0 1.0 files from raw.pixls.us:

- `tests/fixtures/raw/canon-eos-5d-mark-iii.dng`
- `tests/fixtures/raw/panasonic-dmc-lx7.rw2`

`scripts/verify/verify-raw.py` requires the fixture directory, identifies each source, decodes it to PNG, and verifies that the output is non-empty and has the same dimensions as the source. The build records the result in `RAW.json`. The release gate requires at least one representative genuine fixture to decode; both bundled fixtures are exercised by the current Linux and Windows pipelines.

This verifies read-only decoding for the bundled representative samples. It does not claim RAW writing, every camera model, or every RAW extension listed by ImageMagick. LibRaw supports many additional cameras and formats; broader manufacturer coverage and advanced processing features are best-effort follow-up work and do not block a release when the representative sample decodes successfully.
