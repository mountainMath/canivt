# Member-level context for the tidy/Parquet output: the full member list of
# every labelled column, in codebook member-ordinal order, so collected data can
# be converted into factors whose levels keep even the members that were
# filtered out of the rows.

#' Member levels of an IVT table
#'
#' One row per member of every **data** dimension, in the file's member
#' order. [collect_ivt()] uses it to turn dimension columns into factors
#' whose levels cover all members, and [ivt_write_parquet()] stores it in the
#' Parquet's metadata.
#'
#' Geography is not included: it is an identifier to join on (`geo_uid`), not
#' a category. Its members are `metadata$geographies`.
#'
#' @param x An `ivt` object from [read_ivt()].
#' @param trim_labels,dim_names,language As for [ivt_tidy()], whose output
#'   the levels are joined to. Both languages' labels are always returned;
#'   `language` only sets the language of `column` under
#'   `dim_names = "label"`.
#' @param unique_labels As for [ivt_tidy()]: `TRUE` (default) makes `level`
#'   unique within its dimension, `FALSE` gives the label as the file declares
#'   it, trimmed.
#' @return A tibble:
#'   * `column`, `dimension`, `dimension_fr` -- the tidy column name and the
#'     dimension's name;
#'   * `member_id` (1-based, StatCan's member id) and `ordinal`;
#'   * `label` -- the member name as the file declares it, indentation
#'     included; `level` / `level_fr` -- the label as [ivt_tidy()] writes it:
#'     trimmed and made unique within the dimension (a shared name is
#'     qualified by its ancestors, `"Male > 0 to 4 years"`, then by its
#'     member id);
#'   * `depth`, `parent_id` -- the hierarchy the label indentation implies;
#'   * `description`, `description_fr` -- the member's own text, such as an
#'     indicator's definition;
#'   * `decimals`, `sort`, `order` -- the file's display decimals and ranks
#'     for the member, verbatim (values are never rounded);
#'   * `attr_<name>` -- any further text column the dimension declares, such
#'     as a classification code or a unit of measure.
#'
#'   A column is `NA` where the file declares nothing for it.
#' @seealso [collect_ivt()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' ivt_members(ivt)
#' @export
ivt_members <- function(x, trim_labels = TRUE, dim_names = c("slug", "label"),
                        language = "en", unique_labels = TRUE) {
  stopifnot(inherits(x, "ivt"))
  dim_names <- match.arg(dim_names)
  langs <- x$metadata$languages
  ivt_lang_declare(
    ivt_members_impl(ivt_slot_meta(x), trim_labels, dim_names,
                     ivt_norm_lang(language, langs), unique_labels), langs)
}

