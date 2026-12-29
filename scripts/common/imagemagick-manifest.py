#!/usr/bin/env python3
"""Read scalar values from the repository's ImageMagick manifest."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.manifests import imagemagick_value, load_imagemagick_sections


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("manifest", type=Path)
    parser.add_argument("field", nargs="?")
    parser.add_argument("--json", action="store_true", help="Print all parsed manifest sections as JSON")
    args = parser.parse_args()

    if args.json:
        print(json.dumps(load_imagemagick_sections(args.manifest), indent=2, sort_keys=True))
        return 0
    if not args.field:
        parser.error("field is required unless --json is used")
    try:
        value = imagemagick_value(args.field, args.manifest)
    except KeyError as error:
        print(error.args[0], file=sys.stderr)
        return 2
    print(value)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
