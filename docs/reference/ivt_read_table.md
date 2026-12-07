# Download and read a StatCan IVT table in one step

Convenience wrapper that
[`ivt_download()`](https://mountainmath.github.io/canivt/reference/ivt_download.md)s
a table by product id and then
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)s
it.

## Usage

``` r
ivt_read_table(
  pid,
  dest_dir = NULL,
  lang = c("en", "fr"),
  missing = FALSE,
  complete = TRUE,
  ...
)
```

## Arguments

- pid:

  StatCan product id, e.g. `"98100241"` or `9810024101`. Any trailing
  version digits are dropped to the 8-digit table id.

- dest_dir:

  Directory to download into (created if needed). Defaults to a
  per-table folder under the IVT cache
  ([ivt_cache_dir("ivt")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md),
  i.e. option `canivt.ivt_cache` or
  [`tempdir()`](https://rdrr.io/r/base/tempfile.html) when unset).

- lang:

  `"en"` (default) or `"fr"` endpoint.

- missing, complete:

  Passed to
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md).

- ...:

  Passed to
  [`ivt_download()`](https://mountainmath.github.io/canivt/reference/ivt_download.md).

## Value

An `ivt` object (see
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)),
or `NULL` (invisibly, with a warning) if the table could not be
downloaded (e.g. offline).

## Examples

``` r
# Downloads from Statistics Canada. Returns NULL with a warning if offline
# (no error), so no try() is needed.
# \donttest{
tab <- ivt_read_table("98100044")
#> Downloading <https://www150.statcan.gc.ca/n1/en/tbl/b2020/98100044.zip>
if (!is.null(tab)) {
  ivt_write_parquet(tab, file.path(tempdir(), "98100044.parquet"))
  ivt_write_metadata(tab, file.path(tempdir(), "98100044_metadata"))
}
# }
```
