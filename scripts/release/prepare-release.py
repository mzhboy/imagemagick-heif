#!/usr/bin/env python3
"""Validate downloaded build artifacts and assemble the fixed-name release directory."""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.files import read_json_object, sha256_file, walk_named_files, write_json
from common.manifests import dependency_value, imagemagick_value

ROOT = Path(__file__).resolve().parents[2]

TARGETS = [
    {
        "key": "linux-x86_64-musl-static-Q8",
        "artifact": "imagemagick-linux-x86_64-musl-static-Q8",
        "stem": "imagemagick-linux-x86_64-musl-static-Q8",
        "kind": "linux",
        "platform": "linux-x86_64-musl",
        "architecture": "x86_64",
        "quantum": "Q8",
    },
    {
        "key": "linux-x86_64-musl-static-Q16",
        "artifact": "imagemagick-linux-x86_64-musl-static-Q16",
        "stem": "imagemagick-linux-x86_64-musl-static-Q16",
        "kind": "linux",
        "platform": "linux-x86_64-musl",
        "architecture": "x86_64",
        "quantum": "Q16",
    },
    {
        "key": "linux-x86_64-musl-static-Q16-HDRI",
        "artifact": "imagemagick-linux-x86_64-musl-static-Q16-HDRI",
        "stem": "imagemagick-linux-x86_64-musl-static-Q16-HDRI",
        "kind": "linux",
        "platform": "linux-x86_64-musl",
        "architecture": "x86_64",
        "quantum": "Q16-HDRI",
    },
    {
        "key": "linux-arm64-musl-static-Q8",
        "artifact": "imagemagick-linux-arm64-musl-static-Q8",
        "stem": "imagemagick-linux-arm64-musl-static-Q8",
        "kind": "linux",
        "platform": "linux-arm64-musl",
        "architecture": "arm64",
        "quantum": "Q8",
    },
    {
        "key": "linux-arm64-musl-static-Q16",
        "artifact": "imagemagick-linux-arm64-musl-static-Q16",
        "stem": "imagemagick-linux-arm64-musl-static-Q16",
        "kind": "linux",
        "platform": "linux-arm64-musl",
        "architecture": "arm64",
        "quantum": "Q16",
    },
    {
        "key": "linux-arm64-musl-static-Q16-HDRI",
        "artifact": "imagemagick-linux-arm64-musl-static-Q16-HDRI",
        "stem": "imagemagick-linux-arm64-musl-static-Q16-HDRI",
        "kind": "linux",
        "platform": "linux-arm64-musl",
        "architecture": "arm64",
        "quantum": "Q16-HDRI",
    },
    {
        "key": "windows-x86_64-static-Q8",
        "artifact": "imagemagick-windows-x86_64-static-Q8",
        "stem": "imagemagick-windows-x86_64-static-Q8",
        "kind": "windows",
        "platform": "windows-x86_64",
        "architecture": "x86_64",
        "quantum": "Q8",
    },
    {
        "key": "windows-x86_64-static-Q16",
        "artifact": "imagemagick-windows-x86_64-static-Q16",
        "stem": "imagemagick-windows-x86_64-static-Q16",
        "kind": "windows",
        "platform": "windows-x86_64",
        "architecture": "x86_64",
        "quantum": "Q16",
    },
    {
        "key": "windows-x86_64-static-Q16-HDRI",
        "artifact": "imagemagick-windows-x86_64-static-Q16-HDRI",
        "stem": "imagemagick-windows-x86_64-static-Q16-HDRI",
        "kind": "windows",
        "platform": "windows-x86_64",
        "architecture": "x86_64",
        "quantum": "Q16-HDRI",
    },
    {
        "key": "windows-arm64-static-Q8",
        "artifact": "imagemagick-windows-arm64-static-Q8",
        "stem": "imagemagick-windows-arm64-static-Q8",
        "kind": "windows",
        "platform": "windows-arm64",
        "architecture": "arm64",
        "quantum": "Q8",
    },
    {
        "key": "windows-arm64-static-Q16",
        "artifact": "imagemagick-windows-arm64-static-Q16",
        "stem": "imagemagick-windows-arm64-static-Q16",
        "kind": "windows",
        "platform": "windows-arm64",
        "architecture": "arm64",
        "quantum": "Q16",
    },
    {
        "key": "windows-arm64-static-Q16-HDRI",
        "artifact": "imagemagick-windows-arm64-static-Q16-HDRI",
        "stem": "imagemagick-windows-arm64-static-Q16-HDRI",
        "kind": "windows",
        "platform": "windows-arm64",
        "architecture": "arm64",
        "quantum": "Q16-HDRI",
    },
]

