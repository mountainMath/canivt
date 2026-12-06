# Reader options

The settings that change how an `.ivt` file is read, bundled into one
object so the readers take a single `options` argument:
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md),
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
/
[`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
(when handed a file path) and
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md).

## Usage

``` r
ivt_options(
  quieted_bit = c("zero", "missing"),
  max_cells = getOption("canivt.max_cells", 1e+08),
  chunk_cells = getOption("canivt.chunk_cells", 5e+06),
  strict = getOption("canivt.strict", FALSE)
)
```

## Arguments

- quieted_bit:

  Some files' writer overwrote one cell-status bit in certain words, so
  the absent cell at that bit reads as a zero whatever it was (a
  `canivt_status_nan_quieted` warning names an affected table). `"zero"`
  (default) reads the bit as the file holds it; `"missing"` reports
  those cells missing, reason unstated. Read a table both ways to
  compare.

- max_cells:

  The largest published grid `complete = TRUE` will build in memory.
  Default `getOption("canivt.max_cells", 1e8)`.

- chunk_cells:

  When a file is converted a slice at a time, how many grid rows to
  decode, write and drop at once. Default
  `getOption("canivt.chunk_cells", 5e6)`.

- strict:

  If `TRUE`, every fallback read (`canivt_fallback`) and skipped page is
  an error instead of a warning. Default
  `getOption("canivt.strict", FALSE)`.

## Value

A `canivt_options` object: a list with those four elements.

## See also

[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path, options = ivt_options(quieted_bit = "missing"))
```
