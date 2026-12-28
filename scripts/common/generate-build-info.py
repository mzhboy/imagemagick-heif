#!/usr/bin/env python3
"""Generate a deterministic build information document from explicit inputs."""

from __future__ import annotations

import argparse
import json
import os
import platform
import subprocess
from datetime import datetime, timezone
from pathlib import Path


def command_output(command: list[str]) -> str | None:
    try:
        return subprocess.check_output(command, text=True, stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.CalledProcessError):
        return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--binary", type=Path)
    parser.add_argument("--platform", required=True)
    parser.add_argument("--quantum", required=True, choices=["Q8", "Q16", "Q16-HDRI"])
    parser.add_argument("--source-revision", default=os.environ.get("IMAGEMAGICK_SOURCE_REVISION"))
    args = parser.parse_args()

    args.output.parent.mkdir(parents=True, exist_ok=True)
    data = {
        "schema_version": 1,
        "generated_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "project": "imagemagick-static",
        "platform": args.platform,
        "quantum": {
            "name": args.quantum,
            "depth": 8 if args.quantum == "Q8" else 16,
            "hdri": args.quantum == "Q16-HDRI",
        },
        "source": {
            "imagemagick_revision": args.source_revision,
        },
        "host": {
            "system": platform.system(),
            "machine": platform.machine(),
            "python": platform.python_version(),
            "compiler": platform.python_compiler(),
            "cc": command_output(["cc", "--version"]),
        },
    }
    if args.binary:
        data["binary"] = {
            "path": str(args.binary),
            "size": args.binary.stat().st_size,
        }
    args.output.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
