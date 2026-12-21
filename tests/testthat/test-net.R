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

test_that("a refusal safeconduct raises is retried like a returned 403 (safeconduct #6)", {
  skip_if_not_installed("safeconduct")
  # safeconduct >= 0.1.2 raises a read refused with the check, rather than
  # returning it as a 403 response.
  refused <- function(reason, status = 403L)
    structure(class = c("safeconduct_not_passed", "safeconduct_error", "error", "condition"),
              list(message = "answered its read with the browser check again",
                   call = NULL, reason = reason, status = status))
  outcomes <- list(refused("challenged"), refused("blocked"), NULL)
  calls <- 0L
  local_mocked_bindings(
    read_page = function(url, ...) {
      calls <<- calls + 1L
      e <- outcomes[[min(calls, length(outcomes))]]
      if (!is.null(e)) stop(e)
      list(url = url, status_code = 200L, type = "text/html", headers = list(),
           content = charToRaw("<html></html>"))
    },
    .package = "safeconduct")

  # two refusals, then the page
  msgs <- capture_messages(resp <- ivt_read_page("https://www12.statcan.gc.ca/x"))
  expect_length(msgs, 2L)
  expect_match(msgs[1], "answered 403; retrying with a fresh browser")
  expect_equal(resp$status_code, 200L)
  expect_equal(calls, 3L)

  # the tries run out: the refusal comes back as the 403 it used to be, so
  # the file route still ends on the escorted download
  calls <- 0L; outcomes <- list(refused("challenged"))
  resp <- suppressMessages(ivt_read_page("https://www12.statcan.gc.ca/x"))
  expect_equal(resp$status_code, 403L)
  expect_equal(calls, IVT_READ_TRIES)

  # a check not passed at the host's root is not a refusal of the read: raised
  calls <- 0L; outcomes <- list(refused("timeout", NULL))
  expect_error(ivt_read_page("https://www12.statcan.gc.ca/x"),
               class = "safeconduct_not_passed")
  expect_equal(calls, 1L)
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

test_that("when every fresh browser is refused, the file comes from an escorted download (#4)", {
  skip_if_not_installed("safeconduct")
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  fetched <- NULL
  local_mocked_bindings(
    read_page = function(url, ...) list(url = url, status_code = 403L,
                                        type = "text/html", headers = list(),
                                        content = raw()),
    fetch = function(url, destfile, ..., timeout) {
      fetched <<- list(url = url, timeout = timeout)
      writeBin(as.raw(c(4, 0, 32, 0, 9)), destfile)
      invisible(destfile)
    },
    .package = "safeconduct")
  dest <- withr::local_tempfile(fileext = ".bin")
  url <- "https://www12.statcan.gc.ca/datasets/Download.cfm?PID=55702"
  expect_message(ivt_fetch_file(url, dest), "escorted download")
  expect_identical(readBin(dest, "raw", 10L), as.raw(c(4, 0, 32, 0, 9)))
  expect_identical(fetched$url, url)
  expect_identical(fetched$timeout, IVT_ESCORT_TIMEOUT)
})

test_that("a refused escorted download says it was the browser check, and where a hand download goes (#4)", {
  skip_if_not_installed("safeconduct")
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  local_mocked_bindings(
    read_page = function(url, ...) list(url = url, status_code = 403L,
                                        type = "text/html", headers = list(),
                                        content = raw()),
    fetch = function(...) stop("did not pass the check in time"),
    .package = "safeconduct")
  cache <- withr::local_tempdir()
  withr::local_options(canivt.ivt_cache = cache)
  url <- "https://www12.statcan.gc.ca/datasets/Download.cfm?PID=55702"

  # through the exported downloader: a warning and NULL, as for any offline case
  expect_warning(res <- statcan_ivt_download(url, key = "97-570-X1981005", quiet = TRUE),
                 class = "canivt_offline_warning")
  expect_null(res)
  cnd <- tryCatch(ivt_statcan_download_impl(url, key = "97-570-X1981005", quiet = TRUE),
                  canivt_offline = function(e) e)
  msg <- paste(cli::ansi_strip(conditionMessage(cnd)), collapse = "\n")
  expect_match(msg, "refused the file with its browser check (HTTP 403)", fixed = TRUE)
  expect_match(msg, "in your own browser", fixed = TRUE)
  expect_match(msg, file.path("97-570-X1981005", "97-570-X1981005.ivt"), fixed = TRUE)
  expect_no_match(msg, "internet connection")
  # a persistent cache needs no advice on making it last
  expect_no_match(msg, "goes with this R session")
  expect_false(file.exists(file.path(cache, "97-570-X1981005", "97-570-X1981005.ivt")))

  # the tempdir cache is pointed out
  withr::local_options(canivt.ivt_cache = NULL)
  expect_match(paste(cli::ansi_strip(unlist(ivt_manual_deposit_hint("k"))), collapse = " "),
               "goes with this R session")
})

test_that("an escorted download that lands on a page is refused, not kept (#4)", {
  skip_if_not_installed("safeconduct")
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  local_mocked_bindings(
    read_page = function(url, ...) list(url = url, status_code = 429L,
                                        type = "text/html", headers = list(),
                                        content = raw()),
    fetch = function(url, destfile, ...) {
      writeLines("<!DOCTYPE html><html><body>index</body></html>", destfile)
      invisible(destfile)
    },
    .package = "safeconduct")
  dest <- withr::local_tempfile(fileext = ".bin")
  cnd <- tryCatch(suppressMessages(
    ivt_fetch_file("https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1", dest)),
    canivt_offline = function(e) e)
  expect_s3_class(cnd, "canivt_offline")
  expect_match(paste(cli::ansi_strip(conditionMessage(cnd)), collapse = "\n"),
               "escorted download with a page")
  expect_false(file.exists(dest))
})

test_that("the HTML sniff reads bytes, so a binary payload is never a page", {
  f <- withr::local_tempfile()
  writeBin(as.raw(c(4, 0, 32, 0, 0xff, 0xc3, 0x28, 0x80)), f)
  expect_false(ivt_file_is_html(f))
  writeBin(c(as.raw(c(0xef, 0xbb, 0xbf)), charToRaw("\n <HTML><body>")), f)
  expect_true(ivt_file_is_html(f))
  writeBin(raw(), f)
  expect_false(ivt_file_is_html(f))
})

test_that("a refusal the server explains is reported in the server's words", {
  body <- charToRaw('{"status":"ERROR","message":"You may not download this file without the required Guestbook response for guestbookID 108."}')
  url <- "https://borealisdata.ca/api/access/datafile/1"
  h <- ivt_server_answer_hint(url, list(status_code = 400L,
         type = "application/json;charset=UTF-8", content = body))
  expect_match(h, "answered HTTP status 400: You may not download this file without the required Guestbook response", fixed = TRUE)
  # no error status, or no answer: nothing to say
  expect_null(ivt_server_answer_hint(url, list(status_code = 206L, type = "", content = raw())))
  expect_null(ivt_server_answer_hint(url, NULL))
  # an HTML error page is not quoted; the status still is
  expect_match(ivt_server_answer_hint(url, list(status_code = 403L, type = "text/html",
                 content = charToRaw("<html>no</html>"))), "status 403.", fixed = TRUE)
  # the server's text cannot inject cli markup
  inj <- ivt_server_answer_hint(url, list(status_code = 400L, type = "text/plain",
           content = charToRaw("bad {.url x} {y}")))

  local_mocked_bindings(ivt_has_safeconduct = function() FALSE)
  for (ans in list(list(status_code = 400L, type = "application/json", content = body),
                   list(status_code = 400L, type = "text/plain", content = charToRaw("bad {.url x} {y}")))) {
    local_mocked_bindings(ivt_server_answer = function(url, headers = NULL) ans)
    cnd <- tryCatch(
      ivt_fetch_file("http://127.0.0.1:9/nothing", tempfile(), quiet = TRUE,
                     headers = c("X-Dataverse-key" = "k")),
      canivt_offline = function(e) e)
    expect_s3_class(cnd, "canivt_offline")
    msg <- paste(cli::ansi_strip(conditionMessage(cnd)), collapse = "\n")
    expect_match(msg, "answered HTTP status 400", fixed = TRUE)
    expect_no_match(msg, "Check your internet connection", fixed = TRUE)
  }
  expect_match(msg, "bad {.url x} {y}", fixed = TRUE)
})

test_that("a server message with braces survives the warning at the grace boundary", {
  local_mocked_bindings(ivt_has_safeconduct = function() FALSE)
  local_mocked_bindings(ivt_server_answer = function(url, headers = NULL)
    list(status_code = 400L, type = "text/plain", content = charToRaw("bad {.url x} {y}")))
  w <- NULL
  out <- withCallingHandlers(
    ivt_offline_grace(ivt_fetch_file("http://127.0.0.1:9/nothing", tempfile(),
                                     quiet = TRUE, headers = c(a = "b"))),
    canivt_offline_warning = function(c) { w <<- c; invokeRestart("muffleWarning") })
  expect_null(out)
  expect_match(paste(cli::ansi_strip(conditionMessage(w)), collapse = " "),
               "answered HTTP status 400: bad {.url x} {y}", fixed = TRUE)
})

test_that("a host that needs a browser where none can be opened says to install one", {
  no_chrome <- structure(class = c("safeconduct_unavailable", "error", "condition"),
    list(message = paste("'www12.statcan.gc.ca' needs a browser, and no Chrome or",
                         "Chromium was found. Install Google Chrome",
                         "(https://www.google.com/chrome/) or Chromium."), call = NULL))
  url <- "https://www12.statcan.gc.ca/datasets/Download.cfm?PID=1"
  cnd <- tryCatch(ivt_transport_abort(url, no_chrome), canivt_offline = function(e) e)
  expect_s3_class(cnd, "canivt_offline")
  msg <- paste(cli::ansi_strip(conditionMessage(cnd)), collapse = " ")
  expect_match(msg, "no Chrome or Chromium was found", fixed = TRUE)
  expect_match(msg, "Install Google Chrome", fixed = TRUE)
  expect_no_match(msg, "Check your internet connection", fixed = TRUE)
  expect_null(cnd$parent)
  # any other error stays a transport failure with its cause attached
  other <- tryCatch(ivt_transport_abort(url, simpleError("boom")), canivt_offline = function(e) e)
  expect_match(paste(cli::ansi_strip(conditionMessage(other)), collapse = " "),
               "Check your internet connection", fixed = TRUE)

  # through the real routes: a page read and a file, exported entry point degrades
  skip_if_not_installed("xml2"); skip_if_not_installed("rvest")
  local_mocked_bindings(ivt_has_safeconduct = function() TRUE)
  local_mocked_bindings(ivt_read_page = function(url) stop(no_chrome))
  expect_error(ivt_fetch_html(url), "no Chrome or Chromium", class = "canivt_offline")
  expect_error(ivt_fetch_file(url, tempfile(), quiet = TRUE),
               "no Chrome or Chromium", class = "canivt_offline")
  expect_warning(out <- ivt_offline_grace(ivt_fetch_file(url, tempfile(), quiet = TRUE)),
                 "Install Google Chrome", class = "canivt_offline_warning")
  expect_null(out)
})

test_that("a download into a named folder reuses only the requested table's file", {
  d <- withr::local_tempdir()
  other <- file.path(d, "something-else.ivt"); writeLines("x", other)
  # a caller's folder: another table's file is not this table's
  expect_identical(ivt_existing_ivt(d, own = FALSE, "98100044"), character(0))
  mine <- file.path(d, "98100044.IVT"); writeLines("x", mine)
  expect_identical(basename(ivt_existing_ivt(d, own = FALSE, "98100044.ivt")), "98100044.IVT")
  # a file the kept archive lists counts, whatever it is called
  z <- file.path(d, "t.zip")
  withr::with_dir(d, utils::zip(z, "something-else.ivt", flags = "-q"))
  expect_setequal(basename(ivt_existing_ivt(d, own = FALSE, "98100044", zip = z)),
                  c("98100044.IVT", "something-else.ivt"))
  # the package's own per-table folder: any .ivt there is the table's
  expect_length(ivt_existing_ivt(d, own = TRUE, "nomatch"), 2L)
  # end to end: the stray file is not returned, the download is attempted
  unlink(c(mine, z))
  local_mocked_bindings(ivt_download_to = function(...) stop("asked the network"))
  expect_error(ivt_download_impl("98100044", dest_dir = d, quiet = TRUE), "asked the network")
})
