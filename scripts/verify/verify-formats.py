#!/usr/bin/env python3
"""Exercise image write/read paths and dimensions against a built magick executable."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_FIXTURE = ROOT / "sample/sample-boat-800x600.png"

FORMAT_SPECS = {
    "png": {
        "name": "PNG",
        "extensions": ("png",),
        "identified_formats": {"PNG"},
    },
    "jpeg": {
        "name": "JPEG",
        "extensions": ("jpg",),
        "identified_formats": {"JPEG"},
    },
    "tiff": {
        "name": "TIFF",
        "extensions": ("tif",),
        "identified_formats": {"TIFF", "TIFF64"},
    },
    "webp": {
        "name": "WebP",
        "extensions": ("webp",),
        "identified_formats": {"WEBP"},
    },
    "avif": {
        "name": "AVIF",
        "extensions": ("avif",),
        "identified_formats": {"AVIF"},
    },
    "heic": {
        "name": "HEIC",
        "extensions": ("heic",),
        "identified_formats": {"HEIC", "HEIF"},
    },
    "heif": {
        "name": "HEIF",
        "extensions": ("heif",),
        "identified_formats": {"HEIC", "HEIF"},
    },
    "jxl": {
        "name": "JXL",
        "extensions": ("jxl",),
        "identified_formats": {"JXL"},
    },
    "jp2": {
        "name": "JP2",
        "extensions": ("jp2",),
        "identified_formats": {"JP2"},
    },
    "j2k": {
        "name": "J2K",
        "extensions": ("j2k",),
        "identified_formats": {"J2K"},
    },
    "gif": {
        "name": "GIF",
        "extensions": ("gif",),
        "identified_formats": {"GIF", "GIF87"},
    },
}


def run(binary: Path, *args: str) -> tuple[bool, str]:
    env = os.environ.copy()
    for variable in (
        "MAGICK_HOME",
        "MAGICK_CONFIGURE_PATH",
        "MAGICK_CODER_MODULE_PATH",
        "MAGICK_FILTER_MODULE_PATH",
    ):
        env.pop(variable, None)
    result = subprocess.run([str(binary), *args], text=True, capture_output=True, env=env)
    return result.returncode == 0, (result.stdout + result.stderr).strip()


def parse_format_listing(listing: str) -> dict[str, dict[str, bool]]:
    advertised: dict[str, dict[str, bool]] = {}
    for line in listing.splitlines():
        fields = line.strip().split()
        if not fields:
            continue
        name = fields[0].rstrip("*").upper()
        flags = fields[1] if len(fields) > 1 else ""
        if re.fullmatch(r"[r-][w-][+-]", flags):
            advertised[name] = {"read": flags[0] == "r", "write": flags[1] == "w"}
    return advertised


def identify(binary: Path, path: Path) -> tuple[bool, str, str]:
    ok, detail = run(binary, "identify", "-format", "%m %wx%h", str(path))
    if not ok:
        return False, detail, ""
    lines = [line.strip() for line in detail.splitlines() if line.strip()]
    match = re.match(r"^(\S+)\s+(\d+x\d+)$", lines[-1] if lines else "")
    if not match:
        return False, detail, ""
    return True, detail, f"{match.group(1).upper()} {match.group(2)}"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--fixture", type=Path, default=DEFAULT_FIXTURE)
    parser.add_argument(
        "--format",
        action="append",
        choices=sorted(FORMAT_SPECS),
        dest="formats",
        help="Format key to test. Defaults to all implemented formats.",
    )
    parser.add_argument(
        "--require",
        action="append",
        choices=sorted(FORMAT_SPECS),
        dest="required_formats",
        help="Format key that must pass. Defaults to all tested formats.",
    )
    args = parser.parse_args()
    if not args.binary.is_file():
        raise SystemExit(f"Binary not found: {args.binary}")
    if not args.fixture.is_file():
        raise SystemExit(f"Fixture not found: {args.fixture}")

    selected = args.formats or list(FORMAT_SPECS)
    required = args.required_formats or selected
    missing_required = [key for key in required if key not in selected]
    if missing_required:
        raise SystemExit(
            "Required formats were not selected for testing: " + ", ".join(sorted(missing_required))
        )
    fixture_bytes = args.fixture.read_bytes()

    listing_ok, listing = run(args.binary, "-list", "format")
    if not listing_ok:
        raise SystemExit(listing or "magick -list format failed")
    advertised = parse_format_listing(listing)

    fixture_ok, fixture_detail, fixture_identity = identify(args.binary, args.fixture)
    if not fixture_ok:
        raise SystemExit(f"Could not identify fixture {args.fixture}: {fixture_detail}")
    fixture_format, fixture_dimensions = fixture_identity.split(maxsplit=1)

    report: dict[str, object] = {
        "schema_version": 1,
        "binary": str(args.binary),
        "fixture": {
            "path": str(args.fixture),
            "identified_format": fixture_format,
            "dimensions": fixture_dimensions,
            "sha256": hashlib.sha256(fixture_bytes).hexdigest(),
        },
        "tests": {},
    }

    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        for key in selected:
            spec = FORMAT_SPECS[key]
            extension = spec["extensions"][0]
            output = work / f"output.{extension}"
            decoded = work / f"decoded-{key}.png"

            write_ok, write_detail = run(args.binary, str(args.fixture), str(output))
            output_size = output.stat().st_size if output.is_file() else 0
            actual_write = write_ok and output_size > 0
            identified_ok = False
            identified_detail = ""
            actual_format = ""
            dimensions = ""
            if actual_write:
                identified_ok, identified_detail, identity = identify(args.binary, output)
                if identified_ok:
                    actual_format, dimensions = identity.split(maxsplit=1)
            actual_format_ok = identified_ok and actual_format.upper() in spec["identified_formats"]

            read_ok = False
            read_detail = ""
            decoded_ok = False
            decoded_identity = ""
            if actual_write:
                read_ok, read_detail = run(args.binary, str(output), str(decoded))
                if read_ok and decoded.is_file() and decoded.stat().st_size > 0:
                    decoded_ok, _, decoded_identity = identify(args.binary, decoded)

            advertised_entry = advertised.get(spec["name"].upper(), {"read": False, "write": False})
            passed = (
                advertised_entry.get("read", False)
                and advertised_entry.get("write", False)
                and actual_write
                and actual_format_ok
                and dimensions == fixture_dimensions
                and read_ok
                and decoded_ok
                and decoded_identity.endswith(fixture_dimensions)
            )
            report["tests"][spec["name"]] = {
                "advertised": advertised_entry,
                "write": actual_write,
                "read": read_ok and decoded_ok,
                "identified_format": actual_format or None,
                "dimensions": dimensions or None,
                "output_bytes": output_size,
                "passed": passed,
                "write_detail": write_detail,
                "identify_detail": identified_detail,
                "read_detail": read_detail,
                "decoded_identity": decoded_identity or None,
            }

    required_names = [FORMAT_SPECS[key]["name"] for key in required]
    failed = [
        spec["name"]
        for spec in (FORMAT_SPECS[key] for key in selected)
        if not report["tests"][spec["name"]]["passed"]
    ]
    report["required"] = required_names
    report["failed"] = failed
    report["all_required_passed"] = not any(name in failed for name in required_names)

    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if report["all_required_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
