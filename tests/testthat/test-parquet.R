# The single-file Parquet layout (R/parquet.R): ids beside labels, geography
# attributes as columns, everything else as plain JSON in the file's key-value
# metadata.

bundled_ivt <- function() system.file("extdata", "98100044.ivt", package = "canivt")

test_that("shared labels are told apart by their ancestors, then by member id", {
  l <- c("Total", "  Male", "    0 to 4 years", "    5 to 9 years",
         "  Female", "    0 to 4 years", "    5 to 9 years")
  expect_identical(ivt_unique_labels(l),
                   c("Total", "Male", "Male > 0 to 4 years", "Male > 5 to 9 years",
                     "Female", "Female > 0 to 4 years", "Female > 5 to 9 years"))
  # unique labels are left exactly as they are (trimmed)
  expect_identical(ivt_unique_labels(c("A", "  B", "  C")), c("A", "B", "C"))
  # only as many ancestors as it takes
  l <- c("T", "  M", "    X", "      a", "    Y", "      a", "  F", "    X", "      a")
  expect_identical(ivt_unique_labels(l)[c(4, 6, 9)],
                   c("M > X > a", "Y > a", "F > X > a"))
  # nothing left to tell them apart: the member id
  expect_identical(ivt_unique_labels(c("A", "A", "B")), c("A (1)", "A (2)", "B"))
  expect_identical(ivt_unique_labels(c("T", "  a", "  a")),
                   c("T", "T > a (2)", "T > a (3)"))
  u <- ivt_unique_labels(c("A (2)", "A", "A"))
  expect_false(anyDuplicated(u) > 0)
  expect_identical(ivt_unique_labels(c("A", NA, "A"))[2], NA_character_)
})

test_that("ivt_tidy and ivt_members agree on the de-duplicated labels", {
  cells <- tibble::tibble(geo = 1L, sex = 1:5, value = as.numeric(1:5))
  dims <- list(
    list(name = "Geography", count = 1L, is_geography = TRUE),
    list(name = "Sex", count = 5L, is_geography = FALSE,
         members = c("Total", "  Male", "    Young", "  Female", "    Young")))
  x <- structure(list(cells = cells, path = "fake", family = 2L,
                      metadata = list(product_id = "t", dimensions = dims,
                                      dimension_names = c("Geography", "Sex"),
                                      geographies = list(geo_name = "Canada"),
                                      footnotes = list())), class = "ivt")
  td <- ivt_tidy(x)
  expect_identical(td$sex, c("Total", "Male", "Male > Young", "Female",
                             "Female > Young"))
  m <- ivt_members(x)
  expect_identical(m$level, td$sex)
  expect_identical(trimws(m$label), c("Total", "Male", "Young", "Female", "Young"))
  expect_identical(levels(collect_ivt(x)$sex), td$sex)
})

test_that("the Parquet file carries ids, geography columns and its metadata", {
  skip_if_not_installed("arrow")
  skip_if_not_installed("jsonlite")
  dir <- withr::local_tempdir()
  x <- read_ivt(bundled_ivt())
  p <- ivt_write_parquet(x, file.path(dir, "t_en.parquet"),
                         source = list(kind = "statcan", catalogue = "98-10-0044-01"))
  expect_identical(list.files(dir), "t_en.parquet")
  d <- tibble::as_tibble(arrow::read_parquet(p))
  expect_identical(nrow(d), nrow(x$cells))
  # ids are the cells' own member ids, beside the label they belong to
  expect_identical(d$geo_id, x$cells$geo)
  td <- ivt_tidy(x)
  for (c in names(td)) expect_equal(d[[c]], td[[c]], info = c)
  m <- ivt_parquet_metadata(p)
  expect_identical(m$layout, IVT_PARQUET_LAYOUT)
  expect_identical(m$canivt_version, as.character(utils::packageVersion("canivt")))
  expect_identical(m$source$kind, "statcan")
  expect_identical(m$source$catalogue, "98-10-0044-01")
  expect_identical(m$source$file$name, "98100044.ivt")
  expect_identical(m$source$file$md5, unname(tools::md5sum(bundled_ivt())))
  expect_false(grepl(dirname(bundled_ivt()), ivt_parquet_kv_read(p)$canivt, fixed = TRUE))
  expect_identical(m$table$title_en, x$metadata$title_en)
  expect_identical(m$columns$coordinate, c("geo_id", "type_id", "collective_id"))
  expect_true(all(m$columns$coordinate %in% names(d)))
  expect_true(all(m$columns$geography %in% names(d)))
  datacols <- setdiff(names(x$cells), c("geo", "value", "symbol", "status"))
  expect_identical(ivt_coordinate(d, m$columns$coordinate),
                   do.call(paste, c(unname(as.list(x$cells[c("geo", datacols)])),
                                    sep = ".")))
  # the metadata is plain JSON any Parquet reader can get at
  kv <- arrow::open_dataset(p)$schema$metadata
  expect_true(all(IVT_PARQUET_KEYS %in% names(kv)))
  expect_identical(jsonlite::fromJSON(kv$canivt)$layout, IVT_PARQUET_LAYOUT)
  # members: the file's own label beside the label as written
  mem <- ivt_members_from_parquet(p)
  ref <- ivt_members(x)
  for (c in intersect(names(ref), names(mem)))
    expect_equal(mem[[c]], ref[[c]], info = c)
  expect_identical(m$dimensions[[2]]$members$label,
                   x$metadata$dimensions[[2]]$members)
  expect_identical(m$dimensions[[2]]$members$label_fr,
                   x$metadata$dimensions[[2]]$members_fr)
  # footnotes
  expect_identical(nrow(m$footnotes), length(x$metadata$footnotes))
  expect_identical(m$footnotes$text,
                   vapply(x$metadata$footnotes, function(f) f$text, ""))
})

