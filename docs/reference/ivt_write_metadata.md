# Write the table metadata to CSV files

Writes everything but the data as CSV files in `dir`: `table_info.csv`
(identity, reference period), `dimension_members.csv`,
`geographies.csv`, `footnotes.csv`, `table_record.csv` and, where the
file has them, `dimension_groups.csv`, `dimension_texts.csv`,
`dqf_legend.csv` and `view.csv`.
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
describes their content.

## Usage

``` r
ivt_write_metadata(x, dir = NULL)
```

## Arguments

- x:

  An `ivt` object or a metadata list from
  [`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md).

- dir:

  Output directory (created if needed). Defaults to
  `<product_id>_metadata` in the data cache
  ([ivt_cache_dir("data")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)).

## Value

The output directory, invisibly.

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
out <- ivt_write_metadata(ivt, file.path(tempdir(), "98100044_metadata"))
list.files(out)
#> [1] "dimension_members.csv" "dqf_legend.csv"        "footnotes.csv"        
#> [4] "geographies.csv"       "table_info.csv"        "table_record.csv"     
#> [7] "view.csv"             
```
