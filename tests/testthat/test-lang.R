# The declared languages (lang.R) and the page-directory entry shape
# (container-f2.R). No corpus file needed.

es <- data.frame(code = c("en", "es"), name = c("English", "Español"),
                 id = c(1, 6), stringsAsFactors = FALSE)

test_that("English / French tables keep their names", {
  expect_identical(ivt_lang_codes(NULL), c("en", "fr"))
  expect_identical(ivt_lang_codes(data.frame(code = c("en", "fr"))), c("en", "fr"))
  expect_identical(ivt_lang_codes(data.frame(code = "fr")), c("en", "fr"))
  m <- list(title_en = "a", title_fr = "b", members_fr = list("x"))
  expect_identical(ivt_lang_declare(m, data.frame(code = c("en", "fr"))), m)
})

test_that("a second declared language names what the reader returns", {
  expect_identical(ivt_lang_codes(es), c("en", "es"))
  m <- list(title_en = "a", title_fr = "b", language = "fr", keep = "fr",
            dimensions = list(list(name = "u", name_fr = "v",
              members = data.frame(label = "x", label_fr = "y"))))
  d <- ivt_lang_declare(m, es)
  expect_named(d, c("title_en", "title_es", "language", "keep", "dimensions"))
  expect_identical(d$language, "es")
  expect_identical(d$keep, "fr")              # a value is mapped only under `language`
  expect_named(d$dimensions[[1L]], c("name", "name_es", "members"))
  expect_named(d$dimensions[[1L]]$members, c("label", "label_es"))
  expect_identical(ivt_lang_slots(d, es), m)  # and back
  expect_identical(ivt_lang_code("fr", es), "es")
})

test_that("`language` is resolved against the declared languages", {
  expect_identical(ivt_norm_lang("fr"), "fr")
  expect_identical(ivt_norm_lang("English"), "en")
  expect_identical(ivt_norm_lang("es", es), "fr")        # the second SLOT
  expect_identical(ivt_norm_lang("spa", es), "fr")
  expect_identical(ivt_norm_lang("Español", es), "fr")
  expect_identical(ivt_norm_lang("en", es), "en")
  expect_error(ivt_norm_lang("fr", es), "declares")
  expect_error(ivt_norm_lang("es"), "Unknown")
})

test_that("file names carry the declared code", {
  expect_identical(ivt_parquet_language("t_es.parquet"), "es")
  expect_identical(ivt_parquet_language("t_fr.parquet"), "fr")
  expect_identical(ivt_parquet_language("t_l9.parquet"), "l9")
  expect_identical(ivt_parquet_language("t_xx.parquet"), "en")
  expect_identical(ivt_members_path("t_es.parquet"), "t_members.parquet")
  expect_identical(ivt_members_langs(data.frame(level = 1, level_es = 1))$code,
                   c("en", "es"))
  expect_null(ivt_members_langs(data.frame(level = 1, level_fr = 1)))
})

test_that("a page-directory entry is [off][used][allocated]", {
  page <- as.raw(c(0x88, 0x01, 0x00, 0x08))
  entry <- function(used, alloc) {
    con <- rawConnection(raw(0), "wb"); on.exit(close(con))
    writeBin(c(16L), con, size = 4, endian = "little")
    writeBin(c(used, alloc), con, size = 2, endian = "little")
    c(rawConnectionValue(con), raw(8), page, raw(8))
  }
  e <- ivt_dir_entry(entry(40L, 40L), 0L)
  expect_identical(e$size, 40L); expect_true(e$marker)
  # slack of any size is an entry; the USED size is the page's extent
  expect_identical(ivt_dir_entry(entry(40L, 6776L), 0L)$size, 40L)
  # used > allocated is not one -- but it is WRITTEN, so the walk can report it
  bad <- entry(41L, 40L)
  expect_null(ivt_dir_entry(bad, 0L))
  expect_true(ivt_dir_entry_written(bad, 0L))
  expect_false(ivt_dir_entry_written(raw(16), 0L))
  expect_false(ivt_dir_entry_written(raw(4), 0L))
})
