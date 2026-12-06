# Relabel slug data columns with their full dimension names

Renames slug-named data-dimension columns (`age`, `tenure`, ...) to the
full dimension name. On an Arrow dataset or query this is lazy. It works
before or after
[`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md),
and `collect_ivt(dim_names = "label")` does both in one call. Geography
columns and columns it has no name for are left alone.

## Usage

``` r
label_ivt_columns(x, members = NULL, language = NULL)
```

## Arguments

- x:

  An Arrow dataset, a dplyr-on-Arrow query, or a data frame.

- members:

  A level table from
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md).
  Default: the one `x` carries (its `members` attribute or the Parquet's
  metadata).

- language:

  `"en"`, `"fr"` or the code of the table's own second language. `NULL`
  (default) is the language the Parquet was written in
  ([`ivt_parquet_language()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_language.md)).

## Value

`x` with its data-dimension columns renamed.

## See also

[`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md),
[`ivt_parquet_language()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_language.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
if (requireNamespace("dplyr", quietly = TRUE)) {
  df <- ivt_tidy(ivt, labels = FALSE)          # slug-named columns
  labelled <- label_ivt_columns(df, members = ivt_members(ivt))
  names(labelled)
}
#> [1] "geo"                                                                                        
#> [2] "Type of collective dwelling (16)"                                                           
#> [3] "Collective dwellings occupied by usual residents and population in collective dwellings (2)"
#> [4] "value"                                                                                      
#> [5] "symbol"                                                                                     
#> [6] "status"                                                                                     
```
