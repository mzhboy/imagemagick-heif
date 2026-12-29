#!/usr/bin/env python3
"""Read pinned dependency fields from the repository's simple YAML manifest."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.manifests import load_dependencies


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--json", action="store_true", help="Print all dependency entries as JSON")
    parser.add_argument("dependency", nargs="?")
    parser.add_argument("field", nargs="?")
    args = parser.parse_args()

    dependencies = load_dependencies(args.manifest)
    if args.json:
        print(json.dumps(dependencies, indent=2, sort_keys=True))
        return 0
    if not args.dependency or not args.field:
        parser.error("dependency and field are required unless --json is used")
    entry = dependencies.get(args.dependency)
    if entry is None:
        print(f"Dependency not found: {args.dependency}", file=sys.stderr)
        return 2
    value = entry.get(args.field)
    if value is None or value in {"", "null", "~"}:
        print(f"Field {args.field} is not set for dependency {args.dependency}", file=sys.stderr)
        return 2
    print(value)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
