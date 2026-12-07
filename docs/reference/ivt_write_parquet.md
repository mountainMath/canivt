# Write an IVT table to Parquet

Writes one Parquet file that holds the whole decoded table:

## Usage

``` r
ivt_write_parquet(
  x,
  path = NULL,
  labels = TRUE,
  members = FALSE,
  missing = TRUE,
  dim_names = c("slug", "label"),
  language = "en",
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

  Output `.parquet` path. Defaults to `<product_id>.parquet` in the data
  cache
  ([ivt_cache_dir("data")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)).

- labels:

  Write labelled columns with their ids (`TRUE`, default) or the compact
  integer-id table of
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(labels = FALSE)`.

- members:

  Also write
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md)
  as `<name>_members.parquet` next to `path`. Default `FALSE`: the file
  carries its members in its metadata.

- missing:

  Only for a store-only table, read with
  `read_ivt(missing = TRUE, complete = FALSE)`: also write its missing
  cells
  ([`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md))
  as `<name>_missing.parquet` next to `path` (`TRUE`, default). The
  published table needs none: its flagged cells are rows of the data.

- dim_names, language:

  Passed to
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).
  The metadata carries both languages whatever `language` is.

- options:

  Only when `x` is a file path: reader options from
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md).

- chunk_cells:

  Only when `x` is a file path: how many grid rows to decode and write
  at a time (default: the `chunk_cells` of `options`, 5e6). Chunks
  follow the dimension the file pages on, usually geography; a table
  that pages on none is held whole, within `max_cells`.

- source:

  Where the `.ivt` came from, if known: a named list recorded as it is
  in the metadata, e.g.
  `list(kind = "statcan", catalogue = "98-10-0044-01")`.
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  fills it in. The file's name, size and MD5 are always recorded, never
  its directory.

- unique_labels:

  Make the labels of each dimension unique (`TRUE`, default) or write
  them as the file declares them (`FALSE`), in which case two members of
  a dimension can share a label and are told apart by their ids. See
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).

- ...:

  Passed to
  [`arrow::write_parquet()`](https://arrow.apache.org/docs/r/reference/write_parquet.html).
  Compression is zstd at level 9 unless `compression` /
  `compression_level` are given; member-id columns are written without
  dictionary encoding unless `use_dictionary` is; and column statistics
  are written for `geo_id`, the geography's identifier and name, the
  dimension labels and the values unless `write_statistics` is.

## Value

`path`, invisibly.

## Details

- **the data**, one row per cell. Each data dimension is a label column
  and an integer `<column>_id` column (StatCan's member id); the
  geography is `geo_id` and one column per attribute the file declares
  for it. Then `value` and, on the published table, `symbol` / `status`.

- **the metadata**, as JSON in the file's key-value metadata, which any
  Parquet reader exposes: the canivt version, the source of the `.ivt`,
  titles, every dimension's members in both languages, footnotes and the
  cell-status legend.
  [`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)
  reads it back. Entries a reader that knows nothing of canivt can use
  sit beside it (`title_en`, `title_fr`, `language`, `languages`,
  `columns`, `primary_key`, `source_url`).

Labels are written in one language, trimmed of their indentation and, by
default, made unique within their dimension: a name two members share is
qualified by its ancestors (`"Male > 0 to 4 years"`), then by its member
id. `unique_labels = FALSE` writes them as the file declares them.
Either way the declared label is in the metadata and the member id is
beside the label. Geography names are written as they are, and many
repeat: tell geographies apart by `geo_uid` or `geo_id`.

What a geography column already determines is stored once, in the
metadata, instead of on every row: the quality notes (by `dqf_code`),
the area type (by `geo_level` and `geo_type_abbr`) and the other
language's names.
[`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)
returns the complete geography table.

Rows are written geography by geography, in member order, and within a
geography with any large dimension (more than 255 members) varying
slower than the small ones, whatever the order of the dimensions in the
`.ivt`: columns then form long runs, which can make the file several
times smaller. A table without a geography is written in the order it
decodes. A file too large to sort in memory is put in order by a second
pass over the written file.

## See also

[`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md),
[`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md),
[`ivt_coordinate()`](https://mountainmath.github.io/canivt/reference/ivt_coordinate.md),
[`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
if (requireNamespace("arrow", quietly = TRUE)) {
  out <- ivt_write_parquet(ivt, file.path(tempdir(), "98100044.parquet"))
  file.exists(out)
  # the same file, without holding the completed table in memory
  ivt_write_parquet(path, file.path(tempdir(), "streamed.parquet"))
}
```
