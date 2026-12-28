#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 2 ]] || { printf 'Usage: %s PREFIX RESOURCE_DIRECTORY\n' "$0" >&2; exit 2; }
prefix="$1"
resource_directory="$2"
[[ -d "$resource_directory" ]] || { printf 'Resource directory not found: %s\n' "$resource_directory" >&2; exit 1; }
mkdir -p "$prefix/share/ImageMagick-7" "$prefix/etc/ImageMagick-7"
cp -a "$resource_directory"/. "$prefix/etc/ImageMagick-7/"
printf 'Installed ImageMagick resources into %s\n' "$prefix"
