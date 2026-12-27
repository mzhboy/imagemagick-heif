# Release workflow

The active workflow targets Linux x86_64 with glibc and runs on Ubuntu 22.04. It starts on pushes to `main`, daily on a schedule, or through manual dispatch.

The workflow checks the latest official ImageMagick release and skips a build when the release already contains the expected Q8 static CLI artifact for the current commit. Otherwise it installs Ubuntu build dependencies, downloads the ImageMagick source, and builds Q8, Q16, and Q16-HDRI packages.

Each quantum variant produces a static CLI archive and a shared runtime archive, with a matching SHA-256 checksum file. Before packaging, the workflow strips ELF executables and libraries, checks that HEIC/HEIF is listed, and creates a small HEIC image to confirm encoding works.

Shared runtime archives include ImageMagick libraries, coder modules, configuration, and license notices. They use system codec libraries from the build environment, so runtime dependencies and installation guidance are documented in `README.md`.

`release.yml` contains the active build and release commands. The files under `scripts/` are not currently invoked by this workflow.
