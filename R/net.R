# Network transport. StatCan's `www12.statcan.gc.ca` host (the census datasets
# index, `Download.cfm`, the B20/20 viewer) answers every plain request with a
# Cloudflare browser check, so a bare `download.file()` / `xml2::read_html()`
# gets a 403 page instead of the resource. The `safeconduct` package gets past
# that by opening a real browser when, and only when, a plain request is
# refused; it is a soft dependency (Suggests). Every network access in the
# package goes through these two helpers so the choice is made in ONE place:
#
#   ivt_fetch_file(url, destfile)  -- a file to disk
#   ivt_fetch_html(url)            -- a page as an `xml_document`
#
# With safeconduct installed they fetch through it (a plain request first, a
# browser only on a refusal); without it they fall back to base R and, when the
# refusal is a browser check, say how to install safeconduct. Either way a
# failure is raised as a classed `canivt_offline` error (see fallback.R), so the
# exported entry points' `ivt_offline_grace()` boundary is unchanged.
#
# A request carrying custom headers (the Borealis API key) never goes through
# safeconduct, whose transport has no header argument; Borealis does not
# challenge plain requests.
#
# On a host known to challenge (`IVT_BROWSER_HOSTS`) every request -- a page
# AND a file -- is an in-page read from a FRESH browser, retried on a challenge
# (`ivt_read_page()`); safeconduct's own download route (a document navigation
# to the file) is challenged every time there, its read route gets through
# once per browser (a `Download.cfm` answer is the bare .ivt, 2026-11-02). The
# read carries a body up to 16 MB as base64 inside one DevTools message and
# spills a larger one to a browser download (safeconduct >= 0.1.1, the
# Suggests floor and the first CRAN release that does): tables of 49 KB to
# 27.8 MB arrive in 5-40 s, a 134 MB boundary zip in ~7 s (2026-12-02). With an
# older safeconduct a read above ~24 MB hangs past its timeout (2026-11-02).
# On 2026-12-02 `safeconduct::fetch()` got a www12 zip through its navigation
# route, but in 132 s against the read's 7 s, and it still cannot fetch a www12
# PAGE (a navigation to an index page never finishes), so the file branch in
# `ivt_fetch_file()` stays, with `fetch()` as its last resort once every fresh
# browser has been refused (`ivt_fetch_file_escorted()`, #4). Measured
# on `www12` (2026-11-01/02): a headless pass at the host root takes ~1.6 s, the
# browser's first in-page read of a `/datasets/` page then gets through about
# half the time, and every further read from that same browser is challenged
# again, headed or not -- the path runs its own per-navigation check that a
# root pass does not clear. So a browser kept across reads is challenged on
# every read after its first, while a fresh browser per read with a retry
# scrapes the eleven index pages in ~3 minutes. Revisit when safeconduct
# passes the check at the URL itself.

# An error out of safeconduct, as `canivt_offline`. One of them is not a
# transport failure at all: `safeconduct_unavailable` -- the host needs a
# browser and none can be opened (no Chrome or Chromium installed, or opening
# one switched off). safeconduct's message says what to install; it becomes
# the headline reason, without the "check your internet connection" line.
ivt_transport_abort <- function(url, e) {
  if (!inherits(e, "safeconduct_unavailable"))
    return(ivt_offline_abort(url, parent = e))
  msg <- trimws(gsub("[[:space:]]+", " ", conditionMessage(e)))
  msg <- gsub("}", "}}", gsub("{", "{{", msg, fixed = TRUE), fixed = TRUE)
  ivt_offline_abort(url, connection = FALSE, hint = c(x = msg))
}

# Is safeconduct installed? Isolated so tests can mock either branch.
ivt_has_safeconduct <- function() {
  requireNamespace("safeconduct", quietly = TRUE)
}

