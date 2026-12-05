# Zero-suppressed fixed-width records (R/records.R): the storage of the
# `81 01` / `81 02` master-directory blocks. Synthetic blocks are packed here by
# the inverse of the reader, so the tests state the storage rule independently
# of any corpus file; the bundled sample table checks the rule against real
# bytes.

# Pack integer bytes `b` the way the writer does: a mask (one bit per byte,
# MSB-first, padded to 16-bit words, bytes pair-swapped) then the non-zero bytes.
zs_pack <- function(b) {
  nb <- length(b)
  mlen <- 2L * as.integer(ceiling(nb / 16))
  bits <- c(as.integer(b != 0L), integer(mlen * 8L - nb))
  m <- colSums(matrix(bits, nrow = 8L) * 2L^(7:0))
  m <- m[bitwXor(seq_along(m) - 1L, 1L) + 1L]
  as.raw(c(m, b[b != 0L]))
}
u32 <- function(x) as.integer(c(x %% 256, (x %/% 256) %% 256,
                                 (x %/% 65536) %% 256, (x %/% 16777216) %% 256))
field <- function(s, w) c(as.integer(charToRaw(s)), integer(w - nchar(s)))
dimrec <- function(count, type, flag, short, desc, tail = 0L)
  c(u32(count), u32(type), u32(flag), field(short, 16L), field(desc, 50L), u32(tail))

test_that("a zero-suppressed record round-trips and is gated exactly", {
  set.seed(1)
  b <- sample(c(0L, 0L, 1:255), 77L, replace = TRUE)
  raw <- c(as.raw(c(9, 9, 9)), zs_pack(b), as.raw(c(7, 7)))
  u <- ivt_zs_unpack(raw, 3L, 77L)
  expect_identical(u$bytes, b)
  expect_identical(u$end, length(raw) - 2L)

  # a truncated block does not fit
  expect_null(ivt_zs_unpack(raw[seq_len(length(raw) - 10L)], 3L, 77L))
  # a set padding bit (bit 78 of an 80-bit mask) is not this storage
  bad <- raw; bad[3L + 9L] <- as.raw(bitwOr(as.integer(bad[3L + 9L]), 1L))
  expect_null(ivt_zs_unpack(bad, 3L, 77L))
  # a stored zero would have been suppressed
  bad <- raw; bad[3L + 10L + 1L] <- as.raw(0)
  expect_null(ivt_zs_unpack(bad, 3L, 77L))
})

test_that("the 81 01 / 81 02 framings give a record matrix and an exact end", {
  b <- c(5L, 0L, 0L, 200L, 0L, 1L)
  one <- c(as.raw(c(0x81, 0x01, 6, 0)), zs_pack(b))
  x <- ivt_zs_block(one, 0L)
  expect_identical(c(x$kind, x$nrec, x$recbytes), c(1L, 1L, 6L))
  expect_identical(x$m[, 1L], b)
  expect_identical(x$end, length(one))

  two <- c(as.raw(c(0x81, 0x02, 2, 0, 6, 0)), zs_pack(c(b, rev(b))))
  y <- ivt_zs_block(two, 0L)
  expect_identical(dim(y$m), c(6L, 2L))
  expect_identical(y$m[, 2L], rev(b))
  expect_null(ivt_zs_block(as.raw(c(0x82, 0x02, 2, 0, 6, 0, 0, 0)), 0L))
})

