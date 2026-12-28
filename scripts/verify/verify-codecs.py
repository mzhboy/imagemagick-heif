#!/usr/bin/env python3
"""Report codec names exposed by ImageMagick without treating names as proof of support."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_FIXTURE = ROOT / "sample/sample-boat-800x600.png"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--fixture", type=Path, default=DEFAULT_FIXTURE)
    parser.add_argument(
        "--require",
        choices=("AVIF", "HEIC", "HEIF", "JXL", "WEBP"),
        action="append",
        default=[],
        help="Fail unless this format passes both a write and read test. May be repeated.",
    )
    args = parser.parse_args()
    result = subprocess.run([str(args.binary), "-list", "format"], text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(result.stderr.strip() or "magick -list format failed")
    names = {"AVIF": False, "HEIC": False, "HEIF": False, "JXL": False, "WEBP": False}
    advertised = {name: {"read": False, "write": False} for name in names}
    for line in result.stdout.splitlines():
        fields = line.strip().split()
        format_name = fields[0].rstrip("*") if fields else ""
        for name in names:
            if re.fullmatch(name, format_name, flags=re.IGNORECASE):
                names[name] = True
                flags = fields[1] if len(fields) > 1 else ""
                advertised[name] = {"read": "r" in flags, "write": "w" in flags}

    if not args.fixture.is_file():
        raise SystemExit(f"Fixture not found: {args.fixture}")
    input_dimensions = subprocess.run(
        [str(args.binary), "identify", "-format", "%wx%h", str(args.fixture)],
        text=True,
        capture_output=True,
    )
    if input_dimensions.returncode or not input_dimensions.stdout.strip():
        raise SystemExit(f"Could not identify fixture: {args.fixture}")
    expected_dimensions = input_dimensions.stdout.strip()

    actual = {}
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        for name in names:
            extension = name.lower()
            output = root / f"output.{extension}"
            written = subprocess.run(
                [str(args.binary), str(args.fixture), str(output)],
                text=True,
                capture_output=True,
            )
            identified = None
            if written.returncode == 0 and output.is_file():
                identified = subprocess.run(
                    [str(args.binary), "identify", "-format", "%m %wx%h", str(output)],
                    text=True,
                    capture_output=True,
                )
            identified_parts = identified.stdout.strip().split() if identified is not None else []
            actual_format = identified_parts[0].upper() if identified_parts else ""
            actual_dimensions = identified_parts[1] if len(identified_parts) > 1 else ""
            accepted_formats = {"HEIC", "HEIF"} if name in {"HEIC", "HEIF"} else {name}
            actual[name] = {
                "write": identified is not None and identified.returncode == 0 and actual_format in accepted_formats and actual_dimensions == expected_dimensions,
                "read": identified is not None and identified.returncode == 0 and actual_format in accepted_formats and actual_dimensions == expected_dimensions,
                "identified_format": actual_format or None,
                "dimensions": actual_dimensions or None,
                "write_detail": (written.stdout + written.stderr).strip(),
                "read_detail": "" if identified is None else (identified.stdout + identified.stderr).strip(),
            }

    report = {
        "binary": str(args.binary),
        "advertised_formats": names,
        "advertised_capabilities": advertised,
        "actual_capabilities": actual,
    }
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, sort_keys=True))
    failed = [
        name
        for name in args.require
        if not actual[name]["write"] or not actual[name]["read"]
    ]
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
