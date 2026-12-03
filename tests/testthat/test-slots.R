# The header slot table (R/slots.R), the dimension field dictionary (R/fields.R)
# and the dimension record's coordinate width (`ivt_f2_dim_bits()`).

le <- function(x, n) as.raw(bitwAnd(bitwShiftR(as.integer(x), 8L * (seq_len(n) - 1L)), 255L))

# a header carrying a 32-record slot table at 544 whose page-directory slot
# declares `n` entries at `ptr`
fake_slots <- function(ptr = 2048L, n = 5L, alloc = 8L, chunked = 0L, size = 8192L) {
  raw <- as.raw(rep(0L, size))
  raw[12L + 1:8] <- c(le(544L, 4L), le(32L, 2L), le(14L, 2L))
  raw[20L + 1:4] <- le(4096L, 4L)
  o <- 544L + 14L * 1L
  raw[o + 1:14] <- c(le(ptr, 4L), le(alloc, 4L), le(n, 4L), le(chunked, 2L))
  raw
}

test_that("the slot table reads a slot as [ptr][alloc][n][chunked]", {
  raw <- fake_slots()
  st <- ivt_slot_table(raw)
  expect_equal(c(st$off, st$count, st$rec, st$chunk), c(544L, 32L, 14L, 4096L))
  sl <- ivt_slot(raw, IVT_SLOT_PAGES)
  expect_equal(sl$n, 5L)
  expect_false(sl$chunked)
  expect_equal(ivt_page_dir(raw), list(base = 2048L, n = 5L))
  expect_equal(ivt_slot_entry_offsets(raw, sl), 2048 + 8 * 0:4)
  # an unwritten slot, and one past the table
  expect_null(ivt_slot(raw, IVT_SLOT_DIM0))
  expect_null(ivt_slot(raw, 32L))
})

test_that("a slot whose allocation is not the padded entry count is refused", {
  expect_null(ivt_slot(fake_slots(alloc = 16L), IVT_SLOT_PAGES))
  # a one-entry directory is allocated two
  expect_equal(ivt_slot(fake_slots(n = 1L, alloc = 2L), IVT_SLOT_PAGES)$n, 1L)
  expect_null(ivt_slot(fake_slots(n = 1L, alloc = 1L), IVT_SLOT_PAGES))
  # the chunked flag must agree with the chunk size
  expect_null(ivt_slot(fake_slots(chunked = 1L), IVT_SLOT_PAGES))
  # a directory that runs off the file
  raw <- fake_slots(ptr = 8190L)
  expect_null(ivt_page_dir(raw))
  # no slot table at all
  expect_null(ivt_slot_table(as.raw(rep(0L, 4096L))))
})

test_that("a text chunk reads one value per slot, plain or zero-suppressed", {
  payload <- c(le(4L, 2L), as.raw(2L), charToRaw("ab"), as.raw(0L),
               as.raw(c(0L, 0L)),
               as.raw(3L), charToRaw("cde"), as.raw(0L),
               as.raw(c(0L, 0L)))
  blk <- c(as.raw(c(1L, 1L)), le(length(payload), 2L), payload)
  raw <- c(as.raw(rep(0L, 16L)), blk, as.raw(rep(0L, 16L)))
  expect_equal(ivt_f2_text_chunk(raw, 16L, length(blk)), c("ab", NA, "cde", NA))
  # stale bytes past the last slot's record are not addressed by anything
  blk2 <- c(as.raw(c(1L, 1L)), le(length(payload) + 3L, 2L), payload, charToRaw("zzz"))
  raw2 <- c(as.raw(rep(0L, 16L)), blk2, as.raw(rep(0L, 16L)))
  expect_equal(ivt_f2_text_chunk(raw2, 16L, length(blk2)), c("ab", NA, "cde", NA))
  # a record running past the payload is not a text chunk
  bad <- blk; bad[7L] <- as.raw(40L)
  expect_null(ivt_f2_text_chunk(c(as.raw(rep(0L, 16L)), bad, as.raw(rep(0L, 16L))),
                                16L, length(bad)))
  # the same payload zero-suppressed: mask (pair-swapped, MSB-first), then the
  # non-zero bytes
  nz <- payload != as.raw(0L)
  nb <- 2L * ceiling(length(payload) / 16)
  bits <- c(as.integer(nz), integer(8L * nb - length(payload)))
  by <- vapply(seq_len(nb), function(i) sum(bits[8L * (i - 1L) + 1:8] * 2^(7:0)), 0)
  mask <- as.raw(by[bitwXor(seq_len(nb) - 1L, 1L) + 1L])
  zs <- c(as.raw(c(0x81, 1L)), le(length(payload), 2L), mask, payload[nz])
  raw3 <- c(as.raw(rep(0L, 16L)), zs, as.raw(rep(0L, 16L)))
  expect_equal(ivt_f2_text_chunk(raw3, 16L, length(zs)), c("ab", NA, "cde", NA))
})

