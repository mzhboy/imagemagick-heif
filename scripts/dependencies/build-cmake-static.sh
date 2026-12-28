#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

[[ "$#" -ge 2 ]] || die "Usage: $0 SOURCE_DIR PREFIX [CMAKE_ARG ...]"
source_directory="$1"
prefix_directory="$2"
shift 2
[[ -f "$source_directory/CMakeLists.txt" ]] || die "CMake project not found: $source_directory/CMakeLists.txt"

default_build_directory="$repository_root/build/dependencies/$(basename "$source_directory")"
build_directory="${BUILD_DIRECTORY:-$default_build_directory}"
mkdir -p "$build_directory" "$prefix_directory"

cmake -S "$source_directory" -B "$build_directory" -G "${CMAKE_GENERATOR:-Ninja}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$prefix_directory" \
  -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DCMAKE_C_FLAGS='-O2 -g0' \
  -DCMAKE_CXX_FLAGS='-O2 -g0' \
  "$@"
cmake --build "$build_directory" --parallel "${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '2')}"
cmake --install "$build_directory"
