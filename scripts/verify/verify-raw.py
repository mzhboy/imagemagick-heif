#!/usr/bin/env python3
"""Identify and fully decode genuine camera RAW fixtures with a built magick binary."""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.files import sha256_file, write_json
from verify.imagemagick import identify, run


RAW_SUFFIXES = {
    ".3fr",
    ".arw",
    ".cr2",
    ".cr3",
    ".crw",
    ".dcr",
    ".dng",
    ".fff",
    ".iiq",
    ".kdc",
    ".nef",
    ".nrw",
    ".orf",
    ".pef",
    ".raf",
    ".rw2",
    ".srw",
}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("fixtures", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--require", action="store_true", help="Fail when no RAW fixtures are present")
    parser.add_argument(
        "--work-directory",
        type=Path,
        help="Parent directory for temporary decoded files; defaults to the system temp directory.",
    )
    args = parser.parse_args()

    if not args.binary.is_file():
        raise SystemExit(f"Binary not found: {args.binary}")
    if not args.fixtures.is_dir():
        raise SystemExit(f"RAW fixture directory not found: {args.fixtures}")

    fixtures = sorted(
        path
        for path in args.fixtures.rglob("*")
        if path.is_file() and path.suffix.lower() in RAW_SUFFIXES
    )
    if not fixtures and args.require:
        raise SystemExit(f"No genuine RAW fixtures found in {args.fixtures}")

    report: dict[str, object] = {
        "schema_version": 1,
        "binary": str(args.binary),
        "fixture_directory": str(args.fixtures),
        "fixture_count": len(fixtures),
        "tests": {},
    }

    failed: list[str] = []
    if args.work_directory:
        args.work_directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.work_directory) as directory:
        work = Path(directory)
        for fixture in fixtures:
            source = identify(args.binary, fixture, use_last=True)
            source_ok = source.ok
            source_detail = source.detail
            source_format = source.format
            source_dimensions = source.dimensions
            output = work / f"decoded-{fixture.stem}.png"
            decode_ok = False
            decode_detail = ""
            output_bytes = 0
            output_format = ""
            output_dimensions = ""
            output_ok = False
            if source_ok:
                decode_result = run(args.binary, str(fixture), str(output))
                decode_ok = decode_result.ok
                decode_detail = decode_result.detail
                if decode_ok and output.is_file():
                    output_bytes = output.stat().st_size
                    output_identification = identify(args.binary, output)
                    output_ok = output_identification.ok
                    output_format = output_identification.format
                    output_dimensions = output_identification.dimensions

            passed = (
                source_ok
                and bool(source_format)
                and bool(source_dimensions)
                and decode_ok
                and output_bytes > 0
                and output_ok
                and output_format == "PNG"
                and output_dimensions == source_dimensions
            )
            report["tests"][fixture.name] = {
                "source": str(fixture),
                "sha256": sha256_file(fixture),
                "identified_format": source_format or None,
                "dimensions": source_dimensions or None,
                "decode": decode_ok and output_bytes > 0,
                "decoded_format": output_format or None,
                "decoded_dimensions": output_dimensions or None,
                "decoded_png_bytes": output_bytes,
                "passed": passed,
                "identify_detail": source_detail,
                "decode_detail": decode_detail,
            }
            if not passed:
                failed.append(fixture.name)

    report["failed"] = failed
    report["all_required_passed"] = not failed
    if args.output:
        write_json(args.output, report)
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if not failed else 1


if __name__ == "__main__":
    raise SystemExit(main())
