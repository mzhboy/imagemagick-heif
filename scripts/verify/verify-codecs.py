#!/usr/bin/env python3
"""Report codec names exposed by ImageMagick without treating names as proof of support."""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.files import write_json
from verify.imagemagick import identify, parse_format_listing, run


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_FIXTURE = ROOT / "sample/sample-boat-800x600.png"
CODEC_NAMES = ("AVIF", "HEIC", "HEIF", "JXL", "WEBP")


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
    listing_result = run(args.binary, "-list", "format")
    if not listing_result.ok:
        raise SystemExit(listing_result.detail or "magick -list format failed")
    capabilities = parse_format_listing(listing_result.stdout)
    names = {name: name in capabilities for name in CODEC_NAMES}
    advertised = {
        name: {
            "read": capabilities[name].read if name in capabilities else False,
            "write": capabilities[name].write if name in capabilities else False,
        }
        for name in CODEC_NAMES
    }

    if not args.fixture.is_file():
        raise SystemExit(f"Fixture not found: {args.fixture}")
    input_identification = identify(args.binary, args.fixture)
    if not input_identification.ok or not input_identification.dimensions:
        raise SystemExit(f"Could not identify fixture: {args.fixture}")
    expected_dimensions = input_identification.dimensions

    actual = {}
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        for name in names:
            extension = name.lower()
            output = root / f"output.{extension}"
            written = run(args.binary, str(args.fixture), str(output))
            identified = None
            if written.ok and output.is_file():
                identified = identify(args.binary, output)
            actual_format = identified.format if identified is not None else ""
            actual_dimensions = identified.dimensions if identified is not None else ""
            accepted_formats = {"HEIC", "HEIF"} if name in {"HEIC", "HEIF"} else {name}
            passed = bool(
                identified is not None
                and identified.ok
                and actual_format in accepted_formats
                and actual_dimensions == expected_dimensions
            )
            actual[name] = {
                "write": passed,
                "read": passed,
                "identified_format": actual_format or None,
                "dimensions": actual_dimensions or None,
                "write_detail": written.detail,
                "read_detail": "" if identified is None else identified.detail,
            }

    report = {
        "binary": str(args.binary),
        "advertised_formats": names,
        "advertised_capabilities": advertised,
        "actual_capabilities": actual,
    }
    if args.output:
        write_json(args.output, report)
    print(json.dumps(report, indent=2, sort_keys=True))
    failed = [
        name
        for name in args.require
        if not actual[name]["write"] or not actual[name]["read"]
    ]
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
