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

The Windows phase-2 entry point downloads and verifies the pinned x265 source, builds `x265-static.lib` with the static MSVC runtime, and adds libheif's upstream `encoder_x265.cc` directly to the generated libheif project. The static library is registered through ImageMagick Configure's existing `Artifacts/pre-build-libs.txt` mechanism so only the application link step consumes it, and the solution-wide include paths remain untouched. The build fails if x265 is missing, the checksum is wrong, or HEIC, HEIF, and AVIF cannot each be written and read from an isolated directory. This is required because the ImageMagick-maintained Windows HEIF configuration does not include x265 by default.

The Windows workflow builds all six targets: x86_64 and ARM64, each with Q8, Q16, and Q16-HDRI. x86_64 targets run on `windows-2025`; ARM64 targets run natively on `windows-11-arm` so the generated executable is executed and verified on its target architecture. The script selects the Configure executable and Visual Studio host tools for the runner architecture while passing the target architecture separately to Configure and MSBuild.

The resulting binary is expected to report `rw+` for `AVIF`, `HEIC`, and `HEIF` in `magick -list format`. A line showing `r--` is a failed Windows codec build even when the compile job itself succeeds.

```powershell
.\scripts\imagemagick\configure-windows.ps1 -Source C:\src\ImageMagick -BuildDirectory build\windows-Q16 -Quantum Q16
.\scripts\imagemagick\build-windows.ps1 -BuildDirectory build\windows-Q16 -Prefix build\prefix

# ImageMagick's maintained Windows dependency checkout with static HEIC/HEIF encoding
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture x64 -Quantum Q16
.\scripts\imagemagick\build-windows-phase2.ps1 -Architecture ARM64 -Quantum Q16-HDRI
```
