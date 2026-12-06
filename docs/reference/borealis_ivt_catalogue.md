# Catalogue of Borealis Dataverse Beyond 20/20 IVT products

Searches the [Borealis Dataverse](https://borealisdata.ca) for every
deposited `.ivt` file: custom StatCan tabulations that complement the
[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md).
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
looks a table up in both.

## Usage

``` r
borealis_ivt_catalogue(refresh = FALSE, quiet = FALSE)
```

## Arguments

- refresh:

  Re-run the live search even if a cached catalogue exists.

- quiet:

  Suppress per-batch progress messages.

## Value

A tibble with one row per `.ivt` file: `key` (the canonical
`<doi-token>/<file-stem>` address), `file` (the deposited filename),
`file_stem`, `file_id` (the numeric Borealis datafile id – always
unique), `dataset_doi`, `dataset_name`, `download_url`, `size_in_bytes`,
`md5`, `published_at` and `file_type`. `NULL` (invisibly, with a
warning) if the search could not reach Borealis.

## Details

The search takes about 90 s, so the catalogue is cached as a Parquet
file in the data cache
([ivt_cache_dir("data")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md));
`refresh = TRUE` rebuilds it, and a cached catalogue a month or more old
warns once per session. A live search needs the `dataverse` package and
a **Borealis API key**, from your Borealis account
(<https://borealisdata.ca/dataverseuser.xhtml?selectTab=apiTokenTab>),
in the environment variable `BOREALIS_DATAVERSE_KEY`. Reading the cache
needs neither.

## See also

[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md),
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md),
[`borealis_ivt_download()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_download.md)

## Examples

``` r
# Runs only where a Borealis API key (BOREALIS_DATAVERSE_KEY) is set
# \donttest{
catl <- borealis_ivt_catalogue()
head(catl)
#> # A tibble: 6 × 11
#>   key              file  file_stem file_id dataset_doi dataset_name download_url
#>   <chr>            <chr> <chr>     <chr>   <chr>       <chr>        <chr>       
#> 1 SP2/SGQVAE/2016… 2016… 2016Stat… 77170   10.5683/SP… 2016 Census… https://bor…
#> 2 SP3/THNM6I/0004… 0004… 00040200  714488  10.5683/SP… Census of A… https://bor…
#> 3 SP3/WLOGGX/0004… 0004… 00040200  710123  10.5683/SP… Recensement… https://bor…
#> 4 SP3/UV1FDL/0004… 0004… 00040200  709824  10.5683/SP… Recensement… https://bor…
#> 5 SP3/THNM6I/0004… 0004… 00040201  714468  10.5683/SP… Census of A… https://bor…
#> 6 SP3/WLOGGX/0004… 0004… 00040201  710140  10.5683/SP… Recensement… https://bor…
#> # ℹ 4 more variables: size_in_bytes <dbl>, md5 <chr>, published_at <chr>,
#> #   file_type <chr>
# }
```
