#!/usr/bin/env python3
"""Exercise extracted CLI packages and MagickWand in isolated processes."""

import ctypes
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile


def verify_wand(root):
    windows = os.name == "nt"
    library_directory = root / ("bin" if windows else "lib")
    if windows:
        # Keep this handle alive until all MagickWand calls have finished.
        dll_directory = os.add_dll_directory(str(library_directory))
    pattern = "*MagickWand*.dll" if windows else "libMagickWand*.so"
    library = next(library_directory.glob(pattern))
    wand_library = ctypes.CDLL(str(library))
    signatures = {
        "MagickWandGenesis": (None, []),
        "MagickWandTerminus": (None, []),
        "NewMagickWand": (ctypes.c_void_p, []),
        "NewPixelWand": (ctypes.c_void_p, []),
        "PixelSetColor": (ctypes.c_int, [ctypes.c_void_p, ctypes.c_char_p]),
        "MagickNewImage": (ctypes.c_int, [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_size_t, ctypes.c_void_p]),
        "MagickWriteImage": (ctypes.c_int, [ctypes.c_void_p, ctypes.c_char_p]),
        "MagickReadImage": (ctypes.c_int, [ctypes.c_void_p, ctypes.c_char_p]),
        "MagickGetImageWidth": (ctypes.c_size_t, [ctypes.c_void_p]),
        "MagickGetImageHeight": (ctypes.c_size_t, [ctypes.c_void_p]),
        "DestroyMagickWand": (ctypes.c_void_p, [ctypes.c_void_p]),
        "DestroyPixelWand": (ctypes.c_void_p, [ctypes.c_void_p]),
    }
    for name, (result, arguments) in signatures.items():
        function = getattr(wand_library, name)
        function.restype = result
        function.argtypes = arguments
    wand_library.MagickWandGenesis()
    wand = wand_library.NewMagickWand()
    decoded = wand_library.NewMagickWand()
    pixel = wand_library.NewPixelWand()
    try:
        if not all((wand, decoded, pixel)):
            raise RuntimeError("MagickWand allocation failed")
        path = os.fsencode(root / "wand-check.heic")
        operations = (
            lambda: wand_library.PixelSetColor(pixel, b"red"),
            lambda: wand_library.MagickNewImage(wand, 32, 24, pixel),
            lambda: wand_library.MagickWriteImage(wand, path),
            lambda: wand_library.MagickReadImage(decoded, path),
        )
        for operation in operations:
            if not operation():
                raise RuntimeError("MagickWand HEIC round trip failed")
        if (wand_library.MagickGetImageWidth(decoded), wand_library.MagickGetImageHeight(decoded)) != (32, 24):
            raise RuntimeError("MagickWand returned incorrect image dimensions")
    finally:
        wand_library.DestroyPixelWand(pixel)
        wand_library.DestroyMagickWand(decoded)
        wand_library.DestroyMagickWand(wand)
        wand_library.MagickWandTerminus()
        if windows:
            dll_directory.close()


def verify_archive(archive):
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    recorded = archive.with_name(archive.name + ".sha256").read_text().split()
    if recorded != [digest, archive.name]:
        raise ValueError(f"Invalid checksum for {archive.name}")
    # Spaces also exercise relocation across native Windows and MSYS2 paths.
    with tempfile.TemporaryDirectory(prefix="imagemagick runtime ") as temporary:
        with tarfile.open(archive) as package:
            for member in package.getmembers():
                if member.name.startswith("/") or ".." in Path(member.name).parts:
                    raise ValueError(f"Unsafe archive member {member.name}")
                if member.issym() and (Path(member.linkname).is_absolute() or ".." in Path(member.linkname).parts):
                    raise ValueError(f"Unsafe archive link {member.name}")
                if member.isfile() and re.search(r"\.(?:a|la|h|hpp|pc|pdb)$", member.name):
                    raise ValueError(f"Development file in runtime package {member.name}")
            package.extractall(temporary)
        root, = Path(temporary).iterdir()
        if not (root / "sRGB.icc").is_file():
            raise ValueError("Packaged sRGB profile is missing")
        windows = os.name == "nt"
        program = root / "bin" / ("magick.exe" if windows else "magick")
        environment = {
            key: value for key, value in os.environ.items()
            if not key.startswith(("MAGICK_", "LD_", "DYLD_", "PKG_CONFIG"))
        }
        environment["MAGICK_HOME"] = str(root)
        configuration = root / ("bin" if windows else "etc/ImageMagick-7")
        environment["MAGICK_CONFIGURE_PATH"] = str(configuration)
        environment["HOME"] = temporary
        environment["XDG_CONFIG_HOME"] = temporary
        if windows:
            environment["PATH"] = str(Path(os.environ["SystemRoot"]) / "System32")
        version = subprocess.check_output([str(program), "-version"], env=environment, text=True)
        variant = re.search(r"-(Q(?:8|16)(?:-HDRI)?)-", archive.name).group(1)
        if not re.search(rf"\b{variant}\b(?!-HDRI)", version):
            raise ValueError(f"Incorrect quantum configuration\n{version}")
        policy = subprocess.check_output([str(program), "-list", "policy"], env=environment, text=True)
        if str(configuration).replace("\\", "/").lower() not in policy.replace("\\", "/").lower():
            raise ValueError(f"Packaged policy was not loaded\n{policy}")
        for extension in ("png", "jpg", "tiff", "webp", "heic"):
            image = root / ("cli-check." + extension)
            subprocess.run([
                str(program), "-size", "32x24", "xc:red", str(image)
            ], env=environment, cwd=temporary, check=True)
            dimensions = subprocess.check_output([
                str(program), str(image), "-format", "%w %h", "info:"
            ], env=environment, cwd=temporary, text=True)
            if dimensions != "32 24":
                raise ValueError(f"CLI {extension} round trip returned {dimensions!r}")
        if archive.name.endswith("-shared-runtime.tar.gz"):
            subprocess.run([
                sys.executable, str(Path(__file__).resolve()), "--wand", str(root)
            ], env=environment, cwd=temporary, check=True)
        print(f"Verified {archive.name}", flush=True)


if __name__ == "__main__":
    if sys.argv[1] == "--wand":
        verify_wand(Path(sys.argv[2]))
    else:
        archives = sorted(Path(sys.argv[1]).glob("*.tar.gz"))
        if len(archives) != 6:
            raise ValueError(f"Expected six runtime archives, found {len(archives)}")
        for archive in archives:
            verify_archive(archive.resolve())
