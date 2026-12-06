# canivt cache directories

canivt has two caches, each set by an option or by the matching
environment variable (read when the package loads):

## Usage

``` r
ivt_cache_dir(which = c("ivt", "data"), create = TRUE)
```

## Arguments

- which:

  Which cache to resolve: `"ivt"` (raw downloads) or `"data"` (parsed
  Parquet + metadata).

- create:

  Create the directory if it does not exist? Default `TRUE`.

## Value

The cache directory path (a
[`tempdir()`](https://rdrr.io/r/base/tempfile.html) subfolder when the
option is unset).

## Details

- **`ivt`** – downloaded `.ivt` files: option `canivt.ivt_cache`,
  variable `CANIVT_IVT_CACHE`;

- **`data`** – decoded Parquet files and the catalogues: option
  `canivt.data_cache`, variable `CANIVT_DATA_CACHE`.

An unset cache is a folder under
[`tempdir()`](https://rdrr.io/r/base/tempfile.html), gone when the
session ends. Set one with
`options(canivt.data_cache = "~/canivt-cache")` or, in `.Renviron`,
`CANIVT_DATA_CACHE=~/canivt-cache`.

## Examples

``` r
# With no option set, the cache resolves to a per-session tempdir folder.
ivt_cache_dir("data", create = FALSE)
#> [1] "/Users/jens/data/ivt_data"
```