# Download `url` to `destfile`. Through safeconduct when installed and no
# custom `headers` are needed; otherwise `utils::download.file()`. Any failure
# (an error, a non-zero status, a missing file) is a `canivt_offline` error.
#
# Note on `Download.cfm?PID=` (the pre-2021 census tables): on 2026-11-01 the
# server answered it with a 301 to the datasets index for every client, a
# cleared real browser included; on 2026-11-02 it served the file again (to a
# real browser and to the in-page read below); on 2026-12-02 it redirected to
# the index again, for a real cleared browser too, while the index and the
# `Alternative.cfm` landing pages still link to it. A "page, not the file"
# failure that lands on the index is that server-side state, not a transport
# problem, and the error says so (`ivt_download_redirect_hint()`).
ivt_fetch_file <- function(url, destfile, quiet = FALSE, headers = NULL,
                           manual = NULL) {
  if (is.null(headers) && ivt_has_safeconduct()) {
    if (ivt_host_needs_browser(url)) {
      # the host lets a fresh browser's first in-page read through and
      # challenges a document navigation (safeconduct's download route) every
      # time, so the file comes back as a page read -- the bytes of the
      # response, which for `Download.cfm` is the bare .ivt
      resp <- tryCatch(ivt_read_page(url),
                       error = function(e) ivt_transport_abort(url, e))
      if (isTRUE(resp$status_code %in% c(403L, 429L))) {
        # every fresh browser was refused: last, the escorted download
        return(ivt_fetch_file_escorted(url, destfile, resp$status_code,
                                       quiet = quiet, manual = manual))
      }
      if (!identical(resp$status_code, 200L))
        ivt_offline_abort(url, hint = c(x = paste0("'", ivt_url_host(url),
          "' answered HTTP status ", resp$status_code, ".")))
      if (grepl("html", resp$type %||% "", fixed = TRUE)) {
        redirect <- ivt_download_redirect_hint(url, resp$url)
        ivt_offline_abort(url, connection = is.null(redirect),
          hint = c(x = paste0("'", ivt_url_host(url),
                              "' answered with a page, not the file."),
                   redirect))
      }
      writeBin(resp$content, destfile)
      return(invisible(destfile))
    }
    tryCatch(safeconduct::fetch(url, destfile, quiet = quiet),
             error = function(e) ivt_transport_abort(url, e))
    if (!file.exists(destfile)) ivt_offline_abort(url)
    return(invisible(destfile))
  }
  args <- list(url = url, destfile = destfile, mode = "wb", quiet = quiet)
  if (!is.null(headers)) args$headers <- headers
  # a refusal the server explains (Borealis: a guestbook, a restricted file, a
  # bad key) is the server's answer, not a lost connection: say what it said
  refused <- function(parent = NULL) {
    said <- ivt_server_answer_hint(url, ivt_server_answer(url, headers))
    ivt_offline_abort(url, parent = parent, connection = is.null(said),
                      hint = c(said, ivt_net_hint(url)))
  }
  status <- tryCatch(
    suppressWarnings(do.call(utils::download.file, args)),
    error = function(e) refused(e))
  if (!identical(as.integer(status), 0L) || !file.exists(destfile)) refused()
  invisible(destfile)
}

# What the server answered to a request `download.file()` could not complete:
# `list(status_code, type, content)` or NULL (no answer at all). Through
# `curl` (Imports): base R discards the body of an error answer.
# Asked for the first 2 KB only, so a request that succeeds this time does not
# pull the file into memory. Isolated so tests can mock it.
ivt_server_answer <- function(url, headers = NULL) {
  h <- curl::new_handle(range = "0-2047", timeout = 30L)
  if (length(headers)) do.call(curl::handle_setheaders, c(list(h), as.list(headers)))
  r <- tryCatch(curl::curl_fetch_memory(url, handle = h), error = function(e) NULL)
  if (is.null(r)) return(NULL)
  list(status_code = as.integer(r$status_code), type = r$type %||% "",
       content = r$content)
}

# The error bullets for a server's own answer: its HTTP status and, where the
# body is short text or the JSON error envelope of a Dataverse API
# (`{"status":"ERROR","message":...}`), the message verbatim. NULL when the
# server did not answer with an error status. The text is the server's, so it
# is cut to one line of 300 characters and its braces are escaped for cli.
ivt_server_answer_hint <- function(url, answer) {
  code <- answer$status_code
  if (is.null(answer) || !isTRUE(code >= 400L)) return(NULL)
  txt <- tryCatch(rawToChar(answer$content[answer$content != as.raw(0)]),
                  error = function(e) "")
  txt <- iconv(txt, "UTF-8", "UTF-8", sub = "?")
  if (is.na(txt)) txt <- ""
  type <- tolower(answer$type %||% "")
  msg <- ""
  if (grepl("json", type, fixed = TRUE)) {
    m <- regmatches(txt, regexec('"message"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"', txt, perl = TRUE))[[1]]
    if (length(m) == 2L) msg <- gsub('\\\\(.)', "\\1", m[2])
  } else if (grepl("text/plain", type, fixed = TRUE)) {
    msg <- txt
  }
  msg <- trimws(gsub("[[:cntrl:][:space:]]+", " ", msg))
  if (nchar(msg) > 300L) msg <- paste0(substr(msg, 1L, 300L), "...")
  msg <- gsub("}", "}}", gsub("{", "{{", msg, fixed = TRUE), fixed = TRUE)
  c(x = paste0("'", ivt_url_host(url), "' answered HTTP status ", code,
               if (nzchar(msg)) paste0(": ", msg) else "."))
}

