#!/usr/bin/env python3
"""Report codec names exposed by ImageMagick without treating names as proof of support."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    result = subprocess.run([str(args.binary), "-list", "format"], text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(result.stderr.strip() or "magick -list format failed")
    names = {"AVIF": False, "HEIC": False, "HEIF": False, "JXL": False, "WEBP": False}
    for line in result.stdout.splitlines():
        format_name = line.strip().split(None, 1)[0].rstrip("*") if line.strip() else ""
        for name in names:
            if re.fullmatch(name, format_name, flags=re.IGNORECASE):
                names[name] = True
    report = {"binary": str(args.binary), "advertised_formats": names, "capability_note": "Read/write capability requires fixture tests."}
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
