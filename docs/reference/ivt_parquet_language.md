# Detect the language of an IVT Parquet

Reads the language marker (`_en` / `_fr`, or another declared language's
code such as `_es`, before `.parquet`)
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
and
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
put in the file name; `"en"` when there is none.

## Usage

``` r
ivt_parquet_language(x)
```

## Arguments

- x:

  A `.parquet` path, an Arrow dataset or a dplyr-on-Arrow query.

## Value

The language code, e.g. `"en"` or `"fr"`.

## Examples

``` r
ivt_parquet_language("98-10-0044_fr.parquet")
#> [1] "fr"
ivt_parquet_language("98-10-0044_en.parquet")
#> [1] "en"
```
