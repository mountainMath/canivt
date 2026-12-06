# Read the metadata a canivt Parquet file carries

Reads back the metadata
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
and
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
store in the Parquet file itself.

## Usage

``` r
ivt_parquet_metadata(x)

# S3 method for class 'ivt_parquet_metadata'
format(x, width = getOption("width"), ...)

# S3 method for class 'ivt_parquet_metadata'
print(x, ...)
```

## Arguments

- x:

  A Parquet path, the Arrow connection
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  returns, a dplyr query on it, or a collected table that still has its
  `path` attribute.

- width:

  Width of the printed lines; longer text is cut to it.

- ...:

  Passed from [`print()`](https://rdrr.io/r/base/print.html) to
  [`format()`](https://rdrr.io/r/base/format.html); otherwise unused.

## Value

A list, or `NULL` for a file without this metadata (one written by an
older canivt):

- `layout`, `canivt_version`, `written` – the layout number of the file
  (what a reader should branch on), the version that wrote it, and when;

- `source` – the catalogue entry or URL the `.ivt` was fetched from, as
  far as known, and the file's name, size and MD5;

- `language`, `dim_names`, `labels`, `complete` – how it was written;

- `table` – the table-level metadata of
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md);

- `status_legend` – the file's cell-status legend;

- `columns` – which column is what, and `coordinate`: the id columns in
  the order StatCan's `COORDINATE` joins them;

- `dimensions` – per dimension its names and texts in both languages,
  its columns, its declared groups and its `members` (`member_id`,
  `label` / `label_fr` as the file declares them, `level` / `level_fr`
  as written, plus hierarchy, descriptions and attributes);

- `footnotes`;

- `geography` – what was taken out of the geography columns (see
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md));
  [`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)
  puts the table back together.

It prints as a summary and is otherwise an ordinary list.

[`format()`](https://rdrr.io/r/base/format.html) returns the printed
lines as a character vector,
[`print()`](https://rdrr.io/r/base/print.html) its argument, invisibly.

## See also

[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md),
[`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md),
[`ivt_coordinate()`](https://mountainmath.github.io/canivt/reference/ivt_coordinate.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
if (requireNamespace("arrow", quietly = TRUE) &&
    requireNamespace("jsonlite", quietly = TRUE)) {
  out <- ivt_write_parquet(path, file.path(tempdir(), "98100044.parquet"))
  m <- ivt_parquet_metadata(out)
  m
  m$canivt_version
  m$table$title_en
}
#> [1] "Type of collective dwelling and collective dwellings occupied by usual residents and population in collective dwellings: Canada, provinces and territories"
```
