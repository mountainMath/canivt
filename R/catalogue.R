# Catalogue of StatCan Beyond 20/20 IVT products, scraped from the public
# census datasets index (https://www12.statcan.gc.ca/datasets/). Each census
# "Temporal" version is one Index page that lists every product in a table; the
# IVT download link is either a direct b2020 `.zip` (2021 era) or an
# `Alternative.cfm?PID=` intermediate page (older eras) that forwards to a
# `Download.cfm?PID=` raw `.ivt`.

STATCAN_DATASETS_BASE <- "https://www12.statcan.gc.ca/datasets/"

# Age (days) beyond which the cached catalogue is considered out of date.
IVT_CATALOGUE_MAX_AGE_DAYS <- 30

# Per-session state (e.g. "stale-catalogue warning already shown").
.ivt_session <- new.env(parent = emptyenv())

#' Available census versions on the StatCan datasets index
#'
#' Reads the `Temporal` selector from the StatCan census datasets index page,
#' i.e. the list of census versions whose IVT products can be catalogued with
#' [statcan_ivt_catalogue()].
#'
#' @return A tibble with one row per version: `temporal` (the URL parameter,
#'   e.g. `"2017"` for the 2016 long-form), `census` (the human label, e.g.
#'   `"2016 Census - Part B (long-form questionnaire)"`) and `census_year` (the
#'   leading 4-digit year of the label as an integer). `NULL` (invisibly, with a
#'   warning) if the index could not be reached.
#' @examplesIf interactive()
#' # Scrapes the StatCan datasets index, through a browser where `safeconduct`
#' # is installed. Returns NULL with a warning if offline (no error), so no
#' # try() is needed.
#' statcan_ivt_years()
#' @export
statcan_ivt_years <- function() ivt_offline_grace(ivt_scrape_years())

# Core scrape (raises `canivt_offline` on a connection failure); the exported
# statcan_ivt_years() wraps this, statcan_ivt_catalogue() calls it directly so
# the offline signal reaches the catalogue's own grace boundary.
ivt_scrape_years <- function() {
  doc <- ivt_read_html(paste0(STATCAN_DATASETS_BASE, "Index-eng.cfm?Temporal=2021"))
  opts <- rvest::html_elements(doc, "select#Temporal option")
  if (!length(opts)) cli::cli_abort("Could not find the Temporal selector on the StatCan index page.")
  label <- trimws(rvest::html_text2(opts))
  tibble::tibble(
    temporal    = rvest::html_attr(opts, "value"),
    census      = label,
    census_year = as.integer(sub("^(\\d{4}).*", "\\1", label))
  )
}

#' Catalogue of StatCan IVT products
#'
#' The catalogue of every IVT product in the StatCan census datasets index.
#' A snapshot ships with the package and is what you get until you refresh:
#' `refresh = TRUE` scrapes the live index and caches the result as a Parquet
#' file in the data cache ([ivt_cache_dir("data")][ivt_cache_dir]), which is
#' used from then on.
#'
#' A refresh takes about 3-4 minutes and needs the \pkg{rvest}, \pkg{xml2}
#' and \pkg{safeconduct} packages in an interactive session, where
#' safeconduct can open a browser to pass StatCan's browser check. A
#' catalogue a month or more old warns once per session, saying how old it is
#' and how to refresh it. If a refresh fails, the catalogue you already had
#' is returned, with a warning.
#'
#' @param temporal Optional character/numeric vector of census versions to
#'   return (the `temporal` values from [statcan_ivt_years()], e.g. `2001` or
#'   `c(2021, 2016)`). When `NULL` (default) the whole catalogue is returned.
#'   Filtering does not avoid building the full cache the first time.
#' @param refresh Scrape the live index and replace the cached catalogue.
#' @param quiet Suppress per-page progress messages.
#' @return A tibble with columns `census_year`, `temporal`, `catalogue`,
#'   `archived`, `release_date`, `date`, `topic`, `title`, `pid`, `ivt_url`,
#'   `download_url` and `http_url`. `ivt_url` is the link as published (the
#'   `Alternative.cfm` intermediate page or a direct b2020 `.zip`);
#'   `download_url` is the resolved direct-download URL (see
#'   [statcan_ivt_resolve_url()]). `attr(, "scraped")` is the date it was
#'   scraped, and `attr(, "bundled")` is `TRUE` for the bundled snapshot.
#' @examples
#' catl <- statcan_ivt_catalogue(temporal = 2021)
#' head(catl)
#' attr(catl, "scraped")
#' @export
statcan_ivt_catalogue <- function(temporal = NULL, refresh = FALSE, quiet = FALSE) {
  ivt_offline_grace(ivt_build_catalogue(temporal = temporal, refresh = refresh,
                                        quiet = quiet))
}

