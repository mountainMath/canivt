# The CSV bundle (`ivt_write_csv()` to a `.zip`) and the `unique_labels` option.

sample_ivt <- function() system.file("extdata", "98100044.ivt", package = "canivt")

unzipped <- function(zip) {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  utils::unzip(zip, exdir = d)
  d
}

test_that("the bundle holds the data, the metadata and a README", {
  dir <- withr::local_tempdir()
  x <- read_ivt(sample_ivt())
  out <- ivt_write_csv(x, file.path(dir, "t.zip"))
  expect_true(file.exists(out))
  d <- unzipped(out)
  expect_setequal(
    list.files(d),
    c("README.txt", "data.csv", "columns.csv", "members.csv",
      "geographies.csv", "footnotes.csv", "status_legend.csv",
      "dqf_legend.csv", "table_info.csv", "table_record.csv", "view.csv"))

  data <- utils::read.csv(file.path(d, "data.csv"), check.names = FALSE)
  expect_equal(nrow(data), nrow(x$cells))
  expect_equal(data$value, x$cells$value)
  # ids beside labels, and every column is described
  cols <- utils::read.csv(file.path(d, "columns.csv"))
  expect_equal(cols$column, names(data))
  expect_true(all(c("geo_id", "geo_uid", "type", "type_id") %in% names(data)))

  # every member id of the data resolves in members.csv to the label written
  mem <- utils::read.csv(file.path(d, "members.csv"))
  for (idc in unique(mem$id_column)) {
    m <- mem[mem$id_column == idc, ]
    expect_equal(m$level[match(data[[idc]], m$member_id)],
                 data[[m$column[1L]]])
  }
  geo <- utils::read.csv(file.path(d, "geographies.csv"),
                         colClasses = "character")
  expect_equal(geo$uid[match(data$geo_id, as.integer(geo$member_id))],
               data$geo_uid)

  info <- utils::read.csv(file.path(d, "table_info.csv"))
  val <- function(f) info$value[info$field == f]
  expect_equal(val("source_file_name"), "98100044.ivt")
  expect_equal(val("source_file_md5"), unname(tools::md5sum(sample_ivt())))
  expect_equal(val("bundle_layout"), as.character(IVT_BUNDLE_LAYOUT))
  expect_equal(val("unique_labels"), "TRUE")

  readme <- readLines(file.path(d, "README.txt"))
  for (f in setdiff(list.files(d), "README.txt"))
    expect_true(any(startsWith(readme, f)), info = f)
  expect_true(any(grepl("448 rows", readme, fixed = TRUE)))
})

test_that("a streamed bundle is the in-memory bundle", {
  dir <- withr::local_tempdir()
  a <- unzipped(ivt_write_csv(read_ivt(sample_ivt()), file.path(dir, "a.zip")))
  b <- unzipped(ivt_write_csv(sample_ivt(), file.path(dir, "b.zip")))
  expect_setequal(list.files(a), list.files(b))
  # all but the two files that carry the time of writing
  for (f in setdiff(list.files(a), c("README.txt", "table_info.csv")))
    expect_identical(readLines(file.path(a, f)), readLines(file.path(b, f)),
                     info = f)
})

test_that("a missing value is an empty field in the bundle", {
  dir <- withr::local_tempdir()
  d <- unzipped(ivt_write_csv(read_ivt(sample_ivt()), file.path(dir, "t.zip")))
  l <- readLines(file.path(d, "data.csv"))
  expect_false(any(grepl("(^|,)NA(,|$)", l)))
})

test_that("a store-only table carries its missing cells in the bundle", {
  dir <- withr::local_tempdir()
  x <- read_ivt(sample_ivt(), missing = TRUE, complete = FALSE)
  d <- unzipped(ivt_write_csv(x, file.path(dir, "s.zip")))
  expect_true("missing.csv" %in% list.files(d))
  mis <- utils::read.csv(file.path(d, "missing.csv"))
  expect_equal(nrow(mis), nrow(x$missing))
  data <- utils::read.csv(file.path(d, "data.csv"))
  expect_equal(setdiff(names(data), "value"),
               setdiff(names(mis), c("symbol", "status")))
})

test_that("the path decides between the bundle and the bare table", {
  dir <- withr::local_tempdir()
  x <- read_ivt(sample_ivt())
  bare <- ivt_write_csv(x, file.path(dir, "t.csv"))
  expect_match(bare, "\\.csv\\.gz$")
  expect_equal(names(utils::read.csv(bare)), names(ivt_tidy(x)))
})

test_that("unique_labels = FALSE writes the labels as declared", {
  labs <- c("Total", "  Male", "    0 to 4 years", "  Female", "    0 to 4 years")
  expect_equal(ivt_written_labels(labs),
               c("Total", "Male", "Male > 0 to 4 years", "Female",
                 "Female > 0 to 4 years"))
  expect_equal(ivt_written_labels(labs, unique = FALSE), trimws(labs))
  expect_equal(ivt_written_labels(labs, trim = FALSE), labs)

  # on a table: the option reaches the tidy table, the member levels and the
  # written files, and ids are unaffected
  x <- read_ivt(sample_ivt())
  d <- which(!vapply(x$metadata$dimensions, function(d) isTRUE(d$is_geography), NA))[1L]
  x$metadata$dimensions[[d]]$members[3L] <- x$metadata$dimensions[[d]]$members[2L]
  dup <- trimws(x$metadata$dimensions[[d]]$members[2L])
  u <- ivt_tidy(x); n <- ivt_tidy(x, unique_labels = FALSE)
  # made unique, neither member keeps the shared name; as declared, both do
  expect_equal(sum(u$type == dup), 0L)
  expect_equal(length(unique(u$type)), length(unique(u$type_id <- x$cells[[2L]])))
  expect_equal(sum(n$type == dup), sum(x$cells[[2L]] %in% 2:3))
  expect_equal(sum(ivt_members(x, unique_labels = FALSE)$level == dup), 2L)
  expect_false(anyDuplicated(ivt_members(x)$level[ivt_members(x)$column == "type"]) > 0L)

  dir <- withr::local_tempdir()
  z <- unzipped(ivt_write_csv(x, file.path(dir, "n.zip"), unique_labels = FALSE))
  data <- utils::read.csv(file.path(z, "data.csv"))
  expect_equal(data$type, n$type)
  info <- utils::read.csv(file.path(z, "table_info.csv"))
  expect_equal(info$value[info$field == "unique_labels"], "FALSE")

  skip_if_not_installed("arrow"); skip_if_not_installed("jsonlite")
  p <- ivt_write_parquet(x, file.path(dir, "n.parquet"), unique_labels = FALSE)
  expect_equal(as.data.frame(arrow::read_parquet(p))$type, n$type)
  expect_false(ivt_parquet_metadata(p)$unique_labels)
})