REQUIRED_FORMAT_NAMES = {
    "PNG",
    "JPEG",
    "TIFF",
    "WebP",
    "AVIF",
    "HEIC",
    "HEIF",
    "GIF",
    "JXL",
    "JP2",
    "J2K",
}


def fail(message: str) -> None:
    raise SystemExit(f"release preparation failed: {message}")


def load_json(path: Path) -> dict[str, object]:
    try:
        return read_json_object(path)
    except (json.JSONDecodeError, ValueError) as error:
        fail(f"invalid JSON in {path}: {error}")


def find_files(root: Path, filename: str) -> list[Path]:
    return sorted(walk_named_files(root, filename))


def find_one(root: Path, filename: str) -> Path:
    matches = find_files(root, filename)
    if len(matches) != 1:
        fail(f"expected one {filename} under {root}, found {len(matches)}")
    return matches[0]


def validate_heif_source(report: dict[str, object], expected_version: str, label: str) -> None:
    version = report.get("version")
    if version != expected_version:
        fail(f"{label} heif-source.json version mismatch: expected {expected_version}, got {version}")
    if report.get("matches_expected") is not True:
        fail(f"{label} heif-source.json does not report matches_expected=true")
    if report.get("cmake_version") != version:
        fail(f"{label} heif-source.json CMakeLists.txt version does not match")
    config_version = report.get("config_version")
    if config_version is not None and config_version != version:
        fail(f"{label} heif-source.json Config.txt version does not match")


def validate_libheif_dependency(
    dependencies: object,
    expected_version: str,
    label: str,
) -> None:
    if not isinstance(dependencies, list):
        fail(f"{label} BUILDINFO.json has no dependency list")
    libheif_entry = next(
        (
            entry
            for entry in dependencies
            if isinstance(entry, dict) and entry.get("name") == "libheif"
        ),
        None,
    )
    if not isinstance(libheif_entry, dict):
        fail(f"{label} BUILDINFO.json has no libheif dependency entry")
    if libheif_entry.get("version") != expected_version:
        fail(
            f"{label} BUILDINFO.json libheif version mismatch: "
            f"expected {expected_version}, got {libheif_entry.get('version')}"
        )


