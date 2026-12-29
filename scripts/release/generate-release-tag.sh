#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/version.sh
source "$repository_root/scripts/common/version.sh"

tag="$(release_tag)"
[[ "$tag" =~ ^im-[^_]+_libheif-[^_]+_run-[^-]+-[^-]+_id-[^_]+_at-[0-9]{8}T[0-9]{6}Z$ ]] || {
  printf 'Generated release tag has an unexpected format: %s\n' "$tag" >&2
  exit 1
}
printf '%s\n' "$tag"
