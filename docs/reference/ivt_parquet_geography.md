# The geography table of a canivt Parquet file

Puts back together what
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
splits between the geography columns and the metadata: one row per
geography, every column the `.ivt` declares, in both languages.

## Usage

``` r
ivt_parquet_geography(x)
```

## Arguments

- x:

  A Parquet path, or the Arrow connection
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  returns.

## Value

A tibble with one row per geography in the file: `geo_id` and the
geography columns, the other language's copies as `<column>_fr` (or
`<column>_en` in a French file). `NULL` for a table without a geography.
A store-only file (`complete = FALSE`) has rows only for the geographies
that hold a value.

## See also

[`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
if (requireNamespace("arrow", quietly = TRUE) &&
    requireNamespace("dplyr", quietly = TRUE) &&
    requireNamespace("jsonlite", quietly = TRUE)) {
  out <- ivt_write_parquet(path, file.path(tempdir(), "98100044.parquet"))
  ivt_parquet_geography(out)
}
#> # A tibble: 14 × 22
#>    geo_id geo_uid        geo_name    geo_label geo_level geo_type_abbr prov_abbr
#>     <int> <chr>          <chr>       <chr>     <chr>     <chr>         <chr>    
#>  1      1 2021A000011124 Canada      Canada    Country   Country       ...      
#>  2      2 2021A000210    Newfoundla… Newfound… Province… PR            N.L.     
#>  3      3 2021A000211    Prince Edw… Prince E… Province… PR            P.E.I.   
#>  4      4 2021A000212    Nova Scotia Nova Sco… Province… PR            N.S.     
#>  5      5 2021A000213    New Brunsw… New Brun… Province… PR            N.B.     
#>  6      6 2021A000224    Quebec      Quebec    Province… PR            Que.     
#>  7      7 2021A000235    Ontario     Ontario   Province… PR            Ont.     
#>  8      8 2021A000246    Manitoba    Manitoba  Province… PR            Man.     
#>  9      9 2021A000247    Saskatchew… Saskatch… Province… PR            Sask.    
#> 10     10 2021A000248    Alberta     Alberta   Province… PR            Alta.    
#> 11     11 2021A000259    British Co… British … Province… PR            B.C.     
#> 12     12 2021A000260    Yukon       Yukon     Province… TERR          Y.T.     
#> 13     13 2021A000261    Northwest … Northwes… Province… TERR          N.W.T.   
#> 14     14 2021A000262    Nunavut     Nunavut   Province… TERR          Nvt.     
#> # ℹ 15 more variables: alt_geo_code <chr>, pr_code <chr>, dqf_code <chr>,
#> #   tnr_short_form <chr>, dqf_note <chr>, dqf_note_fr <chr>,
#> #   dqf_note_truncated <lgl>, geo_level_fr <chr>, geo_type_abbr_fr <chr>,
#> #   geo_type <chr>, geo_type_fr <chr>, geo_label_fr <chr>, geo_name_fr <chr>,
#> #   prov_abbr_fr <chr>, tnr_short_form_fr <chr>
```
