# canivt: Read '.ivt' Data Tables and Convert Them to 'Parquet' and 'CSV'

Decodes data tables stored in the '.ivt' file format, the
multidimensional table files that statistical agencies such as
Statistics Canada distribute for the 'Beyond 20/20' table browser, into
tidy data frames. Converts them to 'Parquet' files, or to archives of
'CSV' files, that keep the metadata of the table beside its cells:
dimension members in every language the file declares, geographic
identifiers, footnotes, and the flags of suppressed or unavailable
cells. The format is undocumented; the decoder reads the declarations in
the file itself and is described in the package vignettes. Helper
functions find and download the tables Statistics Canada publishes under
its Open Licence (<https://www.statcan.gc.ca/en/reference/licence>) and
those held by the 'Borealis' Dataverse.

## See also

Useful links:

- <https://github.com/mountainMath/canivt>

- <https://mountainmath.github.io/canivt/>

- Report bugs at <https://github.com/mountainMath/canivt/issues>

## Author

**Maintainer**: Jens von Bergmann <jens@mountainmath.ca> \[copyright
holder\]

Authors:

- Jens von Bergmann <jens@mountainmath.ca> \[copyright holder\]
