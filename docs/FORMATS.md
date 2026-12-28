# Format capability reporting

`manifests/formats.yml` records priorities and expected capabilities. The expected value is a target, not a test result.

`scripts/verify/verify-formats.py` performs read and write tests against a built executable. A format is reported as working only when both operations complete against an actual output file.
