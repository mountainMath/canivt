# Unit tests for the directory-base helpers and the chunk-run count arithmetic --
# pure functions, no sample .ivt needed.

test_that("ivt_f2_slot_chunk_multiset resolves a run with a LEADING partial", {
  # SP_VB0LLW_PROVSIC4dec1997's SIC-4 industry codebook, EN + FR copies:
  # [94][256][256][256][256][137] per copy = 1255 members
  sizes <- rep(c(94L, 256L, 256L, 256L, 256L, 137L), each = 2L)
  expect_equal(ivt_f2_slot_chunk_multiset(sizes), 1255L)
  # order within the directory must not matter -- it is a multiset
  expect_equal(ivt_f2_slot_chunk_multiset(sample(sizes)), 1255L)

  # a monolingual run (R == 1) declines: the partition is not over-determined
  expect_true(is.na(ivt_f2_slot_chunk_multiset(c(94L, 256L, 256L, 137L))))
  # an unbalanced multiset declines (gcd 1)
  expect_true(is.na(ivt_f2_slot_chunk_multiset(c(94L, 94L, 256L, 256L, 256L, 137L, 137L))))
  # fewer than two full chunks per copy: not a chunked dimension
  expect_true(is.na(ivt_f2_slot_chunk_multiset(c(94L, 94L, 256L, 256L))))
  # no partial at all: nothing pins the tail
  expect_true(is.na(ivt_f2_slot_chunk_multiset(rep(256L, 6L))))
  # a plain bilingual dimension never fires
  expect_true(is.na(ivt_f2_slot_chunk_multiset(c(40L, 40L))))
  expect_true(is.na(ivt_f2_slot_chunk_multiset(c(256L, 256L))))
  expect_true(is.na(ivt_f2_slot_chunk_multiset(integer(0))))
})

test_that("ivt_gcd is the plain gcd over positive integers", {
  expect_equal(ivt_gcd(c(2L, 8L, 2L)), 2L)
  expect_equal(ivt_gcd(c(6L, 9L)), 3L)
  expect_equal(ivt_gcd(c(7L)), 7L)
  expect_equal(ivt_gcd(c(3L, 5L)), 1L)
  expect_true(is.na(ivt_gcd(integer(0))))
  expect_true(is.na(ivt_gcd(c(NA_integer_, 0L))))
})

test_that("passed-through geography columns are named by their own field name", {
  expect_equal(ivt_f2_geo_extra_names(c("POR GNR2AL (%)", "Cansim_sort", "Geocode2")),
               c("geo_por_gnr2al", "geo_cansim_sort", "geocode2"))
  # accents fold, an empty slug still gets a name, names stay distinct from
  # each other and from the columns already there
  expect_equal(ivt_f2_geo_extra_names("Fran\u00e7ais"), "geo_francais")
  expect_equal(ivt_f2_geo_extra_names(c("(%)", "Geo Code", "Geo-Code"), "geo_code"),
               c("geo_field", "geo_code_1", "geo_code_2"))
})

test_that("numeric dictionary chunks read plain and word-masked", {
  le <- function(x, w) as.raw(unlist(lapply(x, function(v)
    (v %/% 256^(seq_len(w) - 1L)) %% 256L)))
  put <- function(b) { raw <- c(raw(8), b); list(raw = raw, len = length(b)) }
  p <- put(c(as.raw(c(0x02, 0x01)), le(3L, 2L), le(c(1L, 0L, 300L), 2L)))
  expect_equal(ivt_f2_num_chunk(p$raw, 8L, p$len), c(1, 0, 300))
  p <- put(c(as.raw(c(0x04, 0x01)), le(2L, 2L), le(c(70000L, 2L), 4L)))
  expect_equal(ivt_f2_num_chunk(p$raw, 8L, p$len), c(70000, 2))
  # 82 01: slots 1 and 3 of 3 non-zero -> mask bits 101 = 0xa0, pair-swapped
  p <- put(c(as.raw(c(0x82, 0x01)), le(3L, 2L), as.raw(c(0x00, 0xa0)),
             le(c(5L, 7L), 2L)))
  expect_equal(ivt_f2_num_chunk(p$raw, 8L, p$len), c(5, 0, 7))
  # the gate: a length that is not mask + words, or a set padding bit
  expect_null(ivt_f2_num_chunk(c(p$raw, as.raw(0)), 8L, p$len + 1L))
  q <- put(c(as.raw(c(0x82, 0x01)), le(3L, 2L), as.raw(c(0x00, 0xb0)),
             le(c(5L, 7L, 9L), 2L)))
  expect_null(ivt_f2_num_chunk(q$raw, 8L, q$len))
})

test_that("dictionary field names slug to column names", {
  expect_equal(ivt_field_slug(c("NOC-S 2001", "Prov. of", "_x_", "ID de cansim")),
               c("noc_s_2001", "prov_of", "x", "id_de_cansim"))
  expect_equal(ivt_field_slug("\u00e9t\u00e9"), "ete")
  expect_equal(ivt_field_slug("--"), "field")
})
