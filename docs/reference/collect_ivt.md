# Collect IVT data with dimension columns as factors

Like
[`dplyr::collect()`](https://dplyr.tidyverse.org/reference/compute.html),
but each dimension column becomes a factor whose levels are the table's
full member list in the file's order: members filtered out of the rows
stay visible as levels, and members sort as StatCan orders them.
Geography columns stay character (see
[`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md)).

## Usage

``` r
collect_ivt(
  x,
  members = NULL,
  dim_names = c("slug", "label"),
  language = NULL,
  ...
)
```

## Arguments

- x:

  An `ivt` object from
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md),
  the Arrow connection
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  returns (or a `dplyr` query on it), or the path of a Parquet written
  by
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md),
  labelled or integer-id.

- members:

  A level table from
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md).
  Default: the one `x` carries (its `members` attribute or the Parquet's
  metadata).

- dim_names:

  Name the data-dimension columns by slug (`"slug"`, default) or by full
  dimension name (`"label"`), as in
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).

- language:

  Language of the factor levels: `"en"`, `"fr"` or the code of the
  table's own second language (see
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)).
  `NULL` (default) is `"en"` for an `ivt` object and the language the
  Parquet was written in otherwise
  ([`ivt_parquet_language()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_language.md)).

- ...:

  For `ivt` objects, passed to
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md).

## Value

A tibble with the dimension columns as factors. It keeps the member
table as its `members` attribute, so
[`label_ivt_columns()`](https://mountainmath.github.io/canivt/reference/label_ivt_columns.md)
still applies.

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
df <- collect_ivt(ivt)
# data-dimension columns become factors whose levels are the full member list
fac <- names(df)[vapply(df, is.factor, logical(1))]
head(levels(df[[fac[1]]]))
#> [1] "Total - Type of collective dwelling"                                                 
#> [2] "Health care and related facilities"                                                  
#> [3] "Hospitals"                                                                           
#> [4] "Nursing homes"                                                                       
#> [5] "Residences for senior citizens"                                                      
#> [6] "Facilities that are a mix of both a nursing home and a residence for senior citizens"
```
