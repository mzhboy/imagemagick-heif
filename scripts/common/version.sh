#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

imagemagick_version() {
  awk '$1 == "version:" { print $2; exit }' "$repository_root/manifests/imagemagick.yml"
}

libheif_version() {
  awk '
    /^  libheif:$/ { in_libheif = 1; next }
    in_libheif && /^  [^ ]/ { exit }
    in_libheif && $1 == "version:" { print $2; exit }
  ' "$repository_root/manifests/dependencies.yml"
}

utc_timestamp() {
  date -u '+%Y%m%dT%H%M%SZ'
}

release_tag() {
  local version="${IMAGEMAGICK_VERSION:-$(imagemagick_version)}"
  local libheif_version="${LIBHEIF_VERSION:-$(libheif_version)}"
  local run_number="${GITHUB_RUN_NUMBER:-local}"
  local run_attempt="${GITHUB_RUN_ATTEMPT:-1}"
  local run_id="${GITHUB_RUN_ID:-local}"
  local timestamp="${BUILD_TIMESTAMP:-$(utc_timestamp)}"
  printf 'im-%s_libheif-%s_run-%s-%s_id-%s_at-%s\n' \
    "$version" "$libheif_version" "$run_number" "$run_attempt" "$run_id" "$timestamp"
}
