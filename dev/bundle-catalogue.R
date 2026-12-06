# bundle-catalogue.R -- refresh the catalogue snapshot shipped with the package.
#
# inst/extdata/statcan_ivt_catalogue.rds is the catalogue statcan_ivt_catalogue()
# (and so get_statcan_ivt()'s catalogue-number lookup) uses until the user
# refreshes it. It is a plain data frame (RDS, so reading it needs no arrow),
# stamped with the date it was scraped in attr(, "scraped").
#
#   Rscript dev/bundle-catalogue.R            # reuse the cached catalogue
#   Rscript dev/bundle-catalogue.R --refresh  # re-scrape first (needs safeconduct)

pkg <- Sys.getenv("CANIVT_PKG")
if (!nzchar(pkg)) pkg <- "."
suppressMessages(devtools::load_all(pkg))

refresh <- "--refresh" %in% commandArgs(trailingOnly = TRUE)
cache_file <- file.path(ivt_cache_dir("data"), "statcan_ivt_catalogue.parquet")
catl <- withCallingHandlers(
  ivt_build_catalogue(refresh = refresh),
  canivt_catalogue_not_refreshed = function(w)
    stop("the live index could not be scraped; nothing to bundle"))
if (isTRUE(attr(catl, "bundled", exact = TRUE)))
  stop("no cached catalogue to bundle; run with --refresh")
scraped <- attr(catl, "scraped", exact = TRUE)
snap <- as.data.frame(catl, stringsAsFactors = FALSE)
attr(snap, "scraped") <- scraped
out <- file.path(pkg, "inst", "extdata", "statcan_ivt_catalogue.rds")
saveRDS(snap, out, compress = "xz", version = 2)
cat(nrow(snap), "products, scraped", format(scraped), "->", out,
    format(file.size(out), big.mark = ","), "bytes\n")
