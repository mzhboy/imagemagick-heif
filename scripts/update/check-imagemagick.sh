#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
current_version="$(awk '$1 == "version:" { print $2; exit }' "$repository_root/manifests/imagemagick.yml")"
printf 'Pinned ImageMagick version: %s\n' "$current_version"
printf '%s\n' 'Upstream update checks will compare verified release metadata in a later phase.'
