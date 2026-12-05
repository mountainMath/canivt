# Master-directory entry 8 is `04 01 <ndim>` + one u32 per dimension: the entry
# number, in that dimension's own directory, of its name-record block
# (`81 02 <n languages> 00 56 00`). The name records are read through it.

test_that("the name index names every dimension's name-record block", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  ne <- ivt_f2_name_entries(raw)
  d <- ivt_f2_descriptor(raw)
  expect_equal(nrow(ne), length(d$dims))
  for (k in seq_len(nrow(ne))) {
    dir <- ivt_slot_dir(raw, IVT_SLOT_DIM0 + k - 1L)
    expect_equal(unname(dir[ne$entry[k] + 1L, "off"]), ne$off[k])
    nr <- ivt_f2_namerec(raw, ne$off[k], ne$off[k] + ne$len[k])
    expect_s3_class(nr, "data.frame")
    # the row the readers use is the declared one
    expect_equal(ivt_f2_dir_marker_entry(raw, NA_character_, ivt_f2_dim_dir(raw, k)),
                 which(ivt_f2_dim_dir(raw, k)[, "off"] == ne$off[k]))
  }
})

test_that("the name index declines anything but an exact, well-aimed list", {
  p <- system.file("extdata", "98100044.ivt", package = "canivt")
  skip_if(p == "", "bundled sample not installed")
  raw <- readBin(p, "raw", n = file.info(p)$size)
  md <- ivt_slot_dir(raw, IVT_SLOT_MASTER)
  off <- md[IVT_MASTER_NAMES + 1L, "off"]
  bad <- raw; bad[off + 1L] <- as.raw(0x81)             # not a `04 01` list
  expect_null(ivt_f2_name_entries(bad))
  bad <- raw; bad[off + 5L] <- as.raw(0)                # dimension 1 -> entry 0,
  expect_null(ivt_f2_name_entries(bad))                 # the field dictionary
  bad <- raw; bad[off + 5L] <- as.raw(1)                # -> the `Code` index
  expect_null(ivt_f2_name_entries(bad))
  bad <- raw; bad[off + 3L] <- as.raw(as.integer(raw[off + 3L]) + 1L)  # count off
  expect_null(ivt_f2_name_entries(bad))
})
