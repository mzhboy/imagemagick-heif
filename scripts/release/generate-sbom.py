#!/usr/bin/env python3
"""Generate a best-effort SPDX 2.3 SBOM from the repository manifests."""

from __future__ import annotations

import argparse
import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
PROJECT_URL = "https://github.com/mzhboy/imagemagick-heif"


def load_dependencies(path: Path) -> dict[str, dict[str, str]]:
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


def load_licenses(path: Path) -> dict[str, str]:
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


def load_imagemagick(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or ":" not in line:
            continue
        key, value = line.split(":", 1)
        key = key.strip()
        if key in {"version", "ref", "source_url", "source_sha256"} and key not in values:
            values[key] = value.strip().strip('"').strip("'")
    return values


def spdx_id(name: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9.-]", "-", name)
    return f"SPDXRef-Package-{cleaned}"


def build_sbom(tag: str, created: str) -> dict[str, object]:
    dependencies = load_dependencies(ROOT / "manifests/dependencies.yml")
    licenses = load_licenses(ROOT / "manifests/licenses.yml")
    imagemagick = load_imagemagick(ROOT / "manifests/imagemagick.yml")

    packages: list[dict[str, object]] = []
    describes: list[str] = []

    imagemagick_package = {
        "name": "ImageMagick",
        "SPDXID": spdx_id("ImageMagick"),
        "versionInfo": imagemagick.get("version", "NOASSERTION"),
        "downloadLocation": imagemagick.get("source_url", "NOASSERTION"),
        "filesAnalyzed": False,
        "licenseConcluded": licenses.get("imagemagick", "NOASSERTION"),
        "licenseDeclared": licenses.get("imagemagick", "NOASSERTION"),
        "copyrightText": "NOASSERTION",
        "comment": "Pinned ImageMagick source revision: " + imagemagick.get("ref", "unknown"),
    }
    packages.append(imagemagick_package)
    describes.append(imagemagick_package["SPDXID"])

    for name in sorted(dependencies):
        entry = dependencies[name]
        license_expression = licenses.get(name) or entry.get("license") or "NOASSERTION"
        package = {
            "name": name,
            "SPDXID": spdx_id(name),
            "versionInfo": entry.get("version", "NOASSERTION"),
            "downloadLocation": entry.get("source_url", "NOASSERTION"),
            "filesAnalyzed": False,
            "licenseConcluded": license_expression,
            "licenseDeclared": license_expression,
            "copyrightText": "NOASSERTION",
            "comment": "Best-effort inventory entry; verify upstream license files for redistribution.",
        }
        if entry.get("repository"):
            package["homepage"] = entry["repository"]
        packages.append(package)
        describes.append(package["SPDXID"])

    return {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": "imagemagick-static",
        "documentNamespace": f"{PROJECT_URL}/sbom/{tag}",
        "creationInfo": {
            "created": created,
            "creators": ["Tool: imagemagick-static/scripts/release/generate-sbom.py"],
        },
        "documentDescribes": describes,
        "packages": packages,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--tag", default=os.environ.get("RELEASE_TAG") or os.environ.get("GITHUB_RUN_ID") or "local")
    parser.add_argument("--created", default=None)
    args = parser.parse_args()

    created = args.created or datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    document = build_sbom(args.tag, created)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
