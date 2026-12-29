#!/usr/bin/env python3
"""Parse repository manifests and inspect libheif source version metadata."""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

from common.files import JsonObject

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_DEPENDENCIES = ROOT / "manifests" / "dependencies.yml"
DEFAULT_LICENSES = ROOT / "manifests" / "licenses.yml"
DEFAULT_IMAGEMAGICK = ROOT / "manifests" / "imagemagick.yml"


def load_dependencies(path: Path = DEFAULT_DEPENDENCIES) -> dict[str, dict[str, str]]:
    dependencies: dict[str, dict[str, str]] = {}
    current: str | None = None
    in_dependencies = False
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line == "dependencies:":
            in_dependencies = True
            continue
        if in_dependencies and not line.startswith(" "):
            in_dependencies = False
        if not in_dependencies:
            continue
        if line.startswith("  ") and not line.startswith("   ") and line.endswith(":"):
            current = line.strip()[:-1].strip()
            dependencies[current] = {}
            continue
        if current is not None and line.startswith("    ") and ":" in line:
            key, value = line.strip().split(":", 1)
            dependencies[current][key.strip()] = value.strip().strip('"').strip("'")
    return dependencies


def dependency_value(
    name: str,
    field: str,
    path: Path = DEFAULT_DEPENDENCIES,
) -> str:
    dependencies = load_dependencies(path)
    entry = dependencies.get(name)
    if entry is None:
        raise KeyError(f"dependency not found: {name}")
    value = entry.get(field)
    if value is None or value in {"", "null", "~"}:
        raise KeyError(f"field {field} is not set for dependency {name}")
    return value


def load_licenses(path: Path = DEFAULT_LICENSES) -> dict[str, str]:
    licenses: dict[str, str] = {}
    in_dependencies = False
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line == "dependencies:":
            in_dependencies = True
            continue
        if in_dependencies and not line.startswith(" "):
            in_dependencies = False
        if not in_dependencies:
            continue
        if line.startswith("  ") and not line.startswith("   ") and ":" in line:
            key, value = line.strip().split(":", 1)
            licenses[key.strip()] = value.strip().strip('"').strip("'")
    return licenses


def load_imagemagick(path: Path = DEFAULT_IMAGEMAGICK) -> dict[str, str]:
    sections = load_imagemagick_sections(path)
    upstream = sections.get("upstream", {})
    return {
        key: upstream[key]
        for key in ("version", "ref", "source_url", "source_sha256")
        if key in upstream
    }


def load_imagemagick_sections(path: Path = DEFAULT_IMAGEMAGICK) -> dict[str, dict[str, str]]:
    sections: dict[str, dict[str, str]] = {"": {}}
    current = ""
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith(" "):
            stripped = line.strip()
            if stripped.endswith(":"):
                current = stripped[:-1].strip()
                sections.setdefault(current, {})
                continue
            if ":" in stripped:
                key, value = stripped.split(":", 1)
                sections[""][key.strip()] = value.strip().strip('"').strip("'")
            continue
        stripped = line.strip()
        if stripped.startswith("- ") or ":" not in stripped:
            continue
        key, value = stripped.split(":", 1)
        sections.setdefault(current, {})[key.strip()] = value.strip().strip('"').strip("'")
    return sections


def imagemagick_value(field: str, path: Path = DEFAULT_IMAGEMAGICK) -> str:
    sections = load_imagemagick_sections(path)
    if "." in field:
        section, key = field.split(".", 1)
        value = sections.get(section, {}).get(key)
    else:
        value = sections.get("", {}).get(field)
        if value is None:
            value = sections.get("upstream", {}).get(field)
    if value is None or value in {"", "null", "~"}:
        raise KeyError(f"ImageMagick manifest field is not set: {field}")
    return value


def libheif_manifest_version(path: Path = DEFAULT_DEPENDENCIES) -> str:
    return dependency_value("libheif", "version", path)


def parse_libheif_config_version(config_path: Path) -> str:
    return parse_config_version(config_path.read_text(encoding="utf-8"), str(config_path))


def parse_config_value(text: str, section_name: str, label: str) -> str:
    in_section = False
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        if stripped == f"[{section_name}]":
            in_section = True
            continue
        if not in_section:
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            break
        return stripped
    raise ValueError(f"{label} [{section_name}] section not found")


def parse_config_version(text: str, label: str) -> str:
    value = parse_config_value(text, "VERSION", label)
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)+", value):
        raise ValueError(f"invalid version in {label}: {value}")
    return value


def parse_libheif_cmake_version_text(text: str, label: str) -> str:
    match = re.search(
        r"project\s*\(\s*libheif\b[^)]*?\bVERSION\s+([0-9]+(?:\.[0-9]+)+)",
        text,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if match is None:
        raise ValueError(f"libheif project VERSION not found in {label}")
    return match.group(1)


def parse_libheif_cmake_version(cmake_path: Path) -> str:
    return parse_libheif_cmake_version_text(cmake_path.read_text(encoding="utf-8"), str(cmake_path))


def git_metadata(source_root: Path) -> tuple[str | None, str | None]:
    if not (source_root / ".git").exists():
        return None, None
    try:
        commit = subprocess.check_output(
            ["git", "-C", str(source_root), "rev-parse", "HEAD"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        subject = subprocess.check_output(
            ["git", "-C", str(source_root), "log", "-1", "--format=%s"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
    except (OSError, subprocess.CalledProcessError):
        return None, None
    return commit, subject


def inspect_libheif_source(source_root: Path, expected_version: str | None = None) -> JsonObject:
    resolved_root = source_root.resolve()
    cmake_path = resolved_root / "CMakeLists.txt"
    if not cmake_path.is_file():
        raise ValueError(f"libheif CMakeLists.txt not found: {cmake_path}")
    cmake_version = parse_libheif_cmake_version(cmake_path)

    config_path = resolved_root / ".ImageMagick" / "Config.txt"
    config_version = parse_libheif_config_version(config_path) if config_path.is_file() else None
    if config_version is not None and config_version != cmake_version:
        raise ValueError(
            "libheif version mismatch: "
            f"{config_path} reports {config_version}, {cmake_path} reports {cmake_version}"
        )

    version = cmake_version
    if expected_version is not None and version != expected_version:
        raise ValueError(
            f"libheif version mismatch: expected {expected_version}, {resolved_root} reports {version}"
        )

    commit, subject = git_metadata(resolved_root)
    return {
        "schema_version": 1,
        "source_root": str(resolved_root),
        "version": version,
        "reported_by": ["cmake", "config.txt"] if config_version is not None else ["cmake"],
        "cmake_version": cmake_version,
        "config_version": config_version,
        "git_commit": commit,
        "commit_subject": subject,
        "commit_subject_mentions_version": version in subject if subject else None,
        "expected_version": expected_version,
        "matches_expected": expected_version is None or version == expected_version,
    }
