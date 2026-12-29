#!/usr/bin/env python3
"""Detect new stable ImageMagick 7.x releases and update pinned manifests."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import sys
import tarfile
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from common.files import write_json
from common.manifests import (
    imagemagick_value,
    load_dependencies,
    parse_config_version,
    parse_libheif_cmake_version_text,
)

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_IMAGEMAGICK_MANIFEST = ROOT / "manifests" / "imagemagick.yml"
DEFAULT_DEPENDENCY_MANIFEST = ROOT / "manifests" / "dependencies.yml"

IMAGEMAGICK_REPOSITORY = "ImageMagick/ImageMagick"
DEPENDENCIES_REPOSITORY = "ImageMagick/Dependencies"
IMAGEMAGICK_TAG_PATTERN = re.compile(r"^7\.(\d+)\.(\d+)-(\d+)$")
SHA256_PATTERN = re.compile(r"^[0-9a-f]{64}$")
COMMIT_PATTERN = re.compile(r"^[0-9a-f]{40}$")

DEPENDENCY_REPOSITORIES: dict[str, str] = {
    "zlib": "zlib",
    "libjpeg-turbo": "jpeg-turbo",
    "libpng": "png",
    "libtiff": "tiff",
    "libwebp": "webp",
    "zstd": "zstd",
    "libde265": "de265",
    "libheif": "heif",
    "aom": "aom",
    "lcms2": "lcms",
    "brotli": "brotli",
    "highway": "highway",
    "libjxl": "jpeg-xl",
    "libraw": "raw",
    "openjpeg": "openjpeg",
}

INDEPENDENT_DEPENDENCIES = frozenset({"x265"})


class UpdateError(RuntimeError):
    """Raised when upstream metadata cannot be resolved safely."""


def image_magick_version_key(tag: str) -> tuple[int, int, int, int]:
    match = IMAGEMAGICK_TAG_PATTERN.fullmatch(tag)
    if match is None:
        raise UpdateError(f"unsupported ImageMagick tag (expected stable 7.x.y-n): {tag}")
    return (7, int(match.group(1)), int(match.group(2)), int(match.group(3)))


class GitHubClient:
    def __init__(self, api_base: str, token: str | None) -> None:
        self.api_base = api_base.rstrip("/")
        self.headers = {
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "imagemagick-heif-updater",
        }
        if token:
            self.headers["Authorization"] = f"Bearer {token}"

    def _request_bytes(self, url: str, timeout: int = 60) -> bytes:
        for attempt in range(3):
            request = urllib.request.Request(url, headers=self.headers)
            try:
                with urllib.request.urlopen(request, timeout=timeout) as response:
                    return response.read()
            except urllib.error.HTTPError as error:
                if error.code in {429, 500, 502, 503, 504} and attempt < 2:
                    time.sleep(2**attempt)
                    continue
                raise UpdateError(f"GitHub request failed with HTTP {error.code}: {url}") from error
            except (urllib.error.URLError, TimeoutError, OSError) as error:
                if attempt < 2:
                    time.sleep(2**attempt)
                    continue
                raise UpdateError(f"GitHub request failed: {url}: {error}") from error
        raise AssertionError("unreachable")

    def get_json(self, path: str) -> object:
        url = f"{self.api_base}/{path.lstrip('/')}"
        try:
            return json.loads(self._request_bytes(url).decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as error:
            raise UpdateError(f"invalid JSON response from {url}: {error}") from error

    def get_repo_text(self, repository: str, path: str, ref: str) -> str:
        quoted_path = urllib.parse.quote(path, safe="/")
        quoted_ref = urllib.parse.quote(ref, safe="")
        data = self.get_json(f"repos/{repository}/contents/{quoted_path}?ref={quoted_ref}")
        if not isinstance(data, dict) or data.get("encoding") != "base64":
            raise UpdateError(f"unexpected contents response for {repository}:{path}@{ref}")
        content = data.get("content")
        if not isinstance(content, str):
            raise UpdateError(f"missing base64 content for {repository}:{path}@{ref}")
        try:
            return base64.b64decode(content).decode("utf-8")
        except (ValueError, UnicodeDecodeError) as error:
            raise UpdateError(f"could not decode {repository}:{path}@{ref}: {error}") from error


def download_and_hash(url: str, destination: Path) -> str:
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(f"{destination.name}.partial")
    for attempt in range(3):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "imagemagick-heif-updater"})
            hasher = hashlib.sha256()
            with urllib.request.urlopen(request, timeout=300) as response, partial.open("wb") as stream:
                while chunk := response.read(1024 * 1024):
                    stream.write(chunk)
                    hasher.update(chunk)
            if partial.stat().st_size == 0:
                raise UpdateError(f"downloaded source archive is empty: {url}")
            partial.replace(destination)
            return hasher.hexdigest()
        except UpdateError:
            partial.unlink(missing_ok=True)
            raise
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            partial.unlink(missing_ok=True)
            if attempt < 2:
                time.sleep(2**attempt)
                continue
            raise UpdateError(f"could not download {url}: {error}") from error
    raise AssertionError("unreachable")


def verify_tar_archive(path: Path, label: str, required_basename: str | None = None) -> None:
    try:
        with tarfile.open(path, "r:*") as archive:
            members = archive.getmembers()
    except (tarfile.TarError, OSError) as error:
        raise UpdateError(f"invalid source archive for {label}: {error}") from error
    files = [member for member in members if member.isfile()]
    if not files:
        raise UpdateError(f"source archive for {label} contains no regular files")
    if required_basename and not any(Path(member.name).name == required_basename for member in files):
        raise UpdateError(f"source archive for {label} has no {required_basename} file")


def latest_stable_7x(client: GitHubClient) -> str:
    best_tag: str | None = None
    best_key: tuple[int, int, int, int] | None = None
    for page in range(1, 4):
        releases = client.get_json(
            f"repos/{IMAGEMAGICK_REPOSITORY}/releases?per_page=100&page={page}"
        )
        if not isinstance(releases, list):
            raise UpdateError("GitHub releases response is not a list")
        if not releases:
            break
        for release in releases:
            if not isinstance(release, dict) or release.get("draft") or release.get("prerelease"):
                continue
            tag = str(release.get("tag_name", ""))
            if IMAGEMAGICK_TAG_PATTERN.fullmatch(tag) is None:
                continue
            key = image_magick_version_key(tag)
            if best_key is None or key > best_key:
                best_key = key
                best_tag = tag
        if len(releases) < 100:
            break
    if best_tag is None:
        raise UpdateError("no stable ImageMagick 7.x release was found")
    return best_tag


def parse_download_release(script: str, function_name: str, label: str) -> str:
    matches = re.findall(rf"{function_name}\s+\"([^\"]+)\"", script)
    if not matches:
        raise UpdateError(f"could not resolve {function_name} release from {label}")
    return matches[-1]


def get_first_repo_text(
    client: GitHubClient,
    repository: str,
    ref: str,
    paths: tuple[str, ...],
    label: str,
) -> tuple[str, str]:
    failures: list[str] = []
    for path in paths:
        try:
            return path, client.get_repo_text(repository, path, ref)
        except UpdateError as error:
            failures.append(str(error))
    raise UpdateError(f"could not read {label} from {repository}@{ref}: {'; '.join(failures)}")


def resolve_commit(client: GitHubClient, repository: str, ref: str) -> str:
    quoted_ref = urllib.parse.quote(ref, safe="")
    data = client.get_json(f"repos/{repository}/commits/{quoted_ref}")
    if not isinstance(data, dict):
        raise UpdateError(f"unexpected commit response for {repository}@{ref}")
    commit = str(data.get("sha", ""))
    if COMMIT_PATTERN.fullmatch(commit) is None:
        raise UpdateError(f"invalid commit SHA resolved for {repository}@{ref}: {commit}")
    return commit


def parse_clone_dependencies(script: str) -> dict[str, str]:
    commits: dict[str, str] = {}
    for match in re.finditer(
        r"^\s*clone\s+'([^']+)'\s+'([0-9a-f]{40})'\s*$",
        script,
        flags=re.MULTILINE,
    ):
        commits[match.group(1)] = match.group(2)
    return commits


def update_imagemagick_manifest_text(
    text: str,
    upstream_updates: dict[str, str],
    windows_updates: dict[str, str],
) -> str:
    lines = text.splitlines()
    for key, value in upstream_updates.items():
        set_section_value(lines, "upstream", key, value)
    for key, value in windows_updates.items():
        set_section_value(lines, "windows", key, value)
    return "\n".join(lines) + "\n"


def section_bounds(lines: list[str], section: str) -> tuple[int, int] | None:
    start: int | None = None
    for index, line in enumerate(lines):
        if line == f"{section}:":
            start = index
            break
    if start is None:
        return None
    end = len(lines)
    for index in range(start + 1, len(lines)):
        if lines[index] and not lines[index].startswith(" "):
            end = index
            break
    return start, end


def ensure_section(lines: list[str], section: str) -> None:
    if section_bounds(lines, section) is not None:
        return
    insert_at = len(lines)
    for index, line in enumerate(lines):
        if line == "build:":
            insert_at = index
            break
    lines.insert(insert_at, f"{section}:")


def set_section_value(lines: list[str], section: str, key: str, value: str) -> None:
    ensure_section(lines, section)
    bounds = section_bounds(lines, section)
    if bounds is None:
        raise UpdateError(f"section is missing after insertion: {section}")
    start, end = bounds
    for index in range(start + 1, end):
        stripped = lines[index].strip()
        if stripped.startswith(f"{key}:"):
            lines[index] = f"  {key}: {value}"
            return
    insert_at = end
    while insert_at > start + 1 and not lines[insert_at - 1].strip():
        insert_at -= 1
    lines.insert(insert_at, f"  {key}: {value}")


def replace_dependency_block(block: list[str], updates: dict[str, str]) -> list[str]:
    result = [block[0]]
    remaining = dict(updates)
    for line in block[1:]:
        match = re.match(r"^    ([A-Za-z0-9_-]+):\s*(.*)$", line)
        if match is not None and match.group(1) in remaining:
            key = match.group(1)
            result.append(f"    {key}: {remaining.pop(key)}")
        else:
            result.append(line)

    insert_at = next(
        (index for index, line in enumerate(result) if re.match(r"^    sha256:", line)),
        None,
    )
    for key, value in remaining.items():
        line = f"    {key}: {value}"
        if insert_at is None:
            result.append(line)
        else:
            result.insert(insert_at, line)
            insert_at += 1
    return result


def update_dependency_manifest_text(text: str, updates: dict[str, dict[str, str]]) -> str:
    lines = text.splitlines()
    header_index = next(
        (index for index, line in enumerate(lines) if line == "dependencies:"),
        None,
    )
    if header_index is None:
        raise UpdateError("dependencies: section not found in dependency manifest")

    block_starts: list[int] = []
    for index in range(header_index + 1, len(lines)):
        line = lines[index]
        if not line.strip():
            continue
        if not line.startswith(" "):
            break
        if re.match(r"^  [A-Za-z0-9_-]+:\s*$", line):
            block_starts.append(index)

    section_end = len(lines)
    for index in range(header_index + 1, len(lines)):
        if lines[index] and not lines[index].startswith(" "):
            section_end = index
            break

    block_ranges: list[tuple[int, int, str]] = []
    for position, start in enumerate(block_starts):
        end = block_starts[position + 1] if position + 1 < len(block_starts) else section_end
        while end > start + 1 and not lines[end - 1].strip():
            end -= 1
        name = lines[start].strip().rstrip(":").strip()
        block_ranges.append((start, end, name))

    known_names = {name for _, _, name in block_ranges}
    unknown = sorted(set(updates) - known_names)
    if unknown:
        raise UpdateError(f"dependency manifest has no block for: {', '.join(unknown)}")

    rebuilt = lines[: header_index + 1]
    cursor = header_index + 1
    for start, end, name in block_ranges:
        rebuilt.extend(lines[cursor:start])
        block = lines[start:end]
        if name in updates:
            block = replace_dependency_block(block, updates[name])
        rebuilt.extend(block)
        cursor = end
    rebuilt.extend(lines[cursor:])
    return "\n".join(rebuilt) + "\n"


def resolve_dependency_updates(
    client: GitHubClient,
    entries: dict[str, dict[str, str]],
    pinned_commits: dict[str, str],
    work_directory: Path,
) -> dict[str, dict[str, str]]:
    unknown = sorted(set(entries) - set(DEPENDENCY_REPOSITORIES) - INDEPENDENT_DEPENDENCIES)
    if unknown:
        raise UpdateError(f"no ImageMagick dependency mapping for: {', '.join(unknown)}")

    updates: dict[str, dict[str, str]] = {}
    downloads: dict[str, tuple[str, Path]] = {}

    for name, repository in DEPENDENCY_REPOSITORIES.items():
        existing = entries.get(name)
        if existing is None:
            raise UpdateError(f"dependency is missing from manifest: {name}")
        commit = pinned_commits.get(repository)
        if commit is None or COMMIT_PATTERN.fullmatch(commit) is None:
            raise UpdateError(f"ImageMagick/Dependencies does not pin a commit for {repository}")

        repo = f"ImageMagick/{repository}"
        config_label = f"{repo}@{commit}:.ImageMagick/Config.txt"
        config_text = client.get_repo_text(repo, ".ImageMagick/Config.txt", commit)
        try:
            version = parse_config_version(config_text, config_label)
        except ValueError as error:
            raise UpdateError(str(error)) from error

        if name == "libheif":
            cmake_label = f"{repo}@{commit}:CMakeLists.txt"
            cmake_text = client.get_repo_text(repo, "CMakeLists.txt", commit)
            try:
                cmake_version = parse_libheif_cmake_version_text(cmake_text, cmake_label)
            except ValueError as error:
                raise UpdateError(str(error)) from error
            if cmake_version != version:
                raise UpdateError(
                    f"libheif version mismatch for {repo}@{commit}: "
                    f"Config.txt={version}, CMakeLists.txt={cmake_version}"
                )

        source_url = f"https://github.com/{repo}/archive/{commit}.tar.gz"
        update = {
            "version": version,
            "repository": f"https://github.com/{repo}",
            "source_url": source_url,
            "source_commit": commit,
        }
        existing_sha = existing.get("sha256", "")
        unchanged = (
            existing.get("version") == version
            and existing.get("repository") == update["repository"]
            and existing.get("source_url") == source_url
            and existing.get("source_commit") == commit
            and SHA256_PATTERN.fullmatch(existing_sha) is not None
        )
        if unchanged:
            update["sha256"] = existing_sha
        else:
            destination = work_directory / "archives" / f"{name}-{commit[:12]}.tar.gz"
            downloads[name] = (source_url, destination)
        updates[name] = update

    if downloads:
        def fetch(name: str) -> tuple[str, str]:
            source_url, destination = downloads[name]
            digest = download_and_hash(source_url, destination)
            verify_tar_archive(destination, f"{name} from {source_url}")
            destination.unlink(missing_ok=True)
            return name, digest

        with ThreadPoolExecutor(max_workers=4) as executor:
            for name, digest in executor.map(fetch, sorted(downloads)):
                updates[name]["sha256"] = digest

    return updates


def current_manifest_report(imagemagick_manifest: Path) -> dict[str, object]:
    values = {
        "version": imagemagick_value("upstream.version", imagemagick_manifest),
        "ref": imagemagick_value("upstream.ref", imagemagick_manifest),
        "source_url": imagemagick_value("upstream.source_url", imagemagick_manifest),
        "source_sha256": imagemagick_value("upstream.source_sha256", imagemagick_manifest),
    }
    for key, field in (
        ("configure_release", "windows.configure_release"),
        ("dependencies_release", "windows.dependencies_release"),
        ("dependencies_ref", "windows.dependencies_ref"),
    ):
        try:
            values[key] = imagemagick_value(field, imagemagick_manifest)
        except KeyError:
            values[key] = ""
    return values


def write_text_atomic(path: Path, text: str) -> None:
    temporary = path.with_name(f".{path.name}.tmp")
    temporary.write_text(text, encoding="utf-8")
    temporary.replace(path)


def write_github_outputs(path: Path, report: dict[str, object]) -> None:
    keys = (
        "changed",
        "version",
        "ref",
        "source_sha256",
        "dependencies_release",
        "dependencies_ref",
        "configure_release",
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as stream:
        for key in keys:
            value = report.get(key, "")
            if isinstance(value, bool):
                value = "true" if value else "false"
            stream.write(f"{key}={value}\n")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--imagemagick-manifest", type=Path, default=DEFAULT_IMAGEMAGICK_MANIFEST)
    parser.add_argument("--dependency-manifest", type=Path, default=DEFAULT_DEPENDENCY_MANIFEST)
    parser.add_argument("--work-directory", type=Path, default=ROOT / "tmp" / "check-upstream")
    parser.add_argument("--api-base", default=os.environ.get("GITHUB_API_URL", "https://api.github.com"))
    parser.add_argument("--tag", help="Explicit ImageMagick 7.x release tag; used for reconciliation or testing")
    parser.add_argument("--allow-downgrade", action="store_true")
    parser.add_argument("--write", action="store_true", help="Write updated manifests")
    parser.add_argument("--report", type=Path, help="Write a JSON update report")
    parser.add_argument("--github-output", type=Path, help="Append GitHub Actions outputs")
    args = parser.parse_args()

    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    client = GitHubClient(args.api_base, token)
    current = current_manifest_report(args.imagemagick_manifest)
    current_version = str(current["version"])

    if args.tag:
        candidate_tag = args.tag
        image_magick_version_key(candidate_tag)
        candidate_key = image_magick_version_key(candidate_tag)
        current_key = image_magick_version_key(current_version)
        if candidate_key < current_key and not args.allow_downgrade:
            raise UpdateError(
                f"refusing to downgrade ImageMagick {current_version} to {candidate_tag} without --allow-downgrade"
            )
    else:
        candidate_tag = latest_stable_7x(client)
        candidate_key = image_magick_version_key(candidate_tag)
        current_key = image_magick_version_key(current_version)
        if candidate_key <= current_key:
            report = {
                "schema_version": 1,
                "changed": False,
                "previous_version": current_version,
                **current,
                "updated_dependencies": [],
                "independent_dependencies": sorted(INDEPENDENT_DEPENDENCIES),
                "written": False,
            }
            if args.report:
                write_json(args.report, report)
            if args.github_output:
                write_github_outputs(args.github_output, report)
            print(f"ImageMagick 7.x is current at {current_version}; no update is needed")
            return 0

    work_directory = args.work_directory
    work_directory.mkdir(parents=True, exist_ok=True)
    source_url = f"https://github.com/{IMAGEMAGICK_REPOSITORY}/archive/refs/tags/{candidate_tag}.tar.gz"
    existing_sha = str(current["source_sha256"])
    if (
        candidate_tag == current_version
        and source_url == current["source_url"]
        and SHA256_PATTERN.fullmatch(existing_sha) is not None
    ):
        source_sha256 = existing_sha
    else:
        archive = work_directory / "archives" / f"ImageMagick-{candidate_tag}.tar.gz"
        source_sha256 = download_and_hash(source_url, archive)
        verify_tar_archive(archive, f"ImageMagick {candidate_tag}", required_basename="configure")
        archive.unlink(missing_ok=True)

    dependencies_path, dependencies_script = get_first_repo_text(
        client,
        IMAGEMAGICK_REPOSITORY,
        candidate_tag,
        (
            ".github/build/shared/download-dependencies.sh",
            ".github/build/windows/download-dependencies.sh",
        ),
        "upstream dependency download script",
    )
    dependencies_release = parse_download_release(
        dependencies_script,
        "download_dependencies",
        f"{IMAGEMAGICK_REPOSITORY}@{candidate_tag}:{dependencies_path}",
    )

    configure_path = ".github/build/windows/download-configure.sh"
    configure_script = client.get_repo_text(IMAGEMAGICK_REPOSITORY, configure_path, candidate_tag)
    configure_release = parse_download_release(
        configure_script,
        "download_configure",
        f"{IMAGEMAGICK_REPOSITORY}@{candidate_tag}:{configure_path}",
    )

    dependencies_ref = resolve_commit(client, DEPENDENCIES_REPOSITORY, dependencies_release)
    clone_script = client.get_repo_text(
        DEPENDENCIES_REPOSITORY,
        "clone-dependencies.sh",
        dependencies_ref,
    )
    pinned_commits = parse_clone_dependencies(clone_script)

    entries = load_dependencies(args.dependency_manifest)
    dependency_updates = resolve_dependency_updates(client, entries, pinned_commits, work_directory)

    old_imagemagick_text = args.imagemagick_manifest.read_text(encoding="utf-8")
    new_imagemagick_text = update_imagemagick_manifest_text(
        old_imagemagick_text,
        {
            "version": candidate_tag,
            "ref": candidate_tag,
            "source_url": source_url,
            "source_sha256": source_sha256,
            "source_sha256_verified": "true",
            "provenance_note": (
                "Checksum verified against the GitHub tag archive by "
                "scripts/update/check-upstream.py."
            ),
        },
        {
            "configure_release": configure_release,
            "dependencies_release": dependencies_release,
            "dependencies_ref": dependencies_ref,
        },
    )
    old_dependency_text = args.dependency_manifest.read_text(encoding="utf-8")
    new_dependency_text = update_dependency_manifest_text(old_dependency_text, dependency_updates)

    imagemagick_changed = new_imagemagick_text != old_imagemagick_text
    dependencies_changed = new_dependency_text != old_dependency_text
    changed = candidate_tag != current_version or imagemagick_changed or dependencies_changed

    updated_dependencies = sorted(
        name
        for name, update in dependency_updates.items()
        if any(entries[name].get(key) != value for key, value in update.items())
    )

    if args.write and changed:
        if imagemagick_changed:
            write_text_atomic(args.imagemagick_manifest, new_imagemagick_text)
        if dependencies_changed:
            write_text_atomic(args.dependency_manifest, new_dependency_text)

    report = {
        "schema_version": 1,
        "changed": changed,
        "previous_version": current_version,
        "version": candidate_tag,
        "ref": candidate_tag,
        "source_url": source_url,
        "source_sha256": source_sha256,
        "dependencies_release": dependencies_release,
        "dependencies_ref": dependencies_ref,
        "configure_release": configure_release,
        "updated_dependencies": updated_dependencies,
        "independent_dependencies": sorted(INDEPENDENT_DEPENDENCIES),
        "written": bool(args.write and changed),
    }
    if args.report:
        write_json(args.report, report)
    if args.github_output:
        write_github_outputs(args.github_output, report)

    if changed:
        print(
            f"ImageMagick {current_version} -> {candidate_tag}; "
            f"Dependencies {dependencies_release} ({dependencies_ref}); "
            f"updated {len(updated_dependencies)} dependency entries"
        )
    else:
        print(f"ImageMagick {candidate_tag} and its dependency pins are already current")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (UpdateError, KeyError, ValueError) as error:
        print(f"check-upstream failed: {error}", file=sys.stderr)
        raise SystemExit(1)
