# Get a StatCan IVT table as a Parquet connection

Resolves a table id, downloads its `.ivt`, decodes it, caches the tidy
table as Parquet in the data cache and returns an Arrow connection to
it, so the data can be queried lazily (e.g. with `dplyr`). The table is
written a slice at a time, so tables larger than memory work. A table
already in the cache is opened without a download.

## Usage

``` r
get_statcan_ivt(
  catalogue,
  labels = TRUE,
  missing = FALSE,
  dim_names = c("slug", "label"),
  language = "en",
  keep_ivt = FALSE,
  refresh = FALSE,
  quiet = FALSE,
  complete = TRUE,
  options = ivt_options()
)
```

## Arguments

- catalogue:

  A StatCan catalogue number (`"98-10-0241-01"`, `"95F0436XCB2001003"`);
  a Borealis file name (`"CD1T29M3"`), key (`"SP3/6DGOTF/CD1T29M3"`) or
  `file_id`; the name of an `.ivt` in the ivt cache; a named URL or
  path; or a one-row tibble from either catalogue. Case and punctuation
  are ignored. A Borealis file name that occurs in several datasets is
  an error naming the keys that tell them apart.

- labels, dim_names, language:

  Passed to
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md).

- missing:

  Only with `complete = FALSE`: also cache the missing cells, as a
  `<key>_<lang>_missing.parquet` sidecar. The published table holds them
  as rows.

- keep_ivt:

  Keep the downloaded `.ivt` in the ivt cache. Default `FALSE`: it is
  decoded from a temporary copy and only the Parquet stays.

- refresh:

  Download and decode again even if cached.

- quiet:

  Suppress progress messages.

- complete:

  Cache the **published table** (`TRUE`, default) or only the stored
  cells; see
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md).
  A table cached in the other form, or in an older file layout, is
  decoded again.

- options:

  Reader options from
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md).
  A cached table keeps the options it was decoded under;
  `refresh = TRUE` decodes again.

## Value

An
[`arrow::open_dataset()`](https://arrow.apache.org/docs/r/reference/open_dataset.html)
connection to the Parquet file
([`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
describes it), or `NULL` with a warning if the table could not be
downloaded. Attributes: `path`, `catalogue_row` (if resolved), `members`
([`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md),
used by
[`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md))
and, for a store-only table cached with `missing = TRUE`, `missing`.

## Details

The id is looked up in the
[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md),
then in the
[`borealis_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_catalogue.md)
of custom tabulations. Two other sources skip the catalogues:

- an `.ivt` already in the ivt cache, by its name: `<id>.ivt` in
  [ivt_cache_dir("ivt")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md),
  or the only `.ivt` in an `<id>/` subfolder;

- a named length-one vector, `c(my_table = "~/Downloads/foo.zip")`: the
  value is a URL or local path to a zipped or raw `.ivt`, the name its
  cache key.

Pre-2021 tables are served from `www12.statcan.gc.ca`, behind a browser
check that the `safeconduct` package (if installed) passes with a real
browser; a "Verify you are human" box may want a click. If the download
is refused, the warning names the URL to download by hand and the path
to save the file at, where the next call picks it up.

## See also

[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md),
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md),
[`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md),
[`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)

## Examples

``` r
# Downloads, decodes and caches. Returns NULL with a warning if offline
# (no error), so no try() is needed.
# \donttest{
# Keep the example out of a configured cache:
old <- options(canivt.ivt_cache = tempdir(), canivt.data_cache = tempdir())
ds <- get_statcan_ivt("98-10-0044-01")
#> Downloading <https://www150.statcan.gc.ca/n1/en/tbl/b2020/98100044.zip>
#> Decoding
#> /private/var/folders/z4/gcjq2cd93p3bs5bgp8j2vv240000gp/T/RtmpRA0kUY/98-10-0044-01/98100044.ivt
# `ds` is an Arrow connection; query it lazily and then collect:
if (!is.null(ds) && requireNamespace("dplyr", quietly = TRUE)) {
  print(dplyr::collect(head(ds)))
}
#> # A tibble: 6 × 18
#>   geo_id geo_uid        geo_name geo_label geo_level geo_type_abbr prov_abbr
#>    <int> <chr>          <chr>    <chr>     <chr>     <chr>         <chr>    
#> 1      1 2021A000011124 Canada   Canada    Country   Country       ...      
#> 2      1 2021A000011124 Canada   Canada    Country   Country       ...      
#> 3      1 2021A000011124 Canada   Canada    Country   Country       ...      
#> 4      1 2021A000011124 Canada   Canada    Country   Country       ...      
#> 5      1 2021A000011124 Canada   Canada    Country   Country       ...      
#> 6      1 2021A000011124 Canada   Canada    Country   Country       ...      
#> # ℹ 11 more variables: alt_geo_code <chr>, pr_code <chr>, dqf_code <chr>,
#> #   tnr_short_form <chr>, type <chr>, type_id <int>, collective <chr>,
#> #   collective_id <int>, value <dbl>, symbol <fct>, status <fct>
options(old)
# }
```
