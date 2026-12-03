# bundle-catalogue.R -- refresh the catalogue snapshot shipped with the package.
#
# inst/extdata/statcan_ivt_catalogue.rds is what statcan_ivt_catalogue() (and so
# get_statcan_ivt()'s catalogue-number lookup) falls back to when there is no
# cached catalogue and the live index cannot be scraped -- no network, the
# Cloudflare check refusing a plain client, or rvest/xml2 not installed. It is
# a plain data frame (RDS, so reading it needs no arrow), stamped with the date
# it was scraped in attr(, "scraped").
#
#   Rscript dev/bundle-catalogue.R            # reuse the cached catalogue
#   Rscript dev/bundle-catalogue.R --refresh  # re-scrape first (needs safeconduct)

pkg <- Sys.getenv("CANIVT_PKG")
if (!nzchar(pkg)) pkg <- "."
suppressMessages(devtools::load_all(pkg))

refresh <- "--refresh" %in% commandArgs(trailingOnly = TRUE)
cache_file <- file.path(ivt_cache_dir("data"), "statcan_ivt_catalogue.parquet")
if (refresh) .ivt_session$catalogue_bundled <- NULL
catl <- ivt_build_catalogue(refresh = refresh)
if (isTRUE(attr(catl, "bundled", exact = TRUE)))
  stop("the live index could not be scraped; nothing to bundle")

scraped <- if (!refresh && file.exists(cache_file)) {
  as.Date(file.mtime(cache_file))
} else {
  Sys.Date()
}
snap <- as.data.frame(catl, stringsAsFactors = FALSE)
attr(snap, "scraped") <- scraped
out <- file.path(pkg, "inst", "extdata", "statcan_ivt_catalogue.rds")
saveRDS(snap, out, compress = "xz", version = 2)
cat(nrow(snap), "products, scraped", format(scraped), "->", out,
    format(file.size(out), big.mark = ","), "bytes\n")
