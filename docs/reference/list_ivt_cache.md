# List the canivt cache contents

One row per cached `.ivt` (ivt cache) and data Parquet (data cache),
with its catalogue entry where the cache key matches one. Sidecar files
and the cached catalogue are not listed.

## Usage

``` r
list_ivt_cache(catalogue = NULL)
```

## Arguments

- catalogue:

  A catalogue tibble from
  [`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md).
  `NULL` (default) uses the cached catalogue if there is one and never
  scrapes, so this works offline.

## Value

A tibble: `kind` (`"ivt"` or `"parquet"`), `key` (the cache key),
`language` (of a Parquet; `NA` otherwise), `path`, `bytes`, `modified`,
and the matched `catalogue`, `title`, `census_year`, `topic` (`NA` when
the key matches no product).

## See also

[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md),
[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)

## Examples

``` r
# Lists whatever is in the configured cache directories (empty when unset):
list_ivt_cache()
#> # A tibble: 232 × 10
#>    kind    key               language catalogue   title census_year topic  bytes
#>    <chr>   <chr>             <chr>    <chr>       <chr>       <int> <chr>  <dbl>
#>  1 ivt     1003011           NA       1003011     E910…        1991 Age,… 2.67e7
#>  2 parquet 1003011           en       1003011     E910…        1991 Age,… 1.22e7
#>  3 parquet 1003011           NA       1003011     E910…        1991 Age,… 1.27e7
#>  4 ivt     1004521           NA       1004521     N910…        1991 Labo… 7.64e6
#>  5 ivt     1006454           NA       1006454     N910…        1991 Labo… 8.36e7
#>  6 ivt     93-337-X          NA       93-337-X    Prof…        1991 Prof… 2.45e5
#>  7 ivt     93-338-X          NA       93-338-X    Prof…        1991 Prof… 7.15e5
#>  8 ivt     94-581-XCB2006004 NA       94-581-XCB… Prof…        2006 Inco… 2.74e6
#>  9 parquet 94-581-XCB2006004 en       94-581-XCB… Prof…        2006 Inco… 7.33e5
#> 10 ivt     94-581-XCB2006007 NA       94-581-XCB… Prof…        2006 Inco… 4.38e6
#> # ℹ 222 more rows
#> # ℹ 2 more variables: modified <dttm>, path <chr>
```
