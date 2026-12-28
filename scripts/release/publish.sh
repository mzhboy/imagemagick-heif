#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

usage() {
  printf 'Usage: %s TAG ASSET_DIRECTORY [--prerelease]\n' "$0" >&2
}

[[ "$#" -ge 2 && "$#" -le 3 ]] || { usage; exit 2; }
tag="$1"
asset_directory="$2"
shift 2
prerelease=false

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --prerelease) prerelease=true; shift ;;
    *) usage; exit 2 ;;
  esac
done

[[ -n "$tag" ]] || { printf 'Release tag is required\n' >&2; exit 2; }
[[ -d "$asset_directory" ]] || { printf 'Asset directory not found: %s\n' "$asset_directory" >&2; exit 1; }

for required in manifest.json SHA256SUMS BUILDINFO.json SBOM.spdx.json FORMATS.json; do
  [[ -f "$asset_directory/$required" ]] || {
    printf 'Required metadata asset is missing: %s/%s\n' "$asset_directory" "$required" >&2
    exit 1
  }
done

shopt -s nullglob
assets=("$asset_directory"/*)
if [[ "${#assets[@]}" -lt 17 ]]; then
  printf 'Expected at least 17 release assets (12 targets + metadata), found %s\n' "${#assets[@]}" >&2
  exit 1
fi

command -v gh >/dev/null 2>&1 || { printf 'gh is required to publish a GitHub Release\n' >&2; exit 1; }

if gh release view "$tag" >/dev/null 2>&1; then
  printf 'Release already exists and will not be overwritten: %s\n' "$tag" >&2
  exit 1
fi

target_ref="${GITHUB_SHA:-}"
if [[ -z "$target_ref" ]] && command -v git >/dev/null 2>&1; then
  target_ref="$(git rev-parse HEAD 2>/dev/null || true)"
fi

arguments=(release create "$tag" "${assets[@]}" --title "$tag" --notes "Automated ImageMagick static build release $tag.")
if [[ "$prerelease" == "true" ]]; then
  arguments+=(--prerelease)
fi
if [[ -n "$target_ref" ]]; then
  arguments+=(--target "$target_ref")
fi

gh "${arguments[@]}"
printf 'Published release %s with %s assets\n' "$tag" "${#assets[@]}"