test_that("label columns are chosen by declared language, else dictionary order", {
  f <- data.frame(name = c("Code", "English Desc", "Desc Francais", "_Description"),
                  type = c(10L, 8L, 8L, 8L), lang = c(0L, 1L, 2L, 0L))
  lf <- ivt_f2_label_fields(f)
  expect_equal(lf, 2:3)                          # not Code, not the system column
  expect_equal(ivt_f2_label_pick(f, lf), c(2L, 3L))
  f$lang <- c(0L, 2L, 1L, 0L)
  expect_equal(ivt_f2_label_pick(f, lf), c(3L, 2L))
  f$lang <- 0L
  expect_equal(ivt_f2_label_pick(f, lf), c(2L, 3L))
  expect_equal(ivt_f2_label_pick(f, integer(0)), c(NA_integer_, NA_integer_))
  # untagged: empty duplicates do not count, but three live columns is a table
  # of attributes, not a label pair
  g <- data.frame(name = c("Code", "D_E", "D_F", "D_E", "D_F"),
                  type = c(10L, 8L, 8L, 8L, 8L), lang = 0L)
  expect_equal(ivt_f2_label_pick(g, 2:5, c(TRUE, TRUE, FALSE, FALSE)), c(2L, 3L))
  expect_equal(ivt_f2_label_pick(g, 2:5, c(TRUE, TRUE, TRUE, FALSE)),
               c(NA_integer_, NA_integer_))
})

test_that("the bundled table declares its geometry, members and labels", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "no bundled sample")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  d <- ivt_f2_descriptor(raw)
  m <- length(d$dims)
  # the page directory is slot 1
  pd <- ivt_page_dir(raw)
  expect_equal(pd$base, ivt_idx0(raw))
  expect_equal(pd$n, ivt_dir_n(raw))
  # every dimension record states its coordinate width, and it holds the members
  bits <- ivt_f2_dim_bits(raw, m)
  expect_length(bits, m)
  cnt <- vapply(d$dims, function(x) as.integer(x$count), 1L)
  expect_true(all(2^bits >= cnt))
  for (k in seq_len(m)) {
    f <- ivt_f2_dim_fields(raw, k)
    expect_s3_class(f, "data.frame")
    expect_equal(sum(f$type == IVT_FIELD_CODE), 1L)
    cs <- ivt_f2_dim_code_slots(raw, k)
    expect_equal(length(cs$live), cnt[k])
    expect_equal(cs$alloc * length(ivt_f2_field_chunks(raw, f, which(f$type == IVT_FIELD_CODE))),
                 2^bits[k])
  }
  # labels by slot agree with the published dimension members
  dims <- ivt_f2_dimensions(raw)
  gd <- ivt_f2_geo_dim_index(raw, d)
  for (k in setdiff(seq_len(m), gd)) {
    lab <- ivt_f2_dim_field_labels(raw, k, d$dims[[k]])
    expect_false(is.null(lab))
    expect_identical(lab$en, dims[[k]]$members)
    expect_identical(lab$fr, dims[[k]]$members_fr)
  }
})
