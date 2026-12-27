#!/usr/bin/env python3
"""Assemble a relocatable runtime and bundle its non-system dependencies."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile


def output(*arguments):
    return subprocess.check_output(arguments, text=True)


def is_elf(path):
    with path.open("rb") as stream:
        return stream.read(4) == b"\x7fELF"


def system_elf(name):
    return re.fullmatch(
        r"(?:ld-linux[^/]*|ld-musl-[^/]*|lib(?:c|m|dl|pthread|rt|resolv|util)\.so(?:\..*)?)",
        name,
    ) is not None


def bundle_linux(root, kind):
    pending = [path for path in root.rglob("*") if path.is_file() and is_elf(path)]
    if kind == "static-cli":
        program = root / "bin/magick"
        if "INTERP" in output("readelf", "-l", str(program)):
            raise ValueError("Static CLI has a dynamic interpreter")
        if "(NEEDED)" in output("readelf", "-d", str(program)):
            raise ValueError("Static CLI has shared library dependencies")
        return
    seen = set()
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        environment = dict(os.environ, LD_LIBRARY_PATH=str(root / "lib"))
        result = subprocess.run(
            ["ldd", str(path)], env=environment, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False,
        )
        if result.returncode or "not found" in result.stdout:
            raise ValueError(f"Unresolved dependencies for {path}\n{result.stdout}")
        for name, resolved in re.findall(r"^\s*(\S+) => (/\S+)", result.stdout, re.M):
            if system_elf(name):
                continue
            destination = root / "lib" / name
            if not destination.exists():
                shutil.copy2(resolved, destination)
                pending.append(destination)
        subprocess.run([
            "patchelf", "--set-rpath", "$ORIGIN:$ORIGIN/../lib", str(path)
        ], check=True)


def bundle_windows(root, kind, runtime_bin):
    pending = list((root / "bin").glob("*.exe")) + list((root / "bin").glob("*.dll"))
    seen = set()
    system = Path(os.environ["SystemRoot"]) / "System32"
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        imports = re.findall(
            r"DLL Name:\s*(\S+)", output(os.environ["OBJDUMP"], "-p", str(path))
        )
        if not imports:
            raise ValueError(f"Could not inspect PE imports for {path}")
        for name in imports:
            if name.lower().startswith(("api-ms-", "ext-ms-")) or (system / name).exists():
                continue
            if kind == "static-cli":
                raise ValueError(f"Static CLI imports non-system DLL {name}")
            destination = root / "bin" / name
            if destination.exists():
                continue
            source = runtime_bin / name
            if not source.is_file():
                raise ValueError(f"Missing runtime DLL {name}")
            shutil.copy2(source, destination)
            pending.append(destination)


def copy_licenses(root, sources, runtime_prefix, kind):
    for source in sorted(sources.iterdir()):
        if not source.is_dir():
            continue
        destination = root / "licenses" / source.name
        destination.mkdir(parents=True)
        for item in source.iterdir():
            if item.name.upper().startswith(("LICENSE", "COPYING", "NOTICE", "PATENTS")):
                if item.is_dir():
                    shutil.copytree(item, destination / item.name)
                else:
                    shutil.copy2(item, destination)
        if source.name == "jpeg":
            shutil.copy2(source / "README.ijg", destination)
        if not any(destination.iterdir()):
            raise ValueError(f"Missing license for {source.name}")
    # Compiler runtimes are included in shared packages and linked into static CLIs.
    runtime_licenses = root / "licenses/compiler-runtime"
    runtime_licenses.mkdir()
    license_source = Path(__file__).resolve().parent / "licenses"
    if os.environ["TARGET_PLATFORM"] == "windows" and os.environ["TARGET_ARCH"] == "arm64":
        notices = ["LLVM-LICENSE.txt"]
    else:
        notices = ["GCC-GPL-3.0.txt", "GCC-Runtime-Exception.txt"]
    if os.environ["TARGET_PLATFORM"] == "linux" and kind == "static-cli":
        notices.append(
            "musl-COPYRIGHT.txt" if os.environ["TARGET_LIBC"] == "musl"
            else "glibc-LGPL-2.1.txt"
        )
    for name in notices:
        shutil.copy2(license_source / name, runtime_licenses)
    candidates = list((runtime_prefix / "share/licenses").glob("*"))
    candidates += list(Path("/usr/share/doc").glob("gcc-*-base"))
    for item in candidates:
        if not re.search(r"gcc|libc\+\+|libunwind|compiler-rt|mingw|winpthread", item.name):
            continue
        if (item / "copyright").is_file():
            shutil.copy2(item / "copyright", runtime_licenses / (item.name + ".txt"))
        elif item.is_dir():
            shutil.copytree(item, runtime_licenses / item.name)


def package(install, sources, distribution, variant, kind, runtime_prefix):
    platform = os.environ["TARGET_PLATFORM"]
    target = f"{platform}-{os.environ['TARGET_ARCH']}"
    if platform == "linux":
        target += "-" + os.environ["TARGET_LIBC"]
    version = os.environ["IMAGEMAGICK_VERSION"]
    suffix = "static" if kind == "static-cli" else kind
    name = f"ImageMagick-{version}-{variant}-{target}-{suffix}"
    with tempfile.TemporaryDirectory(prefix="imagemagick-package-") as temporary:
        root = Path(temporary) / name
        binary = root / "bin"
        binary.mkdir(parents=True)
        extension = ".exe" if platform == "windows" else ""
        shutil.copy2(install / "bin" / ("magick" + extension), binary)
        configuration = binary if platform == "windows" else root / "etc/ImageMagick-7"
        configuration.mkdir(parents=True, exist_ok=True)
        for item in (install / "etc/ImageMagick-7").glob("*.xml"):
            shutil.copy2(item, configuration)
        if not (configuration / "policy.xml").is_file():
            raise ValueError("ImageMagick runtime configuration is missing")
        configure_xml, = install.rglob("configure.xml")
        shutil.copy2(configure_xml, configuration)
        shutil.copytree(install / "share/ImageMagick-7", root / "share/ImageMagick-7")
        shutil.copy2(sources / "imagemagick/config/sRGB.icm", root / "sRGB.icc")
        if kind == "shared-runtime":
            library = binary if platform == "windows" else root / "lib"
            library.mkdir(exist_ok=True)
            pattern = "bin/*Magick*.dll" if platform == "windows" else "lib/libMagick*.so*"
            for item in install.glob(pattern):
                if item.is_symlink() and platform == "linux":
                    (library / item.name).symlink_to(os.readlink(item))
                else:
                    shutil.copy2(item, library)
            if not any(library.glob("*MagickWand*")):
                raise ValueError("MagickWand shared library is missing")
        if platform == "windows":
            bundle_windows(root, kind, runtime_prefix / "bin")
        else:
            bundle_linux(root, kind)
        for path in root.rglob("*"):
            if path.is_symlink() or not path.is_file():
                continue
            if (platform == "linux" and is_elf(path)) or path.suffix.lower() in (".exe", ".dll"):
                subprocess.run([os.environ["STRIP"], "--strip-unneeded", str(path)], check=True)
        copy_licenses(root, sources, runtime_prefix, kind)
        dependencies = json.loads(Path("scripts/dependencies.lock.json").read_text())
        versions = "\n".join(f"{key} {value['version']}" for key, value in dependencies.items())
        external = (
            "Windows 10/11 or Windows Server with the Universal C Runtime.\n"
            if platform == "windows" else
            f"The host's {os.environ['TARGET_LIBC']} C library and loader for shared-runtime.\n"
            "The static CLI has no shared library dependencies.\n"
        )
        (root / "RUNTIME.txt").write_text(
            f"ImageMagick {version} {variant} {kind} {target}\n\n"
            f"Run bin/magick{extension}. HEIC encoding uses the built-in x265 encoder.\n"
            "All codec libraries are statically linked. Shared packages bundle non-system runtimes.\n"
            f"External runtime requirements\n{external}"
            "For bindings set MAGICK_HOME to this directory and MAGICK_CONFIGURE_PATH to "
            + ("its bin directory.\n" if platform == "windows" else "its etc/ImageMagick-7 directory.\n")
            + "Use the MagickWand library in bin (Windows) or lib (Linux).\n"
            "External delegate programs and fonts must be supplied for formats that need them.\n\n"
            "This software is based in part on the work of the Independent JPEG Group.\n"
            "See licenses/ for ImageMagick, codec, and compiler runtime license notices.\n\n"
            f"Codec versions\n{versions}\n",
            encoding="utf-8",
        )
        archive = distribution / (name + ".tar.gz")
        with tarfile.open(archive, "w:gz") as output_archive:
            output_archive.add(root, arcname=name)
        checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
        archive.with_name(archive.name + ".sha256").write_text(
            f"{checksum}  {archive.name}\n", encoding="utf-8"
        )
        print(f"Packaged {archive.name}", flush=True)


if __name__ == "__main__":
    package(
        Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]),
        sys.argv[4], sys.argv[5], Path(sys.argv[6]),
    )
