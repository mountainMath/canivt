# Per-member notes and descriptions are columns of the dimension's field
# dictionary (`_Description` English, `_ItemNotes2` French): each chunk names,
# per slot, the entry number of that member's text.

u32 <- function(x) as.raw(c(x %% 256, (x %/% 256) %% 256, 0, 0))

test_that("a sparse note chunk is a slot bitmap plus one entry number per set bit", {
  # 4 slots, slots 1-3 flagged (pair-swapped, MSB-first: 00 e0), entries 10 14 16
  b <- c(as.raw(c(0x84, 0x01, 4, 0, 0x00, 0xe0)), u32(10), u32(14), u32(16))
  raw <- c(raw(8), b)
  dir <- matrix(c(8, length(b)), 1, dimnames = list(NULL, c("off", "len")))
  x <- ivt_f2_note_chunk(raw, dir, 0L)
  expect_equal(x$n, 4L)
  expect_equal(x$slot, 1:3)
  expect_equal(x$entry, c(10L, 14L, 16L))
  # an entry number short, or one too many: not a fit, so not a chunk
  dir[1, "len"] <- length(b) - 4
  expect_null(ivt_f2_note_chunk(raw, dir, 0L))
  dir[1, "len"] <- length(b) + 4
  expect_null(ivt_f2_note_chunk(c(raw, raw(4)), dir, 0L))
})

test_that("a dense note chunk is one entry number per slot, 0 for none", {
  b <- c(as.raw(c(0x04, 0x01, 3, 0)), u32(7), u32(0), u32(9))
  raw <- c(raw(8), b)
  dir <- matrix(c(8, length(b)), 1, dimnames = list(NULL, c("off", "len")))
  x <- ivt_f2_note_chunk(raw, dir, 0L)
  expect_equal(x$n, 3L)
  expect_equal(x$slot, c(1L, 3L))
  expect_equal(x$entry, c(7L, 9L))
  raw[9] <- as.raw(0x81)                       # neither form
  expect_null(ivt_f2_note_chunk(raw, dir, 0L))
})

test_that("member notes sit on the members the note columns name", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  d <- ivt_f2_descriptor(raw)
  fn <- ivt_f2_dir_footnotes(raw)
  dn <- vapply(d$dims, function(x) x$name, "")
  seen <- 0L
  for (k in seq_along(d$dims)) {
    nt <- ivt_f2_dim_notes(raw, k)
    expect_true(is.null(nt) || is.data.frame(nt))        # never declined here
    if (!is.data.frame(nt) || !nrow(nt)) next
    dir <- ivt_slot_dir(raw, IVT_SLOT_DIM0 + k - 1L)
    framed <- vapply(nt$entry, function(e)
      grepl("^(Footnote|Renvoi)", ivt_f2_note_text(raw, dir, e)), NA)
    for (l in c("en", "fr")) {
      want <- sort(nt$slot[framed & nt$language == l])
      got <- sort(vapply(Filter(function(f) identical(f$scope, "member") &&
                                  f$dimension == dn[k] && f$language == l, fn),
                         function(f) f$member_id, 0L))
      expect_equal(got, want)
      seen <- seen + length(want)
    }
  }
  skip_if(seen == 0L, "bundled sample declares no member notes")
  # every member note has a member; no note is attributed by counting
  mem <- Filter(function(f) identical(f$scope, "member"), fn)
  expect_false(anyNA(vapply(mem, function(f) f$member_id, 0L)))
})

test_that("note columns that do not parse decline loudly and guess no member", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  d <- ivt_f2_descriptor(raw)
  for (k in seq_along(d$dims)) {
    f <- ivt_f2_dim_fields(raw, k)
    i <- if (is.null(f)) integer(0) else which(f$name == "_Description")
    if (!length(i)) next
    ch <- ivt_f2_field_chunks(raw, f, i)
    ch <- ch[ch > 0L]
    if (!length(ch)) next
    dir <- attr(f, "dir", exact = TRUE)
    bad <- raw
    bad[dir[ch[1L] + 1L, "off"] + 1L] <- as.raw(0x81)    # break the chunk marker
    expect_warning(nt <- ivt_f2_dim_notes(bad, k), class = "canivt_notes_declined")
    expect_false(nt)
    fn <- suppressWarnings(ivt_f2_dir_footnotes(bad))
    dn <- d$dims[[k]]$name
    fk <- Filter(function(x) x$dimension == dn, fn)
    sc <- vapply(fk, function(x) x$scope, "")
    # no member is guessed: a note is the dimension's where its name record
    # says so (that declaration does not rest on the note columns), and has
    # no scope otherwise
    expect_true(length(sc) > 0L && anyNA(sc))
    expect_true(all(is.na(sc) | sc == "dimension"))
    expect_true(all(is.na(vapply(fk, function(x) x$member_id, 0L))))
    return(invisible())
  }
  skip("bundled sample declares no note column")
})

test_that("a dimension's own text is written with the metadata, only where there is one", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  m <- suppressWarnings(ivt_metadata(p))
  out <- ivt_write_metadata(m, file.path(withr::local_tempdir(), "a"))
  expect_false(file.exists(file.path(out, "dimension_texts.csv")))
  m$dimensions[[2]]$text <- "Type (16)\nDEFINITION: ..."
  out <- ivt_write_metadata(m, file.path(withr::local_tempdir(), "b"))
  x <- utils::read.csv(file.path(out, "dimension_texts.csv"))
  expect_equal(x$dimension, m$dimensions[[2]]$name)
  expect_equal(x$text, "Type (16)\nDEFINITION: ...")
  expect_true(is.na(x$text_fr))
})