# `ivt_members()` under the language slots (lang.R): `x`'s metadata and
# `language` are slots, and so are the `_fr` columns of the result.
ivt_members_impl <- function(x, trim_labels = TRUE, dim_names = "slug",
                             language = "en", unique_labels = TRUE) {
  meta <- x$metadata
  # the levels are the labels as `ivt_tidy()` writes them: trimmed and, by
  # default, made unique (`ivt_unique_labels()`), so every member is its own
  # factor level
  lev <- function(v) ivt_written_labels(v, trim_labels, unique_labels)
  out <- list()
  # data dimensions: the cells' data columns line up with the non-geography
  # dimensions in declaration order (the same positional match ivt_f2_tidy uses)
  datacols <- setdiff(names(x$cells), c("geo", "value"))
  colnm <- ivt_data_colnames(datacols, meta, dim_names, language)
  data_dims <- Filter(function(d) !d$is_geography, meta$dimensions)
  # French level, aligned to the English member vector `v` (NA when unavailable)
  fr_level <- function(v, fr) {
    if (is.null(fr) || length(fr) != length(v)) rep(NA_character_, length(v))
    else lev(fr)
  }
  # per-member description text (the `_Description` indicator definition), aligned to
  # `v`; NA when the dimension carries none (so most columns/tables get an all-NA
  # column that leaves existing outputs unchanged)
  desc_col <- function(v, desc) {
    if (is.null(desc) || length(desc) != length(v)) rep(NA_character_, length(v))
    else desc
  }
  # the dictionary's numeric member columns (`_Decimals`, `_Sort`), NA where
  # the dimension declares none
  num_col <- function(v, x) {
    if (is.null(x) || length(x) != length(v)) rep(NA_integer_, length(v))
    else as.integer(x)
  }
  for (j in seq_along(datacols)) {
    if (j > length(data_dims)) break
    d <- data_dims[[j]]
    if (is.null(d$members)) next                 # unlabelled: nothing to level
    ord <- d$ordinal
    if (is.null(ord) || length(ord) != length(d$members))
      ord <- seq_along(d$members)
    out[[length(out) + 1L]] <- tibble::tibble(
      column = colnm[j], dimension = d$name,
      dimension_fr = if (is.null(d$name_fr)) NA_character_ else d$name_fr,
      member_id = seq_along(d$members), ordinal = as.integer(ord),
      label = d$members, level = lev(d$members),
      level_fr = fr_level(d$members, d$members_fr),
      depth = ivt_label_depth(d$members),
      parent_id = ivt_label_parent(d$members),
      description = desc_col(d$members, d$description),
      description_fr = desc_col(d$members, d$description_fr),
      decimals = num_col(d$members, d$decimals),
      sort = num_col(d$members, d$sort),
      order = num_col(d$members, d$order))
    # the dimension's other declared text columns, `attr_<field name>`
    for (a in names(d$attributes)) {
      v <- d$attributes[[a]]
      if (length(v) == length(d$members))
        out[[length(out)]][[paste0("attr_", a)]] <- as.character(v)
    }
  }
  # Geography is deliberately NOT levelled here. It is an identity axis, not a
  # category: `geo_uid` is the language-neutral join key, the member list runs to
  # tens of thousands on the big tables (it was 99.7% of this table and of the
  # `_members.parquet` sidecar), and its ordinal is a hierarchy traversal rather
  # than the analytic order that makes a data dimension worth factorizing. The
  # per-member geography context lives in `metadata$geographies` -- including the
  # label hierarchy as `geo_depth`/`geo_parent_id`, one row per geography instead
  # of one per geography per geo column.
  if (!length(out)) return(tibble::tibble(
    column = character(0), dimension = character(0), dimension_fr = character(0),
    member_id = integer(0), ordinal = integer(0), label = character(0),
    level = character(0), level_fr = character(0), depth = integer(0),
    parent_id = integer(0), description = character(0),
    description_fr = character(0), decimals = integer(0), sort = integer(0),
    order = integer(0)))
  # dimensions differ in the attribute columns they declare: NA elsewhere
  cols <- unique(unlist(lapply(out, names)))
  out <- lapply(out, function(o) {
    for (a in setdiff(cols, names(o))) o[[a]] <- NA_character_
    o[cols]
  })
  do.call(rbind, out)
}

