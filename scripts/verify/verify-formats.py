#!/usr/bin/env python3
"""Exercise basic read/write paths against a built magick executable."""

from __future__ import annotations

import argparse
import json
import subprocess
import tempfile
from pathlib import Path


FORMATS = ("png", "jpg", "tiff", "webp")


def run(binary: Path, *args: str) -> tuple[bool, str]:
    result = subprocess.run([str(binary), *args], text=True, capture_output=True)
    return result.returncode == 0, (result.stdout + result.stderr).strip()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if not args.binary.is_file():
        raise SystemExit(f"Binary not found: {args.binary}")

    report = {"binary": str(args.binary), "formats": {}}
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        source = root / "source.png"
        ok, detail = run(args.binary, "-size", "32x32", "gradient:red-blue", str(source))
        if not ok:
            raise SystemExit(f"Could not create PNG fixture: {detail}")
        for extension in FORMATS:
            output = root / f"output.{extension}"
            write_ok, write_detail = run(args.binary, str(source), str(output))
            read_ok, read_detail = run(args.binary, "identify", str(output)) if write_ok else (False, "write failed")
            report["formats"][extension] = {
                "write": write_ok,
                "read": read_ok,
                "write_detail": write_detail,
                "read_detail": read_detail,
            }
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, sort_keys=True))
    failed = [name for name, result in report["formats"].items() if not result["write"] or not result["read"]]
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
