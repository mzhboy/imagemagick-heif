#!/usr/bin/env python3
"""Exercise image write/read paths with ImageMagick-generated test images."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path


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


def run(binary: Path, *args: str, timeout: int = 180) -> tuple[bool, str]:
    env = os.environ.copy()
    for variable in (
        "MAGICK_HOME",
        "MAGICK_CONFIGURE_PATH",
        "MAGICK_CODER_MODULE_PATH",
        "MAGICK_FILTER_MODULE_PATH",
    ):
        env.pop(variable, None)
    try:
        result = subprocess.run(
            [str(binary), *args],
            text=True,
            capture_output=True,
            env=env,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False, f"Timed out after {timeout}s: {binary} {' '.join(args)}"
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


def identify(binary: Path, path: Path) -> tuple[bool, str, str, str]:
    ok, detail = run(binary, "identify", "-format", "%m %wx%h\n", str(path))
    if not ok:
        return False, detail, "", ""
    lines = [line.strip() for line in detail.splitlines() if line.strip()]
    match = re.match(r"^(\S+)\s+(\d+x\d+)$", lines[0] if lines else "")
    if not match:
        return False, detail, "", ""
    return True, detail, match.group(1).upper(), match.group(2)


def identify_property(binary: Path, path: Path, expression: str) -> tuple[bool, str]:
    return run(binary, "identify", "-format", expression, str(path))


def identify_frames(binary: Path, path: Path) -> tuple[bool, list[int], str]:
    ok, detail = identify_property(binary, path, "%n\n")
    if not ok:
        return False, [], detail
    try:
        frames = [int(line.strip()) for line in detail.splitlines() if line.strip()]
    except ValueError:
        return False, [], detail
    return bool(frames), frames, detail


def parse_quantum(version_output: str) -> str:
    match = re.search(r"\b(Q8|Q16-HDRI|Q16)\b", version_output)
    return match.group(1) if match else "unknown"


def file_digest(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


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

    listing_ok, listing = run(args.binary, "-list", "format")
    if not listing_ok:
        raise SystemExit(listing or "magick -list format failed")
    advertised = parse_format_listing(listing)

    version_ok, version_output = run(args.binary, "-version")
    if not version_ok:
        raise SystemExit(version_output or "magick -version failed")
    quantum = parse_quantum(version_output)

    if args.work_directory:
        args.work_directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.work_directory) as directory:
        work = Path(directory)
        base_image = work / "generated-base.png"
        base_ok, base_detail = run(
            args.binary,
            "-size",
            "96x64",
            "gradient:#1e90ff-#ff8c00",
            "-depth",
            "8",
            str(base_image),
        )
        if not base_ok or not base_image.is_file() or base_image.stat().st_size == 0:
            raise SystemExit(f"Could not generate base test image: {base_detail}")

        fixture_ok, fixture_detail, fixture_format, fixture_dimensions = identify(
            args.binary, base_image
        )
        if not fixture_ok:
            raise SystemExit(f"Could not identify generated base image: {fixture_detail}")

        report: dict[str, object] = {
            "schema_version": 1,
            "binary": str(args.binary),
            "quantum": quantum,
            "source": {
                "kind": "imagemagick-generated",
                "path": base_image.name,
                "identified_format": fixture_format,
                "dimensions": fixture_dimensions,
                "sha256": file_digest(base_image),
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

            write_ok, write_detail = run(args.binary, str(base_image), str(output))
            output_size = output.stat().st_size if output.is_file() else 0
            actual_write = write_ok and output_size > 0
            identified_ok = False
            identified_detail = ""
            actual_format = ""
            dimensions = ""
            if actual_write:
                identified_ok, identified_detail, actual_format, dimensions = identify(
                    args.binary, output
                )
            actual_format_ok = identified_ok and actual_format in spec["identified_formats"]

            read_ok = False
            read_detail = ""
            decoded_ok = False
            decoded_identity = ""
            if actual_write:
                read_ok, read_detail = run(args.binary, str(output), str(decoded))
                if read_ok and decoded.is_file() and decoded.stat().st_size > 0:
                    decoded_ok, _, decoded_format, decoded_dimensions = identify(
                        args.binary, decoded
                    )
                    if decoded_ok:
                        decoded_identity = f"{decoded_format} {decoded_dimensions}"

            advertised_entry = advertised.get(
                spec["name"].upper(), {"read": False, "write": False}
            )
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

        advanced_failed: list[str] = []
        if not args.skip_advanced:
            alpha_source = work / "generated-alpha.png"
            alpha_source_ok, alpha_source_detail = run(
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
            alpha_source_properties = ""
            alpha_source_ok = alpha_source_ok and alpha_source.is_file()
            if alpha_source_ok:
                alpha_source_ok, alpha_source_properties = identify_property(
                    args.binary, alpha_source, "%[opaque] %[channels]"
                )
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
                    write_ok, write_detail = run(
                        args.binary, str(alpha_source), str(output)
                    )
                    output_ok = write_ok and output.is_file() and output.stat().st_size > 0
                    properties_ok = False
                    properties_detail = ""
                    opaque = True
                    if output_ok:
                        properties_ok, properties_detail = identify_property(
                            args.binary, output, "%[opaque] %[channels]"
                        )
                        property_fields = properties_detail.lower().split()
                        opaque = property_fields[0] != "false" if property_fields else True
                    decoded_ok = False
                    decoded_opaque = True
                    read_detail = ""
                    if output_ok:
                        read_ok, read_detail = run(args.binary, str(output), str(decoded))
                        if read_ok and decoded.is_file() and decoded.stat().st_size > 0:
                            decoded_ok, decoded_detail = identify_property(
                                args.binary, decoded, "%[opaque]"
                            )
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
            depth_source_ok, depth_source_detail = run(
                args.binary,
                "-size",
                "64x64",
                "gradient:black-white",
                "-depth",
                "16",
                str(depth_source),
            )
            depth_tests: dict[str, object] = {}
            if not (depth_source_ok and depth_source.is_file()):
                advanced_failed.append("high-bit-depth-source")
            else:
                for key in (name for name in HIGH_BIT_DEPTH_FORMATS if name in selected):
                    spec = FORMAT_SPECS[key]
                    extension = spec["extensions"][0]
                    output = work / f"depth16.{extension}"
                    decoded = work / f"depth16-{key}.png"
                    write_ok, write_detail = run(
                        args.binary, str(depth_source), str(output)
                    )
                    output_ok = write_ok and output.is_file() and output.stat().st_size > 0
                    depth = 0
                    depth_detail = ""
                    if output_ok:
                        depth_ok, depth_detail = identify_property(args.binary, output, "%z")
                        if depth_ok and depth_detail.strip().isdigit():
                            depth = int(depth_detail.strip())
                    decoded_ok, _, decoded_format, decoded_dimensions = (
                        identify(args.binary, decoded)
                        if output_ok
                        and run(args.binary, str(output), str(decoded))[0]
                        and decoded.is_file()
                        else (False, "", "", "")
                    )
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
            animation_source_ok, animation_source_detail = run(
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
                    write_ok, write_detail = run(
                        args.binary, str(animation_source), str(output)
                    )
                    output_ok = write_ok and output.is_file() and output.stat().st_size > 0
                    frames_ok = False
                    frames: list[int] = []
                    format_ok = False
                    dimensions_ok = False
                    detail = ""
                    if output_ok:
                        frames_ok, frames, detail = identify_frames(args.binary, output)
                        identify_ok, identify_detail, actual_format, dimensions = identify(
                            args.binary, output
                        )
                        format_ok = identify_ok and actual_format in spec["identified_formats"]
                        dimensions_ok = dimensions == "32x32"
                        detail = f"{detail}\n{identify_detail}".strip()
                    decode_dir = work / f"animation-decode-{key}"
                    decode_dir.mkdir(exist_ok=True)
                    decode_ok = False
                    decode_detail = ""
                    if output_ok:
                        decode_ok, decode_detail = run(
                            args.binary,
                            str(output),
                            "-coalesce",
                            str(decode_dir / "frame-%02d.png"),
                        )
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
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(
                json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8"
            )
        print(json.dumps(report, indent=2, sort_keys=True))
        return 0 if report["all_required_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
