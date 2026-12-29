#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$repository_root/scripts/validate.sh"
tag="$("$repository_root/scripts/release/generate-release-tag.sh")"
[[ "$tag" == im-*_libheif-*_run-* ]] || {
  printf 'Unexpected release tag: %s\n' "$tag" >&2
  exit 1
}
printf 'Foundation smoke tests passed\n'