# Fetch + parse an HTML page. Through safeconduct when installed (a fresh
# browser per read on a challenging host, retried on a challenge; its
# `page_html()` raises on any HTTP error status left), otherwise
# `xml2::read_html()`. A failure is a `canivt_offline` error.
ivt_fetch_html <- function(url) {
  ivt_require_scrape_pkgs()
  if (ivt_has_safeconduct()) {
    return(tryCatch(safeconduct::page_html(ivt_read_page(url)),
                    error = function(e) ivt_transport_abort(url, e)))
  }
  tryCatch(xml2::read_html(url),
           error = function(e) ivt_offline_abort(url, parent = e,
                                                 hint = ivt_net_hint(url)))
}

# Resolve the URL a page lands on after redirects (the B20/20 viewer behind a
# `URLRedirect.cfm` link). Through safeconduct's `read_page()`, whose `url` is
# the address after redirects; otherwise follow with base R. `NA` when the
# address did not change.
ivt_fetch_final_url <- function(url) {
  if (ivt_has_safeconduct()) {
    resp <- tryCatch(ivt_read_page(url),
                     error = function(e) ivt_transport_abort(url, e))
    final <- resp$url
    if (is.null(final) || identical(final, url)) {
      # a redirect the transport did not follow (the browser route may hand
      # back the first answer): fall back to the Location header
      loc <- resp$headers[["location"]]
      final <- if (is.null(loc)) NA_character_ else loc
    }
    return(final)
  }
  h <- tryCatch(curlGetHeaders(url, verify = TRUE),
                error = function(e) ivt_offline_abort(url, parent = e,
                                                      hint = ivt_net_hint(url)))
  loc <- grep("^[Ll]ocation:", h, value = TRUE)
  if (!length(loc)) return(NA_character_)
  trimws(sub("^[Ll]ocation:", "", loc[length(loc)]))
}

# The last resort on a challenging host, when every fresh browser's in-page read
# was refused (#4): `safeconduct::fetch()`, which -- in its default `headed =
# "auto"` -- passes the check AT THE FILE'S URL, escalating to a browser window
# where a "Verify you are human" box may want a click, and downloads under
# escort. It got 97-570-X1981005 and 006 on 2026-11-10 when the reads never
# did, and a 134 MB www12 zip in 132 s on 2026-12-02. It cannot fetch a PAGE
# there (a navigation to an HTML answer runs until its timeout), hence the
# bounded `IVT_ESCORT_TIMEOUT` and the refusal of an HTML payload. A failure
# says the browser check refused the file, where to get it by hand, and --
# `manual`, from the caller that knows the cache key -- where to put it.
IVT_ESCORT_TIMEOUT <- 600

ivt_fetch_file_escorted <- function(url, destfile, status, quiet = FALSE,
                                    manual = NULL) {
  host <- ivt_url_host(url)
  if (!quiet)
    cli::cli_inform(c(
      "{.val {host}} refused {IVT_READ_TRIES} fresh browsers (HTTP {status}); trying an escorted download.",
      i = "If a browser window opens with a {.emph Verify you are human} box, click it."))
  got <- tryCatch({
    safeconduct::fetch(url, destfile, quiet = quiet, timeout = IVT_ESCORT_TIMEOUT)
    TRUE
  }, error = function(e) e)
  if (isTRUE(got) && file.exists(destfile) && !ivt_file_is_html(destfile))
    return(invisible(destfile))
  if (inherits(got, "safeconduct_unavailable")) ivt_transport_abort(url, got)
  page <- isTRUE(got) && file.exists(destfile)
  if (file.exists(destfile)) unlink(destfile)
  ivt_offline_abort(url, parent = if (!isTRUE(got)) got, connection = FALSE,
    hint = c(
      x = if (page)
        paste0("'", host, "' answered the escorted download with a page, not the file.")
      else
        paste0("'", host, "' refused the file with its browser check (HTTP ",
               status, "), in ", IVT_READ_TRIES,
               " fresh browsers and in an escorted download."),
      i = paste0("Open {.url ", url, "} in your own browser to download it by hand."),
      manual))
}