test_that("the geography dictionaries lose nothing, in either language", {
  skip_if_not_installed("arrow")
  skip_if_not_installed("dplyr")
  skip_if_not_installed("jsonlite")
  dir <- withr::local_tempdir()
  x <- read_ivt(bundled_ivt())
  orig <- as.data.frame(x$metadata$geographies, stringsAsFactors = FALSE)
  orig$member_id <- NULL; orig$has_data <- NULL
  for (c in c("geo_label", "geo_name", "geo_label_fr", "geo_name_fr"))
    orig[[c]] <- trimws(orig[[c]])
  en <- ivt_write_parquet(x, file.path(dir, "t_en.parquet"))
  m <- ivt_parquet_metadata(en)
  d <- arrow::read_parquet(en)
  # notes and types are out of the data, keyed by what stays
  expect_false(any(c("dqf_note", "dqf_note_fr", "geo_type", "geo_type_fr",
                     "geo_name_fr", "tnr_short_form_fr") %in% names(d)))
  expect_true(all(c("dqf_code", "geo_level", "geo_type_abbr") %in% names(d)))
  expect_identical(names(m$geography$quality_flags)[1], "dqf_code")
  expect_false(anyDuplicated(m$geography$quality_flags$dqf_code) > 0)
  expect_identical(m$geography$dropped, "tnr_short_form_fr")
  # only names that differ are stored
  tr <- m$geography$translations$geo_name
  expect_true(all(tr$en != tr$fr))
  expect_true("Quebec" %in% tr$en)
  g <- ivt_parquet_geography(en)
  expect_setequal(names(g), c("geo_id", names(orig)))
  for (c in names(orig)) expect_equal(g[[c]], orig[[c]], info = c)
  # the French file is in French, and restores the English the same way
  fr <- ivt_write_parquet(x, file.path(dir, "t_fr.parquet"), language = "fr")
  expect_true("Québec" %in% arrow::read_parquet(fr)$geo_name)
  gf <- ivt_parquet_geography(fr)
  expect_equal(gf$geo_name, orig$geo_name_fr)
  expect_equal(gf$geo_name_en, orig$geo_name)
  expect_equal(gf$dqf_note_en, orig$dqf_note)
  expect_equal(gf$tnr_short_form_en, orig$tnr_short_form)
})

test_that("a rule a table breaks keeps the column", {
  meta <- list(geographies = list(
    geo_name = c("A", "B", "C"), geo_name_fr = c("A", "B", "C"),
    geo_level = c("L", "L", "L"), geo_type_abbr = c("CA", "CA", "CT"),
    geo_type = c("Census agglomeration", "Census agglomeration part", "Tract"),
    dqf_code = c("1", "1", "2"), dqf_note = c("x", "y", "z")))
  g <- ivt_parquet_geo(meta, "en")
  expect_true(all(c("geo_type", "dqf_note") %in% names(g$cols)))
  expect_null(g$dict$area_types)
  expect_null(g$dict$quality_flags)
  # a French copy that is not a function of the English goes by member
  meta$geographies$geo_name <- c("A", "A", "C")
  meta$geographies$geo_name_fr <- c("A", "Z", "C")
  g <- ivt_parquet_geo(meta, "en")
  expect_identical(g$dict$translations$geo_name$by, "geo_id")
  expect_identical(g$dict$translations$geo_name$geo_id, 2L)
  r <- ivt_geo_restore(cbind(geo_id = g$id, g$cols), g$dict)
  expect_identical(r$geo_name_fr, c("A", "Z", "C"))
})

