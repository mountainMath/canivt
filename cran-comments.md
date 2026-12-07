## Submission

This is a new submission (0.6.0). The package has not previously been
published on CRAN.

## Test environments

* local: macOS (aarch64-apple-darwin23), R 4.6.2, `R CMD check --as-cran`
* win-builder: R-devel
* GitHub Actions: macOS (release), Windows (release), Ubuntu (devel, release,
  oldrel-1)
* R-hub: linux, windows, macos

## R CMD check results

0 errors | 0 warnings | 1 note

* New submission.

## Notes for reviewers

* The package reads data tables in the `.ivt` file format, most of them
  published by Statistics Canada. A small
  sample table (`inst/extdata/98100044.ivt`) is bundled, so the core examples,
  the tests and the vignettes run without network access.
* Examples that download are in `\donttest{}`. Every function that uses the
  network fails gracefully: a warning and an invisible `NULL` when the
  resource is unavailable.
* Two examples (`statcan_ivt_years()`, `statcan_ivt_download()`) read a host
  that sits behind a browser check, which the suggested package
  'safeconduct' passes by driving a Chrome browser. So that a check never
  opens a browser, they run only in an interactive session (`@examplesIf
  interactive()`). Without 'safeconduct' or without a browser these functions
  also return `NULL` with a warning.
* The two 'Borealis' examples need a user's own API key; they run only where
  the `BOREALIS_DATAVERSE_KEY` environment variable is set (`@examplesIf`).
* The data is published by Statistics Canada under its Open Licence, noted in
  the DESCRIPTION.
