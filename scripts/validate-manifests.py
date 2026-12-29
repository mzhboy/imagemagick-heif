#!/usr/bin/env python3
"""Perform dependency-free structural checks on the repository manifests."""

from __future__ import annotations

import re
import sys
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.manifests import load_dependencies, load_imagemagick_sections


ROOT = Path(__file__).resolve().parents[1]
REQUIRED = (
    ROOT / "manifests/imagemagick.yml",
    ROOT / "manifests/dependencies.yml",
    ROOT / "manifests/platforms.yml",
    ROOT / "manifests/formats.yml",
    ROOT / "manifests/licenses.yml",
    ROOT / "manifests/build-options.yml",
)


def main() -> int:
    errors: list[str] = []
    for path in REQUIRED:
        if not path.is_file():
            errors.append(f"missing manifest: {path}")
        elif "schema_version:" not in path.read_text(encoding="utf-8"):
            errors.append(f"manifest has no schema_version: {path}")
    platform_text = (ROOT / "manifests/platforms.yml").read_text(encoding="utf-8")
    if len(re.findall(r"^  - platform:", platform_text, flags=re.MULTILINE)) != 12:
        errors.append("platform matrix must contain 12 targets")

    imagemagick = load_imagemagick_sections(ROOT / "manifests/imagemagick.yml")
    upstream = imagemagick.get("upstream", {})
    for key in ("version", "ref", "source_url", "source_sha256"):
        if not upstream.get(key):
            errors.append(f"ImageMagick manifest is missing upstream.{key}")
    if not re.fullmatch(r"7\.\d+\.\d+-\d+", upstream.get("version", "")):
        errors.append("ImageMagick manifest version must be a stable 7.x.y-n tag")
    if not re.fullmatch(r"[0-9a-f]{64}", upstream.get("source_sha256", "")):
        errors.append("ImageMagick manifest upstream.source_sha256 must be a SHA-256 digest")
    windows = imagemagick.get("windows", {})
    for key in ("configure_release", "dependencies_release", "dependencies_ref"):
        if not windows.get(key):
            errors.append(f"ImageMagick manifest is missing windows.{key}")
    if not re.fullmatch(r"[0-9a-f]{40}", windows.get("dependencies_ref", "")):
        errors.append("ImageMagick manifest windows.dependencies_ref must be a commit SHA")

    dependencies = load_dependencies(ROOT / "manifests/dependencies.yml")
    if "libheif" not in dependencies:
        errors.append("dependency manifest is missing libheif")
    for name, entry in dependencies.items():
        for key in ("version", "repository", "source_url", "sha256"):
            if not entry.get(key):
                errors.append(f"dependency {name} is missing {key}")
        if not re.fullmatch(r"[0-9a-f]{64}", entry.get("sha256", "")):
            errors.append(f"dependency {name} sha256 must be a SHA-256 digest")
        if name != "x265" and not re.fullmatch(r"[0-9a-f]{40}", entry.get("source_commit", "")):
            errors.append(f"dependency {name} must record a 40-character source_commit from ImageMagick")

    for script in (ROOT / "scripts").rglob("*.sh"):
        if not script.read_text(encoding="utf-8").startswith("#!/usr/bin/env bash"):
            errors.append(f"shell script has no bash shebang: {script}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print("Manifest and script structure validation passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