#' Collect IVT data with dimension columns as factors
#'
#' Like `dplyr::collect()`, but each dimension column becomes a factor whose
#' levels are the table's full member list in the file's order: members
#' filtered out of the rows stay visible as levels, and members sort as
#' StatCan orders them. Geography columns stay character (see
#' [ivt_members()]).
#'
#' @param x An `ivt` object from [read_ivt()], the Arrow connection
#'   [get_statcan_ivt()] returns (or a `dplyr` query on it), or the path of a
#'   Parquet written by [ivt_write_parquet()], labelled or integer-id.
#' @param members A level table from [ivt_members()]. Default: the one `x`
#'   carries (its `members` attribute or the Parquet's metadata).
#' @param dim_names Name the data-dimension columns by slug (`"slug"`,
#'   default) or by full dimension name (`"label"`), as in [ivt_tidy()].
#' @param language Language of the factor levels: `"en"`, `"fr"` or the
#'   code of the table's own second language (see [ivt_tidy()]). `NULL`
#'   (default) is `"en"` for an `ivt` object and the language the Parquet was
#'   written in otherwise ([ivt_parquet_language()]).
#' @param ... For `ivt` objects, passed to [ivt_tidy()].
#' @return A tibble with the dimension columns as factors. It keeps the member
#'   table as its `members` attribute, so [label_ivt_columns()] still applies.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' df <- collect_ivt(ivt)
#' # data-dimension columns become factors whose levels are the full member list
#' fac <- names(df)[vapply(df, is.factor, logical(1))]
#' head(levels(df[[fac[1]]]))
#' @export
collect_ivt <- function(x, members = NULL,
                        dim_names = c("slug", "label"), language = NULL, ...) {
  dim_names <- match.arg(dim_names)
  # auto-detect the language: "en" for ivt objects, else the file-name marker.
  if (is.null(language))
    language <- if (inherits(x, "ivt")) "en" else ivt_parquet_language(x)
  if (inherits(x, "ivt")) {
    if (is.null(members)) {
      dots <- list(...)
      trim <- if (is.null(dots$trim_labels)) TRUE else isTRUE(dots$trim_labels)
      uniq <- if (is.null(dots$unique_labels)) TRUE else isTRUE(dots$unique_labels)
      members <- ivt_members(x, trim_labels = trim, dim_names = dim_names,
                             language = language, unique_labels = uniq)
    }
    df <- ivt_tidy(x, dim_names = dim_names, language = language, ...)
  } else if (is.character(x) && length(x) == 1L) {
    if (!requireNamespace("arrow", quietly = TRUE)) {
      cli::cli_abort("Package {.pkg arrow} is required to read Parquet.")
    }
    if (is.null(members)) members <- ivt_parquet_members(x)
    df <- tibble::as_tibble(arrow::read_parquet(x))
  } else {
    if (!requireNamespace("dplyr", quietly = TRUE)) {
      cli::cli_abort("Package {.pkg dplyr} is required to collect Arrow queries.")
    }
    if (is.null(members)) members <- ivt_locate_members(x)
    df <- tibble::as_tibble(dplyr::collect(x))
  }
  if (is.null(members)) {
    cli::cli_abort(c(
      "No member-level table found for {.arg x}.",
      i = "Pass {.arg members} (see {.fn ivt_members}), or re-create the
           Parquet (e.g. {.code get_statcan_ivt(..., refresh = TRUE)}) so it
           carries its member table."))
  }
  # An older sidecar may still carry geography rows; drop them once here so the
  # factorizing, the labelling and the attached table all see the same members.
  members <- members[!ivt_legacy_geo_rows(members), , drop = FALSE]
  # the member table says which languages it holds (`level_<code>`); from here
  # on `language` is a slot and the working copy is under slot names
  langs <- ivt_members_langs(members)
  language <- ivt_norm_lang(language, langs)
  declared <- members
  members <- ivt_lang_slots(members, langs)
  df <- ivt_factorize(df, members, language = language)
  # On the ivt path the column names came from ivt_tidy(dim_names = ), which has
  # already applied this; the Arrow / Parquet forms are named by however the
  # Parquet was written, so honour it here instead of silently ignoring it.
  # Renaming after factorizing keeps both the labels and the full member levels.
  if (!inherits(x, "ivt") && dim_names == "label")
    df <- ivt_label_columns_impl(df, members, language)
  # Carry the member table (and the data path it came from) on the result, so
  # label_ivt_columns() and ivt_parquet_language() still work once the data has
  # been collected and the Arrow connection is gone.
  attr(df, "members") <- declared
  p <- ivt_data_path(x)
  if (!is.na(p)) attr(df, "path") <- p
  df
}

# The sidecar path for a data Parquet: <name>_members.parquet next to it. A
# trailing language marker (`_en`/`_fr`) is stripped first, so the English and
# French Parquets of one table (`<key>_en.parquet` / `<key>_fr.parquet`) share a
# single language-neutral sidecar (it carries both `level` and `level_fr`).
ivt_members_path <- function(path) {
  stem <- sub("\\.parquet$", "", path, ignore.case = TRUE)
  stem <- sub(paste0("_(", paste(names(IVT_LANG_IDS), collapse = "|"), "|l[0-9]+)$"),
              "", stem, ignore.case = TRUE)
  paste0(stem, "_members.parquet")
}

#' Get the missing cells of a table
#'
#' The cells the file marks as missing rather than zero, with the reason it
#' states (`symbol` / `status`; `NA` where it states none), from whichever
#' form the table is in. On the published table these are its `is.na(value)`
#' rows; for a store-only table (`complete = FALSE`) they are the only thing
#' that separates a suppressed cell from a zero.
#'
#' @param x An `ivt` object from `read_ivt(missing = TRUE)`, a `.parquet`
#'   path, or the Arrow connection from [get_statcan_ivt()].
#' @return For an `ivt`, its `missing` tibble (member-id coordinates). For a
#'   Parquet, a lazy Arrow query with the coordinates of the data: the rows
#'   without a value, or a store-only table's `_missing.parquet` sidecar.
#'   `NULL` where there is neither.
#' @seealso [read_ivt()], [ivt_tidy_missing()], [ivt_write_parquet()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt_missing(read_ivt(path, missing = TRUE))
#' @export
ivt_missing <- function(x) {
  if (inherits(x, "ivt")) return(x$missing)
  src <- x
  for (i in seq_len(32L)) {
    m <- attr(src, "missing", exact = TRUE)
    if (!is.null(m)) return(m)
    p <- ivt_data_path(src)
    if (!is.na(p)) {
      mp <- ivt_missing_path(p)
      if (file.exists(mp) && requireNamespace("arrow", quietly = TRUE))
        return(tryCatch(arrow::open_dataset(mp), error = function(e) NULL))
      # the published table holds its flagged cells as rows: `value` is NA
      # exactly there
      if (ivt_parquet_layout(p) >= 1L && ivt_parquet_is_complete(p) &&
          requireNamespace("dplyr", quietly = TRUE))
        return(tryCatch({
          ds <- arrow::open_dataset(p)
          dplyr::select(dplyr::filter(ds, is.na(!!as.name("value"))), -"value")
        }, error = function(e) NULL))
    }
    if (is.data.frame(src)) return(NULL)     # no query layers to walk
    nxt <- tryCatch(src$.data, error = function(e) NULL)
    if (is.null(nxt)) break
    src <- nxt
  }
  NULL
}

# The cell-status sidecar path for a data Parquet: <name>_missing.parquet next
# to it. Unlike the member sidecar this KEEPS the language marker
# (`<key>_en_missing.parquet`), because the table is labelled like the data it
# accompanies -- one file per language, not one shared by both.
ivt_missing_path <- function(path) {
  paste0(sub("\\.parquet$", "", path, ignore.case = TRUE), "_missing.parquet")
}

#' Detect the language of an IVT Parquet
#'
#' Reads the language marker (`_en` / `_fr`, or another declared language's
#' code such as `_es`, before `.parquet`) [ivt_write_parquet()] and
#' [get_statcan_ivt()] put in the file name; `"en"` when there is none.
#'
#' @param x A `.parquet` path, an Arrow dataset or a dplyr-on-Arrow query.
#' @return The language code, e.g. `"en"` or `"fr"`.
#' @examples
#' ivt_parquet_language("98-10-0044_fr.parquet")
#' ivt_parquet_language("98-10-0044_en.parquet")
#' @export
ivt_parquet_language <- function(x) {
  path <- ivt_data_path(x)
  if (is.na(path)) return("en")
  fn <- basename(path)
  m <- regmatches(fn, regexec("_([a-z]{2}|l[0-9]+)\\.parquet$", tolower(fn)))[[1L]]
  # a marker is a language code this package knows, or a declared numeric id
  if (length(m) == 2L && (m[2L] %in% names(IVT_LANG_IDS) || grepl("^l[0-9]", m[2L])))
    return(m[2L])
  "en"
}

# Best-effort data-file path for x: the string itself when a path, else the
# `path` attribute (set by get_statcan_ivt()) or the source dataset's single
# file, walking `$.data` down a dplyr-on-Arrow query. NA when none is found.
ivt_data_path <- function(x) {
  if (is.character(x) && length(x) == 1L && !is.na(x)) return(x)
  src <- x
  for (i in seq_len(32L)) {
    p <- attr(src, "path", exact = TRUE)
    if (is.character(p) && length(p) == 1L) return(p)
    # a data frame has no query layers to walk, and `$files` on a tibble warns
    if (is.data.frame(src)) break
    files <- tryCatch(src$files, error = function(e) NULL)
    if (is.character(files) && length(files) == 1L) return(files)
    nxt <- tryCatch(src$.data, error = function(e) NULL)
    if (is.null(nxt)) break
    src <- nxt
  }
  NA_character_
}

# Read a member-level sidecar; NULL when it is absent/unreadable.
ivt_read_members <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path) ||
      !file.exists(path)) return(NULL)
  if (!requireNamespace("arrow", quietly = TRUE)) return(NULL)
  tryCatch(tibble::as_tibble(arrow::read_parquet(path)),
           error = function(e) NULL)
}