# Does a downloaded file hold an HTML page rather than the payload? Sniffs the
# first bytes, skipping a BOM and leading whitespace.
ivt_file_is_html <- function(path) {
  head <- readBin(path, "raw", n = 512L)
  bom <- as.raw(c(0xef, 0xbb, 0xbf))
  if (length(head) >= 3L && identical(head[1:3], bom)) head <- head[-(1:3)]
  # bytes, not text: a binary payload is not valid in any encoding
  head <- head[head != as.raw(0)]
  if (!length(head)) return(FALSE)
  grepl("^[[:space:]]*<(!doctype html|html|head|body|!--)",
        rawToChar(head), ignore.case = TRUE, useBytes = TRUE)
}

# One page read through safeconduct, as `safeconduct::read_page()` returns it
# (`url`, `status_code`, `headers`, raw `content`). On a challenging host the
# read is retried, each time in a fresh browser, while the host answers with a
# browser check (403) or a rate limit (429), up to `IVT_READ_TRIES` times; the
# last answer is returned whatever it is, so the caller's status handling is
# unchanged. Elsewhere it is a single plain-first read.
#
# safeconduct 0.1.1 returned a read the host refused with its check as an
# ordinary 403 response; from 0.1.2 it raises `safeconduct_not_passed` with
# `reason` "challenged" (or "blocked" for a block page) and the status in
# `status` (safeconduct #6). Both are a refusal to retry here, so the raised
# one is turned into the 403 response it used to be (`ivt_refusal_response()`).
# A check not passed at the host's root (`reason` "timeout") is not a refusal
# of the read and is still raised.
IVT_READ_TRIES <- 6L

ivt_read_page <- function(url) {
  tries <- if (ivt_host_needs_browser(url)) IVT_READ_TRIES else 1L
  resp <- NULL
  for (i in seq_len(tries)) {
    resp <- tryCatch(safeconduct::read_page(url, quiet = TRUE),
                     safeconduct_not_passed = function(e) {
                       if (!isTRUE(e$reason %in% c("challenged", "blocked"))) stop(e)
                       ivt_refusal_response(url, e)
                     })
    if (!isTRUE(resp$status_code %in% c(403L, 429L))) break
    if (i < tries)
      cli::cli_inform("{.val {ivt_url_host(url)}} answered {resp$status_code}; retrying with a fresh browser ({i + 1}/{tries}).")
  }
  resp
}

# A read safeconduct raised as refused, as the response safeconduct 0.1.1
# returned for it: the refusal's status (403 when it carries none), and no
# body, which callers never used. `type` is text/html, as a check page is.
ivt_refusal_response <- function(url, e) {
  status <- suppressWarnings(as.integer(e$status %||% 403L))
  if (length(status) != 1L || is.na(status)) status <- 403L
  list(url = url, status_code = status, type = "text/html", headers = list(),
       content = raw())
}

# `Download.cfm?PID=` answering with the datasets index is a server state that
# StatCan has switched on and off (2026-11-01 on, 11-02 off, 12-02 on): every
# client, a real cleared browser included, lands on the index. Nothing on this
# side gets past it, so say that instead of suggesting the connection.
ivt_download_redirect_hint <- function(url, final) {
  if (!grepl("/datasets/Download\\.cfm", url, ignore.case = TRUE) ||
      !isTRUE(grepl("/datasets/Index-eng\\.cfm", final %||% "", ignore.case = TRUE)))
    return(NULL)
  c(i = paste0("StatCan is redirecting {.code Download.cfm} to the datasets ",
               "index, for a real browser as well: the file is not being ",
               "served at the moment. This has come and gone before; try ",
               "again later."))
}

# The hint attached to a failure on a host known to refuse plain requests, when
# safeconduct is not there to get past the refusal.
ivt_net_hint <- function(url) {
  if (ivt_has_safeconduct() || !ivt_host_needs_browser(url)) return(NULL)
  c(i = paste0("'", ivt_url_host(url), "' refuses requests that do not come ",
               "from a browser. Install the {.pkg safeconduct} package ",
               "({.code install.packages(\"safeconduct\")}) and canivt ",
               "will fetch through one."))
}

# Hosts observed to answer plain requests with a browser check (2026-11).
IVT_BROWSER_HOSTS <- c("www12.statcan.gc.ca")

ivt_host_needs_browser <- function(url) {
  ivt_url_host(url) %in% IVT_BROWSER_HOSTS
}

ivt_url_host <- function(url) {
  tolower(sub("^[a-z]+://([^/:?#]+).*$", "\\1", url))
}