# Core catalogue build; the exported statcan_ivt_catalogue() wraps this and
# ivt_lookup_catalogue() calls it directly. Without `refresh` nothing is
# fetched: the cached scrape where there is one, else the bundled snapshot.
# A refresh that fails warns and returns what was there before.
ivt_build_catalogue <- function(temporal = NULL, refresh = FALSE, quiet = FALSE) {
  cache_file <- file.path(ivt_cache_dir("data"), "statcan_ivt_catalogue.parquet")
  have <- function() {
    if (file.exists(cache_file) && requireNamespace("arrow", quietly = TRUE)) {
      catl <- tibble::as_tibble(arrow::read_parquet(cache_file))
      attr(catl, "scraped") <- as.Date(format(file.mtime(cache_file), "%Y-%m-%d"))
      catl
    } else ivt_bundled_catalogue()
  }

  if (!refresh) {
    catl <- have()
    ivt_warn_stale_catalogue(catl)
  } else {
    ivt_require_scrape_pkgs()
    catl <- tryCatch({
      catl <- ivt_scrape_catalogue(quiet = quiet)
      attr(catl, "scraped") <- Sys.Date()
      if (requireNamespace("arrow", quietly = TRUE))
        arrow::write_parquet(catl, cache_file)
      catl
    }, canivt_offline = function(cnd) {
      catl <- have()
      cli::cli_warn(c(
        "Could not scrape the live StatCan IVT catalogue; keeping the {ivt_catalogue_kind(catl)} one ({ivt_catalogue_age(catl)} days old).",
        x = conditionMessage(cnd),
        i = IVT_STATCAN_REFRESH_NEEDS
      ), class = "canivt_catalogue_not_refreshed", parent = cnd)
      catl
    })
  }

  if (!is.null(temporal)) {
    keep <- attributes(catl)[c("bundled", "scraped")]
    catl <- catl[catl$temporal %in% as.character(temporal), , drop = FALSE]
    for (a in names(keep)) if (!is.null(keep[[a]])) attr(catl, a) <- keep[[a]]
  }
  catl
}

# What a refresh of each catalogue costs and needs, said wherever one is
# suggested.
IVT_STATCAN_REFRESH_NEEDS <- "A refresh takes about 3-4 minutes and needs the {.pkg safeconduct} package in an interactive session, where it can open a browser to pass StatCan's browser check."
IVT_BOREALIS_REFRESH_NEEDS <- "A refresh takes about 90 seconds and needs the {.pkg dataverse} package and a Borealis API key in {.envvar BOREALIS_DATAVERSE_KEY}."

# Days since a catalogue was scraped, and which copy it is.
ivt_catalogue_age <- function(catl) {
  scraped <- attr(catl, "scraped", exact = TRUE)
  if (is.null(scraped)) return(NA_real_)
  as.numeric(Sys.Date() - as.Date(scraped))
}
ivt_catalogue_kind <- function(catl) {
  if (isTRUE(attr(catl, "bundled", exact = TRUE))) "bundled" else "cached"
}

