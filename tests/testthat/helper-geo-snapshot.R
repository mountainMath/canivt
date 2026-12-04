# Geo snapshot harness -- shared capture logic.
#
# Captures a stable digest of the geography read (`ivt_f2_geo_light()`, the
# default `metadata$geographies` path) plus the exact set + order of canivt_*
# warnings it emits, so `test-geo-snapshot.R` (opt-in, like the corpus ledger)
# can assert the read never drifts. It is also the source of truth for
# regenerating the fixture (the regen block at the foot of the test file).

# Normalize a warning-set string for comparison: NA (path not captured, or an
# empty warning set stored as "") both read as "".
geo_snap_nastr <- function(x) if (length(x) != 1L || is.na(x)) "" else x

# canivt_* subclasses of a condition, most-specific first (drops the plain
# "warning"/"condition" tail and any non-canivt classes).
geo_snap_warn_classes <- function(w) {
  cl <- class(w)
  cl[grepl("^canivt", cl)]
}

# Run one geo read, muffling + recording its canivt_* warnings in emission order
# (the most-specific subclass of each). An error is recorded verbatim so a read
# that starts erroring is caught as a change rather than aborting the sweep.
geo_snap_capture <- function(expr) {
  warns <- character(0)
  val <- withCallingHandlers(
    tryCatch(expr,
             error = function(e) structure(list(message = conditionMessage(e)),
                                           class = "geo_snap_error")),
    warning = function(w) {
      cw <- geo_snap_warn_classes(w)
      if (length(cw)) warns[[length(warns) + 1L]] <<- cw[[1L]]
      invokeRestart("muffleWarning")
    }
  )
  list(value = val, warnings = warns)
}

# Capture the geography read for one table's raw bytes.
geo_snap_one <- function(raw) {
  # n_geo is a precondition of the read, not part of the snapshot; suppress its
  # (descriptor-parse) warnings here -- they are captured where they matter, when
  # the memoized descriptor compute REPLAYS them inside the read below.
  n_geo <- suppressWarnings(
    tryCatch(ivt_f2_geo_count(raw), error = function(e) NA_integer_))
  list(n_geo = n_geo, light = geo_snap_capture(ivt_f2_geo_light(raw, n_geo)))
}

# A canonical TEXT form of a read's returned value, hashed with md5. Not
# `rlang::hash()`: that hashes R's serialization, which is only promised
# reproducible within one R version -- the R 4.6.1 -> 4.6.2 upgrade moved every
# hash in the fixture with no change to the read (#8). The dump spells out each
# node's type, class, length, names and other attributes, and every value
# (doubles at 17 significant digits), so it moves only when the content does.
geo_snap_canon <- function(x, path = "$") {
  at <- attributes(x)
  at <- at[setdiff(names(at), c("names", "class", "row.names", "levels"))]
  head <- paste(path, typeof(x), paste(class(x), collapse = "/"), length(x),
                if (!is.null(names(x))) paste(encodeString(names(x), quote = '"'), collapse = ","),
                if (is.factor(x)) paste(encodeString(levels(x), quote = '"'), collapse = ","))
  extra <- unlist(lapply(names(at), function(a) geo_snap_canon(at[[a]], paste0(path, "@", a))))
  body <- if (is.null(x)) character() else if (is.list(x)) {
    unlist(lapply(seq_along(x), function(i) geo_snap_canon(x[[i]], paste0(path, "[[", i, "]]"))))
  } else {
    v <- if (is.double(x)) {
      ifelse(is.na(x) & !is.nan(x), "NA", sprintf("%.17g", unclass(x)))
    } else if (is.character(x)) {
      ifelse(is.na(x), "NA", encodeString(x, quote = '"'))
    } else {
      ifelse(is.na(x), "NA", as.character(unclass(x)))
    }
    paste(v, collapse = "\t")
  }
  c(head, extra, body)
}

geo_snap_hash <- function(x) {
  f <- tempfile(fileext = ".txt")
  on.exit(unlink(f))
  con <- file(f, "wb")
  writeLines(enc2utf8(geo_snap_canon(x)), con, useBytes = TRUE)
  close(con)
  unname(tools::md5sum(f))
}

# Collapse one table's capture to the committed-fixture row: a deterministic hash
# of the read's returned value + the DISTINCT warning classes (first-appearance
# order).
#
# Warnings are deduplicated deliberately: a memoized compute (§3) REPLAYS its
# recorded warnings on every cache hit, so the raw multiset counts how many times
# a path touched the memo -- an implementation artifact that shifts with benign
# structural refactors. The invariant the harness pins is WHICH fallback classes
# fired (a new one appearing / an old one vanishing), not the replay count, so it
# stores the distinct classes only.
geo_snap_digest <- function(one) {
  list(
    n_geo          = one$n_geo,
    light_hash     = geo_snap_hash(one$light$value),
    light_warnings = paste(unique(one$light$warnings), collapse = "|")
  )
}
