# The page cell-status tail (R/status.R): which absent cells are genuine ZEROS
# and which are MISSING.
#
# The store keeps only non-zero cells, so absence covers both. The 1-bit absent
# mask separates them -- masked absent = a genuine zero, UNMASKED absent =
# missing -- and it is written as a sparse array of value-width words addressed
# by an index bitmap occupying the WHOLE pre-value region (b2 trailer + the
# 32*(b3-8) head). The length invariant `popcount(index) * width == tail length`
# is the gate, and it is what the corpus sweep below re-measures.

test_that("ivt_mask_bits reads MSB-first and does NOT pair-swap", {
  # the mask is the one bitmap in the container that is not byte-pair-swapped:
  # byte 0 bit 0 (MSB) is grid bit 0, byte 1 bit 0 is grid bit 8.
  b <- c(0x80L, 0x01L, 0x00L, 0x00L)
  expect_identical(ivt_mask_bits(b, 0:15),
                   c(TRUE, rep(FALSE, 14), TRUE))
  # ... which is exactly where it differs from the presence convention
  expect_false(identical(ivt_mask_bits(b, 0:15),
                         ivt_bits_pairswap_msb(b, 0:15)))
})

test_that("the grid's precomputed bit addressing reads what the arithmetic does", {
  # Every page of a table reads the same grid bits, so the addressing rides on
  # the grid rather than being recomputed per page. Both forms must agree, or
  # the speed-up would be a silent decode change.
  set.seed(11)
  bytes <- sample(0:255, 64, replace = TRUE)
  bit <- sample(0:511)
  grid <- c(list(bit = bit), ivt_bit_addr(bit))   # what ivt_f2_cell_grid() builds
  expect_identical(ivt_bits_pairswap_msb(bytes, grid),
                   ivt_bits_pairswap_msb(bytes, bit))
  expect_identical(ivt_mask_bits(bytes, grid), ivt_mask_bits(bytes, bit))
  # ... and the pair-swap really is an address permutation, not a copy
  sw <- bytes; ev <- seq.int(1L, 64L, 2L)
  sw[ev] <- bytes[ev + 1L]; sw[ev + 1L] <- bytes[ev]
  expect_identical(ivt_bits_pairswap_msb(bytes, bit), ivt_mask_bits(sw, bit))
})

test_that("a W-bit status code reads the same in one mask as in W bit reads", {
  set.seed(12)
  blk <- sample(0:255, 512, replace = TRUE)
  bit <- sample(0:255)
  addr <- ivt_status_code_addr(bit)
  for (w in IVT_STATUS_WIDTHS) {
    a0 <- 5L                                     # the form-01 array start
    # the bit-at-a-time reading this replaced: `w` bits, MSB-first
    want <- integer(length(bit))
    for (b in seq_len(w))
      want <- want * 2L + as.integer(ivt_mask_bits(blk, a0 * 8L + bit * w + b - 1L))
    ca <- addr[[as.character(w)]]
    expect_identical(bitwAnd(bitwShiftR(blk[a0 + ca$byte + 1L], ca$sh), ca$mask),
                     want, info = paste("width", w))
  }
})

test_that("the sparse rebuild scatters words to the positions the index names", {
  # words 0 and 3 written, of a 4-word buffer: word 1 and 2 stay zero, which is
  # the file's own statement about them
  tail <- c(11L, 12L, 33L, 34L)
  expect_identical(ivt_status_scatter(c(0L, 3L), tail, 2L, 8L),
                   c(11L, 12L, 0L, 0L, 0L, 0L, 33L, 34L))
  # a word addressed past the end is dropped, not wrapped
  expect_identical(ivt_status_scatter(c(0L, 9L), tail, 2L, 8L),
                   c(11L, 12L, 0L, 0L, 0L, 0L, 0L, 0L))
  # a buffer that is not a whole number of words still comes back its own length
  expect_identical(ivt_status_scatter(0L, c(7L, 8L), 2L, 5L),
                   c(7L, 8L, 0L, 0L, 0L))
  expect_identical(ivt_status_scatter(integer(0), integer(0), 4L, 8L),
                   integer(8))
})