# Scrape every census version's Index page into one catalogue (raises
# `canivt_offline` when the index cannot be reached).
ivt_scrape_catalogue <- function(quiet = FALSE) {
  years <- ivt_scrape_years()
  parts <- lapply(seq_len(nrow(years)), function(i) {
    if (!quiet) cli::cli_inform("Scraping {years$census[i]} ({years$temporal[i]})")
    ivt_scrape_index(years$temporal[i], years$census_year[i])
  })
  tibble::as_tibble(do.call(rbind, parts))
}

# The catalogue snapshot shipped in inst/extdata (rebuilt by
# dev/bundle-catalogue.R), as a tibble flagged `attr(, "bundled")` and carrying
# the date it was scraped in `attr(, "scraped")`.
ivt_bundled_catalogue <- function() {
  f <- system.file("extdata", "statcan_ivt_catalogue.rds", package = "canivt")
  if (!nzchar(f)) cli::cli_abort("The bundled StatCan IVT catalogue is missing from the installation.")
  snap <- readRDS(f)
  catl <- tibble::as_tibble(snap)
  attr(catl, "scraped") <- attr(snap, "scraped", exact = TRUE)
  attr(catl, "bundled") <- TRUE
  catl
}

ivt_have_scrape_pkgs <- function() {
  requireNamespace("rvest", quietly = TRUE) && requireNamespace("xml2", quietly = TRUE)
}

# Warn (once per session, per source) when a catalogue -- the cached scrape or
# the bundled snapshot -- is a month or more old: how old, how to refresh it,
# and what a refresh costs and needs. `flag` is the per-source session slot.
ivt_warn_stale_catalogue <- function(catl, label = "StatCan",
                                     refresh_call = "statcan_ivt_catalogue(refresh = TRUE)",
                                     needs = IVT_STATCAN_REFRESH_NEEDS,
                                     flag = "catalogue_stale_warned") {
  if (isTRUE(.ivt_session[[flag]])) return(invisible())
  age <- ivt_catalogue_age(catl)
  if (is.na(age) || age < IVT_CATALOGUE_MAX_AGE_DAYS) return(invisible())
  .ivt_session[[flag]] <- TRUE
  cli::cli_warn(c(
    "The {ivt_catalogue_kind(catl)} {label} IVT catalogue is {round(age)} days out of date; products released since are missing from it.",
    i = "Call {.code {refresh_call}} to rebuild it from the live index.",
    i = needs
  ), class = "canivt_catalogue_stale")
  invisible()
}

# Scrape one census version's Index page into catalogue rows.
ivt_scrape_index <- function(temporal, census_year = NA_integer_) {
  url <- sprintf("%sIndex-eng.cfm?Temporal=%s", STATCAN_DATASETS_BASE, temporal)
  doc <- ivt_read_html(url)
  rows <- rvest::html_elements(doc, "table.wb-tables tbody tr")
  if (!length(rows)) return(NULL)

  parts <- lapply(rows, ivt_parse_index_row)
  out <- do.call(rbind, parts)
  if (is.null(out)) return(NULL)
  out$temporal <- as.character(temporal)
  out$census_year <- census_year
  out[c("census_year", "temporal", "catalogue", "archived", "release_date",
        "date", "topic", "title", "pid", "ivt_url", "download_url", "http_url")]
}

