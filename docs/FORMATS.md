# Format capability reporting

`manifests/formats.yml` records priorities and expected capabilities. The expected value is a target, not a test result.

`scripts/verify/verify-formats.py` performs write, identify, and read-back tests against a built executable for PNG, JPEG, TIFF, WebP, AVIF, HEIC, HEIF, GIF, JXL, JP2, and J2K. A format is reported as working only when both operations complete against an actual output file, the identified format matches, and the dimensions match the source fixture.

`scripts/verify/verify-raw.py` separately identifies and decodes genuine camera RAW fixtures into PNG and checks the output dimensions. The current CC0 fixtures cover one Canon DNG and one Panasonic RW2 and establish read-only RAW decoding only; they do not establish write support or every camera model.
