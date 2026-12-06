#' canivt cache directories
#'
#' canivt has two caches, each set by an option or by the matching
#' environment variable (read when the package loads):
#'
#' - **`ivt`** -- downloaded `.ivt` files: option `canivt.ivt_cache`,
#'   variable `CANIVT_IVT_CACHE`;
#' - **`data`** -- decoded Parquet files and the catalogues: option
#'   `canivt.data_cache`, variable `CANIVT_DATA_CACHE`.
#'
#' An unset cache is a folder under [tempdir()], gone when the session ends.
#' Set one with `options(canivt.data_cache = "~/canivt-cache")` or, in
#' `.Renviron`, `CANIVT_DATA_CACHE=~/canivt-cache`.
#'
#' @param which Which cache to resolve: `"ivt"` (raw downloads) or `"data"`
#'   (parsed Parquet + metadata).
#' @param create Create the directory if it does not exist? Default `TRUE`.
#' @return The cache directory path (a `tempdir()` subfolder when the option is
#'   unset).
#' @examples
#' # With no option set, the cache resolves to a per-session tempdir folder.
#' ivt_cache_dir("data", create = FALSE)
#' @export
ivt_cache_dir <- function(which = c("ivt", "data"), create = TRUE) {
  which <- match.arg(which)
  opt <- getOption(IVT_CACHE_OPTIONS[[which]])
  dir <- if (!is.null(opt) && nzchar(opt)) {
    path.expand(opt)
  } else {
    file.path(tempdir(), paste0("canivt_", which, "_cache"))
  }
  if (isTRUE(create)) dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  normalizePath(dir, winslash = "/", mustWork = FALSE)
}

# Option name for each cache, and the environment variable that seeds it.
IVT_CACHE_OPTIONS <- c(ivt = "canivt.ivt_cache", data = "canivt.data_cache")
IVT_CACHE_ENVVARS <- c(canivt.ivt_cache = "CANIVT_IVT_CACHE",
                       canivt.data_cache = "CANIVT_DATA_CACHE")

# TRUE when a cache is backed by a user-set option (persistent), FALSE when it
# falls back to tempdir().
ivt_cache_is_set <- function(which) {
  opt <- getOption(IVT_CACHE_OPTIONS[[which]])
  !is.null(opt) && nzchar(opt)
}