# Parse a single product <tr> into a one-row data frame; NULL if it has no IVT.
ivt_parse_index_row <- function(r) {
  td_ivt <- rvest::html_element(r, "td:nth-child(4) a[title*='IVT']")
  ivt_href <- rvest::html_attr(td_ivt, "href")
  if (is.na(ivt_href)) return(NULL)

  th <- rvest::html_element(r, "th")
  catalogue <- trimws(xml2::xml_text(xml2::xml_find_first(th, "./text()")))
  archived <- length(rvest::html_elements(th, "span.label-warning")) > 0L

  td_date <- rvest::html_element(r, "td:nth-child(2)")
  date_disp <- trimws(rvest::html_text2(td_date))
  date_sort <- rvest::html_attr(td_date, "data-sort")
  release_date <- as.Date(date_sort, format = "%Y%m%d")

  topic <- trimws(rvest::html_text2(rvest::html_element(r, "td:nth-child(3)")))

  td_title <- rvest::html_element(r, "td:nth-child(4)")
  title <- trimws(xml2::xml_text(xml2::xml_find_first(td_title, "./text()")))
  http_href <- rvest::html_attr(
    rvest::html_element(td_title, "a[title*='HTML']"), "href")

  ivt_url <- ivt_abs_url(ivt_href)
  data.frame(
    catalogue    = catalogue,
    archived     = archived,
    release_date = release_date,
    date         = date_disp,
    topic        = topic,
    title        = title,
    pid          = ivt_extract_pid(ivt_href),
    ivt_url      = ivt_url,
    download_url = statcan_ivt_resolve_url(ivt_url),
    http_url     = ivt_abs_url(http_href),
    stringsAsFactors = FALSE
  )
}

#' Resolve a published IVT link to its direct-download URL
#'
#' StatCan publishes the IVT link in two forms. The 2021-era products link
#' straight to a zipped `.ivt`; older products link to an
#' `Alternative.cfm?PID=` landing page that itself forwards to a
#' `Download.cfm?PID=` endpoint serving the raw `.ivt`. This returns the direct
#' URL in either case (a `.zip` is returned unchanged).
#'
#' @param ivt_url The published IVT link (absolute or relative to the datasets
#'   base).
#' @return The direct-download URL.
#' @examples
#' # An Alternative.cfm landing page resolves to its Download.cfm endpoint:
#' statcan_ivt_resolve_url("Alternative.cfm?PID=55701&EXT=IVT")
#' # a direct .zip is returned unchanged:
#' statcan_ivt_resolve_url("https://www150.statcan.gc.ca/n1/en/tbl/b2020/98100241.zip")
#' @export
statcan_ivt_resolve_url <- function(ivt_url) {
  out <- ivt_abs_url(ivt_url)
  alt <- grepl("Alternative\\.cfm", out, ignore.case = TRUE)
  pid <- ivt_extract_pid(out)
  out[alt] <- sprintf("%sDownload.cfm?PID=%s", STATCAN_DATASETS_BASE, pid[alt])
  out
}

# Pull the numeric PID out of an Alternative/Download.cfm URL (NA otherwise).
ivt_extract_pid <- function(url) {
  pid <- sub(".*[?&][Pp][Ii][Dd]=([0-9]+).*", "\\1", url)
  ifelse(grepl("[Pp][Ii][Dd]=[0-9]+", url), pid, NA_character_)
}

# Resolve a possibly-relative datasets href to an absolute URL.
ivt_abs_url <- function(href) {
  out <- href
  rel <- !is.na(href) & !grepl("^https?://", href)
  # Leading-slash paths are site-absolute; others are relative to /datasets/.
  root <- sub("^(https?://[^/]+).*", "\\1", STATCAN_DATASETS_BASE)
  out[rel & startsWith(href[rel], "/")] <-
    paste0(root, href[rel & startsWith(href[rel], "/")])
  out[rel & !startsWith(href[rel], "/")] <-
    paste0(STATCAN_DATASETS_BASE, href[rel & !startsWith(href[rel], "/")])
  out
}

# Fetch + parse an HTML page. The transport (safeconduct when installed -- the
# datasets index sits behind a browser check -- xml2 otherwise) is chosen in
# net.R; a connection failure is a classed `canivt_offline` error so the
# scraping entry points can degrade gracefully (see ivt_offline_grace()).
ivt_read_html <- function(url) ivt_fetch_html(url)

ivt_require_scrape_pkgs <- function() {
  for (p in c("rvest", "xml2")) {
    if (!requireNamespace(p, quietly = TRUE)) {
      cli::cli_abort("Package {.pkg {p}} is required to scrape the StatCan catalogue.")
    }
  }
}
