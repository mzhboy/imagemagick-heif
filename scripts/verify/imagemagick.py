#!/usr/bin/env python3
"""Shared ImageMagick invocation and output parsing helpers."""

from __future__ import annotations

import os
import re
import subprocess
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path

type MagickEnvironment = dict[str, str]

_MAGICK_ENV_VARIABLES = (
    "MAGICK_HOME",
    "MAGICK_CONFIGURE_PATH",
    "MAGICK_CODER_MODULE_PATH",
    "MAGICK_FILTER_MODULE_PATH",
)


@dataclass(frozen=True)
class CommandResult:
    ok: bool
    detail: str
    stdout: str
    stderr: str
    returncode: int | None


@dataclass(frozen=True)
class ImageIdentification:
    ok: bool
    detail: str
    format: str
    dimensions: str


@dataclass(frozen=True)
class VersionInfo:
    output: str
    version_line: str
    quantum: str | None
    zero_configuration: bool
    delegates: frozenset[str]


@dataclass(frozen=True)
class FormatCapability:
    read: bool
    write: bool


def clean_environment(extra_removals: Iterable[str] = ()) -> MagickEnvironment:
    env = os.environ.copy()
    for name in (*_MAGICK_ENV_VARIABLES, *extra_removals):
        env.pop(name, None)
    return env


def run(binary: Path, *args: str, timeout: int = 180) -> CommandResult:
    try:
        result = subprocess.run(
            [str(binary), *args],
            text=True,
            capture_output=True,
            env=clean_environment(),
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        detail = f"Timed out after {timeout}s: {binary} {' '.join(args)}"
        return CommandResult(False, detail, "", detail, None)
    except OSError as error:
        detail = f"Could not run {binary}: {error}"
        return CommandResult(False, detail, "", detail, None)
    detail = (result.stdout + result.stderr).strip()
    return CommandResult(result.returncode == 0, detail, result.stdout, result.stderr, result.returncode)


def identify(binary: Path, path: Path, *, use_last: bool = False) -> ImageIdentification:
    result = run(binary, "identify", "-format", "%m %wx%h\n", str(path))
    if not result.ok:
        return ImageIdentification(False, result.detail, "", "")
    lines = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    selected = lines[-1] if use_last and lines else (lines[0] if lines else "")
    match = re.match(r"^(\S+)\s+(\d+x\d+)$", selected)
    if match is None:
        return ImageIdentification(False, result.detail, "", "")
    return ImageIdentification(True, result.detail, match.group(1).upper(), match.group(2))


def identify_property(binary: Path, path: Path, expression: str) -> CommandResult:
    return run(binary, "identify", "-format", expression, str(path))


def identify_frames(binary: Path, path: Path) -> tuple[bool, list[int], str]:
    result = identify_property(binary, path, "%n\n")
    if not result.ok:
        return False, [], result.detail
    try:
        frames = [int(line.strip()) for line in result.stdout.splitlines() if line.strip()]
    except ValueError:
        return False, [], result.detail
    return bool(frames), frames, result.detail


def parse_quantum(version_output: str) -> str | None:
    match = re.search(r"\b(Q8|Q16-HDRI|Q16)\b", version_output)
    return match.group(1) if match else None


def parse_version_output(version_output: str) -> VersionInfo:
    version_line = next((line.strip() for line in version_output.splitlines() if line.strip()), "")
    delegates: set[str] = set()
    for line in version_output.splitlines():
        match = re.match(r"^\s*Delegates[^:]*:\s*(.*)$", line, flags=re.IGNORECASE)
        if match:
            delegates.update(name.lower() for name in match.group(1).split())
    return VersionInfo(
        output=version_output,
        version_line=version_line,
        quantum=parse_quantum(version_output),
        zero_configuration=bool(re.search(r"\bZero-configuration\b", version_output, re.IGNORECASE)),
        delegates=frozenset(delegates),
    )


def parse_format_listing(listing: str) -> dict[str, FormatCapability]:
    advertised: dict[str, FormatCapability] = {}
    for line in listing.splitlines():
        fields = line.strip().split()
        if not fields:
            continue
        name = fields[0].rstrip("*").upper()
        flags = fields[1] if len(fields) > 1 else ""
        if re.fullmatch(r"[r-][w-][+-]", flags):
            advertised[name] = FormatCapability(read=flags[0] == "r", write=flags[1] == "w")
    return advertised