test_that("the bundled table decodes its mask and reports no missing cells", {
  path <- system.file("extdata", "98100044.ivt", package = "canivt")
  x <- read_ivt(path, missing = TRUE, complete = FALSE)
  expect_s3_class(x$missing, "tbl_df")
  # same coordinate columns as `cells`, minus the value, plus the reason
  expect_identical(names(x$missing),
                   c(setdiff(names(x$cells), "value"), "symbol", "status"))
  # the file's own reason-code legend travels with the table
  leg <- attr(x$missing, "legend")
  expect_s3_class(leg, "tbl_df")
  # verbatim from the file -- the census lineage writes `X` where the published
  # legend prints `x`, and canivt reports what the bytes say
  expect_identical(leg$symbol, c("..", "X", "...", "F", "0 s"))
  expect_identical(leg$code, 1:5)
  expect_identical(nrow(x$missing), 0L)
  tally <- attr(x$missing, "pages")
  expect_gt(tally[["mask"]], 0L)
  expect_identical(tally[["unreadable"]], 0L)
  expect_identical(tally[["contradictory"]], 0L)
  # the same tally, as the table-level record a user can find: `x$cell_status`
  cs <- x$cell_status
  expect_type(cs, "list")
  expect_identical(cs$pages[["mask"]], tally[["mask"]])
  expect_identical(cs$pages[["array"]], tally[["status"]])
  expect_identical(cs$pages[["none"]], tally[["none"]])
  expect_identical(cs$n_missing, 0L)
  expect_false(cs$reasons_stated)
  expect_identical(cs$legend, leg)
  expect_identical(cs$nan_words, tally[["nan_words"]])
  # every page carries a readable tail, so 0 missing is the file's statement
  expect_match(cs$verdict, "^every absent cell is classified")
  expect_message(print(x), "cell status: every absent cell is classified")
})

test_that("cell_status is only built when the status tails were read", {
  path <- system.file("extdata", "98100044.ivt", package = "canivt")
  expect_null(read_ivt(path, complete = FALSE)$cell_status)
  # the completed grid reads them, so it carries the record without `missing`
  y <- suppressWarnings(read_ivt(path))
  expect_identical(y$cell_status$pages, read_ivt(path, missing = TRUE,
                                                 complete = FALSE)$cell_status$pages)
})

test_that("a word past the mask is stale only when it restates the mask", {
  # mask bytes 0..7; a word at index j restates bytes 2j, 2j + 1
  buf <- c(0x33L, 0x33L, 0x80L, 0xd8L, 0xffL, 0xffL, 0x00L, 0x0fL)
  m4 <- cbind(c(0x33L, 0x33L, 0x00L, 0x00L),    # j 0: equal
              c(0x80L, 0xd8L, 0xffL, 0xffL),    # j 1: equal, sign-extended
              c(0x80L, 0xd8L, 0x00L, 0x00L),    # j 1: not a sign-extended int16
              c(0x00L, 0xfcL, 0xffL, 0xffL),    # j 2: a subset (a cut-off copy)
              c(0x01L, 0x0fL, 0x00L, 0x00L),    # j 3: a bit the mask lacks
              c(0x33L, 0x33L, 0x00L, 0x00L))    # j 4: past the mask's bytes
  expect_identical(ivt_status_stale(c(0L, 1L, 1L, 2L, 3L, 4L), m4, 4L, buf),
                   c(TRUE, TRUE, FALSE, TRUE, FALSE, FALSE))
  d <- function(x) as.integer(writeBin(x, raw(), size = 8L, endian = "little"))
  m8 <- cbind(d(-1), d(0x3333), d(0.5), d(70000))
  expect_identical(ivt_status_stale(c(2L, 0L, 2L, 2L), m8, 8L, buf),
                   c(TRUE, TRUE, FALSE, FALSE))
  expect_identical(ivt_status_stale(0L, matrix(c(0x33L, 0x33L), 2L), 2L, buf), FALSE)
})

