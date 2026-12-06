# Prune files from the canivt cache

Deletes cached `.ivt` files and data Parquets: those matching `x`,
`kind` and `language`, or every listed file when all three are `NULL`. A
sidecar no remaining Parquet refers to goes with it, and emptied
per-table folders are removed. The cached catalogue is never touched.

## Usage

``` r
prune_ivt_cache(
  x = NULL,
  kind = NULL,
  language = NULL,
  sidecars = TRUE,
  dry_run = FALSE
)
```

## Arguments

- x:

  Catalogue numbers or cache keys (matched as in
  [`list_ivt_cache()`](https://mountainmath.github.io/canivt/reference/list_ivt_cache.md),
  exact or prefix), or a data frame from
  [`list_ivt_cache()`](https://mountainmath.github.io/canivt/reference/list_ivt_cache.md),
  e.g. filtered with `dplyr`: exactly its `path` files are removed.

- kind:

  Restrict to `"ivt"` and/or `"parquet"` files.

- language:

  Restrict to Parquets in these languages (`"en"`, `"fr"`).

- sidecars:

  Also delete the `_members` / `_missing` sidecar of a removed Parquet
  once no other refers to it (default `TRUE`).

- dry_run:

  Report what would be removed without deleting.

## Value

Invisibly, a tibble of the removed (or matched) files: `kind` (`"ivt"`,
`"parquet"` or `"sidecar"`), `path` and `bytes`.

## See also

[`list_ivt_cache()`](https://mountainmath.github.io/canivt/reference/list_ivt_cache.md)

## Examples

``` r
# Preview what a prune would remove without deleting anything:
prune_ivt_cache(dry_run = TRUE)
#> Would remove 252 files (4.8 Gb).
```
