# Catalogue of StatCan Beyond 20/20 IVT products

The catalogue of every IVT product in the StatCan census datasets index.
A snapshot ships with the package and is what you get until you refresh:
`refresh = TRUE` scrapes the live index and caches the result as a
Parquet file in the data cache
([ivt_cache_dir("data")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)),
which is used from then on.

## Usage

``` r
statcan_ivt_catalogue(temporal = NULL, refresh = FALSE, quiet = FALSE)
```

## Arguments

- temporal:

  Optional character/numeric vector of census versions to return (the
  `temporal` values from
  [`statcan_ivt_years()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_years.md),
  e.g. `2001` or `c(2021, 2016)`). When `NULL` (default) the whole
  catalogue is returned. Filtering does not avoid building the full
  cache the first time.

- refresh:

  Scrape the live index and replace the cached catalogue.

- quiet:

  Suppress per-page progress messages.

## Value

A tibble with columns `census_year`, `temporal`, `catalogue`,
`archived`, `release_date`, `date`, `topic`, `title`, `pid`, `ivt_url`,
`download_url` and `http_url`. `ivt_url` is the link as published (the
`Alternative.cfm` intermediate page or a direct b2020 `.zip`);
`download_url` is the resolved direct-download URL (see
[`statcan_ivt_resolve_url()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_resolve_url.md)).
`attr(, "scraped")` is the date it was scraped, and `attr(, "bundled")`
is `TRUE` for the bundled snapshot.

## Details

A refresh takes about 3-4 minutes and needs the rvest, xml2 and
safeconduct packages in an interactive session, where safeconduct can
open a browser to pass StatCan's browser check. A catalogue a month or
more old warns once per session, saying how old it is and how to refresh
it. If a refresh fails, the catalogue you already had is returned, with
a warning.

## Examples

``` r
catl <- statcan_ivt_catalogue(temporal = 2021)
head(catl)
#> # A tibble: 6 × 12
#>   census_year temporal catalogue   archived release_date date  topic title pid  
#>         <int> <chr>    <chr>       <lgl>    <date>       <chr> <chr> <chr> <chr>
#> 1        2021 2021     98-402-X20… FALSE    2022-02-09   Febr… Popu… Popu… NA   
#> 2        2021 2021     98-402-X20… FALSE    2022-02-09   Febr… Popu… Popu… NA   
#> 3        2021 2021     98-402-X20… FALSE    2023-03-29   Marc… Popu… Popu… NA   
#> 4        2021 2021     98-402-X20… FALSE    2022-02-09   Febr… Popu… Popu… NA   
#> 5        2021 2021     98-402-X20… FALSE    2022-02-09   Febr… Popu… Popu… NA   
#> 6        2021 2021     98-402-X20… FALSE    2022-02-09   Febr… Popu… Popu… NA   
#> # ℹ 3 more variables: ivt_url <chr>, download_url <chr>, http_url <chr>
attr(catl, "scraped")
#> [1] "2026-12-02"
```