test_that("the overwritten NaN bit is reported from the file's own evidence", {
  tl <- function(forced = 0L, verified = 0L, open = 0L, moved = 0L)
    c(nan_words = 9L, nan_forced = forced, nan_verified = verified,
      nan_open = open, nan_reassigned = moved)
  # affected: valued cells contradict the bit -> warn, and name the override
  expect_warning(ivt_status_report_quieted(tl(forced = 3L, open = 5L)),
                 "quieted_bit", class = "canivt_status_nan_quieted")
  # the bit verifies and never contradicts: nothing to report
  expect_silent(ivt_status_report_quieted(tl(verified = 2L, open = 5L)))
  # no value at such a bit: the file cannot say, so it is reported
  expect_warning(ivt_status_report_quieted(tl(open = 5L)),
                 "cannot show", class = "canivt_status_nan_quieted")
  # NaN-shaped words whose bit addresses no absent real cell: nothing at stake
  expect_silent(ivt_status_report_quieted(tl(forced = 2L)))
  expect_silent(ivt_status_report_quieted(c(mask = 1L)))
  # the user's override is a message, not a warning
  expect_message(ivt_status_report_quieted(tl(forced = 3L, open = 5L, moved = 5L)),
                 class = "canivt_status_nan_reassigned")
  # source damage, so strict mode leaves it a warning
  withr::local_options(canivt.strict = TRUE)
  expect_warning(ivt_status_report_quieted(tl(forced = 3L, open = 5L)),
                 class = "canivt_source_truncation")
})

test_that("ivt_options() bundles the reader settings and read_ivt() applies them", {
  o <- ivt_options(quieted_bit = "missing", max_cells = 10, strict = TRUE)
  expect_s3_class(o, "canivt_options")
  expect_identical(o$quieted_bit, "missing")
  expect_error(ivt_options(quieted_bit = "maybe"))
  expect_error(ivt_options(max_cells = -1), class = "canivt_bad_option")
  f <- function() { ivt_local_options(o); c(ivt_quieted_bit(), getOption("canivt.max_cells")) }
  expect_identical(f(), c("missing", "10"))
  expect_identical(ivt_quieted_bit(), "zero")          # restored on exit
  path <- system.file("extdata", "98100044.ivt", package = "canivt")
  expect_error(read_ivt(path, options = list(quieted_bit = "missing")),
               class = "canivt_bad_option")
  expect_error(read_ivt(path, options = ivt_options(max_cells = 10)), "complete = FALSE")
  expect_identical(read_ivt(path, options = ivt_options(quieted_bit = "missing"))$cells,
                   read_ivt(path)$cells)
  # a session-level canivt.quieted_bit is not an interface: the argument decides
  withr::local_options(canivt.quieted_bit = "missing")
  expect_identical(ivt_options()$quieted_bit, "zero")
})

test_that("the internal quieted-bit setting accepts only its two values", {
  expect_identical(ivt_quieted_bit(), "zero")
  withr::local_options(canivt.quieted_bit = "missing")
  expect_identical(ivt_quieted_bit(), "missing")
  withr::local_options(canivt.quieted_bit = "maybe")
  expect_error(ivt_quieted_bit(), class = "canivt_bad_option")
})

