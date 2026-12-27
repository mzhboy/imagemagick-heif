#!/usr/bin/env python3
"""Resolve a single upstream version and publish a complete runtime release."""

import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import quote
from urllib.request import urlopen


TARGETS = (
    "linux-x86_64-glibc", "linux-arm64-glibc",
    "linux-x86_64-musl", "linux-arm64-musl",
    "windows-x86_64", "windows-arm64",
)
VARIANTS = ("Q8", "Q16", "Q16-HDRI")
KINDS = ("static-cli", "shared-runtime")


def expected_assets(version):
    names = set()
    for target in TARGETS:
        for variant in VARIANTS:
            for kind in KINDS:
                suffix = "static" if kind == "static-cli" else kind
                name = f"ImageMagick-{version}-{variant}-{target}-{suffix}.tar.gz"
                names.update((name, name + ".sha256"))
    return names


def github_api(endpoint, missing_ok=False):
    result = subprocess.run(
        ["gh", "api", endpoint], text=True, capture_output=True, check=False
    )
    if result.returncode:
        if missing_ok and "(HTTP 404)" in result.stderr:
            return None
        raise RuntimeError(result.stderr)
    return json.loads(result.stdout)


def get_release(tag):
    repository = os.environ["GITHUB_REPOSITORY"]
    return github_api(
        f"repos/{repository}/releases/tags/{quote(tag, safe='')}", missing_ok=True
    )


def prepare():
    upstream = github_api("repos/ImageMagick/ImageMagick/releases/latest")
    version = upstream["tag_name"]
    if not re.fullmatch(r"\d+\.\d+\.\d+-\d+", version):
        raise ValueError(f"Unexpected upstream version {version!r}")
    timestamp = datetime.datetime.fromisoformat(
        upstream["published_at"].replace("Z", "+00:00")
    ).strftime("%Y%m%dT%H%M%SZ")
    dependencies = json.loads(Path("scripts/dependencies.lock.json").read_text())
    x265 = dependencies["x265"]["version"]
    tag = f"{version}_heif+x265-{x265}_{timestamp}_{os.environ['GITHUB_SHA'][:7]}"
    source_name = f"ImageMagick-{version}.tar.xz"
    source = next(asset for asset in upstream["assets"] if asset["name"] == source_name)
    source_url = source["browser_download_url"]
    # GitHub supplies a SHA-256 digest for current assets. Older releases need hashing.
    digest = source.get("digest") or ""
    if digest.startswith("sha256:"):
        checksum = digest.removeprefix("sha256:")
    else:
        checksum_hash = hashlib.sha256()
        with urlopen(source_url, timeout=120) as response:
            for chunk in iter(lambda: response.read(1024 * 1024), b""):
                checksum_hash.update(chunk)
        checksum = checksum_hash.hexdigest()
    if not re.fullmatch(r"[0-9a-f]{64}", checksum):
        raise ValueError("Invalid ImageMagick source checksum")
    existing = get_release(tag)
    complete = existing and not existing["draft"] and expected_assets(version).issubset(
        asset["name"] for asset in existing["assets"] if asset["size"] > 0
    )
    build = os.environ["GITHUB_EVENT_NAME"] == "pull_request" or not complete
    values = dict(
        version=version, tag=tag, source_url=source_url,
        source_sha256=checksum, build=str(build).lower(),
    )
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        for key, value in values.items():
            output.write(f"{key}={value}\n")
    print(json.dumps(values, indent=2))


def publish():
    version = os.environ["IMAGEMAGICK_VERSION"]
    tag = os.environ["RELEASE_TAG"]
    distribution = Path("dist")
    expected = expected_assets(version)
    actual = {path.name for path in distribution.iterdir() if path.is_file()}
    if actual != expected:
        raise ValueError(
            f"Release asset mismatch. Missing {sorted(expected - actual)}. "
            f"Unexpected {sorted(actual - expected)}."
        )
    for path in distribution.glob("*.tar.gz"):
        checksum = hashlib.sha256(path.read_bytes()).hexdigest()
        recorded = path.with_name(path.name + ".sha256").read_text().split()
        if recorded != [checksum, path.name] or path.stat().st_size == 0:
            raise ValueError(f"Invalid checksum for {path.name}")
    repository = os.environ["GITHUB_REPOSITORY"]
    command = ["gh", "release"]
    common = ["--repo", repository]
    if get_release(tag) is None:
        notes = (
            f"ImageMagick {version} with HEIC encoding through libheif and x265.\n\n"
            "Q8, Q16, and Q16-HDRI static CLI and shared runtime packages for "
            "Linux x86_64/arm64 with glibc/musl and Windows x86_64/arm64.\n\n"
            "Each archive includes runtime configuration, required non-system "
            "libraries, license notices, and RUNTIME.txt with usage and dependencies. "
            "Verify downloads with their accompanying SHA-256 files.\n"
        )
        with tempfile.TemporaryDirectory() as temporary:
            notes_file = Path(temporary) / "notes.md"
            notes_file.write_text(notes, encoding="utf-8")
            subprocess.run(command + [
                "create", tag, *common, "--draft", "--target", os.environ["GITHUB_SHA"],
                "--title", f"ImageMagick {version} with HEIF encoding",
                "--notes-file", str(notes_file),
            ], check=True)
    # An interrupted upload leaves a draft. Re-running replaces its partial asset set.
    subprocess.run(command + [
        "upload", tag, *common, "--clobber",
        *(str(distribution / name) for name in sorted(expected)),
    ], check=True)
    release = get_release(tag)
    uploaded = {asset["name"]: asset["size"] for asset in release["assets"]}
    for name in expected:
        if uploaded.get(name) != (distribution / name).stat().st_size:
            raise ValueError(f"Uploaded asset has an unexpected size for {name}")
    subprocess.run(command + ["edit", tag, *common, "--draft=false", "--latest"], check=True)


if __name__ == "__main__":
    {"prepare": prepare, "publish": publish}[sys.argv[1]]()
