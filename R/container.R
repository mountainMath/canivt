#' IVT container: the page-directory anchor
#'
#' The unified decoder (`decode.R`) addresses the page directory positionally:
#' entry `k` is at `ivt_idx0(raw) + 8 * k`, with `k` computed from
#' descriptor-derived strides (`ivt_layout()`). The base and the directory's
#' declared length both come from the header slot table (`slots.R`).
#'
#' @keywords internal
#' @noRd
NULL

# Byte offset of page-directory entry 0, or NA when the file's slot table does
# not declare a page directory this reader can address (`ivt_page_dir()`). There
# is no fallback: the pointer is the file's own, so a base that is not there is
# an unsupported file -- the gate refuses it -- never a reason to go looking.
ivt_idx0 <- function(raw) {
  pd <- ivt_page_dir(raw)
  if (is.null(pd)) NA_integer_ else pd$base
}

# How many entry slots the page directory holds, as declared (NA when unknown).
ivt_dir_n <- function(raw) {
  pd <- ivt_page_dir(raw)
  if (is.null(pd)) NA_integer_ else pd$n
}
