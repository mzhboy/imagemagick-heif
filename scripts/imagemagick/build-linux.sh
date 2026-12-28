#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

source_directory=""
prefix_directory=""
build_directory=""
quantum="Q16"
target_arch="$(uname -m)"
jobs="$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '2')"

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --source) source_directory="$2"; shift 2 ;;
    --prefix) prefix_directory="$2"; shift 2 ;;
    --build-dir) build_directory="$2"; shift 2 ;;
    --quantum) quantum="$2"; shift 2 ;;
    --target-arch) target_arch="$2"; shift 2 ;;
    --jobs) jobs="$2"; shift 2 ;;
    --help)
      sed -n '1,80p' "$0"
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -n "$source_directory" ]] || die "--source is required"
[[ -d "$source_directory" ]] || die "ImageMagick source directory not found: $source_directory"
[[ -n "$prefix_directory" ]] || die "--prefix is required"
[[ "$quantum" == "Q8" || "$quantum" == "Q16" || "$quantum" == "Q16-HDRI" ]] || die "Unsupported quantum configuration: $quantum"

if [[ -z "$build_directory" ]]; then
  build_directory="$repository_root/build/imagemagick-${target_arch}-${quantum}"
fi

[[ -x "$source_directory/configure" ]] || die "Expected an autotools ImageMagick source checkout with configure"
mkdir -p "$build_directory" "$prefix_directory"

quantum_depth=8
configure_args=(
  "--prefix=$prefix_directory"
  --enable-static
  --disable-shared
  --without-modules
  --disable-dependency-tracking
  --disable-opencl
  --disable-openmp
  "--with-quantum-depth=$quantum_depth"
)
if [[ "$quantum" != "Q8" ]]; then
  quantum_depth=16
  configure_args["${#configure_args[@]}-1"]="--with-quantum-depth=$quantum_depth"
fi
if [[ "$quantum" == "Q16-HDRI" ]]; then
  configure_args+=(--enable-hdri)
fi

export CFLAGS="${CFLAGS:--O2 -g0}"
export CXXFLAGS="${CXXFLAGS:--O2 -g0}"
export LDFLAGS="${LDFLAGS:--static}"

log_info "Configuring ImageMagick $quantum for $target_arch"
pushd "$build_directory" >/dev/null
"$source_directory/configure" "${configure_args[@]}" | tee configure.log
log_info "Building ImageMagick with $jobs jobs"
make -j"$jobs" | tee build.log
make install | tee install.log
popd >/dev/null

binary="$prefix_directory/bin/magick"
[[ -x "$binary" ]] || die "Expected installed executable was not produced: $binary"
strip "$binary" 2>/dev/null || log_warn "strip could not remove symbols from $binary"
log_info "Built $binary"
