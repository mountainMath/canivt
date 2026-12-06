# canivt <a href="https://mountainmath.github.io/canivt/"><img src="man/figures/logo.png" align="right" height="120" alt="canivt website" /></a>

<!-- badges: start -->
[![Version](https://img.shields.io/github/r-package/v/mountainMath/canivt?label=version)](https://github.com/mountainMath/canivt/blob/main/NEWS.md)
[![R-CMD-check](https://github.com/mountainMath/canivt/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/mountainMath/canivt/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

**canivt** parses [Statistics Canada *Beyond 20/20* `.ivt` data tables](https://www.statcan.gc.ca/en/public/beyond20-20) into tidy data frames, Parquet, or CSV. It also extracts the table metadata, which is bundled into the Parquet file and can be written as companion CSV files when exporting to CSV.

The package also facilitates data discovery and download from StatCan, and from the Borealis Dataverse if a Borealis API key is set.

See the [documentation and articles](https://mountainmath.github.io/canivt/) for more.

## Installation

```r
# install.packages("remotes")
remotes::install_github("mountainMath/canivt")
```

`arrow` (Parquet) and `readr` (faster CSV) are optional but improve performance if present.

Pre-2021 tables are served from `www12.statcan.gc.ca`, which refuses plain
HTTP requests with a Cloudflare browser check. With the
[`safeconduct`](https://CRAN.R-project.org/package=safeconduct) package (0.1.1
or later) installed, canivt fetches from that host through a real browser;
without it those fetches fail with a message saying so. The 2021 tables and
Borealis need no browser.

## Usage

`get_statcan_ivt()` does everything in one call: it downloads a table,
decodes it, caches it as Parquet and returns an
[`arrow`](https://arrow.apache.org/docs/r/) connection to query lazily. A
table is named by its StatCan catalogue number, a Borealis id, or the name of
an `.ivt` file that was manually placed in the cache.

```r
library(canivt)

ds <- get_statcan_ivt("98-10-0241")   # cached: a second call is instant
collect_ivt(ds)                       # a tibble, dimensions as factors
ivt_parquet_metadata(ds)              # members, footnotes, source, ...
```

To find a table, search the catalogue of StatCan's census IVT products. A
snapshot ships with the package; `statcan_ivt_catalogue(refresh = TRUE)`
scrapes the current one, which takes a few minutes and needs `safeconduct`
in an interactive session.

```r
catl <- statcan_ivt_catalogue()
subset(catl, grepl("tenure", title, ignore.case = TRUE))
```

### Working with a file

`read_ivt()` decodes an `.ivt` file into its cells and its codebook, in
memory.

```r
tab <- read_ivt(ivt_download("98100044"))   # or the path of a local .ivt
tab
#> ── IVT table 98100044 ──
#> Type of collective dwelling and collective dwellings occupied by usual residents ...
#> 448 cells | 14 geographies | 3 dimensions | 10 footnotes
#> geography labelled by name + uid
#> published grid: 448 values, 0 flagged as missing

ivt_tidy(tab)                     # labelled long table, one value per row
ivt_tidy(tab, language = "fr")    # French labels where the file has them
collect_ivt(tab)                  # dimensions as factors with all members as levels

ivt_metadata(tab$path)            # a summary of the file, without decoding a cell
```

Tables can be converted to Parquet or CSV for more convenient and faster subsequent access. The conversion streams the data in chunks to avoid memory bottlenecks.

```r
ivt_write_parquet("98100241.ivt", "98100241.parquet")  # data and metadata in one file
ivt_write_csv("98100241.ivt", "98100241.csv.gz")       # data only
ivt_write_metadata(ivt_metadata("98100241.ivt"), "98100241_metadata")  # metadata as CSV files
```

The resulting Parquet file, or the CSV with its metadata files, faithfully encodes the information contained in the `.ivt` file. Suppressed or unavailable cells are marked as `NA` with the symbol and reason given in the `.ivt`.

## Coverage

canivt aims to read every IVT file, and has been validated against a sizeable
corpus of standard and custom releases. There are currently no known failures of parsing `.ivt` files. The format is undocumented, though,
so there may be vintages it does not cover. If you find one, please
[open an issue](https://github.com/mountainMath/canivt/issues) with a link to
the file and a brief description of the failure.

## How it works

The [file format article](https://mountainmath.github.io/canivt/articles/ivt-format.html)
(`vignette("ivt-format")`) walks through the reverse-engineered format and
how the package maps onto it.

## Related packages

There are several packages that perform related tasks accessing StatCan data.

The [cansim package](https://mountainmath.github.io/cansim/) is designed to retrieve and work with public Statistics Canada data tables via the New Dissemination Model (NDM) API interface. This is the preferred method to access these tables, but only tables from the 2021 census and newer are available via this interface. The **cansim** package is available on CRAN and on [Github](https://github.com/mountainMath/cansim).

The [cancensus package](https://mountainmath.github.io/cancensus/) ties into the [CensusMapper](https://censusmapper.ca) data API to retrieve Statistics Canada census profile data. It provides more pinpointed data access than pulling entire tables, and it provides access to the Statistics Canada API for census data that serves newer vintage census data, albeit with several downsides. The **cancensus** package is available on CRAN and on [Github](https://github.com/mountainMath/cancensus).


## Cite **canivt**

If you wish to cite canivt:

  von Bergmann, J. (2026). canivt: Download and Parse Statistics Canada
  'Beyond 20/20' Tables. R package version 0.6.0.

A BibTeX entry for LaTeX users is

```
  @Manual{canivt,
    author = {Jens {von Bergmann}},
    title = {canivt: Download and Parse Statistics Canada 'Beyond 20/20' Tables},
    year = {2026},
    note = {R package version 0.6.0},
    url = {https://mountainmath.github.io/canivt/}
  }
```

## Statistics Canada Attribution

Subject to the Statistics Canada Open Data License Agreement, licensed products using Statistics Canada data should employ the following acknowledgement of source:

```
Acknowledgment of Source

(a) You shall include and maintain the following notice on all licensed rights of the Information:

  - Source: Statistics Canada, name of product, reference date. Reproduced and distributed on an "as is" basis with the permission of Statistics Canada.
 
(b) Where any Information is contained within a Value-added Product, you shall include on such Value-added Product the following notice:

  - Adapted from Statistics Canada, name of product, reference date. This does not constitute an endorsement by Statistics Canada of this product.
```

## License

MIT