# Locate the member-level table for an Arrow dataset / dplyr-on-Arrow query: an
# attached `members` attribute, a `path` attribute pointing at the data Parquet
# (both set by get_statcan_ivt()), walking `$.data` down through query layers to
# the source dataset, whose file list is the last resort.
# The member table of a data Parquet: the one the file carries in its own
# metadata (the single-file layout), else the `_members.parquet` sidecar an
# older canivt wrote beside it.
ivt_parquet_members <- function(path) {
  m <- ivt_members_from_parquet(path)
  if (!is.null(m)) return(m)
  ivt_read_members(ivt_members_path(path))
}

ivt_locate_members <- function(x) {
  src <- x
  for (i in seq_len(32L)) {
    m <- attr(src, "members", exact = TRUE)
    if (!is.null(m)) return(m)
    p <- attr(src, "path", exact = TRUE)
    if (!is.null(p)) {
      m <- ivt_parquet_members(p)
      if (!is.null(m)) return(m)
    }
    if (is.data.frame(src)) return(NULL)   # no query layers to walk
    nxt <- tryCatch(src$.data, error = function(e) NULL)
    if (is.null(nxt)) break
    src <- nxt
  }
  files <- tryCatch(src$files, error = function(e) NULL)
  if (is.character(files) && length(files) == 1L) {
    return(ivt_parquet_members(files))
  }
  NULL
}

