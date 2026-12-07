# Getting started: reading and converting an .ivt file

As an example we use a small table that ships with the package; use the
path of your own file in its place.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`canivt`](https://github.com/mountainMath/canivt)`)`\
\
`file`` ``<-`` `[`system.file`](https://rdrr.io/r/base/system.file.html)`(``"extdata"``, ``"98100044.ivt"``, package ``=`` ``"canivt"``)`

## 1. What is in the file

[`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md)
reads the file’s declarations without decoding a cell, so it is quick on
a table of any size. Printing it gives a summary: the title in each
language the file declares, the dimensions and how many members each
has, whether one of them is a geography, and what else is there.

\
`meta`` ``<-`` `[`ivt_metadata`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md)`(``file``)`\
`meta`\
`#> <IVT metadata: 98100044>`\
`#> title       Type of collective dwelling and collective dwellings occupied by`\
`#>             usual residents and population in collective dwellings: Canada,`\
`#>             provinces and territories`\
`#> title (fr)  Type de logement collectif et logements collectifs occupés par des`\
`#>             résidents habituels et population dans les logements collectifs :`\
`#>             Canada, provinces et territoires`\
`#> universe    Persons in collective dwellings and collective dwellings occupied`\
`#>             by usual residents, 2021 Census — 100% data`\
`#> decimals    0`\
`#> grid        14 x 16 x 2 = 448 cells in the published table`\
`#> `\
`` #> dimensions (3), in `$dimensions` ``\
`#>      members             name`\
`#>   1  14       geography  Geography`\
`#>   2  16                  Type of collective dwelling (16) / Type de logement ...`\
`#>   3  2                   Collective dwellings occupied by usual residents and...`\
`#> `\
`#> first members`\
`#>   2  Total - Type of collective dwelling; Health care and related facilities;...`\
`#>   3  Collective dwellings occupied by usual residents; Population in collecti...`\
`#> `\
`` #> geography, in `$geographies`: 14 members: Country (1), Province or territory ``\
`#>   (13)`\
`#>   columns  geo_label, geo_name, geo_uid, geo_label_fr, geo_name_fr, geo_level...`\
`#> `\
`` #> also: `$footnotes` (10); `$dqf_legend` (7); `$view`; `$dimensions[[k]]$members` ``

The result is a list, and the summary names its parts:
`meta$dimensions`, `meta$geographies`, `meta$footnotes`,
`meta$languages`.

## 2. Read it

[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
decodes the whole file: the cells and the metadata.

\
`tab`` ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(``file``)`\
`tab`\
`#> `\
`#> ``──`` ``IVT table 98100044`` ``──────────────────────────────────────────────────────────`\
`#> Type of collective dwelling and collective dwellings occupied by usual`\
`#> residents and population in collective dwellings: Canada, provinces and`\
`#> territories`\
`#> 448 cells | 14 geographies | 3 dimensions | 10 footnotes`\
`#> ``geography labelled by name + uid`\
`#> ``published grid: 448 values, 0 flagged as missing`\
`#> ``cell status: every absent cell is classified by the file (1 page with a status`\
`#> ``tail): 0 missing, every other absence a declared zero; legend .. X ... F 0 s`

[`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)
turns that into a long table with one row per cell, labelled from the
file’s own member lists:

\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``)`\
`#> ``# A tibble: 448 × 9`\
`#>    geo_label geo_name geo_uid    geo_level type  collective  value symbol status`\
`#>    ``<chr>``     ``<chr>``    ``<chr>``      ``<chr>``     ``<chr>`` ``<chr>``       ``<dbl>`` ``<fct>``  ``<fct>`` `\
`#> `` 1`` Canada    Canada   2021A0000… Country   Tota… Collectiv…  ``24``140 ``NA``     ``NA``    `\
`#> `` 2`` Canada    Canada   2021A0000… Country   Tota… Populatio… ``657``920 ``NA``     ``NA``    `\
`#> `` 3`` Canada    Canada   2021A0000… Country   Heal… Collectiv…  ``13``020 ``NA``     ``NA``    `\
`#> `` 4`` Canada    Canada   2021A0000… Country   Heal… Populatio… ``485``320 ``NA``     ``NA``    `\
`#> `` 5`` Canada    Canada   2021A0000… Country   Hosp… Collectiv…    300 ``NA``     ``NA``    `\
`#> `` 6`` Canada    Canada   2021A0000… Country   Hosp… Populatio…  ``11``125 ``NA``     ``NA``    `\
`#> `` 7`` Canada    Canada   2021A0000… Country   Nurs… Collectiv…   ``2``435 ``NA``     ``NA``    `\
`#> `` 8`` Canada    Canada   2021A0000… Country   Nurs… Populatio… ``184``890 ``NA``     ``NA``    `\
`#> `` 9`` Canada    Canada   2021A0000… Country   Resi… Collectiv…   ``2``505 ``NA``     ``NA``    `\
`#> ``10`` Canada    Canada   2021A0000… Country   Resi… Populatio… ``159``750 ``NA``     ``NA``    `\
`#> ``# ℹ 438 more rows`

There is one column per dimension, then `value`, then `symbol` and
`status`. Where a dimension is a geography, its columns start with
`geo_` and include the identifier the file gives each place.

A few variations:

\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``, language ``=`` ``"fr"``)``       ``# the file's second language`\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``, dim_names ``=`` ``"label"``)``   ``# columns named by the dimension's full name`\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``, labels ``=`` ``FALSE``)``        ``# member ids instead of labels`\
[`collect_ivt`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)`(``tab``)``                     ``# dimensions as factors, all members as levels`

[`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md)
lists every member of every dimension, with its id, its label in each
language, and its place in the hierarchy the labels’ indentation
declares:

\
[`ivt_members`](https://mountainmath.github.io/canivt/reference/ivt_members.md)`(``tab``)`\
`#> ``# A tibble: 18 × 15`\
`#>    column    dimension dimension_fr member_id ordinal label level level_fr depth`\
`#>    ``<chr>``     ``<chr>``     ``<chr>``            ``<int>``   ``<int>`` ``<chr>`` ``<chr>`` ``<chr>``    ``<int>`\
`#> `` 1`` type      Type of … Type de log…         1       1 ``"``Tot… Tota… Total -…     0`\
`#> `` 2`` type      Type of … Type de log…         2       2 ``"``  H… Heal… Établis…     1`\
`#> `` 3`` type      Type of … Type de log…         3       3 ``"``   … Hosp… Hôpitaux     2`\
`#> `` 4`` type      Type of … Type de log…         4       4 ``"``   … Nurs… Établis…     2`\
`#> `` 5`` type      Type of … Type de log…         5       5 ``"``   … Resi… Résiden…     2`\
`#> `` 6`` type      Type of … Type de log…         6       6 ``"``   … Faci… Établis…     2`\
`#> `` 7`` type      Type of … Type de log…         7       7 ``"``   … Resi… Établis…     2`\
`#> `` 8`` type      Type of … Type de log…         8       8 ``"``  C… Corr… Établis…     1`\
`#> `` 9`` type      Type of … Type de log…         9       9 ``"``  S… Shel… Refuges      1`\
`#> ``10`` type      Type of … Type de log…        10      10 ``"``  S… Serv… Logemen…     1`\
`#> ``11`` type      Type of … Type de log…        11      11 ``"``   … Lodg… Maisons…     2`\
`#> ``12`` type      Type of … Type de log…        12      12 ``"``   … Hote… Hôtels,…     2`\
`#> ``13`` type      Type of … Type de log…        13      13 ``"``   … Othe… Autres …     2`\
`#> ``14`` type      Type of … Type de log…        14      14 ``"``  R… Reli… Établis…     1`\
`#> ``15`` type      Type of … Type de log…        15      15 ``"``  H… Hutt… Colonie…     1`\
`#> ``16`` type      Type of … Type de log…        16      16 ``"``  O… Othe… Autres …     1`\
`#> ``17`` collecti… Collecti… Logements c…         1       1 ``"``Col… Coll… Logemen…     0`\
`#> ``18`` collecti… Collecti… Logements c…         2       2 ``"``Pop… Popu… Populat…     0`\
`#> ``# ℹ 6 more variables: parent_id <int>, description <chr>, description_fr <chr>,`\
`#> ``#   decimals <int>, sort <int>, order <int>`

### Cells without a value

An `.ivt` stores only its non-zero cells. A cell that is not stored is
either a zero or a value that was withheld, and the file says which.
What
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
returns is the **published table**: every cell of the grid, zeros
written out, and a withheld cell as `NA` with its reason.

\
`#> ... value  symbol status`\
`#>      24140  NA     NA               # a value`\
`#>          0  NA     NA               # a published zero`\
`#>         NA  x      Suppressed ...   # flagged, and why`

`symbol` and `status` are the file’s own words: each table declares its
own legend. `read_ivt(complete = FALSE)` returns only the stored cells,
which is smaller and faster, but then an absent cell is ambiguous again;
[`?read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
has the details.

### Labels that repeat

Two members of a dimension can share a name: `"0 to 4 years"` under
`"Male"` and again under `"Female"`. By default a shared name is
qualified by its ancestors (`"Male > 0 to 4 years"`), so that filtering
on a label selects one member. `unique_labels = FALSE`, here and in the
converters below, gives the labels exactly as the file declares them;
the member ids tell the members apart either way.

## 3. Convert it

Both converters take the path of the `.ivt` and write the table a chunk
at a time, so a table that does not fit in memory still converts.

### Parquet

Writing and reading from parquet requires the `arrow` package to be
installed.

\
`pq`` ``<-`` `[`ivt_write_parquet`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)`(``file``, `[`file.path`](https://rdrr.io/r/base/file.path.html)`(`[`tempdir`](https://rdrr.io/r/base/tempfile.html)`(``)``, ``"98100044.parquet"``)``)`

The resulting parquet files is self-contained. The data has the member
ids beside the labels:

\
`arrow``::`[`read_parquet`](https://arrow.apache.org/docs/r/reference/read_parquet.html)`(``pq``)`\
`#> ``# A tibble: 448 × 18`\
`#>    geo_id geo_uid        geo_name geo_label geo_level geo_type_abbr prov_abbr`\
`#>     ``<int>`` ``<chr>``          ``<chr>``    ``<chr>``     ``<chr>``     ``<chr>``         ``<chr>``    `\
`#> `` 1``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 2``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 3``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 4``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 5``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 6``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 7``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 8``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> `` 9``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> ``10``      1 2021A000011124 Canada   Canada    Country   Country       ...      `\
`#> ``# ℹ 438 more rows`\
`#> ``# ℹ 11 more variables: alt_geo_code <chr>, pr_code <chr>, dqf_code <chr>,`\
`#> ``#   tnr_short_form <chr>, type <chr>, type_id <int>, collective <chr>,`\
`#> ``#   collective_id <int>, value <dbl>, symbol <fct>, status <fct>`

The rest of the metadata travels in the file’s key-value metadata as
JSON, which any Parquet reader exposes. In R,
[`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)
reads it back:

\
`m`` ``<-`` `[`ivt_parquet_metadata`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)`(``pq``)`\
\
`m`\
`#> <canivt Parquet metadata: 98100044>`\
`#> title       Type of collective dwelling and collective dwellings occupied by`\
`#>             usual residents and population in collective dwellings: Canada,`\
`#>             provinces and territories`\
`#> title (fr)  Type de logement collectif et logements collectifs occupés par des`\
`#>             résidents habituels et population dans les logements collectifs :`\
`#>             Canada, provinces et territoires`\
`#> universe    Persons in collective dwellings and collective dwellings occupied`\
`#>             by usual residents, 2021 Census — 100% data`\
`#> source      98100044.ivt (19,784 bytes, md5 7de7d62b01b1a90242315040ffa7741b)`\
`#> written     canivt 0.6.0, layout 1, 2026-12-07T03:59:24Z`\
`#> contents    the published table (zeros and flagged cells written out); labels`\
`#>             in en; columns named by slug`\
`#> decimals    0`\
`#> `\
`` #> dimensions (3), in `$dimensions` ``\
`#>      members  column       id column      name`\
`#>   1  14       (geography)  geo_id         Geography`\
`#>   2  16       type         type_id        Type of collective dwelling (16) / ...`\
`#>   3   2       collective   collective_id  Collective dwellings occupied by us...`\
`#> `\
`` #> columns, in `$columns` ``\
`#>   geography   geo_uid, geo_name, geo_label, geo_level, geo_type_abbr, prov_ab...`\
`#>   value       value, symbol, status`\
`#>   coordinate  geo_id . type_id . collective_id`\
`#> `\
`` #> also: `$footnotes` (10); `$status_legend` (5 codes); `$geography`: ``\
`#>       quality_flags (3), area_types (3), translations (3), dropped (1),`\
`` #>       dqf_legend (7); `$table$view`; `$dimensions[[k]]$members` ``

Geographies take a special place in Statistics Canada data, especially
census data, which is the main use of `.ivt` files.
[`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)
surfaces the geography-related information.

\
[`ivt_parquet_geography`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)`(``pq``)``    ``# every attribute of every place`\
`#> ``# A tibble: 14 × 22`\
`#>    geo_id geo_uid        geo_name    geo_label geo_level geo_type_abbr prov_abbr`\
`#>     ``<int>`` ``<chr>``          ``<chr>``       ``<chr>``     ``<chr>``     ``<chr>``         ``<chr>``    `\
`#> `` 1``      1 2021A000011124 Canada      Canada    Country   Country       ...      `\
`#> `` 2``      2 2021A000210    Newfoundla… Newfound… Province… PR            N.L.     `\
`#> `` 3``      3 2021A000211    Prince Edw… Prince E… Province… PR            P.E.I.   `\
`#> `` 4``      4 2021A000212    Nova Scotia Nova Sco… Province… PR            N.S.     `\
`#> `` 5``      5 2021A000213    New Brunsw… New Brun… Province… PR            N.B.     `\
`#> `` 6``      6 2021A000224    Quebec      Quebec    Province… PR            Que.     `\
`#> `` 7``      7 2021A000235    Ontario     Ontario   Province… PR            Ont.     `\
`#> `` 8``      8 2021A000246    Manitoba    Manitoba  Province… PR            Man.     `\
`#> `` 9``      9 2021A000247    Saskatchew… Saskatch… Province… PR            Sask.    `\
`#> ``10``     10 2021A000248    Alberta     Alberta   Province… PR            Alta.    `\
`#> ``11``     11 2021A000259    British Co… British … Province… PR            B.C.     `\
`#> ``12``     12 2021A000260    Yukon       Yukon     Province… TERR          Y.T.     `\
`#> ``13``     13 2021A000261    Northwest … Northwes… Province… TERR          N.W.T.   `\
`#> ``14``     14 2021A000262    Nunavut     Nunavut   Province… TERR          Nvt.     `\
`#> ``# ℹ 15 more variables: alt_geo_code <chr>, pr_code <chr>, dqf_code <chr>,`\
`#> ``#   tnr_short_form <chr>, dqf_note <chr>, dqf_note_fr <chr>,`\
`#> ``#   dqf_note_truncated <lgl>, geo_level_fr <chr>, geo_type_abbr_fr <chr>,`\
`#> ``#   geo_type <chr>, geo_type_fr <chr>, geo_label_fr <chr>, geo_name_fr <chr>,`\
`#> ``#   prov_abbr_fr <chr>, tnr_short_form_fr <chr>`

### CSV

A CSV file has room for the cells only.
[`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
therefore writes a zip archive: the data, the metadata as further CSV
files, and a `README.txt` written for this table that says what each
file is and how they join.

\
`zip`` ``<-`` `[`ivt_write_csv`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)`(``file``, `[`file.path`](https://rdrr.io/r/base/file.path.html)`(`[`tempdir`](https://rdrr.io/r/base/tempfile.html)`(``)``, ``"98100044.zip"``)``)`\
[`unzip`](https://rdrr.io/r/utils/unzip.html)`(``zip``, list ``=`` ``TRUE``)``[``, `[`c`](https://rdrr.io/r/base/c.html)`(``"Name"``, ``"Length"``)``]`\
`#>                 Name Length`\
`#> 1         README.txt   4354`\
`#> 2           data.csv  52355`\
`#> 3        columns.csv    753`\
`#> 4     dqf_legend.csv    394`\
`#> 5      footnotes.csv   4279`\
`#> 6    geographies.csv   4939`\
`#> 7        members.csv   4521`\
`#> 8  status_legend.csv    673`\
`#> 9     table_info.csv    834`\
`#> 10  table_record.csv    100`\
`#> 11          view.csv    215`

The archive is the form to hand to somebody who does not use R:
`data.csv` opens anywhere, and `README.txt` and `columns.csv` explain
it.

\
[`writeLines`](https://rdrr.io/r/base/writeLines.html)`(`[`head`](https://rdrr.io/r/utils/head.html)`(`[`readLines`](https://rdrr.io/r/base/readLines.html)`(`[`unz`](https://rdrr.io/r/base/connections.html)`(``zip``, ``"README.txt"``)``)``, ``30``)``)`\
`#> Type of collective dwelling and collective dwellings occupied by usual`\
`#> residents and population in collective dwellings: Canada, provinces and`\
`#> territories`\
`#> Type de logement collectif et logements collectifs occupés par des résidents`\
`#> habituels et population dans les logements collectifs : Canada, provinces et`\
`#> territoires`\
`#> `\
`#> This archive holds one data table, decoded from a file in the '.ivt' format`\
`#> by the R package canivt 0.6.0 (https://github.com/mountainMath/canivt) and`\
`#> written as plain CSV files. Everything in it was read from that file; nothing`\
`#> was added from another source.`\
`#> `\
`#> Source file : 98100044.ivt (19784 bytes, MD5 7de7d62b01b1a90242315040ffa7741b)`\
`#> Written     : 2026-12-07T03:59:25Z`\
`#> Layout      : 1 (the 'bundle_layout' of table_info.csv)`\
`#> `\
`#> FILES`\
`#> `\
`#> data.csv              the table, one row per cell (448 rows)`\
`#> columns.csv           one row per column of data.csv: what it is, what it`\
`#>                       joins to`\
`#> members.csv           the members of every dimension: id, label as the file`\
`#>                       declares it (indentation kept), label as written in`\
`#>                       data.csv ('level'), position in the hierarchy the`\
`#>                       indentation implies (depth, parent_id), descriptions`\
`#>                       and every other attribute the file declares`\
`#> geographies.csv       one row per geography: every identifier, name, level,`\
`#>                       type and quality attribute the file declares`\
`#> footnotes.csv         the footnotes, with what each is attached to (scope:`\
`#>                       table, dimension or member)`

While we recommend always bundling the metadata, a path ending in `.csv`
or `.csv.gz` writes the data table alone, for a tool that wants a single
file.
[`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md)
writes the metadata files into a directory.

### Which one

Parquet is the faithful export, it keeps column types and holds data and
metadata in one file. The CSV archive holds the same content in a form
every tool opens, at the cost of types.

## 4. Query a large table without loading it

For a table too large to work with in memory, convert it once and query
the Parquet.
[`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
does both and keeps the result in a cache. Give it a **named** path: the
name is the key the table is filed under.

\
`ds`` ``<-`` `[`get_statcan_ivt`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)`(`[`c`](https://rdrr.io/r/base/c.html)`(``my_table ``=`` ``"~/Downloads/my_table.ivt"``)``)`\
\
[`library`](https://rdrr.io/r/base/library.html)`(`[`dplyr`](https://dplyr.tidyverse.org)`)`\
`ds`` ``|>`\
`  `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(``geo_name`` ``==`` ``"Canada"``)`` ``|>`\
`  `[`collect`](https://dplyr.tidyverse.org/reference/compute.html)`(``)`

`ds` is an [`arrow`](https://arrow.apache.org/docs/r/) dataset, so the
filter runs before any rows are read. A second call with the same key
returns the cached Parquet. The value can also be the URL of an `.ivt`
or of a zip holding one. Your file is never moved; `keep_ivt = TRUE`
keeps a copy in the cache as well.
[`ivt_cache_dir()`](https://mountainmath.github.io/canivt/reference/ivt_cache_dir.md)
says where the cache is,
[`list_ivt_cache()`](https://mountainmath.github.io/canivt/reference/list_ivt_cache.md)
what is in it, and the cache directories are set with
`options(canivt.ivt_cache = , canivt.data_cache = )` or in `.Renviron`
(`CANIVT_IVT_CACHE`, `CANIVT_DATA_CACHE`).

## Where to go next

- [`vignette("statcan-tables")`](https://mountainmath.github.io/canivt/articles/statcan-tables.md):
  finding and downloading the tables Statistics Canada publishes.
- [`vignette("borealis")`](https://mountainmath.github.io/canivt/articles/borealis.md):
  custom tabulations held by the Borealis Dataverse.
- [`vignette("ivt-format")`](https://mountainmath.github.io/canivt/articles/ivt-format.md):
  the file format, and how the package reads it.
