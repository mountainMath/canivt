# Data-dimension column slugs (codebook-f2.R). Pure unit tests -- no sample
# file needed.

test_that("ivt_dim_slug takes the lower-cased leading word, else dim<i>", {
  expect_equal(ivt_dim_slug("Marital status", 2L), "marital")
  expect_equal(ivt_dim_slug("Age (in single years)", 3L), "age")
  expect_equal(ivt_dim_slug("2021 Household Income (3)", 4L), "household")
  expect_equal(ivt_dim_slug("(!!)", 5L), "dim5")
  expect_equal(ivt_dim_slug(NA_character_, 6L), "dim6")
})

test_that("slugs are unique against the reserved output columns geo/value", {
  # `ivt_decode()` assigns "geo" to the geography column and appends "value";
  # a dimension slugging to either ("Value of dwelling" is a real census
  # dimension) must not collide -- the value column would silently overwrite
  # the member-id column and ivt_f2_tidy() would drop the dimension.
  s <- ivt_dim_slugs(c("Value of dwelling", "Tenure"), idx = c(2L, 3L))
  expect_equal(s, c("value1", "tenure"))
  s <- ivt_dim_slugs(c("Geo classification", "Age"), idx = c(2L, 3L))
  expect_equal(s, c("geo1", "age"))
  # ... and against each other, as before
  s <- ivt_dim_slugs(c("Age of maintainer", "Age at immigration"), idx = c(2L, 3L))
  expect_equal(s, c("age", "age1"))
  # non-colliding slugs are untouched
  s <- ivt_dim_slugs(c("Tenure", "Statistics"), idx = c(2L, 3L))
  expect_equal(s, c("tenure", "statistics"))
})

test_that("ivt_parse_geo_label() splits the common combined labels", {
  x <- ivt_parse_geo_label(c("Vancouver (5915022) CY 00000",
                             "East Kootenay, RD (5901)",
                             "  Canada [000000000]",
                             "3520 - Toronto Division",
                             "Atlantic provinces", NA))
  expect_identical(x$geo_uid, c("5915022", "5901", "000000000", "3520", NA, NA))
  expect_identical(x$name, c("Vancouver", "East Kootenay, RD", "Canada",
                             "Toronto Division", "Atlantic provinces", NA))
  expect_identical(x$type, c("CY", "RD", NA, NA, NA, NA))
  expect_identical(x$flag[1], "00000")
  expect_identical(x$matched, c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE))
  expect_identical(x$label[3], "  Canada [000000000]")
  expect_identical(nrow(ivt_parse_geo_label(character(0))), 0L)
})
