#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

target_arch="${TARGET_ARCH:-}"
quantum="${QUANTUM:-}"
imagemagick_ref="${IMAGEMAGICK_REF:-}"
build_root="${BUILD_ROOT:-}"
source_cache="${SOURCE_CACHE:-}"
artifact_directory="${ARTIFACT_DIRECTORY:-}"
report_directory="${REPORT_DIRECTORY:-}"
prefix_directory="${PREFIX_DIRECTORY:-}"
jobs="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '2')}"

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --target-arch) target_arch="$2"; shift 2 ;;
    --quantum) quantum="$2"; shift 2 ;;
    --imagemagick-ref) imagemagick_ref="$2"; shift 2 ;;
    --build-root) build_root="$2"; shift 2 ;;
    --source-cache) source_cache="$2"; shift 2 ;;
    --artifact-directory) artifact_directory="$2"; shift 2 ;;
    --report-directory) report_directory="$2"; shift 2 ;;
    --prefix-directory) prefix_directory="$2"; shift 2 ;;
    --jobs) jobs="$2"; shift 2 ;;
    --help)
      sed -n '1,80p' "$0"
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -n "$target_arch" ]] || die "TARGET_ARCH or --target-arch is required"
[[ -n "$quantum" ]] || die "QUANTUM or --quantum is required"
[[ "$target_arch" == "x86_64" || "$target_arch" == "arm64" ]] \
  || die "Unsupported target architecture: $target_arch"
[[ "$quantum" == "Q8" || "$quantum" == "Q16" || "$quantum" == "Q16-HDRI" ]] \
  || die "Unsupported quantum configuration: $quantum"

case "$target_arch" in
  x86_64)
    target_triple="x86_64-linux-musl"
    cmake_processor="x86_64"
    ;;
  arm64)
    target_triple="aarch64-linux-musl"
    cmake_processor="aarch64"
    ;;
esac

if [[ -z "$build_root" ]]; then
  build_root="$repository_root/build/linux-${target_arch}-${quantum}"
fi
mkdir -p "$build_root"
build_root="$(cd "$build_root" && pwd)"

source_cache="${source_cache:-$build_root/source-cache}"
artifact_directory="${artifact_directory:-$build_root/artifacts}"
report_directory="${report_directory:-$build_root/reports}"
prefix_directory="${prefix_directory:-$build_root/prefix}"

mkdir -p "$source_cache" "$artifact_directory" "$report_directory" "$(dirname "$prefix_directory")"
source_cache="$(cd "$source_cache" && pwd)"
artifact_directory="$(cd "$artifact_directory" && pwd)"
report_directory="$(cd "$report_directory" && pwd)"
prefix_directory="$(cd "$(dirname "$prefix_directory")" && pwd)/$(basename "$prefix_directory")"

sources_directory="$build_root/sources"
work_directory="$build_root/work"
temporary_directory="$build_root/tmp"
tools_directory="$build_root/tools"

rm -rf "$sources_directory" "$work_directory" "$temporary_directory" "$tools_directory" "$prefix_directory"
mkdir -p "$sources_directory" "$work_directory" "$temporary_directory" "$tools_directory" "$prefix_directory"

export TMPDIR="$temporary_directory"
export TMP="$temporary_directory"
export TEMP="$temporary_directory"
export CMAKE_BUILD_PARALLEL_LEVEL="$jobs"
umask 022

for command_name in autoreconf awk cmake curl file grep make python3 readelf sed sha256sum tar; do
  require_command "$command_name"
done
python3 -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 12) else 1)' \
  || die "Python 3.12 or newer is required"

real_pkg_config="${PKG_CONFIG:-pkg-config}"
command -v "$real_pkg_config" >/dev/null 2>&1 \
  || die "pkg-config implementation was not found: $real_pkg_config"