test_that("ivt_cell_status reads the tally into a verdict", {
  t0 <- c(mask = 3L, none = 0L, status = 0L, unreadable = 0L, extra = 0L,
          nan_words = 2L, contradictory = 0L, beyond = 0L, status_unread = 0L,
          status_unknown = 0L)
  a <- ivt_cell_status(t0, NULL, 0L)
  expect_match(a$verdict, "every absent cell is classified by the file \\(3 pages")
  expect_match(a$verdict, "0 missing")
  expect_identical(a$nan_words, 2L)
  t1 <- t0; t1[["none"]] <- 1L; t1[["status"]] <- 2L
  b <- ivt_cell_status(t1, NULL, 7L)
  expect_true(b$reasons_stated)
  expect_match(b$verdict, "^5 of 6 pages classify their absent cells \\(7 missing\\); 1 page carry")
  expect_identical(b$pages, c(mask = 3L, array = 2L, none = 1L, unreadable = 0L,
                              contradictory = 0L))
  expect_identical(ivt_cell_status(t0 * 0L, NULL, 0L)$verdict,
                   "no page carries a cell-status tail")
  expect_null(ivt_cell_status(NULL, NULL, 0L))
})

test_that("missing = FALSE (the default) leaves cells and the object untouched", {
  path <- system.file("extdata", "98100044.ivt", package = "canivt")
  a <- read_ivt(path, complete = FALSE)
  b <- read_ivt(path, missing = TRUE, complete = FALSE)
  expect_null(a$missing)
  expect_null(attr(a$cells, "missing", exact = TRUE))
  expect_null(attr(b$cells, "missing", exact = TRUE))   # moved onto x$missing
  expect_equal(a$cells, b$cells)
})

test_that("covered_bits is the index's REACH, not the last word written", {
  # A dropped all-zero word inside the index's span is the file stating "no
  # genuine zeros here", so the cells it covers are missing and must NOT be
  # counted as beyond the mask. Only a word the index has no bit for is a gap.
  #
  # One 8-bit grid, width 2, rec_bytes 4 (2 mask words), b2 = 0x10 -> a 2-byte
  # trailer = 16 index bits, so the index reaches both mask words. The page
  # writes only word 0 (index bit 0 set, pair-swapped: byte 1 bit 7).
  lay <- list(rec_bytes = 4L, grid = list(bit = 0:7))
  raw <- as.raw(c(0x82, 0x01, 0x10, 0x08,      # marker: width 2, trailer 2
                  0x00, 0x00, 0x00, 0x00,      # presence record (4 bytes, empty)
                  0x00, 0x80,                  # index: word 0 only
                  0xff, 0x00))                 # the one written mask word
  st <- ivt_page_status(raw, 0L, lay, size = 12L)
  expect_identical(st$kind, "mask")
  expect_identical(st$covered_bits, 32L)       # both words, not just the written one
  expect_identical(st$extra_words, 0L)
  expect_true(all(ivt_mask_bits(st$mask_bytes, 0:7)))

  # Halve the index (b2 = 0x00 -> a 1-byte... trailer of 0 is rejected; use a
  # width that makes the mask span more words than the index can address).
  lay8 <- list(rec_bytes = 64L, grid = list(bit = 0:7))
  raw8 <- as.raw(c(0x82, 0x01, 0x10, 0x08, rep(0x00, 64), 0x00, 0x80, 0xff, 0x00))
  st8 <- ivt_page_status(raw8, 0L, lay8, size = 4L + 64L + 2L + 2L)
  expect_identical(st8$kind, "mask")
  # 16 index bits address 16 of the mask's 32 words -> the mask stops at bit 256
  expect_identical(st8$covered_bits, 256L)
})

