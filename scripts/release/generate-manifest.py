#!/usr/bin/env python3
"""Create a release manifest from build-info JSON files and packaged artifacts."""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.files import sha256_file, write_json


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--imagemagick-version", required=True)
    parser.add_argument("--libheif-version", required=True)
    parser.add_argument("--x265-version", required=True)
    parser.add_argument("--artifact", action="append", default=[], type=Path)
    parser.add_argument("--build-info", action="append", default=[], type=Path)
    parser.add_argument("--prerelease", action="store_true")
    args = parser.parse_args()

    artifacts = {}
    for artifact in args.artifact:
        matching_info = next((path for path in args.build_info if Path(path).stem == artifact.stem), None)
        build_info = json.loads(Path(matching_info).read_text(encoding="utf-8")) if matching_info else {}
        artifacts[artifact.name] = {
            "filename": artifact.name,
            "sha256": sha256_file(artifact),
            "tested": bool(build_info.get("tested", False)),
            "build_info": build_info,
        }
    manifest = {
        "project": "imagemagick-static",
        "schema_version": 1,
        "imagemagick": {"version": args.imagemagick_version},
        "libheif": {"version": args.libheif_version},
        "x265": {"version": args.x265_version},
        "release": {
            "tag": args.tag,
            "timestamp": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
            "prerelease": args.prerelease,
        },
        "artifacts": artifacts,
    }
    write_json(args.output, manifest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
