#!/usr/bin/env python3
"""Cross-platform filesystem, hashing, and JSON helpers."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

type JsonObject = dict[str, object]


def sha256_file(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def read_json(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8"))


def read_json_object(path: Path) -> JsonObject:
    value = read_json(path)
    if not isinstance(value, dict):
        raise ValueError(f"expected a JSON object in {path}")
    return value


def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def walk_named_files(root: Path, filename: str) -> list[Path]:
    matches: list[Path] = []
    if not root.is_dir():
        return matches
    for directory, dirnames, filenames in root.walk():
        dirnames.sort()
        if filename in filenames:
            matches.append(directory / filename)
    return matches


def find_one_named_file(root: Path, filename: str) -> Path:
    matches = walk_named_files(root, filename)
    if len(matches) != 1:
        raise FileNotFoundError(f"expected one {filename} under {root}, found {len(matches)}")
    return matches[0]