test_that("the 0xa status array decodes at W = 2", {
  # Same sparse-word rebuild as the mask, then a self-describing header:
  #   [form][02][W]  (+ [u16] when form 02)  [01][W]  <W-bit codes>
  # with the code array starting at byte 5 (form 01) and addressed at the same
  # padded presence-grid bit as the presence record.
  lay <- list(rec_bytes = 4L, grid = list(bit = 0:7))
  raw <- as.raw(c(
    0xa2, 0x01, 0x10, 0x08,                        # 0xa marker, width 2, trailer 2
    0x00, 0x80, 0x00, 0x00,                        # presence: cell 0 only
    0x00, 0xf0,                                    # index: words 0-3 written
    0x01, 0x00,                                    # the one stored value
    0x01, 0x02, 0x02, 0x01, 0x02, 0x1b, 0x0b, 0x00 # the tail words
  ))
  st <- ivt_page_status(raw, 0L, lay, size = 20L)
  expect_identical(st$kind, "status")
  expect_identical(st$status_form, 1L)
  expect_identical(st$status_width, 2L)
  # 0 value/genuine zero, 1 nothing-here, 2 = `x` suppressed, 3 = `...` n/a
  expect_identical(st$codes, c(0L, 1L, 2L, 3L, 0L, 0L, 2L, 3L))
  # the one cell that carries a value is code 0, as the model requires
  expect_identical(st$codes[[1L]], 0L)
})

test_that("the same array decodes at W = 4 -- the width is storage, not dialect", {
  # A page uses the narrowest width that holds its largest code, so W carries no
  # meaning of its own (two corpus files mix W = 2 and W = 4 pages). Codes past
  # the validated vocabulary still come back as codes; refusing to TRANSLATE
  # them is the caller's job, not this reader's.
  lay <- list(rec_bytes = 4L, grid = list(bit = 0:7))
  raw <- as.raw(c(
    0xa2, 0x01, 0x10, 0x08,                        # 0xa marker, width 2, trailer 2
    0x00, 0x00, 0x00, 0x00,                        # nothing present
    0x00, 0xf8,                                    # index: words 0-4 written
    0x01, 0x02, 0x04, 0x01, 0x04,                  # form 01, W = 4, `[01][W]` intro
    0x01, 0x23, 0x45, 0x78, 0x00                   # eight 4-bit codes
  ))
  st <- ivt_page_status(raw, 0L, lay, size = 20L)
  expect_identical(st$kind, "status")
  expect_identical(st$status_width, 4L)
  expect_identical(st$codes, c(0L, 1L, 2L, 3L, 4L, 5L, 7L, 8L))
})

test_that("a 0xa page whose header is not the known form decodes nothing", {
  lay <- list(rec_bytes = 4L, grid = list(bit = 0:7))
  raw <- as.raw(c(
    0xa2, 0x01, 0x10, 0x08,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0xf0,
    0x01, 0x02, 0x02, 0x01, 0x03, 0x1b, 0x0b, 0x00 # intro says W = 3, header W = 2
  ))
  st <- ivt_page_status(raw, 0L, lay, size = 18L)
  expect_identical(st$kind, "status")
  expect_null(st$codes)

  # a width the array cannot be written at is refused outright
  raw3 <- raw; raw3[13L] <- as.raw(0x03); raw3[15L] <- as.raw(0x03)
  st3 <- ivt_page_status(raw3, 0L, lay, size = 18L)
  expect_identical(st3$kind, "status")
  expect_null(st3$codes)
})

test_that("a page with no readable tail contributes nothing, loudly", {
  # A no-tail page must NOT read as "every absent cell is missing": the
  # lineages that write no tail at all (Business Patterns, the type-00 sub-A
  # cluster) would otherwise report their whole grid missing.
  lay <- list(rec_bytes = 4L, grid = list(bit = 0:7))
  # a 4-byte page header + presence record and nothing beyond it
  raw <- as.raw(c(0x84, 0x01, 0x00, 0x08, 0xff, 0x00, 0x00, 0x00))
  st <- ivt_page_status(raw, 0L, lay, size = 8L)
  expect_identical(st$kind, "none")
  # and with no size at all there is nothing to measure the tail against
  expect_identical(ivt_page_status(raw, 0L, lay)$kind, "none")
})