test_that("a dimension's name is chosen from the record's own two text fields", {
  recs <- c(
    dimrec(53488L, 16L, 0L, "Geography", "Geography"),
    # the census record: the short name is the first 15 characters of the name
    dimrec(3L, 2L, 1L, "Household Size ", "Household Size (3)"),
    # a custom extract: a display name beside an unrelated description
    dimrec(5L, 3L, 1L, "Housing Tenure", "Housing tenure (5)"),
    # a survey variable beside its label
    dimrec(13L, 4L, 1L, "REGION", "Canada, Provinces and Territories"),
    # stale bytes after the terminator are not part of the name
    c(u32(1041L), u32(13L), u32(1L),
      c(as.integer(charToRaw("Geography")), 0L, as.integer(charToRaw("ens (p"))),
      field("Geography", 50L), u32(0L)))
  blk <- c(as.raw(c(0x81, 0x02, 5, 0, 82, 0)), zs_pack(recs))
  b <- ivt_zs_block(blk, 0L)
  expect_identical(b$end, length(blk))
  d <- ivt_f2_dimrec_dims(blk, b)
  expect_identical(vapply(d, `[[`, "", "name"),
                   c("Geography", "Household Size (3)", "Housing Tenure",
                     "REGION", "Geography"))
  expect_identical(vapply(d, `[[`, 1L, "count"), c(53488L, 3L, 5L, 13L, 1041L))
  expect_identical(vapply(d, `[[`, 1L, "type"), c(16L, 2L, 3L, 4L, 13L))
  expect_identical(d[[4L]]$description, "Canada, Provinces and Territories")
})

test_that("the bundled table's descriptor and title come from its record blocks", {
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(!nzchar(f))
  raw <- readBin(f, "raw", file.size(f))
  b <- ivt_f2_dimrec_block(raw)
  expect_false(is.null(b))
  expect_identical(b$recbytes, 82L)
  d <- ivt_f2_descriptor(raw)
  expect_true(isTRUE(d$declared))
  expect_identical(length(d$dims), b$nrec)
  expect_identical(vapply(d$dims, `[[`, 1L, "count"),
                   as.integer(vapply(seq_len(b$nrec), function(k)
                     ivt_zs_u32(b$m[1:4, k]), 0)))
  # the table record is the master-directory entry after it, and nothing the
  # free list names is a live block
  tr <- ivt_f2_table_record(raw)
  expect_length(tr$m, 32L)
  expect_identical(tr$m[17:20], c(20L, 0L, 0L, 0L))
  # ... and metadata carries it word by word, under byte offsets, unconverted
  trf <- ivt_f2_table_record_fields(raw)
  expect_identical(names(trf), c("offset", "width", "value"))
  expect_identical(sum(trf$width), 32L)
  expect_identical(trf$value[trf$offset == 16L], 20)
  expect_identical(trf$value[trf$offset == 8L], 2147483647)
  expect_identical(ivt_metadata(f)$table_record, trf)
  fb <- ivt_free_blocks(raw)
  live <- do.call(rbind, lapply(c(0L, 1L, 20L), function(k) ivt_slot_dir(raw, k)))
  expect_false(any(fb[, "off"] %in% live[, 1L]))
  tb <- ivt_f2_title_blocks(raw)
  expect_gte(length(tb), 1L)
  expect_match(tb[[1L]]$signature, "^FACET0[0-9]$")
  expect_identical(d$title, tb[[1L]]$title)
  expect_false(is.na(d$title))
})

test_that("the language table declares which title block and texts are whose", {
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(!nzchar(f))
  raw <- readBin(f, "raw", file.size(f))
  lt <- ivt_f2_languages(raw)
  expect_identical(lt$language, c("en", "fr"))
  expect_identical(lt$title[1L], 0L)                 # the English record: entry 0
  tb <- ivt_f2_title_blocks(raw)
  expect_true(all(lt$title %in% vapply(tb, `[[`, 0L, "entry")))
  tx <- ivt_f2_language_texts(raw)
  expect_true(all(c("en", "fr") %in% tx$language))
  expect_true(all(raw[tx$off + 1L] == as.raw(0x01)))
  tt <- ivt_f2_declared_title(raw)
  expect_false(is.na(tt$en)); expect_false(is.na(tt$fr))
  expect_identical(tt$undeclared, character())
  m <- ivt_metadata(f)
  expect_identical(m$product_id, "98100044")
  expect_false(is.na(m$title_fr))
  expect_identical(m$title_undeclared, character())
  fn <- m$footnotes
  if (length(fn)) expect_true(all(fn$language %in% c("en", "fr")))

  # no language table: nothing is declared, and nothing is guessed
  md <- ivt_slot_dir(raw, IVT_SLOT_MASTER)
  bad <- raw
  bad[md[IVT_MASTER_LANGS + 1L, "off"] + 2L] <- as.raw(0x01)     # not an `81 02` block
  expect_null(ivt_f2_languages(bad))
  expect_null(ivt_f2_master_identity(bad))
  expect_true(is.na(ivt_f2_declared_title(bad)$fr))
  expect_identical(ivt_f2_table_footnotes(bad), list())
})

