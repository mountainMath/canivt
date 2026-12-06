# Get the missing cells of a table

The cells the file marks as missing rather than zero, with the reason it
states (`symbol` / `status`; `NA` where it states none), from whichever
form the table is in. On the published table these are its
`is.na(value)` rows; for a store-only table (`complete = FALSE`) they
are the only thing that separates a suppressed cell from a zero.

## Usage

``` r
ivt_missing(x)
```

## Arguments

- x:

  An `ivt` object from `read_ivt(missing = TRUE)`, a `.parquet` path, or
  the Arrow connection from
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md).

## Value

For an `ivt`, its `missing` tibble (member-id coordinates). For a
Parquet, a lazy Arrow query with the coordinates of the data: the rows
without a value, or a store-only table's `_missing.parquet` sidecar.
`NULL` where there is neither.

## See also

[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md),
[`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md),
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt_missing(read_ivt(path, missing = TRUE))
#> # A tibble: 0 × 5
#> # ℹ 5 variables: geo <int>, type <int>, collective <int>, symbol <chr>,
#> #   status <chr>
```
