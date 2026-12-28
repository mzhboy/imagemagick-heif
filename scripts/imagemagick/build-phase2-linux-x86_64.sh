#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

target_arch="${TARGET_ARCH:-x86_64}"
target_libc="${TARGET_LIBC:-musl}"
imagemagick_ref="${IMAGEMAGICK_REF:-7.1.2-39}"
build_root="${BUILD_ROOT:-$repository_root/build/phase2-linux-x86_64-q16}"
prefix_directory="$build_root/prefix"
source_directory="$build_root/source"
artifact_directory="${ARTIFACT_DIRECTORY:-$build_root/artifacts}"
report_directory="${REPORT_DIRECTORY:-$build_root/reports}"
jobs="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '2')}"

[[ "$target_arch" == "x86_64" ]] || die "Phase 2 only supports x86_64, got $target_arch"
[[ "$target_libc" == "musl" ]] || die "Phase 2 requires musl, got $target_libc"

for command_name in apk curl tar cmake make gcc g++ file readelf strip python3; do
  require_command "$command_name"
done

mkdir -p "$build_root" "$artifact_directory" "$report_directory"
toolchain_directory="$build_root/toolchain"
mkdir -p "$toolchain_directory"
cat > "$toolchain_directory/gcc-static" <<'EOF'
#!/bin/sh
exec gcc -static "$@"
EOF
cat > "$toolchain_directory/gxx-static" <<'EOF'
#!/bin/sh
exec g++ -static "$@"
EOF
chmod +x "$toolchain_directory/gcc-static" "$toolchain_directory/gxx-static"

archive="$build_root/ImageMagick-${imagemagick_ref}.tar.gz"
source_url="https://github.com/ImageMagick/ImageMagick/archive/refs/tags/${imagemagick_ref}.tar.gz"
if [[ ! -f "$archive" ]]; then
  log_info "Downloading ImageMagick ${imagemagick_ref}"
  curl --fail --location --retry 3 --retry-delay 2 --output "$archive" "$source_url"
fi

rm -rf "$source_directory"
mkdir -p "$source_directory"
tar -xzf "$archive" -C "$source_directory" --strip-components=1
[[ -x "$source_directory/configure" ]] || die "ImageMagick configure script was not found after extraction"

rm -rf "$prefix_directory"
mkdir -p "$prefix_directory"
export CFLAGS="${CFLAGS:--O2 -g0 -fno-pie}"
export CXXFLAGS="${CXXFLAGS:--O2 -g0 -fno-pie}"
export CPPFLAGS="${CPPFLAGS:-}"
export LDFLAGS="-no-pie ${LDFLAGS:-}"
export LIBS="${LIBS:-}"
export CC="${CC:-$toolchain_directory/gcc-static}"
export CXX="${CXX:-$toolchain_directory/gxx-static}"
export PKG_CONFIG_PATH="${PKG_CONFIG_PATH:-/usr/lib/pkgconfig:/usr/share/pkgconfig}"

configure_args=(
  "--prefix=$prefix_directory"
  --enable-static
  --disable-shared
  --without-modules
  --disable-openmp
  --disable-opencl
  --disable-dependency-tracking
  --with-gcc-arch=x86-64
  --with-quantum-depth=16
  --disable-hdri
  --with-jpeg=yes
  --with-png=yes
  --with-tiff=yes
  --with-webp=yes
  --without-heic
  --without-jxl
  --without-lcms
  --without-raw
  --without-rsvg
  --without-xml
  --without-freetype
  --without-fontconfig
  --without-x
  --without-djvu
  --without-openexr
  --without-gslib
  --without-perl
  --without-magick-plus-plus
)

pushd "$source_directory" >/dev/null
log_info "Configuring ImageMagick ${imagemagick_ref} Q16 for Linux musl x86_64"
./configure "${configure_args[@]}" LDFLAGS="$LDFLAGS" LIBS="$LIBS" | tee "$report_directory/configure.log"
log_info "Compiling ImageMagick with $jobs jobs"
make -j"$jobs" V=1 LDFLAGS="$LDFLAGS" LIBS="$LIBS" | tee "$report_directory/build.log"
make -n V=1 -W utilities/magick > "$report_directory/link-dry-run.log" || true
make install V=1 LDFLAGS="$LDFLAGS" LIBS="$LIBS" | tee "$report_directory/install.log"
popd >/dev/null

binary="$prefix_directory/bin/magick"
[[ -x "$binary" ]] || die "ImageMagick executable was not produced: $binary"
strip --strip-all "$binary"

artifact="$artifact_directory/imagemagick-linux-x86_64-musl-static-Q16"
cp "$binary" "$artifact"
chmod +x "$artifact"
file "$artifact" | tee "$report_directory/file.txt"
readelf -l "$artifact" > "$report_directory/program-headers.txt"
readelf -d "$artifact" > "$report_directory/dynamic-section.txt" 2>&1 || true

log_info "Verifying static ELF"
"$repository_root/scripts/verify/verify-static-linux.sh" "$artifact"
log_info "Verifying no debug information"
"$repository_root/scripts/verify/verify-debug-info.sh" "$artifact"
log_info "Verifying single-file execution"
"$repository_root/scripts/verify/verify-single-file.sh" "$artifact"
log_info "Verifying required format read/write paths"
python3 "$repository_root/scripts/verify/verify-formats.py" "$artifact" --output "$report_directory/formats.json"

sha256sum "$artifact" > "$artifact.sha256"
python3 "$repository_root/scripts/common/generate-build-info.py" \
  --output "$report_directory/BUILDINFO.json" \
  --binary "$artifact" \
  --platform linux-x86_64-musl \
  --quantum Q16 \
  --source-revision "$imagemagick_ref"

python3 - "$report_directory/phase2-report.json" "$artifact" "$archive" "$source_url" "$imagemagick_ref" <<'PY'
import hashlib
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

report_path, artifact, archive, source_url, imagemagick_ref = map(Path, sys.argv[1:])

def digest(path: Path) -> str:
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()

report = {
    'schema_version': 1,
    'phase': 2,
    'target': 'linux-x86_64-musl-Q16',
    'status': 'passed',
    'verified_at': datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace('+00:00', 'Z'),
    'imagemagick_ref': str(imagemagick_ref),
    'source_archive': {
        'url': str(source_url),
        'sha256': digest(archive),
    },
    'artifact': {
        'filename': artifact.name,
        'sha256': digest(artifact),
        'static_linked': True,
        'debug_info': False,
    },
    'tests': {
        'static_elf': True,
        'single_file_execution': True,
        'jpeg': True,
        'png': True,
        'tiff': True,
        'webp': True,
    },
}
report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + '\n', encoding='utf-8')
PY

log_info "Phase 2 Linux x86_64 musl Q16 build passed"
printf '%s\n' "$artifact"
