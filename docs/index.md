# canivt

**canivt** reads data tables in the `.ivt` file format and converts them
to tidy data frames, Parquet, or CSV.

IVT (Beyond 20/20) is an undocumented file format widely used by
Statistics Canada to disseminate data; there are isolated instances of
other agencies distributing data in `.ivt` format. It can be read via
the [Beyond 20/20 Browser for Windows operating
systems](https://www.statcan.gc.ca/en/public/beyond20-20) and exported
to CSV, a manual process only available to Windows users that can result
in truncated data and silent data loss on low-memory machines.

An `.ivt` file stores the table as a sparse multidimensional array.
Cells are addressed by position, not by stored keys, and only non-zero
cells are written. The file also contains metadata, including footnotes
and labels in up to two languages. **canivt** converts these faithfully
to Parquet with embedded metadata, or to a zip archive holding the data
as CSV alongside further CSV files for the metadata.

Parquet is the preferred conversion target. It is self-contained,
encoding the metadata and the data schema, and it can be queried
efficiently. For small `.ivt` tables the Parquet file tends to be
larger; for large tables it tends to be considerably smaller than the
original `.ivt` file.

Statistics Canada is the largest publisher of `.ivt` tables, and the
package includes helpers to find and download them from Statistics
Canada and from the Borealis Dataverse. Tables from other publishers
read the same way.

**canivt** is an independent open-source project focused on decoding the
file format. It is not a table browser, and is not affiliated with or
endorsed by the makers of the Beyond 20/20 software or by Statistics
Canada.

See the [documentation](https://mountainmath.github.io/canivt/) for
more: [getting
started](https://mountainmath.github.io/canivt/articles/getting-started.html)
reads and converts a file, and [Statistics Canada census
tables](https://mountainmath.github.io/canivt/articles/statcan-tables.html)
covers finding and downloading them.

## Installation

\
`# install.packages("remotes")`\
`remotes``::`[`install_github`](https://remotes.r-lib.org/reference/install_github.html)`(``"mountainMath/canivt"``)`

Reading a file needs nothing further. Writing and querying Parquet files
needs the `arrow` package installed; `readr` makes CSV writing faster
and `zip` makes it independent of a system `zip` program.

## Reading an `.ivt` file

[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
decodes a file into its cells and its metadata, in memory.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`canivt`](https://github.com/mountainMath/canivt)`)`\
\
`tab`` ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(``"98100044.ivt"``)`\
`tab`\
`#> ── IVT table 98100044 ──`\
`#> Type of collective dwelling and collective dwellings occupied by usual residents ...`\
`#> 448 cells | 14 geographies | 3 dimensions | 10 footnotes`\
`#> geography labelled by name + uid`\
`#> published grid: 448 values, 0 flagged as missing`\
\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``)``                     ``# labelled long table, one value per row`\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``, language ``=`` ``"fr"``)``    ``# the file's second language, where it has one`\
[`collect_ivt`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)`(``tab``)``                  ``# dimensions as factors with all members as levels`\
[`ivt_members`](https://mountainmath.github.io/canivt/reference/ivt_members.md)`(``tab``)``                  ``# every member of every dimension`\
\
[`ivt_metadata`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md)`(``"98100044.ivt"``)``      ``# a summary of the file, without decoding a cell`

The result is the table as published: one row per cell, zeros written
out, and suppressed or unavailable cells as `NA` with the symbol and the
reason the file gives for them.

A small sample file ships with the package:
`system.file("extdata", "98100044.ivt", package = "canivt")`.

## Converting to Parquet or CSV

Both converters take the path of an `.ivt` file and write the table a
chunk at a time, so a table larger than memory converts.

\
[`ivt_write_parquet`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)`(``"98100241.ivt"``, ``"98100241.parquet"``)``  ``# one file: data and metadata`\
[`ivt_write_csv`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)`(``"98100241.ivt"``, ``"98100241.zip"``)``          ``# an archive of CSV files and a README`

**Parquet** is the faithful export. The file holds the data, with member
ids beside the labels and typed columns, and carries everything else as
JSON in its key-value metadata, which any Parquet reader exposes.
[`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)
and
[`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)
read it back in R.

**CSV** has room for the cells only, so
[`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
writes a zip archive: `data.csv`, the metadata as further CSV files, and
a `README.txt` generated for the table that says what each file is and
how they join. It is meant to be handed to somebody who does not use R.

|  | Parquet | CSV archive (`.zip`) |
|----|----|----|
| Cells, published zeros, flagged cells with symbol and reason | ✓ | ✓ |
| Member ids beside labels | ✓ | ✓ |
| Members in every declared language, descriptions, hierarchy | file metadata | `members.csv` |
| Geography identifiers and attributes | columns and file metadata | `geographies.csv` |
| Footnotes and what they are attached to, legends | file metadata | `footnotes.csv`, `status_legend.csv`, … |
| Name, size and MD5 of the source file | ✓ | `table_info.csv` |
| Column types | ✓ | — (read identifiers as text) |
| Order of a dimension’s members | file metadata | `members.csv` |
| Self-describing without canivt | key-value JSON | `README.txt`, `columns.csv` |

Labels are written in one language (`language =`), trimmed of their
indentation and made unique within their dimension: a name two members
share is qualified by its ancestors (`"Male > 0 to 4 years"`), so that a
filter on a label selects one member. `unique_labels = FALSE` writes the
labels exactly as the file declares them; the member ids tell members
apart either way.

A path ending in `.csv` or `.csv.gz` writes the tidy data table alone,
and
[`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md)
writes the metadata files into a directory.

## Getting tables from Statistics Canada

[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
downloads a table, decodes it, caches it as Parquet and returns an
[`arrow`](https://arrow.apache.org/docs/r/) connection to query lazily.
A table is named by its StatCan catalogue number, a Borealis id, or the
name of an `.ivt` file that was manually placed in the cache.

\
`ds`` ``<-`` `[`get_statcan_ivt`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)`(``"98-10-0241"``)``   ``# cached: a second call is instant`\
[`collect_ivt`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)`(``ds``)``                       ``# a tibble, dimensions as factors`\
[`ivt_parquet_metadata`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)`(``ds``)``              ``# members, footnotes, source, ...`

To find a table, search the catalogue of StatCan’s census `.ivt`
products. A snapshot ships with the package;
`statcan_ivt_catalogue(refresh = TRUE)` scrapes the current one, which
takes a few minutes and needs `safeconduct` in an interactive session.

\
`catl`` ``<-`` `[`statcan_ivt_catalogue`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)`(``)`\
[`subset`](https://rdrr.io/r/base/subset.html)`(``catl``, `[`grepl`](https://rdrr.io/r/base/grep.html)`(``"tenure"``, ``title``, ignore.case ``=`` ``TRUE``)``)`

Pre-2021 tables are served from `www12.statcan.gc.ca`, which refuses
plain HTTP requests with a Cloudflare browser check. With the
[`safeconduct`](https://CRAN.R-project.org/package=safeconduct) package
(0.1.1 or later) installed, canivt fetches from that host through a real
browser; without it those fetches fail with a message saying so. The
2021 tables and Borealis need no browser. The [Borealis
article](https://mountainmath.github.io/canivt/articles/borealis.html)
covers the Dataverse holdings, which need an API key.

## Coverage

canivt aims to read every `.ivt` file. It is tested against a corpus of
203 files, all of which decode: Statistics Canada census tables and
profiles from 1981 to 2021, survey and justice tables, Canadian Business
Patterns, custom extracts, and files from outside Statistics Canada —
the JODI world oil database (English and Spanish) and extracts re-saved
by Alberta’s open-data portal.

The format is undocumented, so there may be variants the package has not
seen. If a file does not read, please [open an
issue](https://github.com/mountainMath/canivt/issues) with a link to the
file and a brief description of the failure.

## How it works

Everything is read from declarations in the `.ivt` file. The [file
format
article](https://mountainmath.github.io/canivt/articles/ivt-format.html)
([`vignette("ivt-format")`](https://mountainmath.github.io/canivt/articles/ivt-format.md))
walks through the reverse-engineered format and how the package maps
onto it.

## Related packages

There are several packages that perform related tasks accessing StatCan
data.

The [cansim package](https://mountainmath.github.io/cansim/) is designed
to retrieve and work with public Statistics Canada data tables via the
New Dissemination Model (NDM) API interface. This is the preferred
method to access these tables, but only tables from the 2021 census and
newer are available via this interface. The **cansim** package is
available on CRAN and on
[Github](https://github.com/mountainMath/cansim).

The [cancensus package](https://mountainmath.github.io/cancensus/) ties
into the [CensusMapper](https://censusmapper.ca) data API to retrieve
Statistics Canada census profile data. It provides more pinpointed data
access than pulling entire tables, and it provides access to the
Statistics Canada API for census data that serves newer vintage census
data, albeit with several downsides. The **cancensus** package is
available on CRAN and on
[Github](https://github.com/mountainMath/cancensus).

## Cite **canivt**

If you wish to cite canivt:

von Bergmann, J. (2026). canivt: Read ‘.ivt’ Data Tables and Convert
Them to ‘Parquet’ and ‘CSV’. R package version 0.6.0.

A BibTeX entry for LaTeX users is

      @Manual{canivt,
        author = {Jens {von Bergmann}},
        title = {canivt: Read '.ivt' Data Tables and Convert Them to 'Parquet' and 'CSV'},
        year = {2026},
        note = {R package version 0.6.0},
        url = {https://mountainmath.github.io/canivt/}
      }

## Statistics Canada Attribution

For tables published by Statistics Canada: subject to the Statistics
Canada Open Data License Agreement, licensed products using Statistics
Canada data should employ the following acknowledgement of source:

    Acknowledgment of Source

    (a) You shall include and maintain the following notice on all licensed rights of the Information:

      - Source: Statistics Canada, name of product, reference date. Reproduced and distributed on an "as is" basis with the permission of Statistics Canada.

    (b) Where any Information is contained within a Value-added Product, you shall include on such Value-added Product the following notice:

      - Adapted from Statistics Canada, name of product, reference date. This does not constitute an endorsement by Statistics Canada of this product.

## License

MIT
