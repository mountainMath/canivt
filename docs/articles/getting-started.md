# Getting started: reading an older census table

This vignette walks through the typical use: **look up a table in the
Statistics Canada catalogue, download and decode it, and work with the
data**.

The example is the **1981 Census Profile for Canada, Provinces,
Territories, Census Divisions and Census Subdivisions**
(`97-570-X1981004`). Modern census tables come with a CSV and an API,
but the pre-2001 vintages are published **only** as *Beyond 20/20*
`.ivt` files. `canivt` decodes them straight from their bytes, so a 1981
profile becomes an ordinary data frame.

``` r

library(canivt)
```

## (Optional) set a cache

`canivt` can cache the downloaded `.ivt` files and the decoded Parquet,
so a second run is instant. Set the directories in `.Renviron`
(`CANIVT_IVT_CACHE`, `CANIVT_DATA_CACHE`) or per session:

``` r

options(
  canivt.ivt_cache  = "~/canivt-cache/ivt",   # raw .ivt downloads
  canivt.data_cache = "~/canivt-cache/data"   # decoded Parquet + catalogue
)
```

Without a cache everything still works, and is downloaded again each
session. The Parquet files are what you work with, so the data cache
alone is enough.

## 1. Look up the table in the catalogue

[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)
is the StatCan census datasets index as one tibble, one row per table,
with its `catalogue` number, `census_year`, `title`, `topic` and
download URLs. A snapshot ships with the package, so this needs no
network. `refresh = TRUE` scrapes the current index and caches it; that
takes a few minutes and, because the index sits behind a Cloudflare
browser check, needs the
[`safeconduct`](https://CRAN.R-project.org/package=safeconduct) package
in an interactive session. Downloading a pre-2021 table needs
`safeconduct` for the same reason.

``` r

catl <- statcan_ivt_catalogue()

# Find the 1981 census-division / subdivision profile
library(dplyr)
#> 
#> Attaching package: 'dplyr'
#> The following objects are masked from 'package:stats':
#> 
#>     filter, lag
#> The following objects are masked from 'package:base':
#> 
#>     intersect, setdiff, setequal, union
catl |>
  filter(census_year == 1981, grepl("Profile.*Census Divisions", title)) |>
  select(catalogue, census_year, title)
#> # A tibble: 2 × 3
#>   catalogue       census_year title                                             
#>   <chr>                 <int> <chr>                                             
#> 1 97-570-X1981004        1981 Census Profile for Canada, Provinces and Territor…
#> 2 97-570-X1981005        1981 Census Profile for Canada, Provinces and Territor…
```

If you already know the catalogue number, skip this step.

## 2. Download and decode with `get_statcan_ivt()`

[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
resolves the id against the catalogue, downloads the `.ivt`, decodes it,
caches the result as Parquet, and hands back an
[`arrow`](https://arrow.apache.org/docs/r/) dataset connection. The
second call skips the download and decode.

``` r

ds <- get_statcan_ivt("97-570-X1981004")
ds
#> FileSystemDataset with 1 Parquet file
#> 14 columns
#> geo_id: int32
#> geo_uid: string
#> geo_name: string
#> geo_label: string
#> geo_type_abbr: string
#> geo_label_unof: string
#> dqf_code: string
#> values: string
#> values_id: int32
#> profile: string
#> profile_id: int32
#> value: double
#> symbol: dictionary<values=string, indices=int8>
#> status: dictionary<values=string, indices=int8>
#> 
#> See $metadata for additional Schema metadata
```

The table is a classic profile: one row per **geography × profile
characteristic**, with the count in `value`. The `profile` column holds
the ~80 characteristics (population, age groups, mother tongue, tenure,
…) and `geo_name` the bilingual place name.

``` r

ds |> distinct(profile) |> collect() |> head(6)
```

## 3. Query the data you want

Because `ds` is an Arrow dataset you can filter and select with `dplyr`
verbs and only
[`collect()`](https://dplyr.tidyverse.org/reference/compute.html) the
rows you need. Here we pull the **mother-tongue** counts (English /
French / Other) for the ten provinces:

``` r

provinces <- c(
  "Newfoundland - Terre-Neuve", "Prince Edward Island - Île-du-Prince-Édouard",
  "Nova Scotia - Nouvelle-Écosse", "New Brunswick - Nouveau-Brunswick",
  "Quebec - Québec", "Ontario", "Manitoba", "Saskatchewan", "Alberta",
  "British Columbia - Colombie-Britannique"
)

res <- ds |>
  filter(
    geo_name %in% provinces,
    profile  %in% c("Mother tongue - English", "Mother tongue - French",
                    "Mother tongue - Other")
  ) |>
  select(geo_name, profile, value) |>
  collect()
```

That query returns 30 rows — the real decoded 1981 counts.

## 4. Work with the data

A little tidying — short province labels, and mother-tongue shares
within each province — then a stacked bar chart. In 1981 Quebec is
overwhelmingly French-mother-tongue while New Brunswick is the one
clearly bilingual province:

``` r

library(ggplot2)

plot_data <- res |>
  mutate(province = sub(" - .*$", "", geo_name), # shorter province name
         mt = factor(sub("Mother tongue - ", "", profile),
                     levels = c("French", "Other", "English"))) |>
  mutate(share = value / sum(value), .by = province)

# order provinces by their French share
french_order <- plot_data |>
  filter(mt == "French") |>
  arrange(share) |>
  pull(province)

plot_data |>
  mutate(province = factor(province, levels = french_order)) |>
  ggplot(aes(share, province, fill = mt)) +
  geom_col(width = 0.75) +
  scale_x_continuous(labels = function(x) paste0(x * 100, "%"),
                     expand = expansion(mult = c(0, 0.03))) +
  scale_fill_manual(NULL,
    values = c(French = "#2c7fb8", Other = "#c7c7c7", English = "#d95f0e"),
    breaks = c("English", "French", "Other")) +
  labs(y = NULL, x = "Share of population",
       title = "Mother tongue by province, 1981 Census",
       caption = "Data: Decoded from the Beyond 20/20 .ivt file (97-570-X1981004)")
```

![Stacked bar chart of 1981 mother-tongue composition by province:
English, French and Other shares, ordered by French share. Quebec is
overwhelmingly French, New Brunswick roughly one-third French, the rest
predominantly English.](getting-started_files/figure-html/plot-1.png)

## A note on cells that aren’t there

An IVT stores only its non-zero cells: zeros are not written, and
neither are suppressed or not-applicable cells. What you get back is the
**published table** — every coordinate of the grid, the rows StatCan’s
own CSV download carries:

``` r

tab <- read_ivt("98100040.ivt")
ivt_tidy(tab)
#> ... value  symbol status
#>      24140  NA     NA               # a value
#>          0  NA     NA               # a published zero
#>         NA  x      Suppressed ...   # flagged, and why
```

The last two kinds of row are the point: filling the grid yourself from
the stored values would turn every suppressed cell into a `0`. The file
says which is which, and `symbol` and `status` are **the file’s own
words**: each table declares its own legend, so `x` means what this
table says it means.

`read_ivt(complete = FALSE)` returns only the stored cells — smaller and
faster, but absence is ambiguous again; add `missing = TRUE` and use
[`ivt_missing()`](https://mountainmath.github.io/canivt/reference/ivt_missing.md)
if you plan to fill the grid.
[`?read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
has the details.

## Other tables

The same steps work for any table in the catalogue — 1981 profiles, 2021
dissemination-area crosstabs, commuting-flow tables — because every
vintage is decoded through one path. See
[`vignette("borealis")`](https://mountainmath.github.io/canivt/articles/borealis.md)
for custom tabulations,
[`vignette("custom-files")`](https://mountainmath.github.io/canivt/articles/custom-files.md)
for files you already have, and
[`vignette("ivt-format")`](https://mountainmath.github.io/canivt/articles/ivt-format.md)
for the format itself.
