# StatCan's coordinate of each row

StatCan identifies a cell by its `COORDINATE`: the member id of each
dimension, geography first, joined by `"."`. A canivt Parquet file
stores the ids as separate integer columns, which compress and filter
far better; this joins them.

## Usage

``` r
ivt_coordinate(x, columns = NULL)
```

## Arguments

- x:

  A data frame read from a canivt Parquet file that still holds the id
  columns.

- columns:

  The id columns, in coordinate order. Defaults to
  `ivt_parquet_metadata(x)$columns$coordinate`, which needs `x` to carry
  its `path` attribute.

## Value

A character vector, one coordinate per row.

## See also

[`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
if (requireNamespace("arrow", quietly = TRUE) &&
    requireNamespace("jsonlite", quietly = TRUE)) {
  out <- ivt_write_parquet(path, file.path(tempdir(), "98100044.parquet"))
  df <- arrow::read_parquet(out)
  head(ivt_coordinate(df, ivt_parquet_metadata(out)$columns$coordinate))
}
#> [1] "1.1.1" "1.1.2" "1.2.1" "1.2.2" "1.3.1" "1.3.2"
```
