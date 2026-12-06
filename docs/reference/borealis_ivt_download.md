# Download a Borealis IVT file into the ivt cache

Downloads one Borealis `.ivt` into the ivt cache and returns its local
path. Requires the Borealis API key (`BOREALIS_DATAVERSE_KEY`).

## Usage

``` r
borealis_ivt_download(
  x,
  key = NULL,
  dest_dir = NULL,
  overwrite = FALSE,
  quiet = FALSE
)
```

## Arguments

- x:

  A one-row tibble from
  [`borealis_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_catalogue.md),
  or a Borealis `file_id` (character/numeric).

- key:

  Cache key naming the per-table folder under the ivt cache. Defaults to
  the catalogue row's `key` (or the `file_id` when `x` is a bare id).

- dest_dir:

  Directory to download into. Defaults to a per-table folder under the
  ivt cache
  ([ivt_cache_dir("ivt")](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)).

- overwrite:

  Re-download even if a `.ivt` already exists.

- quiet:

  Suppress the download message.

## Value

Path to the local `.ivt` file, or `NULL` (invisibly, with a warning that
carries the server's own message) if the file could not be fetched – the
server unreachable, or the file refused (restricted, or behind a
guestbook that has to be answered in a browser).

## See also

[`borealis_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_catalogue.md),
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)

## Examples

``` r
# Runs only where a Borealis API key (BOREALIS_DATAVERSE_KEY) is set
# \donttest{
hits <- borealis_ivt_catalogue()
if (!is.null(hits)) {
  smallest <- hits[which.min(hits$size_in_bytes), ]
  path <- borealis_ivt_download(smallest, dest_dir = tempdir())
}
#> Downloading Borealis file "449359"
#> (<https://borealisdata.ca/api/access/datafile/449359>)
# }
```