resolve_tool() {
  local tool="$1"
  if [[ "$tool" == */* ]]; then
    [[ -x "$tool" ]] || die "Tool is not executable: $tool"
    local directory
    directory="$(cd "$(dirname "$tool")" && pwd)"
    printf '%s/%s\n' "$directory" "$(basename "$tool")"
  else
    command -v "$tool" || die "Required tool was not found: $tool"
  fi
}

cc="$(resolve_tool "${CC:-gcc}")"
cxx="$(resolve_tool "${CXX:-g++}")"
ar="$(resolve_tool "${AR:-ar}")"
ranlib="$(resolve_tool "${RANLIB:-ranlib}")"
strip_tool="$(resolve_tool "${STRIP:-strip}")"

compiler_triple="$("$cc" -dumpmachine 2>/dev/null || true)"
[[ -n "$compiler_triple" ]] || die "Could not determine compiler target from $cc"

host_arch="$(uname -m)"
case "$host_arch" in
  amd64) host_arch="x86_64" ;;
  aarch64) host_arch="arm64" ;;
esac

pkg_config_wrapper="$tools_directory/pkg-config-static"
cat > "$pkg_config_wrapper" <<EOF
#!/bin/sh
exec "$real_pkg_config" --static "\$@"
EOF
chmod +x "$pkg_config_wrapper"

toolchain_file="$tools_directory/linux-musl-toolchain.cmake"
cat > "$toolchain_file" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR $cmake_processor)
set(CMAKE_C_COMPILER "$cc")
set(CMAKE_CXX_COMPILER "$cxx")
set(CMAKE_AR "$ar" CACHE FILEPATH "")
set(CMAKE_RANLIB "$ranlib" CACHE FILEPATH "")
set(CMAKE_STRIP "$strip_tool" CACHE FILEPATH "")
set(CMAKE_C_FLAGS_INIT "-O2 -g0 -fno-pie")
set(CMAKE_CXX_FLAGS_INIT "-O2 -g0 -fno-pie")
set(CMAKE_EXE_LINKER_FLAGS_INIT "-no-pie")
set(CMAKE_FIND_ROOT_PATH "$prefix_directory")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF

export CC="$cc"
export CXX="$cxx"
export AR="$ar"
export RANLIB="$ranlib"
export STRIP="$strip_tool"
export CFLAGS="-O2 -g0 -fno-pie"
export CXXFLAGS="-O2 -g0 -fno-pie"
export CPPFLAGS="-I$prefix_directory/include"
export LDFLAGS="-no-pie -L$prefix_directory/lib"
export PKG_CONFIG="$pkg_config_wrapper"
export PKG_CONFIG_LIBDIR="$prefix_directory/lib/pkgconfig"
export PKG_CONFIG_PATH="$prefix_directory/lib/pkgconfig"
unset PKG_CONFIG_SYSROOT_DIR

dependency_manifest="$repository_root/manifests/dependencies.yml"
dependency_script="$repository_root/scripts/common/dependency-manifest.py"
imagemagick_manifest="$repository_root/manifests/imagemagick.yml"

dependency_value() {
  python3 "$dependency_script" "$dependency_manifest" "$1" "$2"
}

imagemagick_manifest_value() {
  python3 - "$imagemagick_manifest" "$1" <<'PY'
import re
import sys
from pathlib import Path

manifest = Path(sys.argv[1])
requested = sys.argv[2]
section = ""
for raw_line in manifest.read_text(encoding="utf-8").splitlines():
    if not raw_line.strip() or raw_line.lstrip().startswith("#"):
        continue
    if not raw_line.startswith(" "):
        section = raw_line.strip().rstrip(":")
        continue
    match = re.match(r"  ([A-Za-z0-9_-]+):\s*(.+?)\s*$", raw_line)
    if match and f"{section}.{match.group(1)}" == requested:
        print(match.group(2).strip().strip("'\""))
        raise SystemExit(0)
raise SystemExit(1)
PY
}

manifest_ref="$(imagemagick_manifest_value upstream.ref)" || die "ImageMagick manifest has no upstream.ref"
manifest_source_url="$(imagemagick_manifest_value upstream.source_url)" \
  || die "ImageMagick manifest has no upstream.source_url"
manifest_source_sha256="$(imagemagick_manifest_value upstream.source_sha256)" \
  || die "ImageMagick manifest has no upstream.source_sha256"

imagemagick_ref="${imagemagick_ref:-$manifest_ref}"
if [[ "$imagemagick_ref" == "$manifest_ref" ]]; then
  imagemagick_source_url="$manifest_source_url"
  imagemagick_source_sha256="$manifest_source_sha256"
else
  imagemagick_source_sha256="${IMAGEMAGICK_SOURCE_SHA256:-}"
  if [[ -n "${IMAGEMAGICK_SOURCE_URL:-}" ]]; then
    imagemagick_source_url="$IMAGEMAGICK_SOURCE_URL"
  elif [[ "$imagemagick_ref" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]]; then
    imagemagick_source_url="https://github.com/ImageMagick/ImageMagick/archive/refs/tags/${imagemagick_ref}.tar.gz"
  else
    imagemagick_source_url="https://github.com/ImageMagick/ImageMagick/archive/${imagemagick_ref}.tar.gz"
  fi
  [[ -n "$imagemagick_source_sha256" ]] \
    || die "IMAGEMAGICK_SOURCE_SHA256 is required when building unpinned ref: $imagemagick_ref"
fi

run_logged() {
  local log_file="$1"
  shift
  if ! "$@" >"$log_file" 2>&1; then
    log_warn "Command failed: $*"
    tail -n 80 "$log_file" >&2 || true
    die "Build step failed; see $log_file"
  fi
}

fetch_archive() {
  local name="$1"
  local url="$2"
  local expected_sha256="$3"
  local filename="$4"
  local archive="$source_cache/$filename"
  if [[ ! -f "$archive" ]]; then
    log_info "Downloading $name from $url" >&2
    local partial="$archive.partial"
    run_logged "$report_directory/download-${name}.log" \
      curl --fail --location --retry 3 --retry-delay 2 --output "$partial" "$url"
    mv "$partial" "$archive"
  fi
  local actual_sha256
  actual_sha256="$(sha256sum "$archive" | awk '{print $1}')"
  [[ "$actual_sha256" == "$expected_sha256" ]] \
    || die "Checksum mismatch for $name: expected $expected_sha256, got $actual_sha256"
  printf '%s\n' "$archive"
}

extract_archive() {
  local name="$1"
  local archive="$2"
  local destination="$sources_directory/$name"
  rm -rf "$destination"
  mkdir -p "$destination"
  tar --no-same-owner -xzf "$archive" -C "$destination" --strip-components=1
  printf '%s\n' "$destination"
}

prepare_dependency() {
  local name="$1"
  local archive_name="$2"
  local version
  local source_url
  local sha256
  local archive
  version="$(dependency_value "$name" version)" || die "Missing version for $name"
  log_info "Preparing $name $version" >&2
  source_url="$(dependency_value "$name" source_url)" || die "Missing source_url for $name"
  sha256="$(dependency_value "$name" sha256)" || die "Missing sha256 for $name"
  archive="$(fetch_archive "$name" "$source_url" "$sha256" "$archive_name")"
  extract_archive "$name" "$archive"
}

cmake_build() {
  local project="$1"
  local source_directory="$2"
  shift 2
  local build_directory="$work_directory/$project"
  rm -rf "$build_directory"
  log_info "Configuring $project"
  run_logged "$report_directory/configure-${project}.log" \
    cmake -S "$source_directory" -B "$build_directory" -G "Unix Makefiles" \
      -DCMAKE_TOOLCHAIN_FILE="$toolchain_file" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$prefix_directory" \
      -DCMAKE_INSTALL_LIBDIR=lib \
      -DCMAKE_C_FLAGS="-O2 -g0 -fno-pie" \
      -DCMAKE_CXX_FLAGS="-O2 -g0 -fno-pie" \
      -DCMAKE_C_FLAGS_RELEASE="-O2 -DNDEBUG" \
      -DCMAKE_CXX_FLAGS_RELEASE="-O2 -DNDEBUG" \
      -DCMAKE_EXE_LINKER_FLAGS="-no-pie" \
      -DCMAKE_FIND_ROOT_PATH="$prefix_directory" \
      -DCMAKE_PREFIX_PATH="$prefix_directory" \
      -DPKG_CONFIG_EXECUTABLE="$pkg_config_wrapper" \
      "$@"
  log_info "Building $project with $jobs jobs"
  run_logged "$report_directory/build-${project}.log" \
    cmake --build "$build_directory" --parallel "$jobs"
  log_info "Installing $project"
  run_logged "$report_directory/install-${project}.log" \
    cmake --install "$build_directory"
}

verify_package_version() {
  local package="$1"
  local expected="$2"
  local actual
  actual="$("$pkg_config_wrapper" --modversion "$package")" \
    || die "pkg-config cannot find installed package: $package"
  [[ "$actual" == "$expected" ]] || versions_equivalent "$actual" "$expected" \
    || die "Package version mismatch for $package: expected $expected, got $actual"
  log_info "Verified $package version $actual"
}

versions_equivalent() {
  local left="$1"
  local right="$2"
  [[ "$left" =~ ^[0-9]+(\.[0-9]+)*$ && "$right" =~ ^[0-9]+(\.[0-9]+)*$ ]] || return 1
  while [[ "$left" == *.0 ]]; do left="${left%.0}"; done
  while [[ "$right" == *.0 ]]; do right="${right%.0}"; done
  [[ "$left" == "$right" ]]
}

verify_static_library() {
  local library="$prefix_directory/lib/$1"
  [[ -f "$library" ]] || die "Expected static library was not installed: $library"
}

log_info "Building Linux $target_arch musl $quantum static target"
log_info "Build root: $build_root"
log_info "Target triple: $target_triple"
log_info "Compiler: $cc ($compiler_triple)"

zlib_source="$(prepare_dependency zlib zlib.tar.gz)"
cmake_build zlib "$zlib_source" \
  -DZLIB_BUILD_SHARED=OFF \
  -DZLIB_BUILD_STATIC=ON \
  -DZLIB_BUILD_TESTING=OFF \
  -DZLIB_INSTALL=ON
verify_static_library libz.a
verify_package_version zlib "$(dependency_value zlib version)"

zstd_source="$(prepare_dependency zstd zstd.tar.gz)"
cmake_build zstd "$zstd_source/build/cmake" \
  -DZSTD_BUILD_PROGRAMS=OFF \
  -DZSTD_BUILD_TESTS=OFF \
  -DZSTD_BUILD_CONTRIB=OFF \
  -DZSTD_BUILD_SHARED=OFF \
  -DZSTD_BUILD_STATIC=ON
verify_static_library libzstd.a
verify_package_version libzstd "$(dependency_value zstd version)"

jpeg_source="$(prepare_dependency libjpeg-turbo jpeg.tar.gz)"
rm -f "$jpeg_source/src/jconfig.h" "$jpeg_source/src/jconfigint.h" "$jpeg_source/src/jversion.h"
cmake_build libjpeg-turbo "$jpeg_source" \
  -DENABLE_SHARED=OFF \
  -DENABLE_STATIC=ON \
  -DWITH_SYSTEM_ZLIB=ON \
  -DZLIB_INCLUDE_DIR="$prefix_directory/include" \
  -DZLIB_LIBRARY="$prefix_directory/lib/libz.a" \
  -DWITH_TOOLS=OFF \
  -DWITH_TESTS=OFF \
  -DWITH_TURBOJPEG=OFF \
  -DWITH_SIMD=OFF
verify_static_library libjpeg.a
verify_package_version libjpeg "$(dependency_value libjpeg-turbo version)"

png_source="$(prepare_dependency libpng png.tar.gz)"
cmake_build libpng "$png_source" \
  -DPNG_SHARED=OFF \
  -DPNG_STATIC=ON \
  -DPNG_TESTS=OFF \
  -DPNG_TOOLS=OFF \
  -DPNG_EXECUTABLES=OFF \
  -DZLIB_LIBRARY="$prefix_directory/lib/libz.a" \
  -DZLIB_INCLUDE_DIR="$prefix_directory/include"
verify_static_library libpng16.a
verify_package_version libpng "$(dependency_value libpng version)"

webp_source="$(prepare_dependency libwebp webp.tar.gz)"
cmake_build libwebp "$webp_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DWEBP_ENABLE_SIMD=OFF \
  -DWEBP_BUILD_ANIM_UTILS=OFF \
  -DWEBP_BUILD_CWEBP=OFF \
  -DWEBP_BUILD_DWEBP=OFF \
  -DWEBP_BUILD_GIF2WEBP=OFF \
  -DWEBP_BUILD_IMG2WEBP=OFF \
  -DWEBP_BUILD_VWEBP=OFF \
  -DWEBP_BUILD_WEBPINFO=OFF \
  -DWEBP_BUILD_WEBPMUX=OFF \
  -DWEBP_BUILD_EXTRAS=OFF \
  -DWEBP_BUILD_LIBWEBPMUX=ON \
  -DWEBP_BUILD_FUZZTEST=OFF
verify_static_library libwebp.a
verify_static_library libwebpmux.a
verify_static_library libwebpdemux.a
verify_package_version libwebp "$(dependency_value libwebp version)"
"$pkg_config_wrapper" --exists libwebpmux libwebpdemux \
  || die "libwebpmux or libwebpdemux pkg-config metadata is missing"

tiff_source="$(prepare_dependency libtiff tiff.tar.gz)"
rm -f "$tiff_source/libtiff/tif_config.h" "$tiff_source/libtiff/tiffconf.h"
cmake_build libtiff "$tiff_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -Dtiff-static=ON \
  -Dtiff-tools=OFF \
  -Dtiff-tests=OFF \
  -Dtiff-contrib=OFF \
  -Dtiff-docs=OFF \
  -Dtiff-cxx=OFF \
  -Djbig=OFF \
  -Dlzma=OFF \
  -Dlerc=OFF \
  -Dzstd=ON \
  -Dwebp=ON \
  -Djpeg=ON \
  -Dzlib=ON \
  -DZSTD_LIBRARY="$prefix_directory/lib/libzstd.a" \
  -DZSTD_INCLUDE_DIR="$prefix_directory/include" \
  -DWebP_LIBRARY="$prefix_directory/lib/libwebp.a" \
  -DWebP_INCLUDE_DIR="$prefix_directory/include" \
  -DJPEG_LIBRARY="$prefix_directory/lib/libjpeg.a" \
  -DJPEG_INCLUDE_DIR="$prefix_directory/include" \
  -DZLIB_LIBRARY="$prefix_directory/lib/libz.a" \
  -DZLIB_INCLUDE_DIR="$prefix_directory/include"
verify_static_library libtiff.a
verify_package_version libtiff-4 "$(dependency_value libtiff version)"

lcms_source="$(prepare_dependency lcms2 lcms2.tar.gz)"
cmake_build lcms2 "$lcms_source" \
  -DLCMS2_BUILD_SHARED=OFF \
  -DLCMS2_BUILD_STATIC=ON \
  -DLCMS2_BUILD_TOOLS=OFF \
  -DLCMS2_BUILD_TESTS=OFF \
  -DLCMS2_WITH_FASTFLOAT=OFF \
  -DLCMS2_WITH_THREADED_PLUGIN=OFF
verify_static_library liblcms2.a
verify_package_version lcms2 "$(dependency_value lcms2 version)"

brotli_source="$(prepare_dependency brotli brotli.tar.gz)"
cmake_build brotli "$brotli_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DBROTLI_DISABLE_TESTS=ON \
  -DBROTLI_BUILD_TOOLS=OFF \
  -DBROTLI_BUNDLED_MODE=OFF
verify_static_library libbrotlicommon.a
verify_static_library libbrotlidec.a
verify_static_library libbrotlienc.a
verify_package_version libbrotlicommon "$(dependency_value brotli version)"
verify_package_version libbrotlidec "$(dependency_value brotli version)"
verify_package_version libbrotlienc "$(dependency_value brotli version)"

highway_source="$(prepare_dependency highway highway.tar.gz)"
cmake_build highway "$highway_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DHWY_FORCE_STATIC_LIBS=ON \
  -DHWY_ENABLE_CONTRIB=OFF \
  -DHWY_ENABLE_EXAMPLES=OFF \
  -DHWY_ENABLE_TESTS=OFF \
  -DBUILD_TESTING=OFF
verify_static_library libhwy.a
verify_package_version libhwy "$(dependency_value highway version)"

de265_source="$(prepare_dependency libde265 de265.tar.gz)"
cmake_build libde265 "$de265_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DENABLE_DECODER=ON \
  -DENABLE_ENCODER=OFF \
  -DENABLE_SDL=OFF \
  -DENABLE_SHERLOCK265=OFF \
  -DENABLE_INTERNAL_DEVELOPMENT_TOOLS=OFF \
  -DWITH_FUZZERS=OFF \
  -DENABLE_SIMD=OFF
verify_static_library libde265.a
verify_package_version libde265 "$(dependency_value libde265 version)"

x265_source="$(prepare_dependency x265 x265-4.4.tar.gz)"
cmake_build x265 "$x265_source/source" \
  -DENABLE_SHARED=OFF \
  -DENABLE_CLI=OFF \
  -DENABLE_MULTILIB=ON \
  -DENABLE_ASSEMBLY=OFF \
  -DENABLE_LIBNUMA=OFF \
  -DENABLE_HDR10_PLUS=OFF \
  -DENABLE_LIBVMAF=OFF \
  -DENABLE_PIC=OFF
verify_static_library libx265.a
verify_package_version x265 "$(dependency_value x265 version)"
x265_pc="$prefix_directory/lib/pkgconfig/x265.pc"
[[ -f "$x265_pc" ]] || die "x265 pkg-config file was not installed: $x265_pc"
sed -i 's/ -lgcc_s//g' "$x265_pc"
if grep -q -- '-lgcc_s' "$x265_pc"; then
  die "Failed to remove unsupported -lgcc_s reference from $x265_pc"
fi

aom_source="$(prepare_dependency aom aom.tar.gz)"
rm -f "$aom_source"/config/*.h
cmake_build aom "$aom_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DAOM_TARGET_CPU=generic \
  -DCONFIG_AV1_DECODER=1 \
  -DCONFIG_AV1_ENCODER=1 \
  -DCONFIG_AV1_HIGHBITDEPTH=1 \
  -DCONFIG_MULTITHREAD=1 \
  -DCONFIG_LIBYUV=0 \
  -DCONFIG_WEBM_IO=0 \
  -DCONFIG_PIC=0 \
  -DENABLE_APPS=OFF \
  -DENABLE_TESTS=OFF \
  -DENABLE_TESTDATA=OFF \
  -DENABLE_EXAMPLES=OFF \
  -DENABLE_TOOLS=OFF \
  -DENABLE_DOCS=OFF
verify_static_library libaom.a
verify_package_version aom "$(dependency_value aom version)"

jxl_source="$(prepare_dependency libjxl jxl.tar.gz)"
rm -f "$jxl_source/lib/include/jxl/jxl_export.h" \
  "$jxl_source/lib/include/jxl/jxl_threads_export.h" \
  "$jxl_source/lib/include/jxl/version.h"
cmake_build libjxl "$jxl_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DJPEGXL_STATIC=ON \
  -DBUILD_TESTING=OFF \
  -DJPEGXL_VERSION="$(dependency_value libjxl version)" \
  -DJPEGXL_ENABLE_TOOLS=OFF \
  -DJPEGXL_ENABLE_DEVTOOLS=OFF \
  -DJPEGXL_ENABLE_BENCHMARK=OFF \
  -DJPEGXL_ENABLE_EXAMPLES=OFF \
  -DJPEGXL_ENABLE_JNI=OFF \
  -DJPEGXL_ENABLE_MANPAGES=OFF \
  -DJPEGXL_ENABLE_DOXYGEN=OFF \
  -DJPEGXL_ENABLE_SJPEG=OFF \
  -DJPEGXL_ENABLE_OPENEXR=OFF \
  -DJPEGXL_ENABLE_VIEWERS=OFF \
  -DJPEGXL_ENABLE_TCMALLOC=OFF \
  -DJPEGXL_ENABLE_PLUGINS=OFF \
  -DJPEGXL_ENABLE_FUZZERS=OFF \
  -DJPEGXL_ENABLE_JPEGLI=OFF \
  -DJPEGXL_ENABLE_JPEGLI_LIBJPEG=OFF \
  -DJPEGXL_BUNDLE_LIBPNG=OFF \
  -DJPEGXL_ENABLE_SKCMS=OFF \
  -DJPEGXL_FORCE_SYSTEM_LCMS2=ON \
  -DJPEGXL_FORCE_SYSTEM_BROTLI=ON \
  -DJPEGXL_FORCE_SYSTEM_HWY=ON \
  -DJPEGXL_ENABLE_LTO=OFF \
  -DJPEGXL_WARNINGS_AS_ERRORS=OFF
verify_static_library libjxl.a
verify_static_library libjxl_cms.a
verify_static_library libjxl_threads.a
verify_package_version libjxl "$(dependency_value libjxl version)"
verify_package_version libjxl_cms "$(dependency_value libjxl version)"
verify_package_version libjxl_threads "$(dependency_value libjxl version)"

heif_source="$(prepare_dependency libheif heif.tar.gz)"
python3 "$repository_root/scripts/common/heif-version.py" "$heif_source" \
  --expected-version "$(dependency_value libheif version)" \
  --output "$report_directory/heif-source.json" \
  --quiet
cmake_build libheif "$heif_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DENABLE_PLUGIN_LOADING=OFF \
  -DWITH_LIBDE265=ON \
  -DWITH_X265=ON \
  -DWITH_AOM_DECODER=ON \
  -DWITH_AOM_ENCODER=ON \
  -DWITH_X264=OFF \
  -DWITH_DAV1D=OFF \
  -DWITH_SvtEnc=OFF \
  -DWITH_RAV1E=OFF \
  -DWITH_KVAZAAR=OFF \
  -DWITH_UVG266=OFF \
  -DWITH_VVDEC=OFF \
  -DWITH_VVENC=OFF \
  -DWITH_OPENJPH_ENCODER=OFF \
  -DWITH_JPEG_DECODER=OFF \
  -DWITH_JPEG_ENCODER=OFF \
  -DWITH_OpenJPEG_ENCODER=OFF \
  -DWITH_OpenJPEG_DECODER=OFF \
  -DWITH_FFMPEG_DECODER=OFF \
  -DWITH_OpenH264_DECODER=OFF \
  -DWITH_UNCOMPRESSED_CODEC=OFF \
  -DWITH_HEADER_COMPRESSION=OFF \
  -DWITH_WEBCODECS=OFF \
  -DWITH_LIBSHARPYUV=OFF \
  -DWITH_EXAMPLES=OFF \
  -DWITH_EXAMPLE_HEIF_THUMB=OFF \
  -DWITH_EXAMPLE_HEIF_VIEW=OFF \
  -DWITH_GDK_PIXBUF=OFF \
  -DBUILD_TESTING=OFF \
  -DBUILD_DEVELOPMENT_TOOLS=OFF \
  -DBUILD_DOCUMENTATION=OFF \
  -DWITH_REDUCED_VISIBILITY=ON
verify_static_library libheif.a
verify_package_version libheif "$(dependency_value libheif version)"

libraw_source="$(prepare_dependency libraw libraw.tar.gz)"
if [[ ! -x "$libraw_source/configure" ]]; then
  log_info "Generating LibRaw configure script"
  pushd "$libraw_source" >/dev/null
  chmod +x ./version.sh ./shlib-version.sh
  run_logged "$report_directory/autoreconf-libraw.log" autoreconf -fiv
  chmod +x ./configure
  popd >/dev/null
fi
[[ -x "$libraw_source/configure" ]] || die "LibRaw configure script was not generated"
log_info "Configuring libraw"
pushd "$libraw_source" >/dev/null
run_logged "$report_directory/configure-libraw.log" \
  ./configure \
    --prefix="$prefix_directory" \
    --host="$compiler_triple" \
    --disable-shared \
    --enable-static \
    --disable-dependency-tracking \
    --disable-openmp \
    --disable-examples \
    --enable-jpeg \
    --enable-zlib \
    --enable-lcms
log_info "Building libraw with $jobs jobs"
run_logged "$report_directory/build-libraw.log" \
  make -j"$jobs" V=1
log_info "Installing libraw"
run_logged "$report_directory/install-libraw.log" \
  make install
popd >/dev/null
verify_static_library libraw_r.a
verify_package_version libraw_r "$(dependency_value libraw version)"
rm -f "$prefix_directory/lib/libraw.la" "$prefix_directory/lib/libraw_r.la"
libraw_pc="$prefix_directory/lib/pkgconfig/libraw_r.pc"
[[ -f "$libraw_pc" ]] || die "libraw pkg-config file was not installed: $libraw_pc"
if ! grep -q '^Requires:.*zlib' "$libraw_pc"; then
  sed -i '/^Requires:/s/$/ zlib/' "$libraw_pc"
fi
grep -q '^Requires:.*zlib' "$libraw_pc" \
  || die "Failed to add zlib to $libraw_pc"

openjpeg_source="$(prepare_dependency openjpeg openjpeg.tar.gz)"
rm -f "$openjpeg_source/src/lib/openjp2/opj_config.h" \
  "$openjpeg_source/src/lib/openjp2/opj_config_private.h"
cmake_build openjpeg "$openjpeg_source" \
  -DBUILD_SHARED_LIBS=OFF \
  -DBUILD_STATIC_LIBS=ON \
  -DBUILD_CODEC=OFF \
  -DBUILD_TESTING=OFF \
  -DBUILD_DOC=OFF \
  -DBUILD_JPIP=OFF
verify_static_library libopenjp2.a
verify_package_version libopenjp2 "$(dependency_value openjpeg version)"

shared_libraries="$(find "$prefix_directory/lib" -maxdepth 1 -name '*.so*' -print)"
[[ -z "$shared_libraries" ]] || die "Shared libraries were installed into the static prefix: $shared_libraries"

log_info "Dependency build complete; recording provenance"
python3 "$dependency_script" "$dependency_manifest" --json \
  > "$report_directory/dependencies-all.json"
python3 - "$report_directory/dependencies-all.json" "$report_directory/dependencies.json" <<'PY'
import json
import sys
from pathlib import Path

source = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
target = Path(sys.argv[2])
built = [
    "zlib", "zstd", "libjpeg-turbo", "libpng", "libwebp", "libtiff",
    "lcms2", "brotli", "highway", "libde265", "x265", "aom", "libjxl",
    "libheif", "libraw", "openjpeg",
]
records = []
for name in built:
    entry = source[name]
    records.append({
        "name": name,
        "version": entry.get("version"),
        "repository": entry.get("repository"),
        "source_url": entry.get("source_url"),
        "sha256": entry.get("sha256"),
        "license": entry.get("license"),
        "build_system": entry.get("build_system"),
        "static": entry.get("static") == "true",
        "built": True,
    })
target.write_text(json.dumps(records, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY

imagemagick_archive="$(fetch_archive imagemagick "$imagemagick_source_url" \
  "$imagemagick_source_sha256" "ImageMagick-${imagemagick_ref}.tar.gz")"
imagemagick_source="$(extract_archive imagemagick "$imagemagick_archive")"
[[ -x "$imagemagick_source/configure" ]] \
  || die "ImageMagick configure script was not found after extraction"

static_cc_wrapper="$tools_directory/cc-static"
static_cxx_wrapper="$tools_directory/cxx-static"
cat > "$static_cc_wrapper" <<EOF
#!/bin/sh
exec "$cc" -static "\$@"
EOF
cat > "$static_cxx_wrapper" <<EOF
#!/bin/sh
exec "$cxx" -static "\$@"
EOF
chmod +x "$static_cc_wrapper" "$static_cxx_wrapper"

quantum_depth=8
hdri_flag="--disable-hdri"
if [[ "$quantum" == "Q16" ]]; then
  quantum_depth=16
  hdri_flag="--disable-hdri"
elif [[ "$quantum" == "Q16-HDRI" ]]; then
  quantum_depth=16
  hdri_flag="--enable-hdri"
fi

configure_args=(
  "--prefix=$prefix_directory"
  "--enable-static"
  "--disable-shared"
  "--without-modules"
  "--enable-zero-configuration"
  "--disable-openmp"
  "--disable-opencl"
  "--disable-dependency-tracking"
  "--disable-docs"
  "--without-gcc-arch"
  "--with-quantum-depth=$quantum_depth"
  "$hdri_flag"
  "--with-heic=yes"
  "--with-jxl=yes"
  "--with-jpeg=yes"
  "--with-lcms=yes"
  "--with-png=yes"
  "--with-raw=yes"
  "--with-tiff=yes"
  "--with-openjp2=yes"
  "--with-webp=yes"
  "--with-zlib=yes"
  "--with-zstd=yes"
  "--without-bzlib"
  "--without-lzma"
  "--without-zip"
  "--without-rsvg"
  "--without-xml"
  "--without-freetype"
  "--without-fontconfig"
  "--without-x"
  "--without-djvu"
  "--without-openexr"
  "--without-gslib"
  "--without-perl"
  "--without-magick-plus-plus"
  "--without-jbig"
  "--without-lqr"
  "--without-pango"
  "--without-thorvg"
  "--without-uhdr"
  "--without-wmf"
  "--host=$compiler_triple"
)

log_info "Configuring ImageMagick $imagemagick_ref $quantum for $target_triple"
imagemagick_configure_ldflags="-no-pie -L$prefix_directory/lib"
imagemagick_link_ldflags="-all-static -no-pie -L$prefix_directory/lib"
pushd "$imagemagick_source" >/dev/null
run_logged "$report_directory/imagemagick-configure.log" \
  env CC="$static_cc_wrapper" CXX="$static_cxx_wrapper" \
    LDFLAGS="$imagemagick_configure_ldflags" \
    ./configure "${configure_args[@]}"
log_info "Compiling ImageMagick with $jobs jobs"
run_logged "$report_directory/imagemagick-build.log" \
  make -j"$jobs" V=1 LDFLAGS="$imagemagick_link_ldflags"
make -n V=1 LDFLAGS="$imagemagick_link_ldflags" -W utilities/magick \
  > "$report_directory/imagemagick-link-dry-run.log" 2>&1 || true
log_info "Installing ImageMagick"
run_logged "$report_directory/imagemagick-install.log" \
  make install V=1 LDFLAGS="$imagemagick_link_ldflags"
popd >/dev/null

installed_binary="$prefix_directory/bin/magick"
[[ -x "$installed_binary" ]] || die "ImageMagick executable was not produced: $installed_binary"
installed_description="$(file -b "$installed_binary")"
printf '%s\n' "$installed_description" | tee "$report_directory/installed-file.txt"
if [[ "$installed_description" != *"ELF"* ]]; then
  die "Installed ImageMagick entry point is not an ELF executable: $installed_binary"
fi

"$strip_tool" --strip-all "$installed_binary"

artifact_name="imagemagick-linux-${target_arch}-musl-static-${quantum}"
artifact="$artifact_directory/$artifact_name"
cp "$installed_binary" "$artifact"
chmod 0755 "$artifact"

file "$artifact" | tee "$report_directory/file.txt"
readelf -l "$artifact" > "$report_directory/program-headers.txt"
readelf -d "$artifact" > "$report_directory/dynamic-section.txt" 2>&1 || true

log_info "Hiding dependency prefix before isolated verification"
prefix_disabled="$prefix_directory.disabled"
rm -rf "$prefix_disabled"
mv "$prefix_directory" "$prefix_disabled"

log_info "Verifying static ELF and architecture"
run_logged "$report_directory/verify-static.log" \
  "$repository_root/scripts/verify/verify-static-linux.sh" "$artifact" "$target_arch"
log_info "Verifying no debug information"
"$repository_root/scripts/verify/verify-debug-info.sh" \
  "$artifact" "$report_directory/debug-info-report.json" \
  | tee "$report_directory/debug-verification.txt"
log_info "Verifying single-file execution"
"$repository_root/scripts/verify/verify-single-file.sh" "$artifact" \
  | tee "$report_directory/single-file-verification.txt"
log_info "Verifying shared runtime checks"
python3 "$repository_root/scripts/verify/verify-runtime.py" "$artifact" \
  --quantum "$quantum" \
  --require-zero-configuration \
  --require-delegate heic \
  --require-delegate jxl \
  --require-delegate lcms \
  --require-delegate raw \
  --require-delegate jp2 \
  --require-format-rw PNG \
  --require-format-rw JPEG \
  --require-format-rw TIFF \
  --require-format-rw WEBP \
  --require-format-rw AVIF \
  --require-format-rw HEIC \
  --require-format-rw HEIF \
  --require-format-rw GIF \
  --require-format-rw JXL \
  --require-format-rw JP2 \
  --require-format-rw J2K \
  --require-format-rw BMP \
  --work-directory "$temporary_directory" \
  --version-output "$report_directory/version.txt" \
  --format-list-output "$report_directory/list-format.txt" \
  --output "$report_directory/RUNTIME.json" \
  > "$report_directory/runtime-verification.txt"
log_info "Verifying format read/write paths"
python3 "$repository_root/scripts/verify/verify-formats.py" "$artifact" \
  --work-directory "$temporary_directory" \
  --output "$report_directory/FORMATS.json" \
  > "$report_directory/formats-verification.txt"
log_info "Verifying ICC color management"
lcms_profile_directory="$sources_directory/lcms2/testbed"
"$repository_root/scripts/verify/verify-icc.sh" "$artifact" \
  --rgb "$lcms_profile_directory/ibm-t61.icc" \
  --rgb-alt "$lcms_profile_directory/crayons.icc" \
  --cmyk "$lcms_profile_directory/test1.icc" \
  --output "$report_directory/ICC.json" \
  | tee "$report_directory/icc-verification.txt"
log_info "Verifying genuine RAW decoding"
python3 "$repository_root/scripts/verify/verify-raw.py" "$artifact" \
  "$repository_root/tests/fixtures/raw" \
  --work-directory "$temporary_directory" \
  --require \
  --output "$report_directory/RAW.json" \
  > "$report_directory/raw-verification.txt"

log_info "Generating build metadata"
(cd "$artifact_directory" && sha256sum "$artifact_name" > "$artifact_name.sha256")

compiler_version="$("$cc" --version | head -n 1)"
cxx_version="$("$cxx" --version | head -n 1)"
linker_path="$(dirname "$cc")/$(basename "$cc" | sed -E 's/g(cc|\+\+)$/ld/')"
if [[ -x "$linker_path" ]]; then
  linker_version="$("$linker_path" --version | head -n 1)"
else
  linker_version="$(readelf --version | head -n 1)"
fi
cmake_version="$(cmake --version | head -n 1)"
make_version="$(make --version | head -n 1)"
libc_version=""
if command -v apk >/dev/null 2>&1; then
  libc_version="$(apk info -v musl 2>/dev/null | head -n 1 || true)"
fi

python3 "$repository_root/scripts/common/generate-build-info.py" \
  --output "$report_directory/BUILDINFO.json" \
  --binary "$artifact" \
  --platform "linux-${target_arch}-musl" \
  --architecture "$target_arch" \
  --build-architecture "$host_arch" \
  --target-os linux \
  --target-libc musl \
  --target-triple "$target_triple" \
  --quantum "$quantum" \
  --source-revision "$imagemagick_ref" \
  --source-url "$imagemagick_source_url" \
  --source-sha256 "$imagemagick_source_sha256" \
  --compiler-version "$compiler_version" \
  --cxx-version "$cxx_version" \
  --linker-version "$linker_version" \
  --cmake-version "$cmake_version" \
  --make-version "$make_version" \
  --libc-version "${libc_version:-unknown}" \
  --dependencies-json "$report_directory/dependencies.json" \
  --version-output "$report_directory/version.txt" \
  --configure-output "$report_directory/imagemagick-configure.log" \
  --static-linked \
  --tested

python3 - \
  "$report_directory/build-report.json" \
  "$artifact" \
  "$report_directory/FORMATS.json" \
  "$report_directory/debug-info-report.json" \
  "$report_directory/ICC.json" \
  "$report_directory/RAW.json" \
  "$target_arch" \
  "$target_triple" \
  "$quantum" \
  "$imagemagick_ref" \
  "$imagemagick_source_url" \
  "$imagemagick_source_sha256" <<'PY'
import hashlib
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

(
    report_path,
    artifact_path,
    formats_path,
    debug_path,
    icc_path,
    raw_path,
    architecture,
    target_triple,
    quantum,
    imagemagick_ref,
    source_url,
    source_sha256,
) = sys.argv[1:]

artifact = Path(artifact_path)
formats = json.loads(Path(formats_path).read_text(encoding="utf-8"))
debug = json.loads(Path(debug_path).read_text(encoding="utf-8"))
icc = json.loads(Path(icc_path).read_text(encoding="utf-8"))
raw = json.loads(Path(raw_path).read_text(encoding="utf-8"))
icc_tests = icc.get("icc", {})

def digest(path: Path) -> str:
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()

report = {
    "schema_version": 1,
    "status": "passed",
    "generated_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "target": {
        "platform": f"linux-{architecture}-musl",
        "architecture": architecture,
        "triple": target_triple,
        "quantum": quantum,
    },
    "imagemagick": {
        "ref": imagemagick_ref,
        "source_url": source_url,
        "sha256": source_sha256,
    },
    "artifact": {
        "filename": artifact.name,
        "sha256": digest(artifact),
        "size": artifact.stat().st_size,
        "static_linked": True,
        "debug_info": bool(debug.get("debug_info_present")),
    },
    "verification": {
        "static_elf": True,
        "debug_info_present": bool(debug.get("debug_info_present")),
        "single_file_execution": True,
        "formats_passed": formats.get("all_required_passed"),
        "advanced_format_tests_passed": not formats.get("advanced_failed", []),
        "advanced_format_failures": formats.get("advanced_failed", []),
        "format_count": len(formats.get("tests", {})),
        "failed_formats": formats.get("failed", []),
        "icc_delegate": icc.get("lcms", {}).get("enabled", False),
        "icc_profile_tests_passed": all(
            icc_tests.get(name, False)
            for name in ("rgb_to_rgb", "rgb_to_cmyk", "cmyk_to_rgb")
        ),
        "raw_fixtures_passed": raw.get("all_required_passed"),
        "raw_fixture_count": raw.get("fixture_count"),
    },
}
Path(report_path).write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY

log_info "Linux $target_arch musl $quantum static build passed"
printf '%s\n' "$artifact"