test_that("the source record never carries a directory", {
  f <- bundled_ivt()
  s <- ivt_source_record(f, list(kind = "url", url = "https://example.org/t.ivt"))
  expect_identical(s$kind, "url")
  expect_identical(s$file$name, basename(f))
  expect_false(any(grepl(dirname(f), unlist(s), fixed = TRUE)))
  expect_null(ivt_source_record("no-such-file", NULL))
  row <- tibble::tibble(catalogue = "98-10-0044-01", title = "T",
                        download_url = "https://example.org/x", n = NA)
  r <- ivt_source_from_row("statcan", row)
  expect_identical(r, list(kind = "statcan", catalogue = "98-10-0044-01",
                           title = "T", download_url = "https://example.org/x"))
})

test_that("a Parquet from before the layout is not the current layout", {
  skip_if_not_installed("arrow")
  skip_if_not_installed("jsonlite")
  p <- withr::local_tempfile(fileext = ".parquet")
  arrow::write_parquet(data.frame(a = 1L, symbol = "x"), p)
  expect_identical(ivt_parquet_layout(p), 0L)
  expect_null(ivt_parquet_metadata(p))
  expect_null(ivt_members_from_parquet(p))
  ivt_write_parquet(bundled_ivt(), p)
  expect_identical(ivt_parquet_layout(p), IVT_PARQUET_LAYOUT)
})

test_that("the file carries the conventional footer entries and is zstd-compressed", {
  skip_if_not_installed("arrow")
  skip_if_not_installed("jsonlite")
  x <- read_ivt(system.file("extdata", "98100044.ivt", package = "canivt"))
  o <- tempfile(fileext = ".parquet")
  ivt_write_parquet(x, o, source = list(kind = "statcan",
                                        download_url = "https://example.org/t.zip"))
  kv <- ivt_parquet_kv_read(o)
  # single values are plain strings, the rest JSON -- the r2parquet convention
  expect_identical(kv$title_en, x$metadata$title_en)
  expect_identical(kv$title_fr, x$metadata$title_fr)
  expect_identical(kv$language, "en")
  expect_identical(kv$source_url, "https://example.org/t.zip")
  expect_identical(jsonlite::fromJSON(kv$languages), c("en", "fr"))
  key <- jsonlite::fromJSON(kv$primary_key)
  d <- arrow::read_parquet(o)
  expect_true(all(key %in% names(d)))
  expect_identical(anyDuplicated(d[key]), 0L)
  cols <- jsonlite::fromJSON(kv$columns)
  expect_true(all(names(cols) %in% names(d)))
  expect_identical(cols$type$label_en, x$metadata$dimensions[[2]]$name)
  expect_identical(cols$type$label_fr, x$metadata$dimensions[[2]]$name_fr)
  # nothing the file does not say
  expect_false(any(c("licence", "license", "attribution") %in% names(kv)))

  # zstd unless the caller names a codec, on both write paths
  skip_if_not(arrow::codec_is_available("zstd"))
  expect_identical(ivt_parquet_args()$compression, "zstd")
  expect_identical(ivt_parquet_args(compression = "snappy")$compression, "snappy")
  o2 <- tempfile(fileext = ".parquet")
  ivt_write_parquet(x, o2, compression = "uncompressed")
  o3 <- tempfile(fileext = ".parquet")
  ivt_write_parquet(system.file("extdata", "98100044.ivt", package = "canivt"), o3)
  o4 <- tempfile(fileext = ".parquet")
  ivt_write_parquet(system.file("extdata", "98100044.ivt", package = "canivt"), o4,
                    compression = "uncompressed")
  expect_lt(file.size(o), file.size(o2))
  expect_lt(file.size(o3), file.size(o4))
})

test_that("an empty JSON column store reads back as a zero-row table", {
  # a geography whose other-language names never differ writes a translation
  # table with no pairs (46 corpus tables)
  t <- ivt_json_columns(list(en = list(), fr = list()))
  expect_identical(names(t), c("en", "fr"))
  expect_identical(nrow(t), 0L)
})