test_that("a title block no language record names is reported undeclared", {
  f <- locate_sample_ivt("", "EO2654_2011_Van", "EO2654_2011_Van.ivt")
  skip_if(!nzchar(f) || !grepl("EO2654", f))
  raw <- readBin(f, "raw", file.size(f))
  expect_identical(ivt_f2_languages(raw)$language, "en")
  expect_gte(length(ivt_f2_title_blocks(raw)), 2L)
  m <- ivt_metadata(f)
  expect_true(is.na(m$title_fr))
  expect_length(m$title_undeclared, 1L)
})

test_that("the table record's span is read as the reference period", {
  rec <- function(first, last, ppy, ppy2 = ppy) {
    u32 <- function(x) as.integer((x %/% 256^(0:3)) %% 256)
    m <- integer(32L)
    m[7:8] <- u32(ppy)[1:2]; m[9:12] <- u32(first); m[13:16] <- u32(last)
    m[17:20] <- u32(20); m[21:24] <- u32(ppy2)
    list(off = 1L, m = m)
  }
  # LFHR Table-023's record: monthly, 1987-01 to 2009-12
  local_mocked_bindings(ivt_f2_table_record = function(raw) rec(725678, 734048, 12))
  expect_identical(ivt_f2_reference_period(raw(0)),
                   list(first = as.Date("1987-01-01"), last = as.Date("2009-12-01"),
                        periods_per_year = 12L))
  # the decimals word is not set on that record
  expect_null(ivt_f2_table_decimals(raw(0)))
  local_mocked_bindings(ivt_f2_table_record = function(raw) {
    r <- rec(725678, 734048, 12); r$m[5L] <- 2L; r })
  expect_identical(ivt_f2_table_decimals(raw(0)), 2L)
  # no span (every table without a time dimension)
  local_mocked_bindings(ivt_f2_table_record = function(raw) rec(2147483647, 0, 0))
  expect_null(ivt_f2_reference_period(raw(0)))
  # words that do not form a span are not offered: dates out of order, a date
  # outside the time table's range, the two frequency words disagreeing
  local_mocked_bindings(ivt_f2_table_record = function(raw) rec(734048, 725678, 12))
  expect_null(ivt_f2_reference_period(raw(0)))
  local_mocked_bindings(ivt_f2_table_record = function(raw) rec(1000, 734048, 1))
  expect_null(ivt_f2_reference_period(raw(0)))
  local_mocked_bindings(ivt_f2_table_record = function(raw) rec(725678, 734048, 12, 1))
  expect_null(ivt_f2_reference_period(raw(0)))
})

test_that("the bundled table's saved view names one row and one column dimension", {
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(!nzchar(f))
  raw <- readBin(f, "raw", file.size(f))
  m <- ivt_metadata(f)
  v <- m$view
  expect_identical(names(v), c("dimension", "name", "placement", "order"))
  expect_identical(v$dimension, seq_along(m$dimensions))
  expect_identical(v$name, unname(m$dimension_names))
  expect_identical(sum(v$placement == "row"), 1L)
  expect_identical(sum(v$placement == "column"), 1L)
  oth <- v$order[v$placement == "other"]
  expect_identical(sort(oth), seq_along(oth) - 1L)
  # one record per dimension or no view at all
  expect_null(ivt_f2_view(raw, length(m$dimensions) + 1L))
  # its decimals come from the geography's `_Decimals` column; the table
  # record's word is 0 and supplies nothing
  expect_null(ivt_f2_table_decimals(raw))
  # a census table has no time dimension, so no reference period
  expect_null(m$reference_period)
  # both are written with the rest of the metadata
  d <- file.path(tempfile("meta")); on.exit(unlink(d, recursive = TRUE))
  suppressMessages(ivt_write_metadata(m, d))
  vf <- list.files(d, pattern = "^view\\.csv", full.names = TRUE)
  expect_length(vf, 1L)
  expect_identical(utils::read.csv(vf)$placement, v$placement)
})
