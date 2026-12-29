#!/usr/bin/env python3
"""Inspect and validate libheif source version metadata."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.files import write_json
from common.manifests import inspect_libheif_source


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("source_root", type=Path)
    parser.add_argument("--expected-version")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()

    try:
        report = inspect_libheif_source(args.source_root, args.expected_version)
    except ValueError as error:
        print(f"libheif version validation failed: {error}", file=sys.stderr)
        return 1

    if args.output:
        write_json(args.output, report)
    if not args.quiet:
        print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
