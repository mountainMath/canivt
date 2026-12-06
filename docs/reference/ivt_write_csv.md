# Write an IVT table to CSV

Writes the tidy table as CSV, gzipped by default: the repeated labels
compress by about a factor of ten, and `readr`, `arrow`, `pandas` and
`duckdb` open a `.csv.gz` directly.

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

  Output path. Defaults to `<product_id>.csv.gz` in the data cache
  ([ivt_cache_dir("data")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)).

- labels:

  Write labelled columns with their ids (`TRUE`, default) or the compact
  integer-id table of
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(labels = FALSE)`.

- missing:

  Also write the missing cells
  ([`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md))
  as `<name>_missing.csv.gz` next to `path` (`TRUE`, default) when `x`
  was read with `read_ivt(missing = TRUE)`.

- dim_names, language:

  Passed to
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).
  The metadata carries both languages whatever `language` is.

- compress:

  Gzip the output (`TRUE`, default). `.gz` is appended to a `path` that
  lacks it, and a `path` ending in `.gz` is always compressed.

- options:

  Only when `x` is a file path: reader options from
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md).

- chunk_cells:

  Only when `x` is a file path: how many grid rows to decode and write
  at a time (default: the `chunk_cells` of `options`, 5e6). Chunks
  follow the dimension the file pages on, usually geography; a table
  that pages on none is held whole, within `max_cells`.

- ...:

  Passed to
  [`readr::write_csv()`](https://readr.tidyverse.org/reference/write_delim.html)
  if available, else
  [`utils::write.table()`](https://rdrr.io/r/utils/write.table.html).

## Value

The path written, invisibly.

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
out <- ivt_write_csv(ivt, file.path(tempdir(), "98100044.csv"))
basename(out)                       # .gz appended
#> [1] "98100044.csv.gz"
head(readLines(out), 3)             # ... and read back transparently
#> [1] "geo_label,geo_name,geo_uid,geo_level,type,collective,value,symbol,status"                                                             
#> [2] "Canada,Canada,2021A000011124,Country,Total - Type of collective dwelling,Collective dwellings occupied by usual residents,24140,NA,NA"
#> [3] "Canada,Canada,2021A000011124,Country,Total - Type of collective dwelling,Population in collective dwellings,657920,NA,NA"             
# the same file, decoded and written a chunk at a time, uncompressed
ivt_write_csv(path, file.path(tempdir(), "streamed.csv"), compress = FALSE)
```
