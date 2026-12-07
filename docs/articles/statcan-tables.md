# Statistics Canada census tables: find, download, query

Statistics Canada is the largest publisher of `.ivt` tables, and
`canivt` can fetch them. This vignette walks through that: **look up a
table in the Statistics Canada catalogue, download and decode it, and
work with the data**. For reading and converting a file you already
have, see
[`vignette("getting-started")`](https://mountainmath.github.io/canivt/articles/getting-started.md).

The example is the **1981 Census Profile for Canada, Provinces,
Territories, Census Divisions and Census Subdivisions**
(`97-570-X1981004`). Modern census tables come with a CSV and an API,
but the pre-2001 vintages are published **only** as `.ivt` files.
`canivt` decodes them straight from their bytes, so a 1981 profile
becomes an ordinary data frame.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`canivt`](https://github.com/mountainMath/canivt)`)`

## (Optional) set a cache

`canivt` can cache the downloaded `.ivt` files and the decoded Parquet,
so a second run is instant. Set the directories in `.Renviron`
(`CANIVT_IVT_CACHE`, `CANIVT_DATA_CACHE`) or per session:

\
[`options`](https://rdrr.io/r/base/options.html)`(`\
`  canivt.ivt_cache  ``=`` ``"~/canivt-cache/ivt"``,   ``# raw .ivt downloads`\
`  canivt.data_cache ``=`` ``"~/canivt-cache/data"``   ``# decoded Parquet + catalogue`\
`)`

Without a cache everything still works, and is downloaded again each
session. The Parquet files are what you work with, so the data cache
alone is enough.

## 1. Look up the table in the catalogue

[`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)
is the StatCan census datasets index as one tibble, one row per table,
with its `catalogue` number, `census_year`, `title`, `topic` and
download URLs. A snapshot ships with the package, so this needs no
network. `refresh = TRUE` scrapes the current index and caches it; that
takes a few minutes. StatCan moved automated data discovery behind a
Cloudflare browser check, so this needs the
[`safeconduct`](https://CRAN.R-project.org/package=safeconduct) package
in an interactive session to run. Downloading a pre-2021 table needs
`safeconduct` for the same reason: StatCan moved direct access to a
large range of data products behind a Cloudflare browser check.

\
`catl`` ``<-`` `[`statcan_ivt_catalogue`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)`(``)`\
\
`# Find the 1981 census-division / subdivision profile`\
[`library`](https://rdrr.io/r/base/library.html)`(`[`dplyr`](https://dplyr.tidyverse.org)`)`\
`#> `\
`#> Attaching package: 'dplyr'`\
`#> The following objects are masked from 'package:stats':`\
`#> `\
`#>     filter, lag`\
`#> The following objects are masked from 'package:base':`\
`#> `\
`#>     intersect, setdiff, setequal, union`\
`catl`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(``census_year`` ``==`` ``1981``, `[`grepl`](https://rdrr.io/r/base/grep.html)`(``"Profile.*Census Divisions"``, ``title``)``)`` ``|>`\
`  `[`select`](https://dplyr.tidyverse.org/reference/select.html)`(``catalogue``, ``census_year``, ``title``)`\
`#> ``# A tibble: 2 × 3`\
`#>   catalogue       census_year title                                             `\
`#>   ``<chr>``                 ``<int>`` ``<chr>``                                             `\
`#> ``1`` 97-570-X1981004        ``1``981 Census Profile for Canada, Provinces and Territor…`\
`#> ``2`` 97-570-X1981005        ``1``981 Census Profile for Canada, Provinces and Territor…`

If you already know the catalogue number, skip this step.

## 2. Download and decode with `get_statcan_ivt()`

[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
resolves the id against the catalogue, downloads the `.ivt`, decodes it,
caches the result as Parquet, and hands back an
[`arrow`](https://arrow.apache.org/docs/r/) dataset connection. The
second call skips the download and decode.

\
`ds`` ``<-`` `[`get_statcan_ivt`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)`(``"97-570-X1981004"``)`\
`ds`\
`#> FileSystemDataset with 1 Parquet file`\
`#> 14 columns`\
`#> geo_id: int32`\
`#> geo_uid: string`\
`#> geo_name: string`\
`#> geo_label: string`\
`#> geo_type_abbr: string`\
`#> geo_label_unof: string`\
`#> dqf_code: string`\
`#> values: string`\
`#> values_id: int32`\
`#> profile: string`\
`#> profile_id: int32`\
`#> value: double`\
`#> symbol: dictionary<values=string, indices=int8>`\
`#> status: dictionary<values=string, indices=int8>`\
`#> `\
`#> See $metadata for additional Schema metadata`

The table is a classic profile: one row per **geography × profile
characteristic**, with the count in `value`. The `profile` column holds
the ~80 characteristics (population, age groups, mother tongue, tenure,
…) and `geo_name` the bilingual place name.

\
`ds`` ``|>`` `[`distinct`](https://dplyr.tidyverse.org/reference/distinct.html)`(``profile``)`` ``|>`` `[`collect`](https://dplyr.tidyverse.org/reference/compute.html)`(``)`` ``|>`` `[`head`](https://rdrr.io/r/utils/head.html)`(``6``)`

## 3. Query the data you want

Because `ds` is an Arrow dataset you can filter and select with `dplyr`
verbs and only
[`collect()`](https://dplyr.tidyverse.org/reference/compute.html) the
rows you need. Here we pull the **mother-tongue** counts (English /
French / Other) for the ten provinces:

\
`provinces`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(`\
`  ``"Newfoundland - Terre-Neuve"``, ``"Prince Edward Island - Île-du-Prince-Édouard"``,`\
`  ``"Nova Scotia - Nouvelle-Écosse"``, ``"New Brunswick - Nouveau-Brunswick"``,`\
`  ``"Quebec - Québec"``, ``"Ontario"``, ``"Manitoba"``, ``"Saskatchewan"``, ``"Alberta"``,`\
`  ``"British Columbia - Colombie-Britannique"`\
`)`\
\
`res`` ``<-`` ``ds`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(`\
`    ``geo_name`` `[`%in%`](https://rdrr.io/r/base/match.html)` ``provinces``,`\
`    ``profile``  `[`%in%`](https://rdrr.io/r/base/match.html)` `[`c`](https://rdrr.io/r/base/c.html)`(``"Mother tongue - English"``, ``"Mother tongue - French"``,`\
`                    ``"Mother tongue - Other"``)`\
`  ``)`` ``|>`\
`  `[`select`](https://dplyr.tidyverse.org/reference/select.html)`(``geo_name``, ``profile``, ``value``)`` ``|>`\
`  `[`collect`](https://dplyr.tidyverse.org/reference/compute.html)`(``)`

That query returns 30 rows — the real decoded 1981 counts.

## 4. Work with the data

A little tidying — short province labels, and mother-tongue shares
within each province — then a stacked bar chart. In 1981 Quebec is
overwhelmingly French-mother-tongue while New Brunswick is the one
clearly bilingual province:

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`ggplot2`](https://ggplot2.tidyverse.org)`)`\
\
`plot_data`` ``<-`` ``res`` ``|>`\
`  `[`mutate`](https://dplyr.tidyverse.org/reference/mutate.html)`(``province ``=`` `[`sub`](https://rdrr.io/r/base/grep.html)`(``" - .*$"``, ``""``, ``geo_name``)``, ``# shorter province name`\
`         mt ``=`` `[`factor`](https://rdrr.io/r/base/factor.html)`(`[`sub`](https://rdrr.io/r/base/grep.html)`(``"Mother tongue - "``, ``""``, ``profile``)``,`\
`                     levels ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"French"``, ``"Other"``, ``"English"``)``)``)`` ``|>`\
`  `[`mutate`](https://dplyr.tidyverse.org/reference/mutate.html)`(``share ``=`` ``value`` ``/`` `[`sum`](https://rdrr.io/r/base/sum.html)`(``value``)``, .by ``=`` ``province``)`\
\
`# order provinces by their French share`\
`french_order`` ``<-`` ``plot_data`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(``mt`` ``==`` ``"French"``)`` ``|>`\
`  `[`arrange`](https://dplyr.tidyverse.org/reference/arrange.html)`(``share``)`` ``|>`\
`  `[`pull`](https://dplyr.tidyverse.org/reference/pull.html)`(``province``)`\
\
`plot_data`` ``|>`\
`  `[`mutate`](https://dplyr.tidyverse.org/reference/mutate.html)`(``province ``=`` `[`factor`](https://rdrr.io/r/base/factor.html)`(``province``, levels ``=`` ``french_order``)``)`` ``|>`\
`  `[`ggplot`](https://ggplot2.tidyverse.org/reference/ggplot.html)`(`[`aes`](https://ggplot2.tidyverse.org/reference/aes.html)`(``share``, ``province``, fill ``=`` ``mt``)``)`` ``+`\
`  `[`geom_col`](https://ggplot2.tidyverse.org/reference/geom_bar.html)`(``width ``=`` ``0.75``)`` ``+`\
`  `[`scale_x_continuous`](https://ggplot2.tidyverse.org/reference/scale_continuous.html)`(``labels ``=`` ``function``(``x``)`` `[`paste0`](https://rdrr.io/r/base/paste.html)`(``x`` ``*`` ``100``, ``"%"``)``,`\
`                     expand ``=`` `[`expansion`](https://ggplot2.tidyverse.org/reference/expansion.html)`(``mult ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0``, ``0.03``)``)``)`` ``+`\
`  `[`scale_fill_manual`](https://ggplot2.tidyverse.org/reference/scale_manual.html)`(``NULL``,`\
`    values ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``French ``=`` ``"#2c7fb8"``, Other ``=`` ``"#c7c7c7"``, English ``=`` ``"#d95f0e"``)``,`\
`    breaks ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"English"``, ``"French"``, ``"Other"``)``)`` ``+`\
`  `[`labs`](https://ggplot2.tidyverse.org/reference/labs.html)`(``y ``=`` ``NULL``, x ``=`` ``"Share of population"``,`\
`       title ``=`` ``"Mother tongue by province, 1981 Census"``,`\
`       caption ``=`` ``"Data: Decoded from the .ivt file (97-570-X1981004)"``)`

![Stacked bar chart of 1981 mother-tongue composition by province:
English, French and Other shares, ordered by French share. Quebec is
overwhelmingly French, New Brunswick roughly one-third French, the rest
predominantly English.](statcan-tables_files/figure-html/plot-1.png)

## Other tables

The same steps work for any table in the catalogue — 1981 profiles, 2021
dissemination-area crosstabs, commuting-flow tables — because every
vintage is decoded through one path. See
[`vignette("borealis")`](https://mountainmath.github.io/canivt/articles/borealis.md)
for custom tabulations,
[`vignette("getting-started")`](https://mountainmath.github.io/canivt/articles/getting-started.md)
for files you already have and for converting a table to Parquet or CSV,
and
[`vignette("ivt-format")`](https://mountainmath.github.io/canivt/articles/ivt-format.md)
for the format itself.
