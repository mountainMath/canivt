# Tidy the missing-cell table

Labels `x$missing` exactly as
[`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)
labels `x$cells`, so the two line up column for column. Requires
`read_ivt(path, missing = TRUE)`.

## Usage

``` r
ivt_tidy_missing(
  x,
  labels = TRUE,
  trim_labels = TRUE,
  dim_names = c("slug", "label"),
  language = "en",
  depth = FALSE
)
```

## Arguments

- x:

  An `ivt` object from
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md).

- labels:

  Replace member ids with member labels (`TRUE`, default) or keep the
  compact integer-id table.

- trim_labels:

  Strip the hierarchy indentation from member labels (`TRUE`, default).

- dim_names:

  Name the data-dimension columns by a terse slug (`"slug"`, default,
  e.g. `age`) or by the full dimension name (`"label"`, e.g.
  `Age of primary household maintainer`).
  [`label_ivt_columns()`](https://mountainmath.github.io/canivt/reference/label_ivt_columns.md)
  relabels slug columns afterwards.

- language:

  Language of labels and label-derived column names: `"en"` (default) or
  `"fr"`. English is used wherever the file has no French.

- depth:

  Add a `<column>_depth` column after each data-dimension column: the
  member's depth in the hierarchy its label indentation implies. Default
  `FALSE`.

## Value

A tibble: the coordinate columns of
[`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md),
then `symbol` and `status` – the reason the file states, `NA` where it
states none. The file's legend is `attr(., "legend")`, the page tally
`attr(., "pages")`.

## See also

[`ivt_missing()`](https://mountainmath.github.io/canivt/reference/ivt_missing.md),
and "Missing values" in
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md).

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path, missing = TRUE)
ivt_tidy_missing(ivt)
#> # A tibble: 0 × 8
#> # ℹ 8 variables: geo_label <chr>, geo_name <chr>, geo_uid <chr>,
#> #   geo_level <chr>, type <chr>, collective <chr>, symbol <chr>, status <chr>
```