#' Relabel slug data columns with their full dimension names
#'
#' Renames slug-named data-dimension columns (`age`, `tenure`, ...) to the
#' full dimension name. On an Arrow dataset or query this is lazy. It works
#' before or after [collect_ivt()], and `collect_ivt(dim_names = "label")`
#' does both in one call. Geography columns and columns it has no name for
#' are left alone.
#'
#' @param x An Arrow dataset, a dplyr-on-Arrow query, or a data frame.
#' @param members A level table from [ivt_members()]. Default: the one `x`
#'   carries (its `members` attribute or the Parquet's metadata).
#' @param language `"en"`, `"fr"` or the code of the table's own second
#'   language. `NULL` (default) is the language the
#'   Parquet was written in ([ivt_parquet_language()]).
#' @return `x` with its data-dimension columns renamed.
#' @seealso [collect_ivt()], [ivt_parquet_language()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' if (requireNamespace("dplyr", quietly = TRUE)) {
#'   df <- ivt_tidy(ivt, labels = FALSE)          # slug-named columns
#'   labelled <- label_ivt_columns(df, members = ivt_members(ivt))
#'   names(labelled)
#' }
#' @export
label_ivt_columns <- function(x, members = NULL, language = NULL) {
  if (!requireNamespace("dplyr", quietly = TRUE)) {
    cli::cli_abort("Package {.pkg dplyr} is required to rename columns.")
  }
  if (is.null(language)) language <- ivt_parquet_language(x)
  if (is.null(members)) {
    members <- if (is.character(x) && length(x) == 1L)
      ivt_parquet_members(x) else ivt_locate_members(x)
  }
  if (is.null(members)) {
    cli::cli_abort(c(
      "No member-level table found for {.arg x}.",
      i = "Pass {.arg members} (see {.fn ivt_members}), or write the Parquet with
           {.fn ivt_write_parquet}, which carries its member table."))
  }
  langs <- ivt_members_langs(members)
  ivt_label_columns_impl(x, ivt_lang_slots(members, langs),
                         ivt_norm_lang(language, langs))
}

# `label_ivt_columns()` with the member table and `language` under the
# language slots (lang.R).
ivt_label_columns_impl <- function(x, members, language) {
  # slug -> full label, one row per data-dimension column
  md <- members[!ivt_legacy_geo_rows(members) & !is.na(members$column), ,
                drop = FALSE]
  md <- md[!duplicated(md$column), , drop = FALSE]
  lab <- if (language == "fr" && "dimension_fr" %in% names(md))
    ifelse(!is.na(md$dimension_fr) & nzchar(md$dimension_fr),
           md$dimension_fr, md$dimension)
  else md$dimension
  cols <- ivt_colnames(x)
  keep <- md$column %in% cols & md$column != lab & !is.na(lab) & nzchar(lab)
  if (!any(keep)) return(x)
  nv <- stats::setNames(md$column[keep], make.unique(lab[keep]))   # new = old
  out <- dplyr::rename(x, !!!nv)
  # keep the lookup attributes collect_ivt attached, so the labelled result is
  # no less self-describing than the one it was made from
  if (is.data.frame(out)) {
    for (a in c("members", "path")) {
      v <- attr(x, a, exact = TRUE)
      if (!is.null(v) && is.null(attr(out, a, exact = TRUE))) attr(out, a) <- v
    }
  }
  out
}

# Column names of x (Arrow dataset / query / data frame), or character(0).
ivt_colnames <- function(x) {
  n <- tryCatch(names(x), error = function(e) NULL)
  if (is.null(n)) n <- tryCatch(colnames(x), error = function(e) NULL)
  if (is.null(n)) character(0) else n
}

# Map each member-table `column` onto the column that actually carries it in
# `cols`. The member table records the name the data was written with (the
# structural slug, or the full label when written with `dim_names = "label"`),
# so that is the primary key. But a table that has been through
# label_ivt_columns() carries the full dimension label instead -- and the member
# table records that too, in `dimension`/`dimension_fr`, which makes the mapping
# recoverable from the metadata rather than from the column name alone. Label
# matches only claim columns no slug matched, so a dimension whose label happens
# to equal another dimension's slug cannot steal it. Unmatched entries map to NA.
ivt_member_col_map <- function(members, cols, language = "en") {
  slugs <- unique(members$column)
  out <- stats::setNames(rep(NA_character_, length(slugs)), slugs)
  if (!length(slugs)) return(out)
  first <- match(slugs, members$column)
  dimen <- members$dimension[first]
  dimfr <- if ("dimension_fr" %in% names(members)) members$dimension_fr[first]
           else rep(NA_character_, length(slugs))
  # pass 1: the name the data was written with
  hit <- slugs %in% cols
  out[hit] <- slugs[hit]
  # pass 2: the full dimension label, in the same make.unique() form
  # label_ivt_columns() writes it (uniquified over the data columns only, in
  # member-table order), then the bare EN/FR names as a last resort
  is_geo <- ivt_legacy_geo_rows(data.frame(column = slugs, dimension = dimen))
  lab <- if (language == "fr")
    ifelse(!is.na(dimfr) & nzchar(dimfr), dimfr, dimen) else dimen
  uni <- rep(NA_character_, length(slugs))
  d <- which(!is_geo)
  if (length(d)) uni[d] <- make.unique(lab[d])
  for (i in which(!hit & !is_geo)) {
    cand <- unique(c(uni[i], lab[i], dimen[i], dimfr[i]))
    cand <- cand[!is.na(cand) & nzchar(cand) & cand %in% cols & !cand %in% out]
    if (length(cand)) out[i] <- cand[1L]
  }
  out
}

# The geography rows an older `_members.parquet` still carries: the member
# table once levelled the geography columns too, as dimension "Geography" with
# `column` one of the four below. Both are tested, because "Geography" alone is
# also the name of an ordinary data dimension on a table that declares no
# geography (its column is the dimension's slug, never a `geo_*` name).
ivt_legacy_geo_rows <- function(members)
  !is.na(members$dimension) & members$dimension == "Geography" &
    !is.na(members$column) &
    members$column %in% c("geo_label", "geo_name", "geo_uid", "geo_level")

# Convert the columns listed in `members` into factors. Levels are the full
# member list in (ordinal, member_id) order; duplicate levels (e.g. identical
# labels at different hierarchy depths after trimming) collapse onto the first.
# Numeric columns are the compact member-id table (`labels = FALSE`) and are
# mapped to their labels while converting; the integer `geo` key has no level
# rows (the geography levels live on geo_label/geo_name/geo_uid/geo_level) and
# is left as is. `language = "fr"` uses the French `level_fr` where the column
# has one (per column, so a column with no French copy -- which the tidy output
# also left English -- keeps its English levels).
ivt_factorize <- function(df, members, language = "en") {
  # Geography is never levelled (see ivt_members()). The filter stays because a
  # `_members.parquet` written by an older version still carries geography rows,
  # and an existing cache must not start factorizing `geo_uid` behind the user.
  members <- members[!ivt_legacy_geo_rows(members), , drop = FALSE]
  has_fr <- language == "fr" && "level_fr" %in% names(members)
  colmap <- ivt_member_col_map(members, names(df), language = language)
  for (col in unique(members$column)) {
    target <- colmap[[col]]
    if (is.na(target)) next
    m <- members[members$column == col, , drop = FALSE]
    m <- m[order(m$ordinal, m$member_id), , drop = FALSE]
    lev <- if (has_fr && !all(is.na(m$level_fr))) m$level_fr else m$level
    lvls <- unique(lev)
    lvls <- lvls[!is.na(lvls)]         # e.g. undecodable geo_name code partials
    orig <- df[[target]]
    v <- if (is.numeric(orig)) lev[match(orig, m$member_id)] else orig
    f <- factor(v, levels = lvls)
    dropped <- sum(!is.na(orig) & is.na(f))
    if (dropped > 0L) {
      cli::cli_warn(paste(
        "{dropped} value{?s} in column {.field {target}} matched no member level",
        "and became NA (were the data and the member table written with",
        "different {.arg trim_labels}?)."))
    }
    df[[target]] <- f
  }
  df
}
