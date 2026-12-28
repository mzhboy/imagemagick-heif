# Releases

Release tags include the ImageMagick version, x265 version, workflow run identity, and UTC timestamp. Binary asset names are fixed by platform and Quantum configuration.

The release workflow remains gated until every required matrix target produces a tested artifact. `scripts/release/generate-release-tag.sh` and `scripts/release/generate-manifest.py` are ready for that phase.
