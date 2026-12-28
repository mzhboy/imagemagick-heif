#!/usr/bin/env python3
"""Run identify against genuine RAW fixtures when they are present."""

from __future__ import annotations

import argparse
import subprocess
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("fixtures", type=Path)
    args = parser.parse_args()
    suffixes = {".cr2", ".cr3", ".crw", ".nef", ".nrw", ".arw", ".dng", ".raf", ".orf", ".rw2", ".pef", ".srw", ".3fr", ".fff", ".iiq", ".dcr", ".kdc"}
    fixtures = sorted(path for path in args.fixtures.rglob("*") if path.suffix.lower() in suffixes)
    if not fixtures:
        print("No genuine RAW fixtures found")
        return 0
    failed = 0
    for fixture in fixtures:
        result = subprocess.run([str(args.binary), "identify", str(fixture)], text=True, capture_output=True)
        print(f"{fixture}: {'passed' if result.returncode == 0 else 'failed'}")
        failed += result.returncode != 0
    return int(failed > 0)


if __name__ == "__main__":
    raise SystemExit(main())
