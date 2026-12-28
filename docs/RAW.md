# RAW support

LibRaw 0.22.3 is statically linked through the thread-safe `libraw_r` library with JPEG, zlib, and lcms2 support. ImageMagick's native `DNG`/RAW coder uses LibRaw, and the Linux build reports the `raw` delegate.

RAW support is reported only after genuine camera RAW fixtures are decoded. PNG files renamed with a RAW extension do not count as fixtures. The repository includes two CC0 1.0 files from raw.pixls.us:

- `tests/fixtures/raw/canon-eos-5d-mark-iii.dng`
- `tests/fixtures/raw/panasonic-dmc-lx7.rw2`

`scripts/verify/verify-raw.py` requires the fixture directory, identifies each source, decodes it to PNG, and verifies that the output is non-empty and has the same dimensions as the source. The build records the result in `RAW.json`.

This verifies read-only decoding for the two bundled fixtures. It does not claim RAW writing, every camera model, or every RAW extension listed by ImageMagick. Additional fixtures can be added without changing the build path.
