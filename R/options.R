#' Reader options
#'
#' The settings that change how an `.ivt` file is read, bundled into one object
#' so the readers take a single `options` argument: [read_ivt()],
#' [ivt_write_parquet()] / [ivt_write_csv()] (when handed a file path) and
#' [get_statcan_ivt()].
#'
#' @param quieted_bit How to read an absent cell at the one cell-status bit a
#'   NaN-shaped 8-byte mask word may have lost (see the "Missing values" section
#'   of [read_ivt()]): `"zero"` (default) reads the bit as the file holds it;
#'   `"missing"` reports those cells missing, reason unstated (announced by a
#'   `canivt_status_nan_reassigned` message). Read a table both ways to
#'   compare.
#' @param max_cells The largest published grid `complete = TRUE` will build in
#'   memory. Default `getOption("canivt.max_cells", 1e8)`.
#' @param chunk_cells When a file is converted a slice at a time, how many grid
#'   rows to decode, write and drop at once. Default
#'   `getOption("canivt.chunk_cells", 5e6)`.
#' @param strict If `TRUE`, every fallback read (`canivt_fallback`) and skipped
#'   page is an error instead of a warning. Default
#'   `getOption("canivt.strict", FALSE)`.
#' @return A `canivt_options` object: a list with those four elements.
#' @seealso [read_ivt()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path, options = ivt_options(quieted_bit = "missing"))
#' @export
ivt_options <- function(quieted_bit = c("zero", "missing"),
                        max_cells = getOption("canivt.max_cells", 1e8),
                        chunk_cells = getOption("canivt.chunk_cells", 5e6),
                        strict = getOption("canivt.strict", FALSE)) {
  quieted_bit <- match.arg(quieted_bit)
  num1 <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x) && x > 0
  if (!num1(max_cells))
    cli::cli_abort("{.arg max_cells} must be one positive number.",
                   class = "canivt_bad_option")
  if (!num1(chunk_cells))
    cli::cli_abort("{.arg chunk_cells} must be one positive number.",
                   class = "canivt_bad_option")
  if (!is.logical(strict) || length(strict) != 1L || is.na(strict))
    cli::cli_abort("{.arg strict} must be {.code TRUE} or {.code FALSE}.",
                   class = "canivt_bad_option")
  structure(list(quieted_bit = quieted_bit, max_cells = max_cells,
                 chunk_cells = chunk_cells, strict = strict),
            class = "canivt_options")
}

#' @export
print.canivt_options <- function(x, ...) {
  cat("<canivt reader options>\n")
  for (n in names(x)) cat(sprintf("  %-12s %s\n", n, format(x[[n]])))
  invisible(x)
}

# Put a reader-options object into effect for the rest of the CALLER's frame.
# The decoder reads its settings where it needs them (`ivt_quieted_bit()`,
# `ivt_complete_budget()`, `ivt_chunk_plan()`, `ivt_fallback()`), so a public
# entry point calls this once and nothing has to be threaded through.
# `canivt.quieted_bit` is internal: it is only ever set here.
ivt_local_options <- function(options, envir = parent.frame()) {
  if (!inherits(options, "canivt_options"))
    cli::cli_abort(c("{.arg options} must come from {.fn ivt_options}.",
                     i = "For example {.code options = ivt_options(quieted_bit = \"missing\")}."),
                   class = "canivt_bad_option")
  old <- options(canivt.quieted_bit = options$quieted_bit,
                 canivt.max_cells = options$max_cells,
                 canivt.chunk_cells = options$chunk_cells,
                 canivt.strict = options$strict)
  do.call(on.exit, list(bquote(options(.(old))), add = TRUE), envir = envir)
  invisible(old)
}
