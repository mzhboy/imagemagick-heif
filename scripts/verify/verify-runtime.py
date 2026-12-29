#!/usr/bin/env python3
"""Run shared ImageMagick runtime checks for Linux and Windows artifacts."""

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
from verify.imagemagick import (
    parse_format_listing,
    parse_version_output,
    run,
)

DEFAULT_DELEGATES = ("heic", "jxl", "lcms", "raw", "jp2")
DEFAULT_FORMATS = (
    "PNG",
    "JPEG",
    "TIFF",
    "WEBP",
    "AVIF",
    "HEIC",
    "HEIF",
    "GIF",
    "JXL",
    "JP2",
    "J2K",
    "BMP",
)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--quantum", choices=["Q8", "Q16", "Q16-HDRI"])
    parser.add_argument(
        "--require-delegate",
        action="append",
        dest="required_delegates",
        help="Delegate name that must be reported by magick -version.",
    )
    parser.add_argument(
        "--require-format-rw",
        action="append",
        dest="required_formats",
        help="Format name that must be advertised with both read and write support.",
    )
    parser.add_argument("--require-zero-configuration", action="store_true")
    parser.add_argument("--work-directory", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--version-output", type=Path)
    parser.add_argument("--format-list-output", type=Path)
    parser.add_argument("--timeout", type=int, default=180)
    args = parser.parse_args()

    if not args.binary.is_file():
        raise SystemExit(f"Binary not found: {args.binary}")

    required_delegates = tuple(args.required_delegates or DEFAULT_DELEGATES)
    required_formats = tuple(args.required_formats or DEFAULT_FORMATS)
    failures: list[str] = []

    version_run = run(args.binary, "-version", timeout=args.timeout)
    version_text = version_run.stdout if version_run.ok else version_run.detail
    if args.version_output:
        args.version_output.parent.mkdir(parents=True, exist_ok=True)
        args.version_output.write_text(version_text, encoding="utf-8")
    if not version_run.ok:
        failures.append(version_run.detail or "magick -version failed")
    version_info = parse_version_output(version_text)

    quantum_passed = args.quantum is None or version_info.quantum == args.quantum
    if not quantum_passed:
        failures.append(
            f"expected quantum {args.quantum}, reported {version_info.quantum or 'unknown'}"
        )

    if args.require_zero_configuration and not version_info.zero_configuration:
        failures.append("zero-configuration mode is not reported")

    delegate_results = {
        name: name.lower() in version_info.delegates for name in required_delegates
    }
    for name, present in delegate_results.items():
        if not present:
            failures.append(f"required delegate is not reported: {name}")

    format_run = run(args.binary, "-list", "format", timeout=args.timeout)
    format_text = format_run.stdout if format_run.ok else format_run.detail
    if args.format_list_output:
        args.format_list_output.parent.mkdir(parents=True, exist_ok=True)
        args.format_list_output.write_text(format_text, encoding="utf-8")
    if not format_run.ok:
        failures.append(format_run.detail or "magick -list format failed")
    capabilities = parse_format_listing(format_text)

    format_results: dict[str, bool] = {}
    for name in required_formats:
        capability = capabilities.get(name.upper())
        passed = bool(capability and capability.read and capability.write)
        format_results[name.upper()] = passed
        if not passed:
            failures.append(f"format is not advertised with read/write support: {name}")

    subcommand_identify = False
    subcommand_detail = ""
    if args.work_directory:
        args.work_directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.work_directory) as directory:
        working_directory = Path(directory)
        generated = working_directory / "generated.png"
        generate_run = run(
            args.binary,
            "-size",
            "16x16",
            "xc:#ff0000",
            "-depth",
            "8",
            str(generated),
            timeout=args.timeout,
        )
        if not generate_run.ok or not generated.is_file() or generated.stat().st_size == 0:
            subcommand_detail = generate_run.detail or "could not generate runtime test image"
            failures.append(f"runtime image generation failed: {subcommand_detail}")
        else:
            identify_run = run(
                args.binary,
                "identify",
                "-format",
                "%m %wx%h\n",
                str(generated),
                timeout=args.timeout,
            )
            identify_line = next(
                (line.strip() for line in identify_run.stdout.splitlines() if line.strip()),
                "",
            )
            subcommand_identify = identify_run.ok and identify_line.upper() == "PNG 16X16"
            subcommand_detail = identify_run.detail
            if not subcommand_identify:
                failures.append(
                    f"magick identify subcommand failed: {subcommand_detail or identify_line}"
                )

    report = {
        "schema_version": 1,
        "binary": str(args.binary),
        "version": version_info.version_line,
        "version_ok": version_run.ok,
        "quantum": version_info.quantum,
        "quantum_expected": args.quantum,
        "quantum_passed": quantum_passed,
        "zero_configuration": version_info.zero_configuration,
        "zero_configuration_required": args.require_zero_configuration,
        "delegates": sorted(version_info.delegates),
        "required_delegates": delegate_results,
        "format_listing_ok": format_run.ok,
        "required_formats": format_results,
        "subcommand_identify": subcommand_identify,
        "subcommand_detail": subcommand_detail,
        "failures": failures,
        "passed": not failures,
    }
    if args.output:
        write_json(args.output, report)
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())
