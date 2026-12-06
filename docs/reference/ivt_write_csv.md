# Write an IVT table to CSV

A CSV file holds the cells of a table and nothing else, so by default
the table is written as a **zip archive** of CSV files that together
hold what the `.ivt` file does:

## Usage

``` r
ivt_write_csv(
  x,
  path = NULL,
  labels = TRUE,
  missing = TRUE,
  dim_names = c("slug", "label"),
  language = "en",
  compress = TRUE,
  options = ivt_options(),
  chunk_cells = options$chunk_cells,
  source = NULL,
  unique_labels = TRUE,
  ...
)
```

## Arguments

- x:

  An `ivt` object from
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md),
  or the path to an `.ivt` file. A file is decoded and written a chunk
  at a time, so a table larger than memory converts; the written file is
  the same either way.

- path:

  Output path. One ending in `.zip` writes the archive; so does the
  default, `<product_id>_<language>.zip` in the data cache
  ([ivt_cache_dir("data")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)).
  Any other path writes the data table alone.

- labels:

  Write labelled columns with their ids (`TRUE`, default) or the compact
  integer-id table of
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(labels = FALSE)`.

- missing:

  For the archive, and only for a store-only table read with
  `read_ivt(missing = TRUE, complete = FALSE)`: add its missing cells as
  `missing.csv` (`TRUE`, default). For the data table alone: also write
  the missing cells
  ([`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md))
  as `<name>_missing.csv.gz` next to `path` when `x` was read with
  `read_ivt(missing = TRUE)`.

- dim_names, language:

  Passed to
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).
  The metadata carries both languages whatever `language` is.

- compress:

  Only for the data table alone: gzip it (`TRUE`, default). `.gz` is
  appended to a `path` that lacks it, and a `path` ending in `.gz` is
  always compressed.

- options:

  Only when `x` is a file path: reader options from
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md).

- chunk_cells:

  Only when `x` is a file path: how many grid rows to decode and write
  at a time (default: the `chunk_cells` of `options`, 5e6). Chunks
  follow the dimension the file pages on, usually geography; a table
  that pages on none is held whole, within `max_cells`.

- source:

  For the archive: where the `.ivt` came from, as for
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md);
  written to `table_info.csv`.

- unique_labels:

  Make the labels of each dimension unique (`TRUE`, default) or write
  them as the file declares them (`FALSE`), in which case two members of
  a dimension can share a label and are told apart by their ids. See
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).

- ...:

  Passed to
  [`readr::write_csv()`](https://readr.tidyverse.org/reference/write_delim.html)
  if available, else
  [`utils::write.table()`](https://rdrr.io/r/utils/write.table.html).

## Value

The path written, invisibly.

## Details

- `data.csv` – one row per cell: for each dimension a label column and a
  `<column>_id` column, for the geography `geo_id` with its identifier
  and name, then `value` and, on the published table, `symbol` /
  `status`;

- `members.csv`, `geographies.csv`, `footnotes.csv`, `status_legend.csv`
  and the other files of
  [`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md)
  – the members of every dimension in every declared language, every
  geography attribute, the footnotes and what they are attached to, the
  legends;

- `columns.csv` – what each column of `data.csv` is and what it joins
  to;

- `table_info.csv` – titles, reference period, the name, size and MD5 of
  the source file, and how the archive was written;

- `README.txt` – generated for the table: what each file is, how they
  join and how to read the values, for a reader who does not have this
  package.

The archive is the CSV counterpart of the file
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
writes. What it cannot keep is what CSV has no place for: column types
and the order of a dimension's members, which a reader restores from
`members.csv`.

A `path` ending in `.csv` or `.csv.gz` writes the tidy data table alone
instead
([`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md):
labels without ids), gzipped by default. Its metadata can be written
beside it with
[`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md).

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
# \donttest{
# the archive: data, metadata and a README
out <- ivt_write_csv(ivt, file.path(tempdir(), "98100044.zip"))
utils::unzip(out, list = TRUE)$Name
#>  [1] "README.txt"        "data.csv"          "columns.csv"      
#>  [4] "dqf_legend.csv"    "footnotes.csv"     "geographies.csv"  
#>  [7] "members.csv"       "status_legend.csv" "table_info.csv"   
#> [10] "table_record.csv"  "view.csv"         
# the same archive, decoded and written a chunk at a time
ivt_write_csv(path, file.path(tempdir(), "streamed.zip"))
# }
# the data table alone
out <- ivt_write_csv(ivt, file.path(tempdir(), "98100044.csv"))
basename(out)                       # .gz appended
#> [1] "98100044.csv.gz"
head(readLines(out), 3)             # ... and read back transparently
#> [1] "geo_label,geo_name,geo_uid,geo_level,type,collective,value,symbol,status"                                                             
#> [2] "Canada,Canada,2021A000011124,Country,Total - Type of collective dwelling,Collective dwellings occupied by usual residents,24140,NA,NA"
#> [3] "Canada,Canada,2021A000011124,Country,Total - Type of collective dwelling,Population in collective dwellings,657920,NA,NA"             
```
