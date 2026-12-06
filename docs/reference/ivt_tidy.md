# Tidy an `ivt` object into a labelled data frame

Joins the decoded cells to the codebook: each dimension column holds its
member label and the geography becomes `geo_label`, `geo_name`,
`geo_uid` and `geo_level` – a long table like the StatCan CSV download.

## Usage

``` r
ivt_tidy(
  x,
  labels = TRUE,
  trim_labels = TRUE,
  dim_names = c("slug", "label"),
  language = "en",
  depth = FALSE,
  missing = FALSE,
  unique_labels = TRUE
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
  the table's second language – `"fr"` on a Statistics Canada table,
  otherwise the code in `metadata$languages` (`"es"`). The file's own
  name for the language is accepted too. The first language is used
  wherever the file has no second-language copy; a language the table
  does not declare is an error.

- depth:

  Add a `<column>_depth` column after each data-dimension column: the
  member's depth in the hierarchy its label indentation implies. Default
  `FALSE`.

- missing:

  For a store-only table read with
  `read_ivt(missing = TRUE, complete = FALSE)`: append its missing cells
  as rows with `value = NA`, with `symbol` and `status` columns. The
  published table already holds them. Default `FALSE`.

- unique_labels:

  Make the trimmed labels unique within their dimension (`TRUE`,
  default), so that a filter on a label selects one member: a name two
  members share is qualified by its ancestors (`"Male > 0 to 4 years"`),
  then by its member id. `FALSE` writes every label as the file declares
  it; tell members apart by their ids then. Without `trim_labels` the
  labels are never changed.

## Value

A tibble.

## Examples

``` r
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
ivt_tidy(ivt)
#> # A tibble: 448 × 9
#>    geo_label geo_name geo_uid    geo_level type  collective  value symbol status
#>    <chr>     <chr>    <chr>      <chr>     <chr> <chr>       <dbl> <fct>  <fct> 
#>  1 Canada    Canada   2021A0000… Country   Tota… Collectiv…  24140 NA     NA    
#>  2 Canada    Canada   2021A0000… Country   Tota… Populatio… 657920 NA     NA    
#>  3 Canada    Canada   2021A0000… Country   Heal… Collectiv…  13020 NA     NA    
#>  4 Canada    Canada   2021A0000… Country   Heal… Populatio… 485320 NA     NA    
#>  5 Canada    Canada   2021A0000… Country   Hosp… Collectiv…    300 NA     NA    
#>  6 Canada    Canada   2021A0000… Country   Hosp… Populatio…  11125 NA     NA    
#>  7 Canada    Canada   2021A0000… Country   Nurs… Collectiv…   2435 NA     NA    
#>  8 Canada    Canada   2021A0000… Country   Nurs… Populatio… 184890 NA     NA    
#>  9 Canada    Canada   2021A0000… Country   Resi… Collectiv…   2505 NA     NA    
#> 10 Canada    Canada   2021A0000… Country   Resi… Populatio… 159750 NA     NA    
#> # ℹ 438 more rows
ivt_tidy(ivt, dim_names = "label")
#> # A tibble: 448 × 9
#>    geo_label geo_name geo_uid        geo_level Type of collective dwelling (16…¹
#>    <chr>     <chr>    <chr>          <chr>     <chr>                            
#>  1 Canada    Canada   2021A000011124 Country   Total - Type of collective dwell…
#>  2 Canada    Canada   2021A000011124 Country   Total - Type of collective dwell…
#>  3 Canada    Canada   2021A000011124 Country   Health care and related faciliti…
#>  4 Canada    Canada   2021A000011124 Country   Health care and related faciliti…
#>  5 Canada    Canada   2021A000011124 Country   Hospitals                        
#>  6 Canada    Canada   2021A000011124 Country   Hospitals                        
#>  7 Canada    Canada   2021A000011124 Country   Nursing homes                    
#>  8 Canada    Canada   2021A000011124 Country   Nursing homes                    
#>  9 Canada    Canada   2021A000011124 Country   Residences for senior citizens   
#> 10 Canada    Canada   2021A000011124 Country   Residences for senior citizens   
#> # ℹ 438 more rows
#> # ℹ abbreviated name: ¹​`Type of collective dwelling (16)`
#> # ℹ 4 more variables:
#> #   `Collective dwellings occupied by usual residents and population in collective dwellings (2)` <chr>,
#> #   value <dbl>, symbol <fct>, status <fct>
```
