# Declared member groups (markers.md §E.1b): the slot record's u16 points at a
# block listing the members a member is made of. No packaged sample declares
# any, so the positive path is corpus-gated.

groups_corpus_file <- function(key) {
  cache <- Sys.getenv("CANIVT_IVT_CACHE", "")
  if (!nzchar(Sys.getenv("CANIVT_CORPUS_TESTS", "")) || !nzchar(cache))
    testthat::skip("group corpus tests are opt-in: set CANIVT_CORPUS_TESTS=1 (and CANIVT_IVT_CACHE)")
  f <- list.files(file.path(path.expand(cache), key), pattern = "\\.ivt$",
                  full.names = TRUE, ignore.case = TRUE)
  if (!length(f)) testthat::skip(paste("corpus file not available:", key))
  f[[1L]]
}

test_that("a table without group pointers declares no groups", {
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(!nzchar(f))
  md <- ivt_metadata(f)
  expect_true(all(vapply(md$dimensions, function(d) is.null(d$groups), NA)))
})

test_that("Business Register groups are exact sums of their members", {
  f <- groups_corpus_file("SP3_PAWNKX_CDNAIC3_LOC-1")
  x <- suppressWarnings(read_ivt(f, complete = FALSE))
  dims <- x$metadata$dimensions
  k <- which(vapply(dims, function(d) d$count == 104L, NA))
  expect_length(k, 1L)
  g <- dims[[k]]$groups
  # one group: the Total over the 103 sub-sectors
  expect_equal(nrow(g), 103L)
  expect_equal(unique(g$member_id), 1L)
  expect_setequal(g$child_id, 2:104)
  expect_equal(unique(g$kind), 1L)
  col <- setdiff(names(x$cells), "value")[k]
  oth <- setdiff(names(x$cells), c("value", col))
  key <- do.call(paste, x$cells[oth])
  tot <- x$cells$value[x$cells[[col]] == 1L]
  names(tot) <- key[x$cells[[col]] == 1L]
  kid <- tapply(x$cells$value[x$cells[[col]] != 1L],
                key[x$cells[[col]] != 1L], sum)
  expect_setequal(names(kid), names(tot))
  expect_equal(as.vector(kid[names(tot)]), unname(tot))
})

test_that("a member can belong to several groups", {
  f <- groups_corpus_file(
    "SP3_MRVVPK_accs-number-of-cases-and-charges-by-type-of-decision-1994-1995-to-2009-2010")
  # (this table's geography raises an unrelated, pre-existing fallback)
  md <- suppressWarnings(ivt_metadata(f))
  g <- do.call(rbind, lapply(md$dimensions, function(d) d$groups))
  expect_gt(nrow(g), 0L)
  for (d in md$dimensions) if (!is.null(d$groups)) {
    expect_true(all(d$groups$member_id %in% seq_len(d$count)))
    expect_true(all(d$groups$child_id %in% seq_len(d$count)))
    expect_false(any(d$groups$member_id == d$groups$child_id))
  }
  multi <- vapply(md$dimensions, function(d)
    !is.null(d$groups) && anyDuplicated(d$groups$child_id) > 0L, NA)
  expect_true(any(multi))
})