test_that("the Parquet metadata prints as a summary and stays a list", {
  skip_if_not_installed("arrow"); skip_if_not_installed("jsonlite")
  p <- ivt_write_parquet(bundled_ivt(), tempfile(fileext = ".parquet"))
  m <- ivt_parquet_metadata(p)
  expect_s3_class(m, "ivt_parquet_metadata")
  expect_true(is.list(m))
  expect_identical(m$table$product_id, "98100044")
  out <- format(m, width = 80)
  expect_true(all(nchar(out, type = "width") <= 80))
  expect_match(out[1], "98100044", fixed = TRUE)
  # the title is wrapped, never cut
  ti <- paste(trimws(sub("^title +", "", out[2:4])), collapse = " ")
  expect_identical(ti, m$table$title_en)
  expect_true(any(grepl("^dimensions \\(3\\)", out)))
  expect_true(any(grepl("(geography)", out, fixed = TRUE)))
  expect_true(any(grepl("geo_id . type_id . collective_id", out, fixed = TRUE)))
  expect_true(any(grepl("`$footnotes` (10)", out, fixed = TRUE)))
  expect_output(expect_invisible(print(m)), "canivt Parquet metadata")
  # a narrow console cuts the table rows, not the layout
  expect_true(all(nchar(format(m, width = 60), type = "width") <= 60))
})

test_that("ivt_metadata() prints as a summary and stays a list", {
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  m <- ivt_metadata(f)
  expect_s3_class(m, "ivt_metadata")
  expect_true(is.list(m))
  expect_identical(m$dimension_counts, c(14L, 16L, 2L))
  out <- format(m, width = 80)
  expect_true(all(nchar(out, type = "width") <= 80))
  expect_match(out[1], "98100044", fixed = TRUE)
  ti <- paste(trimws(sub("^title +", "", out[2:4])), collapse = " ")
  expect_identical(ti, m$title_en)
  expect_true(any(grepl("14 x 16 x 2 = 448 cells", out, fixed = TRUE)))
  expect_true(any(grepl("Country (1), Province or territory", out, fixed = TRUE)))
  expect_true(any(grepl("Total - Type of collective dwelling; Health care", out, fixed = TRUE)))
  expect_false(any(grepl("first members", format(m, max_members = 0), fixed = TRUE)))
  expect_output(expect_invisible(print(m)), "IVT metadata")
  # read_ivt()'s metadata is the same list, unclassed, plus what only the
  # cells can say (`has_data`)
  full <- read_ivt(f)$metadata
  expect_null(oldClass(full))
  full$geographies$has_data <- NULL
  expect_identical(unclass(m), full)
})

test_that("zstd is written at level 9 unless the caller says otherwise", {
  skip_if_not_installed("arrow")
  skip_if_not(arrow::codec_is_available("zstd"))
  expect_identical(ivt_parquet_args()$compression_level, 9L)
  expect_identical(ivt_parquet_args(compression_level = 3)$compression_level, 3)
  a <- ivt_parquet_args(compression = "snappy")
  expect_identical(a[["compression"]], "snappy")
  expect_null(a[["compression_level"]])
})

test_that("rows are sorted by the keys, and a table without keys is left alone", {
  td <- tibble::tibble(geo_id = rep(1:3, times = 4), k = rep(4:1, each = 3),
                       value = as.numeric(1:12))
  s <- ivt_rows_sorted(td, c("geo_id", "k"))
  expect_identical(s$geo_id, rep(1:3, each = 4))
  expect_identical(s$k, rep(1:4, times = 3))
  expect_identical(ivt_rows_sorted(td, NULL), td)
  expect_identical(ivt_rows_sorted(s, c("geo_id", "k")), s)
})

test_that("the sort keys are the geography, then the large data dimensions, then the rest", {
  x <- read_ivt(system.file("extdata", "98100044.ivt", package = "canivt"))
  k <- ivt_parquet_sort_keys(ivt_slot_meta(x))
  n <- vapply(Filter(function(d) !isTRUE(d$is_geography), x$metadata$dimensions),
              function(d) d$count, 0)
  expect_identical(k[[1]], "geo_id")
  expect_length(k, length(n) + 1L)
  o <- tempfile(fileext = ".parquet"); on.exit(unlink(o), add = TRUE)
  ivt_write_parquet(x, o)
  d <- as.data.frame(arrow::read_parquet(o))
  expect_true(all(k %in% names(d)))
  expect_false(is.unsorted(do.call(order, unname(d[k]))))
  expect_identical(ivt_dim_sort_order(c(3, 300, 12, 929, 300, 255)),
                   c(4L, 2L, 5L, 1L, 3L, 6L))
  expect_identical(ivt_dim_sort_order(c(11, 28, 3)), 1:3)
  x$cells$geo <- NULL
  expect_null(ivt_parquet_sort_keys(x))
})

