# Custom tabulations from the Borealis Dataverse

The StatCan census index (see
[`vignette("statcan-tables")`](https://mountainmath.github.io/canivt/articles/statcan-tables.md))
is not the only place `.ivt` tables live. The [**Borealis
Dataverse**](https://borealisdata.ca) hosts **custom StatCan
tabulations**: cross-tabulations produced on order and deposited by
researchers. Many deposits are re-posts of standard StatCan tables, but
about 3,000 are found nowhere else. This vignette browses that
catalogue, downloads one custom tabulation and draws a graph from it.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`canivt`](https://github.com/mountainMath/canivt)`)`

## A note of caution

Data on the Borealis Dataverse is of mixed quality. It is deposited by
researchers and can be incorrect for a variety of reasons. For example,
`95F0491XCB2001003` in the
[`doi:10.5683/SP3/NIQKF5`](https://doi.org/10.5683/SP3/NIQKF5) series
distributed by ODESI (catalogue key `SP3/NIQKF5/95f0491xcb01003`)
contains data that is incorrect and differs from the latest version
available from StatCan. Whenever possible, data should be obtained from
StatCan instead of secondary data services that might host corrupted or
outdated data.

In some cases researchers require supplying user information or
secondary data agreements, and automatic download fails. In these cases
the data needs to be downloaded manually after the required information
is supplied; the [getting started
vignette](https://mountainmath.github.io/canivt/articles/getting-started.html)
lays out how to proceed after a manual download.

## An API key

Building the catalogue and downloading a file need a free API key.
Create one from your Borealis account ([API token
tab](https://borealisdata.ca/dataverseuser.xhtml?selectTab=apiTokenTab))
and put it in `.Renviron`, or set it for the session:

\
[`Sys.setenv`](https://rdrr.io/r/base/Sys.setenv.html)`(``BOREALIS_DATAVERSE_KEY ``=`` ``"xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"``)`

## 1. Browse the Borealis catalogue

[`borealis_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_catalogue.md)
searches the Dataverse for every deposited `.ivt` and returns one row
per file. The search takes about 90 s, so it is cached after the first
call; `refresh = TRUE` rebuilds it.

\
`catl`` ``<-`` `[`borealis_ivt_catalogue`](https://mountainmath.github.io/canivt/reference/borealis_ivt_catalogue.md)`(``)`\
[`dim`](https://rdrr.io/r/base/dim.html)`(``catl``)`\
`#> [1] 3300   11`\
[`names`](https://rdrr.io/r/base/names.html)`(``catl``)`\
`#>  [1] "key"           "file"          "file_stem"     "file_id"`\
`#>  [5] "dataset_doi"   "dataset_name"  "download_url"  "size_in_bytes"`\
`#>  [9] "md5"           "published_at"  "file_type"`

A file is addressed by its `key`, `<doi-token>/<file-stem>`: file names
are reused across datasets, so the key includes the deposit’s DOI. The
numeric `file_id` is unique on its own.

Filter it like any tibble. Here we look for a 2006 British Columbia
custom tabulation of housing tenure by selected characteristics (order
`cro0172986`):

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`dplyr`](https://dplyr.tidyverse.org)`)`\
`hits`` ``<-`` ``catl`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(`[`grepl`](https://rdrr.io/r/base/grep.html)`(``"cro0172986"``, ``file``)``)`` ``|>`\
`  `[`select`](https://dplyr.tidyverse.org/reference/select.html)`(``key``, ``file``, ``file_id``, ``size_in_bytes``)`\
`hits`\
`#> # A tibble: 2 × 4`\
`#>   key                          file                                  file_id size_in_bytes`\
`#>   <chr>                        <chr>                                 <chr>           <dbl>`\
`#> 1 …/cro0172986_ct.7-2006-popu… cro0172986_ct.7-2006-population.ivt   …              995468`\
`#> 2 …/cro0172986_ct.8-2006-priv… cro0172986_ct.8-2006-private_hous…    …             1358173`

(The keys and file ids are abbreviated here.)

## 2. Download and decode one

[`borealis_ivt_download()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_download.md)
takes one catalogue row, downloads the file into the ivt cache and
returns its path, which
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
decodes like any other table:

\
`path`` ``<-`` `[`borealis_ivt_download`](https://mountainmath.github.io/canivt/reference/borealis_ivt_download.md)`(``hits``[``1``, ``]``)``   ``# or a bare file_id`\
`tab``  ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(``path``)`\
`tab`\
`#> ── IVT table NA ──`\
`#> CRO0172986_CT.7 (2006 Pop): Tenure (4) and Selected Characteristics (79) for`\
`#> Population in Private Households of British Columbia, Census Divisions and`\
`#> Census Subdivisions and Island Trust Areas, 2006 Census, 20% Sample-based Data`\
`#> 183596 cells | 581 geographies | 3 dimensions | 2 footnotes`\
`#> geography labelled by name + uid`\
`#> published grid: 183596 values, 0 flagged as missing`

A custom order has no product id, hence the `NA`.

[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
does the same in one call and caches the result as Parquet. It looks an
id up in the StatCan catalogue first and in Borealis second, so it takes
a Borealis `key`, file name or `file_id` as well:

\
`ds`` ``<-`` `[`get_statcan_ivt`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)`(``"cro0172986_ct.7-2006-population"``)``   ``# by file stem / key`

The table is
`Geography (581 BC census divisions & subdivisions) × Tenure (Owner / Renter / Band housing) × Characteristics (79)`,
with the population in private households in `value`.

## 3. Query and graph

We pull the owner- vs renter-occupied **population** (the “Total - Sex
of the population” characteristic) for a set of BC cities:

\
`cities`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(``"Vancouver, CY"``, ``"Surrey, CY"``, ``"Burnaby, CY"``, ``"Richmond, CY"``,`\
`            ``"Victoria, CY"``, ``"Kelowna, CY"``, ``"Abbotsford, CY"``, ``"Nanaimo, CY"``,`\
`            ``"Kamloops, CY"``, ``"Prince George, CY"``)`\
\
`res`` ``<-`` `[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``)`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(``geo_name`` `[`%in%`](https://rdrr.io/r/base/match.html)` ``cities``,`\
`         ``characteristics`` ``==`` ``"Total - Sex of the population"``,`\
`         ``tenure`` `[`%in%`](https://rdrr.io/r/base/match.html)` `[`c`](https://rdrr.io/r/base/c.html)`(``"Owner"``, ``"Renter"``)``)`` ``|>`\
`  `[`select`](https://dplyr.tidyverse.org/reference/select.html)`(``geo_name``, ``tenure``, ``value``)`

For a self-contained example, those real decoded 2006 counts are inline
here:

A quick tidy — the owner share of each city’s household population — and
an ordered bar chart. In 2006 Surrey and the Fraser Valley are strongly
owner-occupied, while central Vancouver and Victoria are the most
renter-heavy:

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`ggplot2`](https://ggplot2.tidyverse.org)`)`\
[`library`](https://rdrr.io/r/base/library.html)`(`[`dplyr`](https://dplyr.tidyverse.org)`)`\
`#> `\
`#> Attaching package: 'dplyr'`\
`#> The following objects are masked from 'package:stats':`\
`#> `\
`#>     filter, lag`\
`#> The following objects are masked from 'package:base':`\
`#> `\
`#>     intersect, setdiff, setequal, union`\
\
`res`` ``|>`\
`  `[`mutate`](https://dplyr.tidyverse.org/reference/mutate.html)`(``city``=`[`sub`](https://rdrr.io/r/base/grep.html)`(``", CY$"``, ``""``, ``geo_name``)``)`` ``|>`\
`  `[`mutate`](https://dplyr.tidyverse.org/reference/mutate.html)`(``share``=``value``/`[`sum`](https://rdrr.io/r/base/sum.html)`(``value``)``,.by``=``city``)`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(``tenure``==``"Owner"``)`` ``|>`\
`  `[`ggplot`](https://ggplot2.tidyverse.org/reference/ggplot.html)`(`[`aes`](https://ggplot2.tidyverse.org/reference/aes.html)`(``share``, `[`reorder`](https://rdrr.io/r/stats/reorder.factor.html)`(``city``,``share``)``)``)`` ``+`\
`  `[`geom_col`](https://ggplot2.tidyverse.org/reference/geom_bar.html)`(``fill ``=`` ``"#2c7fb8"``, width ``=`` ``0.72``)`` ``+`\
`  `[`geom_vline`](https://ggplot2.tidyverse.org/reference/geom_abline.html)`(``xintercept ``=`` ``0.5``, linetype ``=`` ``2``, colour ``=`` ``"grey40"``)`` ``+`\
`  `[`scale_x_continuous`](https://ggplot2.tidyverse.org/reference/scale_continuous.html)`(``labels ``=`` ``function``(``x``)`` `[`paste0`](https://rdrr.io/r/base/paste.html)`(``x`` ``*`` ``100``, ``"%"``)``,`\
`                     limits ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0``, ``1``)``, expand ``=`` `[`expansion`](https://ggplot2.tidyverse.org/reference/expansion.html)`(``mult ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0``, ``0.02``)``)``)`` ``+`\
`  `[`labs`](https://ggplot2.tidyverse.org/reference/labs.html)`(``y ``=`` ``NULL``, x ``=`` ``"Share of owner households"``,`\
`       title ``=`` ``"Home ownership by city, B.C. 2006"``,`\
`       caption ``=`` ``"Data: Custom StatCan tabulation on the Borealis Dataverse (cro0172986)"``)`

![Ordered horizontal bar chart of owner-occupancy share of the household
population in ten BC cities in 2006, with a 50% reference line. Surrey,
Abbotsford and Richmond are around three-quarters owner-occupied;
Vancouver is just above half and Victoria is below, the only city where
renters outnumber owners.](borealis_files/figure-html/plot-1.png)

Whichever source a table comes from, it is decoded through one path. See
[`vignette("statcan-tables")`](https://mountainmath.github.io/canivt/articles/statcan-tables.md)
for the StatCan catalogue.
