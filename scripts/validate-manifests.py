#!/usr/bin/env python3
"""Perform dependency-free structural checks on the repository manifests."""

from __future__ import annotations

import re
import sys
from pathlib import Path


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