test_that("the sorting pass of a streamed file equals a stable sort of the table", {
  skip_if_not_installed("arrow")
  set.seed(1)
  n <- 5000L
  td <- tibble::tibble(geo_id = sample.int(40L, n, replace = TRUE),
                       geo_name = paste("place", geo_id), k = seq_len(n),
                       value = stats::runif(n),
                       symbol = factor(sample(c("x", "F", NA), n, replace = TRUE)))
  p <- tempfile(fileext = ".parquet")
  on.exit(unlink(p), add = TRUE)
  sink <- ivt_sink_open(p, "parquet")
  for (i in 1:5)
    ivt_sink_write(sink, td[(i - 1L) * 1000L + 1:1000, ],
                   kv = if (i == 1L) list(canivt = "{\"layout\":1}"))
  ivt_sink_close(sink)
  ivt_parquet_resort(p, c("geo_id", "k"), 700)
  back <- arrow::read_parquet(p)
  expect_identical(as.data.frame(back),
                   as.data.frame(td[order(td$geo_id, td$k), ]))
  expect_gt(arrow::ParquetFileReader$create(p)$num_row_groups, 5L)
  expect_identical(arrow::open_dataset(p)$schema$metadata$canivt, "{\"layout\":1}")
  expect_false(file.exists(paste0(p, ".unsorted")))
})

test_that("id columns are written plain, labels dictionary-encoded, on both write paths", {
  skip_if_not_installed("arrow")
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  a <- tempfile(fileext = ".parquet"); b <- tempfile(fileext = ".parquet")
  on.exit(unlink(c(a, b)), add = TRUE)
  ivt_write_parquet(read_ivt(f), a)
  ivt_write_parquet(f, b)
  expect_identical(arrow::read_parquet(a), arrow::read_parquet(b))
  expect_identical(file.size(a), file.size(b))
  td <- tibble::tibble(geo_id = 1:3, name = c("a", "b", "c"), value = c(1, 2, 3))
  expect_identical(ivt_parquet_dict(td, list())$use_dictionary,
                   c(geo_id = FALSE, name = TRUE, value = TRUE))
  expect_identical(ivt_parquet_dict(arrow::as_arrow_table(td), list())$use_dictionary,
                   c(geo_id = FALSE, name = TRUE, value = TRUE))
  expect_false(ivt_parquet_dict(td, list(use_dictionary = FALSE))$use_dictionary)
})

test_that("statistics are written for the filter columns only", {
  td <- tibble::tibble(geo_id = 1:3, geo_uid = c("a", "b", "c"), geo_name = geo_uid,
                       geo_name_fr = geo_uid, geo_level = geo_uid, geo_sort = 1:3,
                       geo_zone = geo_uid, geo_zone_id = 1:3, age = geo_uid,
                       age_id = 1:3, value = c(1, 2, 3))
  want <- c(geo_id = TRUE, geo_uid = TRUE, geo_name = TRUE, geo_name_fr = TRUE,
            geo_level = FALSE, geo_sort = FALSE, geo_zone = TRUE, geo_zone_id = FALSE,
            age = TRUE, age_id = FALSE, value = TRUE)
  expect_identical(ivt_parquet_stats(td, list())$write_statistics, want)
  expect_identical(ivt_parquet_stats(arrow::as_arrow_table(td), list())$write_statistics, want)
  expect_null(ivt_parquet_stats(td[-1], list())$write_statistics)
  expect_false(ivt_parquet_stats(td, list(write_statistics = FALSE))$write_statistics)
  f <- system.file("extdata", "98100044.ivt", package = "canivt")
  p <- vapply(1:4, function(i) tempfile(fileext = ".parquet"), "")
  on.exit(unlink(p), add = TRUE)
  ivt_write_parquet(read_ivt(f), p[1]); ivt_write_parquet(f, p[2])
  ivt_write_parquet(f, p[3], write_statistics = TRUE)
  ivt_write_parquet(f, p[4], write_statistics = FALSE)
  s <- file.size(p)
  expect_identical(s[1], s[2])
  expect_lt(s[1], s[3]); expect_gt(s[1], s[4])
  expect_identical(arrow::read_parquet(p[1]), arrow::read_parquet(p[3]))
})
