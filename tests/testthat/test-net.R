# Offline tests for the network transport (net.R): which route a request takes
# and how a refusal is reported. The live routes (safeconduct / download.file
# against StatCan) are exercised manually.

test_that("ivt_url_host / ivt_host_needs_browser pick out the challenged host", {
  expect_equal(ivt_url_host("https://www12.statcan.gc.ca/datasets/Index-eng.cfm?Temporal=2021"),
               "www12.statcan.gc.ca")
  expect_equal(ivt_url_host("https://WWW150.statcan.gc.ca/n1/en/tbl/b2020/x.zip"),
               "www150.statcan.gc.ca")
  expect_true(ivt_host_needs_browser("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1"))
  expect_false(ivt_host_needs_browser("https://www150.statcan.gc.ca/n1/en/tbl/b2020/x.zip"))
  expect_false(ivt_host_needs_browser("https://borealisdata.ca/api/access/datafile/1"))
})

test_that("the install hint is given only for a challenged host without safeconduct", {
  local_mocked_bindings(ivt_has_safeconduct = function() FALSE)
  h <- ivt_net_hint("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1")
  expect_match(h, "safeconduct")
  expect_null(ivt_net_hint("https://www150.statcan.gc.ca/n1/en/tbl/b2020/x.zip"))

  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  expect_null(ivt_net_hint("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1"))
})

test_that("ivt_offline_abort carries the hint into the canivt_offline message", {
  cnd <- tryCatch(
    ivt_offline_abort("https://x.test/y", hint = c(i = "install it")),
    canivt_offline = function(e) e)
  expect_s3_class(cnd, "canivt_offline")
  expect_match(paste(cli::ansi_strip(conditionMessage(cnd)), collapse = "\n"), "install it")
})

test_that("ivt_fetch_file without safeconduct raises canivt_offline on an unreachable host", {
  local_mocked_bindings(ivt_has_safeconduct = function() FALSE)
  dest <- withr::local_tempfile(fileext = ".bin")
  expect_error(ivt_fetch_file("https://example.invalid/x.zip", dest, quiet = TRUE),
               class = "canivt_offline")
  expect_false(file.exists(dest))
})

test_that("ivt_fetch_file routes through safeconduct's download when installed and no headers are set", {
  skip_if_not_installed("safeconduct")
  seen <- list()
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  local_mocked_bindings(
    fetch = function(url, destfile, quiet = FALSE, ...) {
      seen$url <<- url
      writeBin(as.raw(1:4), destfile); invisible(destfile)
    },
    .package = "safeconduct")
  # a host that is not in IVT_BROWSER_HOSTS: safeconduct's plain-first download
  dest <- withr::local_tempfile(fileext = ".bin")
  ivt_fetch_file("https://www150.statcan.gc.ca/n1/en/tbl/b2020/x.zip", dest, quiet = TRUE)
  expect_equal(seen$url, "https://www150.statcan.gc.ca/n1/en/tbl/b2020/x.zip")
  expect_true(file.exists(dest))

  # a safeconduct failure is a canivt_offline error, with the cause attached
  local_mocked_bindings(
    fetch = function(url, destfile, ...) stop("blocked", call. = FALSE),
    .package = "safeconduct")
  dest2 <- withr::local_tempfile(fileext = ".bin")
  expect_error(ivt_fetch_file("https://www150.statcan.gc.ca/x", dest2, quiet = TRUE),
               class = "canivt_offline")

  # custom headers never go through safeconduct
  local_mocked_bindings(
    fetch = function(...) stop("must not be called"), .package = "safeconduct")
  dest3 <- withr::local_tempfile(fileext = ".bin")
  expect_error(
    ivt_fetch_file("https://example.invalid/x", dest3, quiet = TRUE,
                   headers = c("X-Dataverse-key" = "k")),
    class = "canivt_offline")
})

