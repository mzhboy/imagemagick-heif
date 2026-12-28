# ImageMagick Static

Build automation for portable ImageMagick binaries with static third-party dependencies.

The repository is being implemented in phases described in [PROJECT_SPEC.md](PROJECT_SPEC.md). The current first version provides the repository foundation, pinned local dependency metadata, build entry points, verification scripts, release metadata helpers, and GitHub Actions skeletons.

## Local commands

Validate the repository manifests and shell scripts with:

```bash
./scripts/validate.sh
```

Build a Q16 Linux target from an ImageMagick source checkout with:

```bash
./scripts/imagemagick/build-linux.sh \
  --source /path/to/ImageMagick \
  --prefix "$PWD/build/prefix" \
  --quantum Q16
```

The build script expects dependencies to be installed into the selected prefix. Dependency compilation is intentionally kept separate so every dependency can be recorded and verified independently.

## Current scope

- Phase 1 repository foundation is implemented.
- Linux build and verification entry points are ready for the first target.
- Windows x86_64 and ARM64 static Q8, Q16, and Q16-HDRI builds are implemented and exercised by the Windows CI matrix with isolated codec read/write checks.
- The complete 12-target release matrix, remaining codec integration, and RAW support remain subsequent phases.

No release artifact is advertised as complete until it has passed the verification scripts against the actual binary.

## License

The automation in this repository is released under the MIT License. ImageMagick and every bundled dependency retain their own licenses. See `manifests/licenses.yml` for the dependency license inventory.