# --- the export path -----------------------------------------------------------
#
# The data table carries only the cells that HAVE a value, so on its own it
# cannot say which of the rest are zeros; the cell-status sidecar is what makes
# an exported table complete. These check that it travels -- labelled exactly
# like the data, so the two join -- and that a table decoded without it exports
# no sidecar rather than an empty one.

test_that("ivt_tidy_missing labels the coordinates exactly like ivt_tidy", {
  path <- system.file("extdata", "98100044.ivt", package = "canivt")
  x <- read_ivt(path, missing = TRUE, complete = FALSE)
  m <- ivt_tidy_missing(x)
  # the value column is replaced by the reason; everything else lines up
  expect_identical(names(m), c(setdiff(names(ivt_tidy(x)), "value"),
                               "symbol", "status"))
  expect_identical(names(ivt_tidy_missing(x, dim_names = "label")),
                   c(setdiff(names(ivt_tidy(x, dim_names = "label")), "value"),
                     "symbol", "status"))
  # the compact id form keeps the member-id coordinates, not labels
  expect_identical(names(ivt_tidy_missing(x, labels = FALSE)),
                   c(setdiff(names(x$cells), "value"), "symbol", "status"))
  # the file's legend rides along
  expect_identical(attr(m, "legend"), attr(x$missing, "legend"))
  # and a table read without `missing` says so rather than returning nothing
  expect_error(ivt_tidy_missing(read_ivt(path)), "no cell-status table")
})

test_that("the cell-status sidecar is written, found and read back", {
  skip_if_not_installed("arrow")
  path <- system.file("extdata", "98100044.ivt", package = "canivt")
  dir <- withr::local_tempdir()
  x <- read_ivt(path, missing = TRUE, complete = FALSE)
  pq <- ivt_write_parquet(x, file.path(dir, "t_en.parquet"))
  side <- ivt_missing_path(pq)
  # unlike the member sidecar this keeps the language marker: it is labelled
  # like the data it accompanies, so there is one per language
  expect_identical(basename(side), "t_en_missing.parquet")
  expect_true(file.exists(side))
  expect_identical(names(tibble::as_tibble(arrow::read_parquet(side))),
                   names(ivt_tidy_missing(x)))
  # ivt_missing() resolves the sidecar from the data path alone
  expect_s3_class(ivt_missing(pq), "Dataset")
  # the published table writes no sidecar: its flagged cells are rows of the
  # data, and ivt_missing() reads them from there
  y <- read_ivt(path)
  pq2 <- ivt_write_parquet(y, file.path(dir, "u_en.parquet"))
  expect_false(file.exists(ivt_missing_path(pq2)))
  expect_null(ivt_missing(y))
  skip_if_not_installed("dplyr")
  skip_if_not_installed("jsonlite")
  fl <- dplyr::collect(ivt_missing(pq2))
  expect_identical(nrow(fl), sum(is.na(y$cells$value)))
  expect_false("value" %in% names(fl))
  expect_true(all(c("symbol", "status") %in% names(fl)))
})

# --- corpus sweep (opt-in) -----------------------------------------------------
#
# Same opt-in contract as test-corpus.R. fixtures/status-ledger.csv records, per
# table with any page tail, the measured page tally and missing-cell counts. The
# two structural columns are the ones that must never move:
#
#   * `unreadable` == 0 everywhere -- the index accounts for the tail byte-exactly
#     on all 1,810,626 mask and 1,273,173 status-array pages of the corpus;
#   * `contradictory` == 0 everywhere -- outside the NaN-shaped words no mask bit
#     ever lands on a cell that carries a value, and no present cell ever carries
#     a non-zero reason code.
#
# `status_unread_pages` counts `0xa` arrays whose header this reader does not
# recognise; `n_unknown` counts absent cells carrying a reason code the file's
# OWN legend does not name. Both are reported and contribute no missing cell,
# and both are 0 for every corpus table.
#
# `legend_codes` is how many reason codes the file declares at header slot 698
# (0 = none). It is the third structural column: a table with `0xa` pages and no
# legend would fall back to a guessed vocabulary, so `status_pages > 0` must
# always come with `legend_codes > 0`.
#
# `n_beyond` counts missing cells past the reach of their page's word INDEX --
# cells the file has no bit with which to classify. It is 0 for every corpus
# table: the index always spans the whole grid, so an unwritten mask word is the
# file declaring that word all-zero, not a mask that stopped short.