test_that("ivt_fetch_html reads through safeconduct and parses with page_html", {
  skip_if_not_installed("safeconduct")
  skip_if_not_installed("xml2")
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  local_mocked_bindings(
    read_page = function(url, ...) {
      list(url = url, status_code = 200L, headers = list(),
           content = charToRaw("<html><body><p>hi</p></body></html>"))
    },
    page_html = function(resp, ...) xml2::read_html(rawToChar(resp$content)),
    .package = "safeconduct")
  doc <- ivt_fetch_html("https://www12.statcan.gc.ca/datasets/Index-eng.cfm?Temporal=2021")
  expect_s3_class(doc, "xml_document")
  # ivt_read_html is the scraper's entry to the same transport
  expect_s3_class(ivt_read_html("https://www12.statcan.gc.ca/x"), "xml_document")
})

test_that("a challenged read on a challenging host is retried in a fresh browser, elsewhere not", {
  skip_if_not_installed("safeconduct")
  answers <- c(403L, 429L, 200L)
  calls <- 0L
  local_mocked_bindings(
    read_page = function(url, ...) {
      calls <<- calls + 1L
      list(url = url, status_code = answers[min(calls, length(answers))],
           headers = list(), content = raw())
    },
    .package = "safeconduct")

  # www12: two refusals, then the page -- three reads, the 200 returned
  expect_message(resp <- ivt_read_page("https://www12.statcan.gc.ca/datasets/Index-eng.cfm?Temporal=2021"),
                 "retrying with a fresh browser")
  expect_equal(resp$status_code, 200L)
  expect_equal(calls, 3L)

  # a host that is never refused: one read, whatever the status
  calls <- 0L
  resp <- ivt_read_page("https://www150.statcan.gc.ca/n1/en/tbl/b2020/x.zip")
  expect_equal(resp$status_code, 403L)
  expect_equal(calls, 1L)

  # the tries run out: the last answer is returned, nothing is raised here
  calls <- 0L; answers <- rep(403L, 10L)
  resp <- suppressMessages(ivt_read_page("https://www12.statcan.gc.ca/x"))
  expect_equal(resp$status_code, 403L)
  expect_equal(calls, IVT_READ_TRIES)
})

test_that("on a challenging host a file is the bytes of an in-page read, a page answer is refused", {
  skip_if_not_installed("safeconduct")
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  local_mocked_bindings(
    read_page = function(url, ...) list(url = url, status_code = 200L,
                                        type = "application/x-beyond2020;charset=utf-8",
                                        headers = list(), content = as.raw(c(4, 0, 32, 0, 9))),
    fetch = function(...) stop("the download route must not be used here"),
    .package = "safeconduct")
  dest <- withr::local_tempfile(fileext = ".bin")
  ivt_fetch_file("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=109538", dest, quiet = TRUE)
  expect_identical(readBin(dest, "raw", 10L), as.raw(c(4, 0, 32, 0, 9)))

  # the index page instead of the file (the 2026-11-01 server state)
  local_mocked_bindings(
    read_page = function(url, ...) list(url = "https://www12.statcan.gc.ca/datasets/Index-eng.cfm",
                                        status_code = 200L, type = "text/html; charset=utf-8",
                                        headers = list(), content = charToRaw("<html></html>")),
    .package = "safeconduct")
  dest2 <- withr::local_tempfile(fileext = ".bin")
  cnd <- tryCatch(ivt_fetch_file("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1", dest2, quiet = TRUE),
                  canivt_offline = function(e) e)
  expect_s3_class(cnd, "canivt_offline")
  expect_match(paste(cli::ansi_strip(conditionMessage(cnd)), collapse = "\n"), "a page, not the file")
  expect_false(file.exists(dest2))
  # ... and it says that the server, not the connection, is refusing
  expect_match(paste(cli::ansi_strip(conditionMessage(cnd)), collapse = "\n"),
               "redirecting .?Download.cfm.? to the datasets index")
  expect_null(ivt_download_redirect_hint("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1",
                                         "https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1"))
})
