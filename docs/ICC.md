# ICC color management

Little CMS is tracked separately from ICC profile data. A future phase will pin lcms2, add licensed profile fixtures, and test actual RGB and CMYK transformations.

`scripts/verify/verify-icc.sh` checks that a built executable reports the lcms delegate. This check alone does not establish that every profile conversion works.
