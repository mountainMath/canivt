# A legend directory opens with an index: `04 02 <u16 codes> <u16 languages>`
# then one u32 entry number per code and language, code-major. Both the
# cell-status legend and the DQF legend are read through it.

u32le <- function(x) as.raw(c(x %% 256, (x %/% 256) %% 256, 0, 0))

test_that("the legend index parses codes x languages entry numbers", {
  b <- c(as.raw(c(0x04, 0x02, 3, 0, 2, 0)),
         unlist(lapply(c(2, 3, 4, 5, 6, 0), u32le)))
  m <- ivt_legend_index(b)
  expect_equal(dim(m), c(3L, 2L))
  expect_equal(m[, 1], c(2, 4, 6))        # column 1: the English records
  expect_equal(m[, 2], c(3, 5, 0))        # column 2: French; 0 = none
  # single-language legend
  expect_equal(dim(ivt_legend_index(c(as.raw(c(4, 2, 2, 0, 1, 0)),
                                      u32le(1), u32le(2)))), c(2L, 1L))
})

test_that("the legend index declines anything but an exact fit", {
  b <- c(as.raw(c(0x04, 0x02, 3, 0, 2, 0)),
         unlist(lapply(c(2, 3, 4, 5, 6, 0), u32le)))
  expect_null(ivt_legend_index(b[-length(b)]))            # one byte short
  expect_null(ivt_legend_index(c(b, as.raw(0))))          # one byte long
  expect_null(ivt_legend_index(replace(b, 1, as.raw(0x81))))  # not `04 02`
  expect_null(ivt_legend_index(as.raw(c(4, 2, 0, 0, 2, 0))))  # no codes
  expect_null(ivt_legend_index(raw(0)))
})

test_that("the DQF legend follows its index and declines loudly without one", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  d <- ivt_slot_dir(raw, IVT_SLOT_DQF)
  im <- ivt_legend_index(raw[(d[1, "off"] + 1L):(d[1, "off"] + d[1, "len"])])
  lg <- ivt_f2_dqf_legend(raw)
  expect_equal(nrow(lg), nrow(im))
  expect_equal(ncol(im), 2L)
  # swap the index's two columns: English and French trade places, by
  # declaration alone (no content score puts them back)
  sw <- raw
  o <- d[1, "off"] + 6L
  for (r in seq_len(nrow(im)) - 1L) {
    a <- o + 8L * r
    sw[a + 1:8] <- raw[a + c(5:8, 1:4)]
  }
  ls <- ivt_f2_dqf_legend(sw)
  expect_identical(ls$text_en, lg$text_fr)
  expect_identical(ls$text_fr, lg$text_en)
  # an index that is not an index: no legend, and a classed warning
  bad <- raw
  bad[d[1, "off"] + 1L] <- as.raw(0x81)
  expect_warning(expect_null(ivt_f2_dqf_legend(bad)),
                 class = "canivt_dqf_legend_declined")
})

test_that("the Variable List lines come from each language's declared text", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  vl <- ivt_f2_vl_lines(raw)
  tx <- ivt_f2_language_texts(raw)
  skip_if(is.null(vl$en) || is.null(vl$fr) || is.null(tx),
          "sample carries no bilingual Variable List")
  inside <- function(needle, lang) {
    t <- tx[tx$language == lang, ]
    hit <- grepRaw(needle, raw, fixed = TRUE, all = TRUE) - 1L
    any(vapply(hit, function(h) any(h >= t$off & h < t$off + t$len), NA))
  }
  expect_true(inside("Variable List:", "en"))
  expect_true(inside("Liste de variables :", "fr"))
})
