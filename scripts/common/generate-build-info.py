#!/usr/bin/env python3
"""Generate a deterministic build information document from explicit inputs."""

from __future__ import annotations

import argparse
import hashlib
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


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--binary", type=Path)
    parser.add_argument("--platform", required=True)
    parser.add_argument("--quantum", required=True, choices=["Q8", "Q16", "Q16-HDRI"])
    parser.add_argument("--architecture", choices=["x86_64", "arm64"])
    parser.add_argument("--build-architecture")
    parser.add_argument("--target-os", default="linux")
    parser.add_argument("--target-libc", default="musl")
    parser.add_argument("--target-triple")
    parser.add_argument("--source-revision", default=os.environ.get("IMAGEMAGICK_SOURCE_REVISION"))
    parser.add_argument("--source-url")
    parser.add_argument("--source-sha256")
    parser.add_argument("--compiler-version")
    parser.add_argument("--cxx-version")
    parser.add_argument("--linker-version")
    parser.add_argument("--cmake-version")
    parser.add_argument("--make-version")
    parser.add_argument("--libc-version")
    parser.add_argument("--dependencies-json", type=Path)
    parser.add_argument("--version-output", type=Path)
    parser.add_argument("--configure-output", type=Path)
    parser.add_argument("--static-linked", action="store_true")
    parser.add_argument("--debug-info", action="store_true")
    parser.add_argument("--tested", action="store_true")
    args = parser.parse_args()

    args.output.parent.mkdir(parents=True, exist_ok=True)
    data = {
        "schema_version": 1,
        "generated_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "project": "imagemagick-static",
        "platform": args.platform,
        "architecture": args.architecture,
        "target": {
            "build_architecture": args.build_architecture,
            "architecture": args.architecture,
            "os": args.target_os,
            "libc": args.target_libc,
            "triple": args.target_triple,
        },
        "quantum": {
            "name": args.quantum,
            "depth": 8 if args.quantum == "Q8" else 16,
            "hdri": args.quantum == "Q16-HDRI",
        },
        "source": {
            "imagemagick_revision": args.source_revision,
            "source_url": args.source_url,
            "sha256": args.source_sha256,
        },
        "toolchain": {
            "cc": args.compiler_version or command_output(["cc", "--version"]),
            "cxx": args.cxx_version or command_output(["c++", "--version"]),
            "ld": args.linker_version or command_output(["ld", "--version"]),
            "cmake": args.cmake_version or command_output(["cmake", "--version"]),
            "make": args.make_version or command_output(["make", "--version"]),
            "libc_version": args.libc_version,
            "host_python": platform.python_version(),
        },
        "host": {
            "system": platform.system(),
            "machine": platform.machine(),
            "python": platform.python_version(),
            "compiler": platform.python_compiler(),
        },
        "tested": args.tested,
    }
    if args.dependencies_json:
        data["dependencies"] = json.loads(args.dependencies_json.read_text(encoding="utf-8"))
    if args.version_output and args.version_output.is_file():
        data["self_reported_version"] = args.version_output.read_text(encoding="utf-8").strip()
    if args.configure_output and args.configure_output.is_file():
        data["self_reported_configure"] = args.configure_output.read_text(encoding="utf-8").strip()
    if args.binary:
        data["binary"] = {
            "path": str(args.binary),
            "size": args.binary.stat().st_size,
            "sha256": file_sha256(args.binary),
            "static_linked": args.static_linked,
            "debug_info": args.debug_info,
        }
    args.output.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
