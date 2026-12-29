#!/usr/bin/env python3
"""Exercise image write/read paths with ImageMagick-generated test images."""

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
from verify.imagemagick import (
    identify,
    identify_frames,
    identify_property,
    parse_format_listing,
    parse_quantum,
    run,
)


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
    "gif": {
        "name": "GIF",
        "extensions": ("gif",),
        "identified_formats": {"GIF", "GIF87"},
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
    "bmp": {
        "name": "BMP",
        "extensions": ("bmp",),
        "identified_formats": {"BMP", "BMP2", "BMP3"},
    },
}

ALPHA_FORMATS = ("png", "tiff", "webp", "avif", "heic", "jxl", "gif")
HIGH_BIT_DEPTH_FORMATS = ("png", "tiff", "jxl", "jp2", "j2k", "avif", "heic")
ANIMATION_FORMATS = ("gif", "webp", "avif", "heic", "jxl")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument(
        "--work-directory",
        type=Path,
        help="Parent directory for temporary test files; defaults to the system temp directory.",
    )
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
    parser.add_argument(
        "--skip-advanced",
        action="store_true",
        help="Skip alpha, high-bit-depth, and animation round-trip checks.",
    )
    args = parser.parse_args()
    if not args.binary.is_file():
        raise SystemExit(f"Binary not found: {args.binary}")

    selected = args.formats or list(FORMAT_SPECS)
    required = args.required_formats or selected
    missing_required = [key for key in required if key not in selected]
    if missing_required:
        raise SystemExit(
            "Required formats were not selected for testing: " + ", ".join(sorted(missing_required))
        )

    listing_result = run(args.binary, "-list", "format")
    if not listing_result.ok:
        raise SystemExit(listing_result.detail or "magick -list format failed")
    advertised = parse_format_listing(listing_result.stdout)

    version_result = run(args.binary, "-version")
    if not version_result.ok:
        raise SystemExit(version_result.detail or "magick -version failed")
    quantum = parse_quantum(version_result.stdout) or "unknown"

    if args.work_directory:
        args.work_directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.work_directory) as directory:
        work = Path(directory)
        base_image = work / "generated-base.png"
        base_result = run(
            args.binary,
            "-size",
            "96x64",
            "gradient:#1e90ff-#ff8c00",
            "-depth",
            "8",
            str(base_image),
        )
        if not base_result.ok or not base_image.is_file() or base_image.stat().st_size == 0:
            raise SystemExit(f"Could not generate base test image: {base_result.detail}")

        fixture = identify(args.binary, base_image)
        if not fixture.ok:
            raise SystemExit(f"Could not identify generated base image: {fixture.detail}")

        report: dict[str, object] = {
            "schema_version": 1,
            "binary": str(args.binary),
            "quantum": quantum,
            "source": {
                "kind": "imagemagick-generated",
                "path": base_image.name,
                "identified_format": fixture.format,
                "dimensions": fixture.dimensions,
                "sha256": sha256_file(base_image),
                "command": "magick -size 96x64 gradient:#1e90ff-#ff8c00 -depth 8 generated-base.png",
            },
            "tests": {},
            "advanced": {},
        }

        for key in selected:
            spec = FORMAT_SPECS[key]
            extension = spec["extensions"][0]
            output = work / f"output.{extension}"
            decoded = work / f"decoded-{key}.png"

            write_result = run(args.binary, str(base_image), str(output))
            write_ok = write_result.ok
            write_detail = write_result.detail
            output_size = output.stat().st_size if output.is_file() else 0
            actual_write = write_ok and output_size > 0
            identified_ok = False
            identified_detail = ""
            actual_format = ""
            dimensions = ""
            if actual_write:
                identified = identify(args.binary, output)
                identified_ok = identified.ok
                identified_detail = identified.detail
                actual_format = identified.format
                dimensions = identified.dimensions
            actual_format_ok = identified_ok and actual_format in spec["identified_formats"]

            read_ok = False
            read_detail = ""
            decoded_ok = False
            decoded_identity = ""
            if actual_write:
                read_result = run(args.binary, str(output), str(decoded))
                read_ok = read_result.ok
                read_detail = read_result.detail
                if read_ok and decoded.is_file() and decoded.stat().st_size > 0:
                    decoded_identification = identify(args.binary, decoded)
                    decoded_ok = decoded_identification.ok
                    decoded_format = decoded_identification.format
                    decoded_dimensions = decoded_identification.dimensions
                    if decoded_ok:
                        decoded_identity = f"{decoded_format} {decoded_dimensions}"

            advertised_capability = advertised.get(spec["name"].upper())
            advertised_entry = {
                "read": bool(advertised_capability and advertised_capability.read),
                "write": bool(advertised_capability and advertised_capability.write),
            }
            passed = (
                advertised_entry.get("read", False)
                and advertised_entry.get("write", False)
                and actual_write
                and actual_format_ok
                and dimensions == fixture.dimensions
                and read_ok
                and decoded_ok
                and decoded_identity.endswith(fixture.dimensions)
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

        advanced_failed: list[str] = []
        if not args.skip_advanced:
            alpha_source = work / "generated-alpha.png"
            alpha_source_result = run(
                args.binary,
                "-size",
                "64x64",
                "xc:none",
                "-fill",
                "rgba(255,0,0,0.5)",
                "-draw",
                "circle 32,32 32,8",
                str(alpha_source),
            )
            alpha_source_ok = alpha_source_result.ok
            alpha_source_detail = alpha_source_result.detail
            alpha_source_properties = ""
            alpha_source_ok = alpha_source_ok and alpha_source.is_file()
            if alpha_source_ok:
                alpha_properties = identify_property(
                    args.binary, alpha_source, "%[opaque] %[channels]"
                )
                alpha_source_ok = alpha_properties.ok
                alpha_source_properties = alpha_properties.detail
                alpha_source_ok = (
                    alpha_source_ok
                    and alpha_source_properties.lower().startswith("false")
                    and "a" in alpha_source_properties.lower()
                )
            if not alpha_source_ok:
                alpha_source_detail = alpha_source_properties or alpha_source_detail
                advanced_failed.append("alpha_source")

            alpha_tests: dict[str, object] = {}
            if alpha_source_ok:
                for key in (name for name in ALPHA_FORMATS if name in selected):
                    spec = FORMAT_SPECS[key]
                    extension = spec["extensions"][0]
                    output = work / f"alpha.{extension}"
                    decoded = work / f"alpha-{key}.png"
                    write_result = run(
                        args.binary, str(alpha_source), str(output)
                    )
                    write_ok = write_result.ok
                    write_detail = write_result.detail
                    output_ok = write_ok and output.is_file() and output.stat().st_size > 0
                    properties_ok = False
                    properties_detail = ""
                    opaque = True
                    if output_ok:
                        properties_result = identify_property(
                            args.binary, output, "%[opaque] %[channels]"
                        )
                        properties_ok = properties_result.ok
                        properties_detail = properties_result.detail
                        property_fields = properties_detail.lower().split()
                        opaque = property_fields[0] != "false" if property_fields else True
                    decoded_ok = False
                    decoded_opaque = True
                    read_detail = ""
                    if output_ok:
                        read_result = run(args.binary, str(output), str(decoded))
                        read_ok = read_result.ok
                        read_detail = read_result.detail
                        if read_ok and decoded.is_file() and decoded.stat().st_size > 0:
                            decoded_result = identify_property(
                                args.binary, decoded, "%[opaque]"
                            )
                            decoded_ok = decoded_result.ok
                            decoded_detail = decoded_result.detail
                            decoded_opaque = decoded_detail.lower().strip() != "false"
                    passed = (
                        output_ok
                        and properties_ok
                        and not opaque
                        and "a" in properties_detail.lower()
                        and decoded_ok
                        and not decoded_opaque
                    )
                    alpha_tests[spec["name"]] = {
                        "write": output_ok,
                        "opaque": opaque,
                        "alpha_channel": "a" in properties_detail.lower(),
                        "read": decoded_ok and not decoded_opaque,
                        "passed": passed,
                        "write_detail": write_detail,
                        "properties_detail": properties_detail,
                        "read_detail": read_detail,
                    }
                    if not passed:
                        advanced_failed.append(f"alpha:{spec['name']}")
            report["advanced"]["alpha"] = alpha_tests

            depth_source = work / "generated-depth16.png"
            depth_source_result = run(
                args.binary,
                "-size",
                "64x64",
                "gradient:black-white",
                "-depth",
                "16",
                str(depth_source),
            )
            depth_source_ok = depth_source_result.ok
            depth_tests: dict[str, object] = {}
            if not (depth_source_ok and depth_source.is_file()):
                advanced_failed.append("high-bit-depth-source")
            else:
                for key in (name for name in HIGH_BIT_DEPTH_FORMATS if name in selected):
                    spec = FORMAT_SPECS[key]
                    extension = spec["extensions"][0]
                    output = work / f"depth16.{extension}"
                    decoded = work / f"depth16-{key}.png"
                    write_result = run(
                        args.binary, str(depth_source), str(output)
                    )
                    write_ok = write_result.ok
                    write_detail = write_result.detail
                    output_ok = write_ok and output.is_file() and output.stat().st_size > 0
                    depth = 0
                    depth_detail = ""
                    if output_ok:
                        depth_result = identify_property(args.binary, output, "%z")
                        depth_ok = depth_result.ok
                        depth_detail = depth_result.detail
                        if depth_ok and depth_detail.strip().isdigit():
                            depth = int(depth_detail.strip())
                    decoded_ok = False
                    decoded_format = ""
                    decoded_dimensions = ""
                    if output_ok:
                        decode_result = run(args.binary, str(output), str(decoded))
                        if decode_result.ok and decoded.is_file():
                            decoded_identification = identify(args.binary, decoded)
                            decoded_ok = decoded_identification.ok
                            decoded_format = decoded_identification.format
                            decoded_dimensions = decoded_identification.dimensions
                    if quantum in {"Q16", "Q16-HDRI"}:
                        minimum_depth = 8 if key in {"avif", "heic"} else 16
                    else:
                        minimum_depth = 8
                    passed = (
                        output_ok
                        and depth >= minimum_depth
                        and decoded_ok
                        and decoded_format == "PNG"
                        and decoded_dimensions == "64x64"
                    )
                    depth_tests[spec["name"]] = {
                        "write": output_ok,
                        "depth": depth,
                        "minimum_depth": minimum_depth,
                        "read": decoded_ok,
                        "passed": passed,
                        "write_detail": write_detail,
                        "depth_detail": depth_detail,
                    }
                    if not passed:
                        advanced_failed.append(f"high-bit-depth:{spec['name']}")
            report["advanced"]["high_bit_depth"] = depth_tests

            animation_source = work / "generated-animation.gif"
            animation_source_result = run(
                args.binary,
                "-size",
                "32x32",
                "xc:red",
                "-size",
                "32x32",
                "xc:green",
                "-size",
                "32x32",
                "xc:blue",
                "-delay",
                "10",
                str(animation_source),
            )
            animation_source_ok = animation_source_result.ok
            animation_source_detail = animation_source_result.detail
            animation_source_ok = animation_source_ok and animation_source.is_file()
            animation_tests: dict[str, object] = {}
            if not animation_source_ok:
                advanced_failed.append("animation-source")
            else:
                source_frames_ok, source_frames, source_frame_detail = identify_frames(
                    args.binary, animation_source
                )
                if not source_frames_ok or set(source_frames) != {3}:
                    advanced_failed.append("animation-source-frames")
                    animation_source_ok = False
                    animation_source_detail = source_frame_detail

            if animation_source_ok:
                for key in (name for name in ANIMATION_FORMATS if name in selected):
                    spec = FORMAT_SPECS[key]
                    extension = spec["extensions"][0]
                    output = work / f"animation.{extension}"
                    write_result = run(
                        args.binary, str(animation_source), str(output)
                    )
                    write_ok = write_result.ok
                    write_detail = write_result.detail
                    output_ok = write_ok and output.is_file() and output.stat().st_size > 0
                    frames_ok = False
                    frames: list[int] = []
                    format_ok = False
                    dimensions_ok = False
                    detail = ""
                    if output_ok:
                        frames_ok, frames, detail = identify_frames(args.binary, output)
                        identified = identify(args.binary, output)
                        identify_ok = identified.ok
                        identify_detail = identified.detail
                        actual_format = identified.format
                        dimensions = identified.dimensions
                        format_ok = identify_ok and actual_format in spec["identified_formats"]
                        dimensions_ok = dimensions == "32x32"
                        detail = f"{detail}\n{identify_detail}".strip()
                    decode_dir = work / f"animation-decode-{key}"
                    decode_dir.mkdir(exist_ok=True)
                    decode_ok = False
                    decode_detail = ""
                    if output_ok:
                        decode_result = run(
                            args.binary,
                            str(output),
                            "-coalesce",
                            str(decode_dir / "frame-%02d.png"),
                        )
                        decode_ok = decode_result.ok
                        decode_detail = decode_result.detail
                        decode_ok = decode_ok and len(list(decode_dir.glob("frame-*.png"))) == 3
                    passed = (
                        output_ok
                        and frames_ok
                        and set(frames) == {3}
                        and format_ok
                        and dimensions_ok
                        and decode_ok
                    )
                    animation_tests[spec["name"]] = {
                        "write": output_ok,
                        "frames": frames,
                        "format_ok": format_ok,
                        "dimensions_ok": dimensions_ok,
                        "decode_ok": decode_ok,
                        "passed": passed,
                        "write_detail": write_detail,
                        "identify_detail": detail,
                        "decode_detail": decode_detail,
                    }
                    if not passed:
                        advanced_failed.append(f"animation:{spec['name']}")
            report["advanced"]["animation"] = animation_tests

        required_names = [FORMAT_SPECS[key]["name"] for key in required]
        failed = [
            spec["name"]
            for spec in (FORMAT_SPECS[key] for key in selected)
            if not report["tests"][spec["name"]]["passed"]
        ]
        report["required"] = required_names
        report["failed"] = failed
        report["advanced_failed"] = advanced_failed
        report["all_required_passed"] = not any(
            name in failed for name in required_names
        ) and not advanced_failed

        if args.output:
            write_json(args.output, report)
        print(json.dumps(report, indent=2, sort_keys=True))
        return 0 if report["all_required_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
