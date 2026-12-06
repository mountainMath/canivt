# Download a Beyond 20/20 IVT table from Statistics Canada

Fetches and unzips the `.ivt` for a StatCan data table from the public
Beyond 20/20 endpoint
(`https://www150.statcan.gc.ca/n1/<lang>/tbl/b2020/<pid>.zip`).

## Usage

``` r
ivt_download(
  pid,
  dest_dir = NULL,
  lang = c("en", "fr"),
  overwrite = FALSE,
  quiet = FALSE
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

- overwrite:

  Re-download even if the `.ivt` already exists. Default `FALSE`.

- quiet:

  Suppress the download progress bar. Default `FALSE`.

## Value

Path to the downloaded `.ivt` file, or `NULL` (invisibly, with a
warning) if the endpoint could not be reached.

## Examples

``` r
# Downloads from Statistics Canada. Returns NULL with a warning if offline
# (no error), so no try() is needed.
# \donttest{
path <- ivt_download("98100044", dest_dir = tempdir())
#> Downloading <https://www150.statcan.gc.ca/n1/en/tbl/b2020/98100044.zip>
if (!is.null(path)) ivt_metadata(path)
#> <IVT metadata: 98100044>
#> title       Type of collective dwelling and collective dwellings occupied by
#>             usual residents and population in collective dwellings: Canada,
#>             provinces and territories
#> title (fr)  Type de logement collectif et logements collectifs occupés par des
#>             résidents habituels et population dans les logements collectifs :
#>             Canada, provinces et territoires
#> universe    Persons in collective dwellings and collective dwellings occupied
#>             by usual residents, 2021 Census — 100% data
#> decimals    0
#> grid        14 x 16 x 2 = 448 cells in the published table
#> 
#> dimensions (3), in `$dimensions`
#>      members             name
#>   1  14       geography  Geography
#>   2  16                  Type of collective dwelling (16) / Type de logement ...
#>   3  2                   Collective dwellings occupied by usual residents and...
#> 
#> first members
#>   2  Total - Type of collective dwelling; Health care and related facilities;...
#>   3  Collective dwellings occupied by usual residents; Population in collecti...
#> 
#> geography, in `$geographies`: 14 members: Country (1), Province or territory
#>   (13)
#>   columns  geo_label, geo_name, geo_uid, geo_label_fr, geo_name_fr, geo_level...
#> 
#> also: `$footnotes` (10); `$dqf_legend` (7); `$view`; `$dimensions[[k]]$members`
# }
```
