#!/usr/bin/env python3
"""Read pinned dependency fields from the repository's simple YAML manifest."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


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
