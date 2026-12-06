# Download a StatCan IVT by its direct-download URL

Downloads an `.ivt`, or the `.zip` holding it, into the ivt cache and
returns the local `.ivt` path.

## Usage

``` r
statcan_ivt_download(
  download_url,
  key = NULL,
  dest_dir = NULL,
  overwrite = FALSE,
  quiet = FALSE
)
```

## Arguments

- download_url:

  A direct-download URL from
  [`statcan_ivt_resolve_url()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_resolve_url.md),
  or a one-row
  [`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)
  tibble.

- key:

  Cache key naming the per-table folder. Defaults to the catalogue
  number when `download_url` is a catalogue row.

- dest_dir:

  Directory to download into. Defaults to a per-table folder under the
  ivt cache
  ([ivt_cache_dir("ivt")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)).

- overwrite:

  Re-download even if the `.ivt` already exists.

- quiet:

  Suppress the download message.

## Value

Path to the local `.ivt` file, or `NULL` (invisibly, with a warning) if
the endpoint could not be reached.

## Examples

``` r
# Downloads from Statistics Canada. Returns NULL with a warning if offline
# (no error), so no try() is needed.
# \donttest{
url <- statcan_ivt_resolve_url("Alternative.cfm?PID=55701&EXT=IVT")
path <- statcan_ivt_download(url, key = "97-570-X1981004", dest_dir = tempdir())
#> Downloading <https://www12.statcan.gc.ca/datasets/Download.cfm?PID=55701>
#> Warning: Could not reach
#>   <https://www12.statcan.gc.ca/datasets/Download.cfm?PID=55701>.
#>   ✖ 'www12.statcan.gc.ca' answered with a page, not the file.
#>   ℹ StatCan is redirecting `Download.cfm` to the datasets index, for a real
#>   browser as well: the file is not being served at the moment. This has come
#>   and gone before; try again later.
# }
```