corpus_dir <- Sys.getenv("CANIVT_IVT_CACHE")
corpus_on <- nzchar(Sys.getenv("CANIVT_CORPUS_TESTS")) &&
  nzchar(corpus_dir) && dir.exists(corpus_dir)

status_ledger <- utils::read.csv(
  testthat::test_path("fixtures", "status-ledger.csv"), stringsAsFactors = FALSE)

status_probe <- function(row) {
  hit <- list.files(file.path(corpus_dir, row$key), pattern = "\\.ivt$",
                    ignore.case = TRUE, full.names = TRUE)
  if (!length(hit)) return(list(key = row$key, absent = TRUE))
  cap <- ivt_test_capture(read_ivt(hit[[1L]], missing = TRUE, complete = FALSE))
  out <- list(key = row$key, absent = FALSE, error = cap$error)
  if (!is.null(cap$value)) {
    out$n_missing <- nrow(cap$value$missing)
    out$tally <- attr(cap$value$missing, "pages")
    leg <- attr(cap$value$missing, "legend", exact = TRUE)
    out$legend <- if (is.null(leg)) 0L else nrow(leg)
  }
  gc(verbose = FALSE)
  out
}

test_that("the corpus cell-status tallies match the ledger", {
  skip_if(!corpus_on, "corpus tests are opt-in: set CANIVT_CORPUS_TESTS=1 (and CANIVT_IVT_CACHE)")
  got <- ivt_test_pmap(split(status_ledger, seq_len(nrow(status_ledger))),
                       status_probe)
  for (r in got) {
    row <- status_ledger[status_ledger$key == r$key, ]
    if (isTRUE(r$absent)) { skip(paste("not in cache:", r$key)); next }
    expect_null(r$error, info = r$key)
    t <- r$tally
    expect_identical(t[["unreadable"]], 0L, info = r$key)
    expect_identical(t[["contradictory"]], 0L, info = r$key)
    expect_identical(t[["mask"]], as.integer(row$mask_pages), info = r$key)
    expect_identical(t[["none"]], as.integer(row$no_tail_pages), info = r$key)
    expect_identical(t[["status"]], as.integer(row$status_pages), info = r$key)
    expect_identical(t[["status_unread"]], as.integer(row$status_unread_pages),
                     info = r$key)
    expect_identical(t[["status_unknown"]], as.integer(row$n_unknown),
                     info = r$key)
    expect_identical(t[["extra"]], as.integer(row$extra_words), info = r$key)
    expect_identical(t[["stale"]], as.integer(row$stale_words), info = r$key)
    expect_identical(t[["nan_words"]], as.integer(row$nan_words), info = r$key)
    # the overwritten-bit test: a file is affected or it is not, never both
    expect_identical(t[["nan_forced"]], as.integer(row$nan_forced), info = r$key)
    expect_identical(t[["nan_verified"]], as.integer(row$nan_verified),
                     info = r$key)
    expect_identical(t[["nan_open"]], as.integer(row$nan_open), info = r$key)
    expect_false(t[["nan_forced"]] > 0L && t[["nan_verified"]] > 0L, info = r$key)
    expect_identical(t[["beyond"]], as.integer(row$n_beyond), info = r$key)
    expect_identical(r$n_missing, as.integer(row$n_missing), info = r$key)
    expect_identical(r$legend, as.integer(row$legend_codes), info = r$key)
    # a `0xa` array is only ever named from the file's own declaration
    if (t[["status"]] > 0L) expect_gt(r$legend, 0L)
  }
})