def verify_checksum(checksum_path: Path, asset_path: Path, expected_hash: str) -> None:
    if not checksum_path.is_file():
        fail(f"missing checksum file {checksum_path}")
    lines = [line.strip() for line in checksum_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    if not lines:
        fail(f"checksum file is empty: {checksum_path}")
    recorded = lines[0].split()[0].lower()
    if recorded != expected_hash:
        fail(f"checksum mismatch for {asset_path.name}: recorded {recorded}, computed {expected_hash}")


def validate_formats_report(report: dict[str, object], label: str) -> None:
    if report.get("all_required_passed") is not True:
        fail(f"{label} FORMATS.json reports a failure")
    if report.get("failed"):
        fail(f"{label} FORMATS.json failed formats: {report.get('failed')}")
    if report.get("advanced_failed"):
        fail(f"{label} FORMATS.json failed advanced tests: {report.get('advanced_failed')}")
    tests = report.get("tests")
    if not isinstance(tests, dict):
        fail(f"{label} FORMATS.json has no tests object")
    missing = sorted(REQUIRED_FORMAT_NAMES - set(tests))
    if missing:
        fail(f"{label} FORMATS.json is missing required format results: {missing}")
    failed = sorted(name for name in REQUIRED_FORMAT_NAMES if not tests.get(name, {}).get("passed"))
    if failed:
        fail(f"{label} FORMATS.json reports failed required formats: {failed}")


def validate_raw_report(report: dict[str, object], label: str) -> None:
    if report.get("all_required_passed") is not True:
        fail(f"{label} RAW.json reports a failure")
    if report.get("failed"):
        fail(f"{label} RAW.json failed fixtures: {report.get('failed')}")
    if int(report.get("fixture_count", 0)) < 1:
        fail(f"{label} RAW.json has no genuine RAW fixture results")


def validate_runtime_report(report: dict[str, object], label: str) -> None:
    if report.get("passed") is not True:
        fail(f"{label} RUNTIME.json reports a failure")
    for key in ("version_ok", "quantum_passed", "format_listing_ok", "subcommand_identify"):
        if report.get(key) is not True:
            fail(f"{label} RUNTIME.json check {key} is not true")
    for mapping in ("required_delegates", "required_formats"):
        entries = report.get(mapping)
        if not isinstance(entries, dict) or not entries:
            fail(f"{label} RUNTIME.json has no {mapping} results")
        failed = sorted(name for name, passed in entries.items() if passed is not True)
        if failed:
            fail(f"{label} RUNTIME.json failed {mapping}: {failed}")


def runtime_imagemagick_version(report: dict[str, object], label: str) -> str:
    version_line = report.get("version")
    if not isinstance(version_line, str):
        fail(f"{label} RUNTIME.json has no ImageMagick version line")
    match = re.search(r"\bImageMagick\s+([^\s]+)", version_line)
    if match is None:
        fail(f"{label} RUNTIME.json has an unexpected ImageMagick version line: {version_line}")
    return match.group(1)


def summarize_formats(formats_report: dict[str, object], raw_report: dict[str, object]) -> dict[str, object]:
    summary: dict[str, object] = {}
    tests = formats_report.get("tests", {})
    for name in sorted(tests):
        entry = tests[name]
        summary[name] = {
            "read": bool(entry.get("read")),
            "write": bool(entry.get("write")),
            "tested": True,
            "passed": bool(entry.get("passed")),
        }
    summary["RAW"] = {
        "read": bool(raw_report.get("all_required_passed")),
        "write": False,
        "tested": True,
        "passed": bool(raw_report.get("all_required_passed")),
    }
    return summary


def validate_linux_target(
    target: dict[str, str],
    artifact_dir: Path,
    expected_libheif_version: str,
    expected_imagemagick_version: str,
    expected_imagemagick_ref: str,
    expected_source_sha256: str,
) -> dict[str, object]:
    stem = target["stem"]
    asset_matches = find_files(artifact_dir, stem)
    if len(asset_matches) != 1:
        fail(f"expected one Linux executable {stem} under {artifact_dir}, found {len(asset_matches)}")
    asset = asset_matches[0]
    expected_hash = sha256_file(asset)
    verify_checksum(find_one(artifact_dir, f"{stem}.sha256"), asset, expected_hash)

    formats_report = load_json(find_one(artifact_dir, "FORMATS.json"))
    raw_report = load_json(find_one(artifact_dir, "RAW.json"))
    icc_report = load_json(find_one(artifact_dir, "ICC.json"))
    debug_report = load_json(find_one(artifact_dir, "debug-info-report.json"))
    build_info = load_json(find_one(artifact_dir, "BUILDINFO.json"))
    build_report = load_json(find_one(artifact_dir, "build-report.json"))
    heif_source = load_json(find_one(artifact_dir, "heif-source.json"))
    runtime_report = load_json(find_one(artifact_dir, "RUNTIME.json"))

    validate_formats_report(formats_report, stem)
    validate_raw_report(raw_report, stem)
    validate_runtime_report(runtime_report, stem)
    validate_heif_source(heif_source, expected_libheif_version, stem)
    validate_libheif_dependency(build_info.get("dependencies"), expected_libheif_version, stem)

    actual_version = runtime_imagemagick_version(runtime_report, stem)
    if actual_version != expected_imagemagick_version:
        fail(
            f"{stem} runtime ImageMagick version mismatch: "
            f"expected {expected_imagemagick_version}, got {actual_version}"
        )
    imagemagick_build = build_report.get("imagemagick")
    if not isinstance(imagemagick_build, dict):
        fail(f"{stem} build-report.json has no imagemagick provenance")
    if imagemagick_build.get("ref") != expected_imagemagick_ref:
        fail(
            f"{stem} build-report.json ImageMagick ref mismatch: "
            f"expected {expected_imagemagick_ref}, got {imagemagick_build.get('ref')}"
        )
    if imagemagick_build.get("sha256") != expected_source_sha256:
        fail(f"{stem} build-report.json ImageMagick source SHA-256 mismatch")
    build_source = build_info.get("source")
    if not isinstance(build_source, dict):
        fail(f"{stem} BUILDINFO.json has no source provenance")
    if build_source.get("imagemagick_revision") != expected_imagemagick_ref:
        fail(f"{stem} BUILDINFO.json ImageMagick revision mismatch")
    if build_source.get("sha256") != expected_source_sha256:
        fail(f"{stem} BUILDINFO.json ImageMagick source SHA-256 mismatch")

    if build_report.get("status") != "passed":
        fail(f"{stem} build-report.json status is not passed")
    verification = build_report.get("verification", {})
    for key in (
        "static_elf",
        "single_file_execution",
        "formats_passed",
        "raw_fixtures_passed",
        "icc_delegate",
        "icc_profile_tests_passed",
    ):
        if verification.get(key) is not True:
            fail(f"{stem} build-report verification.{key} is not true")
    if verification.get("debug_info_present") is not False:
        fail(f"{stem} build-report reports debug information")

    if debug_report.get("passed") is not True or debug_report.get("debug_info_present") is not False:
        fail(f"{stem} debug-info-report.json did not pass")
    if debug_report.get("pdb_present") is not False:
        fail(f"{stem} debug-info-report.json reports a PDB file")

    lcms = icc_report.get("lcms", {})
    icc_tests = icc_report.get("icc", {})
    if lcms.get("enabled") is not True:
        fail(f"{stem} ICC.json does not report Little CMS")
    for key in ("profile_tests_run", "rgb_to_rgb", "rgb_to_cmyk", "cmyk_to_rgb"):
        if icc_tests.get(key) is not True:
            fail(f"{stem} ICC.json ICC test {key} did not pass")

    if build_info.get("tested") is not True:
        fail(f"{stem} BUILDINFO.json does not report tested=true")
    binary_info = build_info.get("binary", {})
    if binary_info.get("static_linked") is not True:
        fail(f"{stem} BUILDINFO.json does not report static_linked=true")
    if binary_info.get("debug_info") is not False:
        fail(f"{stem} BUILDINFO.json reports debug_info")
    if binary_info.get("sha256") not in (None, expected_hash):
        fail(f"{stem} BUILDINFO.json binary hash does not match the artifact")

    return {
        "asset": asset,
        "sha256": expected_hash,
        "formats_report": formats_report,
        "raw_report": raw_report,
        "icc_report": icc_report,
        "build_info": build_info,
        "build_report": build_report,
        "debug_report": debug_report,
        "heif_source": heif_source,
        "runtime_report": runtime_report,
        "archive_format": None,
    }


def list_archive_members(package: Path) -> list[str] | None:
    seven_zip = shutil.which("7z")
    if not seven_zip:
        return None
    test = subprocess.run(
        [seven_zip, "t", "-y", str(package)],
        text=True,
        capture_output=True,
    )
    if test.returncode != 0:
        fail(f"7z integrity test failed for {package}: {test.stderr.strip()}")
    listing = subprocess.run(
        [seven_zip, "l", "-slt", str(package)],
        text=True,
        capture_output=True,
    )
    if listing.returncode != 0:
        fail(f"7z listing failed for {package}: {listing.stderr.strip()}")
    members: list[str] = []
    in_entries = False
    for line in listing.stdout.splitlines():
        if line.startswith("----------"):
            in_entries = True
            continue
        if in_entries and line.startswith("Path = "):
            members.append(line[len("Path = ") :].replace("\\", "/"))
    return members


def validate_windows_target(
    target: dict[str, str],
    artifact_dir: Path,
    expected_libheif_version: str,
    expected_imagemagick_version: str,
    expected_imagemagick_ref: str,
    expected_dependencies_ref: str,
    expected_dependencies_release: str,
    expected_configure_release: str,
) -> dict[str, object]:
    stem = target["stem"]
    candidates = sorted(
        path
        for path in artifact_dir.rglob(f"{stem}.*")
        if path.is_file() and path.suffix.lower() in {".7z", ".zip"}
    )
    if len(candidates) != 1:
        fail(f"expected one Windows package for {stem} under {artifact_dir}, found {len(candidates)}")
    asset = candidates[0]
    archive_format = asset.suffix.lower().lstrip(".")
    expected_hash = sha256_file(asset)
    verify_checksum(find_one(artifact_dir, f"{asset.name}.sha256"), asset, expected_hash)

    phase2 = load_json(find_one(artifact_dir, "phase2-report.json"))
    formats_report = load_json(find_one(artifact_dir, "FORMATS.json"))
    raw_report = load_json(find_one(artifact_dir, "RAW.json"))
    heif_source = load_json(find_one(artifact_dir, "heif-source.json"))
    runtime_report = load_json(find_one(artifact_dir, "RUNTIME.json"))
    validate_formats_report(formats_report, stem)
    validate_raw_report(raw_report, stem)
    validate_runtime_report(runtime_report, stem)
    validate_heif_source(heif_source, expected_libheif_version, stem)

    actual_version = runtime_imagemagick_version(runtime_report, stem)
    if actual_version != expected_imagemagick_version:
        fail(
            f"{stem} runtime ImageMagick version mismatch: "
            f"expected {expected_imagemagick_version}, got {actual_version}"
        )

    if phase2.get("status") != "passed":
        fail(f"{stem} phase2-report.json status is not passed")
    if phase2.get("imagemagick_ref") != expected_imagemagick_ref:
        fail(
            f"{stem} phase2-report.json ImageMagick ref mismatch: "
            f"expected {expected_imagemagick_ref}, got {phase2.get('imagemagick_ref')}"
        )
    if phase2.get("dependencies_ref") != expected_dependencies_ref:
        fail(
            f"{stem} phase2-report.json Dependencies ref mismatch: "
            f"expected {expected_dependencies_ref}, got {phase2.get('dependencies_ref')}"
        )
    if phase2.get("dependencies_release") != expected_dependencies_release:
        fail(
            f"{stem} phase2-report.json Dependencies release mismatch: "
            f"expected {expected_dependencies_release}, got {phase2.get('dependencies_release')}"
        )
    if phase2.get("configure_release") != expected_configure_release:
        fail(
            f"{stem} phase2-report.json Configure release mismatch: "
            f"expected {expected_configure_release}, got {phase2.get('configure_release')}"
        )
    libheif_info = phase2.get("libheif")
    if not isinstance(libheif_info, dict):
        fail(f"{stem} phase2-report.json has no libheif provenance object")
    if libheif_info.get("version") != expected_libheif_version:
        fail(
            f"{stem} phase2-report.json libheif version mismatch: "
            f"expected {expected_libheif_version}, got {libheif_info.get('version')}"
        )
    artifact_info = phase2.get("artifact", {})
    if artifact_info.get("filename") != asset.name:
        fail(f"{stem} phase2-report.json filename does not match {asset.name}")
    if artifact_info.get("sha256") != expected_hash:
        fail(f"{stem} phase2-report.json hash does not match the package")
    if artifact_info.get("archive_format") != archive_format:
        fail(f"{stem} phase2-report.json archive format does not match {archive_format}")
    if artifact_info.get("pdb_present") is not False:
        fail(f"{stem} phase2-report.json reports PDB files")

    tests = phase2.get("tests", {})
    for key in (
        "package_extracted",
        "version",
        "architecture",
        "quantum",
        "format_listing",
        "formats_all_required_passed",
        "advanced_format_tests_passed",
        "raw_fixtures_passed",
        "lcms_delegate",
        "magick_subcommand",
        "libheif_source_version_verified",
        "isolated_directory",
        "third_party_dlls",
    ):
        if tests.get(key) is not True:
            fail(f"{stem} phase2-report test {key} is not true")
    if int(tests.get("raw_fixture_count", 0)) < 1:
        fail(f"{stem} phase2-report has no RAW fixture count")

    members = artifact_info.get("members", [])
    if not isinstance(members, list) or not members:
        fail(f"{stem} phase2-report has no package member list")
    member_paths = [str(member.get("path", "")).replace("\\", "/") for member in members if isinstance(member, dict)]
    if not any(path.lower() == "magick.exe" for path in member_paths):
        fail(f"{stem} package has no magick.exe at its root")
    forbidden = [path for path in member_paths if path.lower().endswith((".dll", ".pdb"))]
    if forbidden:
        fail(f"{stem} package contains forbidden DLL/PDB members: {forbidden}")
    has_srgb = any(path.lower() == "srgb.icc" for path in member_paths)
    if has_srgb and tests.get("icc_profile_assignment") is not True:
        fail(f"{stem} package contains sRGB.icc but ICC profile assignment did not pass")

    independent_members = list_archive_members(asset)
    if independent_members is not None:
        normalized = [path.replace("\\", "/") for path in independent_members if path]
        if not any(path.lower() == "magick.exe" for path in normalized):
            fail(f"{stem} archive listing has no magick.exe at its root")
        forbidden_archive = [path for path in normalized if path.lower().endswith((".dll", ".pdb"))]
        if forbidden_archive:
            fail(f"{stem} archive contains forbidden DLL/PDB members: {forbidden_archive}")

    return {
        "asset": asset,
        "sha256": expected_hash,
        "formats_report": formats_report,
        "raw_report": raw_report,
        "phase2_report": phase2,
        "build_info": phase2,
        "heif_source": heif_source,
        "runtime_report": runtime_report,
        "archive_format": archive_format,
        "archive_listing_verified": independent_members is not None,
    }


def release_timestamp(tag: str) -> str:
    match = re.search(r"_at-(\d{8})T(\d{6})Z$", tag)
    if not match:
        return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    date_part, time_part = match.groups()
    return (
        f"{date_part[0:4]}-{date_part[4:6]}-{date_part[6:8]}T"
        f"{time_part[0:2]}:{time_part[2:4]}:{time_part[4:6]}Z"
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--downloads-root", required=True, type=Path)
    parser.add_argument("--output-directory", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--imagemagick-version", required=True)
    parser.add_argument("--imagemagick-ref", default=None)
    parser.add_argument("--libheif-version", required=True)
    parser.add_argument("--x265-version", required=True)
    parser.add_argument("--prerelease", action="store_true")
    parser.add_argument("--require-7z", action="store_true")
    args = parser.parse_args()

    if not args.downloads_root.is_dir():
        fail(f"downloads directory not found: {args.downloads_root}")
    if args.output_directory.exists() and any(args.output_directory.iterdir()):
        fail(f"output directory must be empty: {args.output_directory}")
    if args.require_7z and shutil.which("7z") is None:
        fail("7z is required to independently verify Windows archives")

    args.output_directory.mkdir(parents=True, exist_ok=True)
    timestamp = release_timestamp(args.tag)
    run_number_raw = os.environ.get("GITHUB_RUN_NUMBER", "0")
    run_attempt_raw = os.environ.get("GITHUB_RUN_ATTEMPT", "1")
    run_number = int(run_number_raw) if run_number_raw.isdigit() else run_number_raw
    run_attempt = int(run_attempt_raw) if run_attempt_raw.isdigit() else run_attempt_raw
    run_id = os.environ.get("GITHUB_RUN_ID", "local")

    manifest_version = imagemagick_value("upstream.version")
    manifest_ref = imagemagick_value("upstream.ref")
    manifest_source_sha256 = imagemagick_value("upstream.source_sha256")
    windows_configure_release = imagemagick_value("windows.configure_release")
    windows_dependencies_release = imagemagick_value("windows.dependencies_release")
    windows_dependencies_ref = imagemagick_value("windows.dependencies_ref")
    libheif_manifest_version = dependency_value("libheif", "version")
    x265_manifest_version = dependency_value("x265", "version")
    expected_ref = args.imagemagick_ref or args.imagemagick_version
    if args.imagemagick_version != manifest_version:
        fail(
            f"ImageMagick version mismatch: argument {args.imagemagick_version}, "
            f"manifest {manifest_version}"
        )
    if expected_ref != manifest_ref:
        fail(
            f"ImageMagick ref mismatch: argument {expected_ref}, manifest {manifest_ref}"
        )
    if args.libheif_version != libheif_manifest_version:
        fail(
            f"libheif version mismatch: argument {args.libheif_version}, "
            f"manifest {libheif_manifest_version}"
        )
    if args.x265_version != x265_manifest_version:
        fail(f"x265 version mismatch: argument {args.x265_version}, manifest {x265_manifest_version}")

    artifacts: dict[str, object] = {}
    build_info_targets: dict[str, object] = {}
    formats_targets: dict[str, object] = {}
    windows_formats: set[str] = set()

    for target in TARGETS:
        artifact_dir = args.downloads_root / target["artifact"]
        if not artifact_dir.is_dir():
            fail(f"missing downloaded artifact directory: {artifact_dir}")
        if target["kind"] == "linux":
            result = validate_linux_target(
                target,
                artifact_dir,
                args.libheif_version,
                manifest_version,
                manifest_ref,
                manifest_source_sha256,
            )
        else:
            result = validate_windows_target(
                target,
                artifact_dir,
                args.libheif_version,
                manifest_version,
                manifest_ref,
                windows_dependencies_ref,
                windows_dependencies_release,
                windows_configure_release,
            )
            if result["archive_format"]:
                windows_formats.add(str(result["archive_format"]))

        extension = "" if target["kind"] == "linux" else f".{result['archive_format']}"
        filename = f"{target['stem']}{extension}"
        destination = args.output_directory / filename
        shutil.copy2(result["asset"], destination)
        if target["kind"] == "linux":
            destination.chmod(0o755)

        build_info_targets[target["key"]] = result["build_info"]
        formats_targets[target["key"]] = result["formats_report"]
        entry: dict[str, object] = {
            "filename": filename,
            "sha256": result["sha256"],
            "size": destination.stat().st_size,
            "platform": target["platform"],
            "architecture": target["architecture"],
            "quantum": target["quantum"],
            "static_linked": True,
            "debug_info": False,
            "tested": True,
            "formats": summarize_formats(result["formats_report"], result["raw_report"]),
            "build_info": result["build_info"],
            "heif_source": result["heif_source"],
        }
        if target["kind"] == "linux":
            entry["binary"] = "magick"
            entry["build_report"] = result["build_report"]
            entry["debug_info_report"] = result["debug_report"]
            entry["icc_report"] = result["icc_report"]
        else:
            entry["archive_format"] = result["archive_format"]
            entry["archive_listing_verified"] = result["archive_listing_verified"]
            entry["package_members"] = [
                member.get("path")
                for member in result["phase2_report"].get("artifact", {}).get("members", [])
                if isinstance(member, dict)
            ]
        artifacts[target["key"]] = entry

    if len(artifacts) != 12:
        fail(f"expected 12 release artifacts, validated {len(artifacts)}")
    if len(windows_formats) != 1:
        fail(f"Windows packages do not share one archive format: {sorted(windows_formats)}")
    windows_archive_format = next(iter(windows_formats))

    manifest = {
        "project": "imagemagick-static",
        "schema_version": 1,
        "imagemagick": {
            "version": args.imagemagick_version,
            "ref": manifest_ref,
            "git_commit": manifest_ref,
            "source_sha256": manifest_source_sha256,
        },
        "libheif": {"version": args.libheif_version},
        "x265": {"version": args.x265_version},
        "release": {
            "tag": args.tag,
            "run_number": run_number,
            "run_attempt": run_attempt,
            "run_id": run_id,
            "timestamp": timestamp,
            "prerelease": args.prerelease,
            "windows_archive_format": windows_archive_format,
        },
        "artifacts": artifacts,
        "metadata_assets": [
            "manifest.json",
            "SHA256SUMS",
            "BUILDINFO.json",
            "SBOM.spdx.json",
            "FORMATS.json",
        ],
    }
    write_json(args.output_directory / "manifest.json", manifest)

    write_json(
        args.output_directory / "BUILDINFO.json",
        {
            "schema_version": 1,
            "project": "imagemagick-static",
            "generated_at": timestamp,
            "targets": build_info_targets,
        },
    )
    write_json(
        args.output_directory / "FORMATS.json",
        {
            "schema_version": 1,
            "project": "imagemagick-static",
            "generated_at": timestamp,
            "targets": formats_targets,
        },
    )

    sbom_spec = importlib.util.spec_from_file_location("release_sbom", ROOT / "scripts/release/generate-sbom.py")
    if sbom_spec is None or sbom_spec.loader is None:
        fail("could not load scripts/release/generate-sbom.py")
    sbom_module = importlib.util.module_from_spec(sbom_spec)
    sbom_spec.loader.exec_module(sbom_module)
    sbom = sbom_module.build_sbom(args.tag, timestamp)
    write_json(args.output_directory / "SBOM.spdx.json", sbom)

    checksum_files = sorted(
        path for path in args.output_directory.iterdir() if path.is_file() and path.name != "SHA256SUMS"
    )
    checksum_lines = [f"{sha256_file(path)}  {path.name}" for path in checksum_files]
    (args.output_directory / "SHA256SUMS").write_text("\n".join(checksum_lines) + "\n", encoding="utf-8")

    print(f"Prepared release assets for {args.tag} in {args.output_directory}")
    print(f"Windows archive format: .{windows_archive_format}")
    print(f"Artifacts: {len(artifacts)}; checksummed files: {len(checksum_files)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
