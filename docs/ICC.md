# ICC color management

## Little CMS integration

Little CMS 2 (lcms2) is compiled statically on both platforms. The resulting executable reports the `lcms` delegate in `magick -version` and supports explicit external ICC profile paths without requiring a profile installation directory or coder modules.

The Linux build compiles the pinned upstream lcms2 2.20 source as a static library without tools, tests, FastFloat, or threading plugins. The Windows build links the Little CMS library provided by ImageMagick's maintained Windows dependency build.

## Profile handling

ImageMagick accepts profiles embedded in images as well as profiles supplied on the command line:

```bash
magick input.jpg -profile sRGB.icc converted.tif
magick tagged.tif -profile cmyk.icc output.tif
magick tagged.tif +profile icc stripped.tif
```

No universal CMYK profile is built into the executable, and no CMYK profile is bundled by default. Operations that require a CMYK or output profile need a user-supplied profile path. Bundled standard profiles and their redistribution terms remain an optional enhancement; the `profiles/` directory is intentionally empty unless a profile has a verified publisher permission and checksum.

## Verification

On Linux, `scripts/verify/verify-icc.sh` first checks that the executable reports `lcms`, then runs actual transformations using RGB monitor profiles and a CMYK printer profile from the pinned Little CMS testbed:

- RGB profile assignment and preservation.
- RGB-to-RGB conversion between two RGB profiles.
- RGB-to-CMYK conversion.
- CMYK-to-RGB round trip.

The build records the results in `ICC.json`, including observed colorspaces, depth, and embedded `icc` profile presence. The test profiles come from the pinned lcms2 source archive and are not embedded in the executable or distributed as release profile assets. Q8 builds remain 8-bit; Q16 and Q16-HDRI builds exercise 16-bit transformations.

On Windows, the package verification checks the `lcms` delegate and, when the build produces `sRGB.icc`, attaches and removes that packaged profile and verifies the profile metadata. Full cross-profile RGB/CMYK transformation testing remains centered on the Linux testbed path; the same statically linked Little CMS engine is included in the Windows executable.

The single-file guarantee applies to the executable and its linked codecs, not to arbitrary external profile data supplied by the user.
