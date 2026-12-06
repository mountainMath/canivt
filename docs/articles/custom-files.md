# Onboarding custom IVT files

The other vignettes pull tables from the two indexes `canivt` knows: the
StatCan census datasets index and the Borealis Dataverse. An `.ivt` can
also come from neither: a custom order someone emailed you, or a table
hosted somewhere else. This vignette shows how to use such a file, from
a **local path** or a **URL**.

``` r

library(canivt)
```

## The direct route: `read_ivt()`

[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
takes a path and returns the decoded table, with no cache, catalogue or
network involved:

``` r

tab <- read_ivt("~/Downloads/cro0172986_ct.7-2006-population.ivt")
tab
ivt_tidy(tab)          # labelled long table
```

That is enough for a one-off look. To decode once and then query a
cached Parquet lazily, as the other vignettes do, hand the file to
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md).

## A file on your local disk

Pass
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
a **named** length-one vector: the name is the cache key to file the
table under, the value the path of your `.ivt` or of a `.zip` holding
one:

``` r

ds <- get_statcan_ivt(c(my_table = "~/Downloads/cro0172986_ct.7-2006-population.ivt"))
ds
```

The file is decoded from a copy (yours is never moved), written to
Parquet under the key `my_table` and returned as an
[`arrow`](https://arrow.apache.org/docs/r/) dataset connection. A second
call with the same key returns the cached Parquet.

## A file at a custom URL

The value can also be a URL, of a zip or a raw `.ivt`:

``` r

ds <- get_statcan_ivt(c(my_table = "https://example.org/tables/cro0172986.zip"))
```

## Depositing files into the cache by hand

With several local files it can be tidier to put them in the ivt cache
and refer to each by name. Place a file as `<id>.ivt` in the ivt cache
directory, or as the only `.ivt` in an `<id>/` subfolder, and call
`get_statcan_ivt("<id>")`:

``` r

ivt_cache_dir("ivt")   # where to put the files
# e.g. copy ~/Downloads/foo.ivt to <ivt cache>/my_table.ivt

ds <- get_statcan_ivt("my_table")   # found locally, no download
```

[`list_ivt_cache()`](https://mountainmath.github.io/canivt/reference/list_ivt_cache.md)
lists what is in the cache: the `.ivt` files and the decoded Parquets.

## What gets kept

By default
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
keeps only the Parquet. `keep_ivt = TRUE` also keeps the `.ivt` in the
ivt cache, which helps if you may decode it again under other options
(`refresh = TRUE` with, say,
`options = ivt_options(quieted_bit = "missing")`).
