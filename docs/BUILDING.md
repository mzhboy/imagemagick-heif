# Building

The first implementation phase separates dependency compilation from ImageMagick compilation. This keeps each static archive, source checksum, and compiler choice visible in build metadata.

## Linux

Use a musl toolchain or an Alpine build environment. Provide an ImageMagick source checkout and an isolated install prefix.

```bash
./scripts/imagemagick/build-linux.sh \
  --source /path/to/ImageMagick \
  --prefix "$PWD/build/prefix" \
  --target-arch x86_64 \
  --quantum Q16
```

The script configures static libraries, disables ImageMagick modules, removes debug information from the installed executable, and leaves configure and build logs in the build directory.

The first phase does not claim that every optional codec is linked. The dependency prefix must be populated and inspected before enabling a release target.

## Windows

Windows uses a separate CMake and MSVC entry point because ImageMagick's Windows build system and runtime library settings differ from the Unix build.

```powershell
.\scripts\imagemagick\configure-windows.ps1 -Source C:\src\ImageMagick -BuildDirectory build\windows-Q16 -Quantum Q16
.\scripts\imagemagick\build-windows.ps1 -BuildDirectory build\windows-Q16 -Prefix build\prefix
```
