# Identify the Beyond 20/20 container family from the raw bytes. Both families
# share the `04 00 20 00` signature; they differ in how page directories are
# stored. Returns 1 (per-geography directories at a fixed stride, e.g. 98-10-0241),
# 2 (single contiguous directory, e.g. 98-10-0023), or NA when unrecognised.
ivt_family <- function(raw) {
  if (length(raw) < 8L) return(NA_integer_)
  # Byte 0 is a container-generation tag: `04` is the modern census/custom
  # lineage, `02` the older survey products (Health Statistics 1999, Census of
  # Agriculture 1996, Small Area Business 1996) -- same header field layout and
  # page/value model, a different descriptor bounding (no FACET04) handled in
  # `ivt_f2_descriptor()`. The three trailing signature bytes (`00 20 00`) are
  # shared; `ivt_f2_decodable()` still gates alien files.
  if (!identical(as.integer(raw[2:4]), c(0L, 32L, 0L)) ||
      !as.integer(raw[1L]) %in% c(2L, 4L)) return(NA_integer_)
  # The cell decode is unified (see decode.R); `family` now only selects the
  # metadata path. The two differ in *which dimension straddles* the 2048-bit page
  # boundary: when the data dimensions alone overflow it a data dimension
  # straddles and geography is paged per-geography (the "family 1" metadata:
  # geography names via the inline codebook); when they fit, geography itself
  # straddles (`geo_in_page`, possibly trivially -- ipc can exceed the geography
  # count, e.g. the one-page 98-10-0044) and packs several geographies per page
  # (the "family 2" metadata: DGUIDs + descriptor-driven members).
  # `ivt_f2_decodable()` is the whole gate: a plausible descriptor, a resolvable
  # layout AND the structural page pre-flight (`ivt_page_preflight()`), which
  # rejects same-signature containers whose pages are inconsistent with the
  # layout (the 2001 "F"-series, the 98-400-X2016203 variant). The legacy
  # 0x1000-stride probe is gone from detection -- it granted family 1 to any
  # file with marker-shaped bytes at the 98-10-0241 offsets, bypassing every
  # validation.
  if (ivt_f2_decodable(raw)) {
    lay <- tryCatch(ivt_layout(raw), error = function(e) NULL)
    if (!is.null(lay)) return(if (lay$geo_in_page) 2L else 1L)
  }
  NA_integer_
}

# A file is supported when it belongs to a recognised container family.
ivt_is_supported <- function(raw) !is.na(ivt_family(raw))

#' Read an `.ivt` file
#'
#' Decodes a data table in the `.ivt` file format from its own bytes:
#' the cells and the codebook (dimension members, geographies, footnotes). No
#' companion CSV or metadata download is needed.
#'
#' Reads follow what the file declares. Where one falls back on a heuristic,
#' or a page cannot be decoded, a classed warning says so (`canivt_fallback`,
#' `canivt_skipped_pages`); `options = ivt_options(strict = TRUE)` turns these
#' into errors.
#'
#' @param path Path to an `.ivt` file.
#' @param missing If `TRUE` (default `FALSE`), also return the flagged cells on
#'   their own as `missing`: the member-id columns of `cells`, then `symbol`
#'   and `status`. With `complete = FALSE` this is the only place the file's
#'   missing values appear.
#' @param complete If `TRUE` (default), return the **published table**: one row
#'   per grid coordinate, as in StatCan's CSV download. Absent cells are
#'   written out as zeros, and cells the file flags have `value = NA` with
#'   their `symbol` and `status`. `FALSE` returns only the stored (non-zero)
#'   cells, which is smaller and faster -- but filling that table to a grid
#'   yourself turns every suppressed cell into a zero. Completion is refused
#'   above the `max_cells` of `options` (1e8 grid cells by default); convert a
#'   larger table with [ivt_write_parquet()] or [get_statcan_ivt()], which
#'   write it a slice at a time.
#' @param options Reader options from [ivt_options()].
#' @section Missing values:
#'   A file stores only its non-zero cells, so an absent cell is either a zero
#'   or a missing value. A cell-status block at the end of each page tells
#'   them apart: an absent cell is a published zero unless that block flags
#'   it. A block either only marks cells as missing (`status = NA`, no reason
#'   stated) or holds a reason code per cell. Each file numbers its codes in
#'   its own legend (symbol and wording, in both languages), and `symbol` and
#'   `status` are read from that legend; a code it does not name is reported
#'   (`canivt_status_code_unknown`), never guessed.
#'
#'   What could not be read is reported as well: a page whose block is
#'   unreadable has its absences published as zeros and counted
#'   (`canivt_absent_unclassified`), and a file whose writer overwrote some
#'   status bits is flagged (`canivt_status_nan_quieted`; see `quieted_bit` in
#'   [ivt_options()]).
#'
#'   `cell_status` summarizes the reading for the table: page counts by kind
#'   (`pages`), `n_missing`, the file's `legend`, the counts behind those
#'   warnings and a one-line `verdict`. `vignette("ivt-format")` describes the
#'   block itself.
#' @return An `ivt` object, a list with:
#'   * `cells` -- one row per cell: a member-id column per dimension (1-based,
#'     StatCan's member ids), `value`, and under `complete = TRUE` the
#'     `symbol` / `status` factors;
#'   * `metadata` -- described below;
#'   * `missing` (with `missing = TRUE`) and `cell_status` (whenever the
#'     status blocks were read);
#'   * `path` and `family`, a provenance tag.
#'
#'   `metadata` holds what the file declares, verbatim:
#'   * `product_id`, `title_en`, `title_fr` (`NA` for a table in one
#'     language), `universe`, and `title_undeclared` (titles the file assigns
#'     no language);
#'   * `languages` -- the languages the file declares: `code`, the file's own
#'     `name` for the language, and its `id` in the file. Every `_fr` name
#'     here and in the functions that take the result is the SECOND declared
#'     language: for a table in English and Spanish it is `title_es`,
#'     `members_es`, `level_es`, and `language = "es"` selects it;
#'   * `dimensions` -- per dimension its name and its members' labels in both
#'     languages and, where declared, its definition (`text` / `text_fr`),
#'     per-member `description`, `decimals` and `sort`, further text columns
#'     such as a classification code or a unit of measure (`attributes`), and
#'     `groups`: which members a member is made of (`member_id`, `child_id`
#'     and the file's `kind` tag). Groups need not form a tree and need not be
#'     complete; read them beside the indentation-derived `parent_id` of
#'     [ivt_members()];
#'   * `geographies` -- one row per geography with every column the file
#'     declares for it, commonly `geo_label`, `geo_name`, `geo_uid` (the
#'     DGUID, or the bare GEOUID on older tables), `geo_level`, `geo_type`,
#'     `geo_depth` / `geo_parent_id` (from label indentation), `dqf_code` /
#'     `dqf_note` (data quality) and `tnr_short_form` (non-response rate). A
#'     French copy is `<column>_fr`, and a column canivt has no name for is
#'     `geo_<its field name>`. [read_ivt()] adds `has_data`: whether the
#'     geography stores any value. `NULL` for a table without a geography;
#'   * `footnotes` -- each with its `language`, `number`, `text`, `scope`
#'     (`"table"`, `"dimension"` or `"member"`), `dimension` and the members
#'     it annotates (`member_id`, `member_refs`); `language` or `scope` is
#'     `NA` where the file declares none;
#'   * `decimals` -- the decimals the cells are published with, where the file
#'     gives one for the whole table. Values are never rounded;
#'   * `reference_period` -- `first`, `last` and `periods_per_year` of a
#'     time-series table;
#'   * `view` -- the layout the table was saved in: per dimension its
#'     `placement` (`"row"`, `"column"` or `"other"`) and `order`;
#'   * `table_record` -- the file's record about the table, word by word and
#'     uninterpreted;
#'   * `dqf_legend` -- the legend of the data-quality flags.
#'
#'   StatCan's writer cuts a `dqf_note` at 252 characters. The affected
#'   geographies are marked in `dqf_note_truncated` and a
#'   `canivt_dqf_note_truncated` warning is raised (a warning under strict
#'   mode too); the full text is in StatCan's own metadata for the table.
#' @examples
#' # A small real table (StatCan 98-10-0044) is bundled for examples/tests.
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' ivt
#' head(ivt$cells)
#' @export
read_ivt <- function(path, missing = FALSE, complete = TRUE,
                     options = ivt_options()) {
  ivt_local_options(options)
  raw <- readBin(path, "raw", n = file.info(path)$size)
  # the per-file parse memo (memo.R) is warm for the duration of this read and
  # dropped on exit, so the file's bytes are not retained afterwards.
  on.exit(ivt_memo_clear(), add = TRUE)
  family <- ivt_family(raw)
  if (is.na(family)) {
    cli::cli_abort(c(
      "Unsupported or unrecognised IVT format in {.path {path}}.",
      i = "The file does not open as an {.file .ivt} table: its header declares no page directory this package can read."
    ))
  }
  # One decode path and one metadata path for every family (the "family" now only
  # tags provenance).
  cells <- ivt_decode(raw, missing = missing || complete, complete = complete)
  miss <- if (isTRUE(complete)) ivt_flagged_cells(cells)
          else attr(cells, "missing", exact = TRUE)
  attr(cells, "missing") <- NULL
  meta <- ivt_f2_metadata(raw)
  # Per-geography PRESENCE summary: the value store keeps only non-zero cells,
  # so within a geography that carries any data an absent cell is a true zero
  # -- but a geography with NO stored cells at all is either wholly suppressed
  # or wholly empty, and the cell store cannot tell which (validated on
  # 98-400-X2016120: every viewer-blank/suppressed cell belongs to a
  # zero-stored-cell geography, and published geographies' absent cells all
  # render as 0). `has_data` exposes that distinction; on the pre-DGUID tables
  # the per-geography `dqf_code` flag corroborates it (last digit 9 =
  # suppressed on the 2016 income table).
  n_geo <- length(meta$geographies$member_id)
  if (n_geo > 0L && nrow(cells) > 0L) {
    # On the completed grid every geography has rows, so presence is "carries a
    # published value that is not a zero" -- the same distinction, read off the
    # published table instead of the store.
    gv <- if (isTRUE(complete)) cells$geo[is.na(cells$value) | cells$value != 0]
          else cells$geo
    meta$geographies$has_data <- tabulate(gv, nbins = n_geo) > 0L
  }
  # the status legend is named by the declared languages, like the metadata
  cells <- ivt_lang_legend(cells, meta$languages)
  if (!is.null(miss)) miss <- ivt_lang_legend(miss, meta$languages)
  out <- list(cells = cells, metadata = meta, path = path, family = family)
  if (isTRUE(missing)) out$missing <- miss
  # The table-level reading of the status tails, whenever they were read: which
  # page forms the file wrote, its legend, and whether every absent cell got
  # classified. A per-file record, so "0 missing" can be told from "not read".
  if (isTRUE(missing) || isTRUE(complete))
    out$cell_status <- ivt_cell_status(attr(miss, "pages", exact = TRUE),
                                       attr(miss, "legend", exact = TRUE),
                                       nrow(miss))
  structure(out, class = "ivt")
}

#' Read only the metadata of an IVT file (no value decoding)
#'
#' Much faster than [read_ivt()] when you only need the codebook: table
#' identity, dimension members, geographic identifiers (names + DGUIDs) and
#' footnotes.
#'
#' @param path Path to an `.ivt` file.
#' @return A list of metadata (see [read_ivt()]). It prints as a summary --
#'   titles, the size of the published grid, one row per dimension with its
#'   first members, the geography's levels and columns -- a cheap way to see
#'   what a file holds before converting it; it is otherwise an ordinary list.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' meta <- ivt_metadata(path)
#' meta
#' meta$dimensions
#' @export
ivt_metadata <- function(path) {
  raw <- readBin(path, "raw", n = file.info(path)$size)
  on.exit(ivt_memo_clear(), add = TRUE)
  family <- ivt_family(raw)
  if (is.na(family)) {
    cli::cli_abort("Unsupported or unrecognised IVT format in {.path {path}}.")
  }
  structure(ivt_f2_metadata(raw), class = c("ivt_metadata", "list"))
}

#' @rdname ivt_metadata
#' @param x The metadata list [ivt_metadata()] returned.
#' @param width Width of the printed lines; longer rows are cut to it.
#' @param max_members How many of a dimension's first members to list.
#' @param ... Passed from `print()` to `format()`; otherwise unused.
#' @return `format()` returns the printed lines as a character vector,
#'   `print()` its argument, invisibly.
#' @export
format.ivt_metadata <- function(x, width = getOption("width"), max_members = 4L, ...) {
  x <- unclass(x)
  second <- ivt_lang_codes(x$languages)[2L]
  x <- ivt_lang_slots(x, x$languages)
  one <- function(v) if (length(v) && !is.na(v[[1]]) && nzchar(as.character(v[[1]])))
    as.character(v[[1]]) else NULL
  lines <- paste0("<IVT metadata", if (!is.null(one(x$product_id)))
    paste0(": ", one(x$product_id)), ">")
  d <- x$dimensions
  counts <- vapply(d, function(e) as.numeric(e$count %||% length(e$members)), 0)
  rp <- x$reference_period
  facts <- list(
    title        = one(x$title_en),
    `title (fr)` = one(x$title_fr),
    universe     = one(x$universe),
    period       = if (length(rp)) paste0(
      format(rp$first), " to ", format(rp$last),
      if (length(rp$periods_per_year)) paste0(", ", rp$periods_per_year, " per year")),
    decimals     = one(x$decimals),
    grid         = if (length(d)) paste0(
      paste(format(counts, big.mark = ",", trim = TRUE), collapse = " x "), " = ",
      format(prod(counts), big.mark = ",", scientific = FALSE),
      " cells in the published table"))
  facts <- Filter(Negate(is.null), facts)
  names(facts)[names(facts) == "title (fr)"] <- paste0("title (", second, ")")
  key <- max(nchar(names(facts)), 0L) + 2L
  for (k in names(facts)) {
    txt <- strwrap(gsub("[[:space:]]+", " ", facts[[k]]), width = max(20L, width - key))
    lines <- c(lines, paste0(formatC(c(k, rep("", length(txt) - 1L)), width = -key), txt))
  }

  if (length(d)) {
    f <- function(k) vapply(d, function(e) one(e[[k]]) %||% "", "")
    geo <- vapply(d, function(e) isTRUE(e$is_geography), NA)
    name <- f("name"); fr <- f("name_fr")
    both <- ifelse(nzchar(fr) & fr != name, paste0(name, " / ", fr), name)
    lines <- c(lines, "", paste0("dimensions (", length(d), "), in `$dimensions`"),
      ivt_text_table(list(
        c("", seq_along(d)),
        c("members", format(counts, big.mark = ",", trim = TRUE)),
        c("", ifelse(geo, "geography", "")),
        c("name", both)), width))
    # the first members of each data dimension, as the file labels them
    first <- vapply(d, function(e) {
      m <- trimws(as.character(e$members))
      m <- m[!is.na(m)]
      if (isTRUE(e$is_geography) || !length(m)) return("")
      paste0(paste(utils::head(m, max_members), collapse = "; "),
             if (length(m) > max_members) paste0("; ... (", length(m) - max_members, " more)"))
    }, "")
    if (max_members > 0L && any(nzchar(first)))
      lines <- c(lines, "", "first members",
        ivt_text_table(list(which(nzchar(first)), first[nzchar(first)]), width))
  }

  g <- x$geographies
  ng <- length(g$member_id)
  if (ng) {
    lv <- g[["geo_level"]]
    levels <- if (!is.null(lv) && !all(is.na(lv))) {
      t <- table(factor(lv, levels = unique(lv[!is.na(lv)])))
      paste0(": ", paste0(names(t), " (", format(as.integer(t), big.mark = ",", trim = TRUE),
                          ")", collapse = ", "))
    }
    lines <- c(lines, "", strwrap(paste0(
      "geography, in `$geographies`: ", format(ng, big.mark = ","), " members", levels),
      width = width, exdent = 2L),
      ivt_text_table(list("columns", paste(setdiff(names(g), "member_id"), collapse = ", ")),
                     width))
  } else if (length(d)) {
    lines <- c(lines, "", "no geography dimension declared")
  }

  n <- function(v) if (is.data.frame(v)) nrow(v) else length(v)
  more <- c(
    if (n(x$footnotes)) paste0("`$footnotes` (", n(x$footnotes), ")"),
    if (n(x$dqf_legend)) paste0("`$dqf_legend` (", n(x$dqf_legend), ")"),
    if (n(x$title_undeclared)) paste0("`$title_undeclared` (", n(x$title_undeclared), ")"),
    if (n(x$view)) "`$view`",
    if (length(d)) "`$dimensions[[k]]$members`")
  if (length(more))
    lines <- c(lines, "", strwrap(paste0("also: ", paste(more, collapse = "; ")),
                                  width = width, exdent = 6L))
  lines
}

#' @rdname ivt_metadata
#' @export
print.ivt_metadata <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

#' Tidy an `ivt` object into a labelled data frame
#'
#' Joins the decoded cells to the codebook: each dimension column holds its
#' member label and the geography becomes `geo_label`, `geo_name`, `geo_uid`
#' and `geo_level` -- a long table like the StatCan CSV download.
#'
#' @param x An `ivt` object from [read_ivt()].
#' @param labels Replace member ids with member labels (`TRUE`, default) or
#'   keep the compact integer-id table.
#' @param trim_labels Strip the hierarchy indentation from member labels
#'   (`TRUE`, default).
#' @param unique_labels Make the trimmed labels unique within their dimension
#'   (`TRUE`, default), so that a filter on a label selects one member: a name
#'   two members share is qualified by its ancestors
#'   (`"Male > 0 to 4 years"`), then by its member id. `FALSE` writes every
#'   label as the file declares it; tell members apart by their ids then.
#'   Without `trim_labels` the labels are never changed.
#' @param dim_names Name the data-dimension columns by a terse slug
#'   (`"slug"`, default, e.g. `age`) or by the full dimension name
#'   (`"label"`, e.g. `Age of primary household maintainer`).
#'   [label_ivt_columns()] relabels slug columns afterwards.
#' @param language Language of labels and label-derived column names: `"en"`
#'   (default) or the table's second language -- `"fr"` on a Statistics
#'   Canada table, otherwise the code in `metadata$languages` (`"es"`). The
#'   file's own name for the language is accepted too. The first language is
#'   used wherever the file has no second-language copy; a language the table
#'   does not declare is an error.
#' @param depth Add a `<column>_depth` column after each data-dimension
#'   column: the member's depth in the hierarchy its label indentation
#'   implies. Default `FALSE`.
#' @param missing For a store-only table read with
#'   `read_ivt(missing = TRUE, complete = FALSE)`: append its missing cells
#'   as rows with `value = NA`, with `symbol` and `status` columns. The
#'   published table already holds them. Default `FALSE`.
#' @return A tibble.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' ivt_tidy(ivt)
#' ivt_tidy(ivt, dim_names = "label")
#' @export
ivt_tidy <- function(x, labels = TRUE, trim_labels = TRUE,
                     dim_names = c("slug", "label"), language = "en",
                     depth = FALSE, missing = FALSE, unique_labels = TRUE) {
  stopifnot(inherits(x, "ivt"))
  dim_names <- match.arg(dim_names)
  langs <- x$metadata$languages
  ivt_lang_legend(
    ivt_tidy_impl(ivt_slot_meta(x), labels, trim_labels, dim_names,
                  ivt_norm_lang(language, langs), depth, missing,
                  unique_labels), langs)
}

# `ivt_tidy()` on an object whose metadata is under the language slots, with
# `language` a slot (lang.R) -- what the package's own callers use.
ivt_tidy_impl <- function(x, labels = TRUE, trim_labels = TRUE,
                          dim_names = "slug", language = "en",
                          depth = FALSE, missing = FALSE,
                          unique_labels = TRUE) {
  # On the published table (`read_ivt(complete = TRUE)`) the missing cells are
  # already rows of `cells`, carrying `symbol`/`status`: `missing = TRUE` asks
  # for a shape it already has, so binding again would duplicate them.
  if (isTRUE(missing) && is.null(x$cells[["symbol"]])) {
    return(ivt_tidy_bind_missing(x, labels = labels, trim_labels = trim_labels,
                                 dim_names = dim_names, language = language,
                                 depth = depth, unique_labels = unique_labels))
  }
  if (!labels) {
    cells <- x$cells
    datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
    out_names <- ivt_data_colnames(datacols, x$metadata, dim_names, language)
    names(cells)[match(datacols, names(cells))] <- out_names
    if (depth) cells <- ivt_tidy_add_depth(cells, out_names, x$metadata, language)
    return(ivt_tidy_status(cells, x, language))
  }
  ivt_tidy_status(ivt_f2_tidy(x, trim_labels, dim_names, language, depth,
                              unique_labels),
                  x, language)
}

# Carry the cell-status columns of a completed table onto a tidied one, in the
# requested language. `status` is decoded in English; the file's own legend
# carries the French wording, so it is swapped in per level (falling back to
# English wherever the file states none, as everywhere else in the language
# handling). Both columns stay factors -- on a completed grid they are one level
# per declared code over tens of millions of rows.
ivt_tidy_status <- function(out, x, language) {
  cells <- x$cells
  if (is.null(cells[["symbol"]])) return(out)
  out$symbol <- cells$symbol
  st <- cells$status
  leg <- attr(cells, "legend", exact = TRUE)
  if (language == "fr" && !is.null(leg$text_fr) && !anyDuplicated(leg$text_en)) {
    fr <- leg$text_fr[match(levels(st), leg$text_en)]
    levels(st)[!is.na(fr)] <- fr[!is.na(fr)]
  }
  out$status <- st
  attr(out, "legend") <- leg
  attr(out, "pages") <- attr(cells, "pages", exact = TRUE)
  out
}

# The long form that carries both: values, then the cells the file says are
# missing, as `value = NA` rows. Keeping the two tidied separately and binding
# them here means the coordinate labelling is computed by one code path, so the
# halves cannot drift apart.
ivt_tidy_bind_missing <- function(x, labels, trim_labels, dim_names, language,
                                  depth, unique_labels = TRUE) {
  val <- ivt_tidy_impl(x, labels = labels, trim_labels = trim_labels,
                       dim_names = dim_names, language = language, depth = depth,
                       unique_labels = unique_labels)
  mis <- ivt_tidy_missing_impl(x, labels = labels, trim_labels = trim_labels,
                               dim_names = dim_names, language = language,
                               depth = depth, unique_labels = unique_labels)
  val$symbol <- NA_character_
  val$status <- NA_character_
  mis$value <- NA_real_
  out <- rbind(val, mis[names(val)])
  attr(out, "legend") <- attr(mis, "legend", exact = TRUE)
  tibble::as_tibble(out)
}

#' Tidy the missing-cell table
#'
#' Labels `x$missing` exactly as [ivt_tidy()] labels `x$cells`, so the two
#' line up column for column. Requires `read_ivt(path, missing = TRUE)`.
#'
#' @inheritParams ivt_tidy
#' @return A tibble: the coordinate columns of [ivt_tidy()], then `symbol` and
#'   `status` -- the reason the file states, `NA` where it states none. The
#'   file's legend is `attr(., "legend")`, the page tally `attr(., "pages")`.
#' @seealso [ivt_missing()], and "Missing values" in [read_ivt()].
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path, missing = TRUE)
#' ivt_tidy_missing(ivt)
#' @export
ivt_tidy_missing <- function(x, labels = TRUE, trim_labels = TRUE,
                             dim_names = c("slug", "label"), language = "en",
                             depth = FALSE, unique_labels = TRUE) {
  stopifnot(inherits(x, "ivt"))
  dim_names <- match.arg(dim_names)
  langs <- x$metadata$languages
  ivt_lang_legend(
    ivt_tidy_missing_impl(ivt_slot_meta(x), labels, trim_labels, dim_names,
                          ivt_norm_lang(language, langs), depth,
                          unique_labels), langs)
}

ivt_tidy_missing_impl <- function(x, labels = TRUE, trim_labels = TRUE,
                                  dim_names = "slug", language = "en",
                                  depth = FALSE, unique_labels = TRUE) {
  miss <- x$missing
  if (is.null(miss)) {
    cli::cli_abort(c(
      "This {.cls ivt} carries no cell-status table.",
      i = "Decode it with {.code read_ivt(path, missing = TRUE)}."))
  }
  status_cols <- intersect(c("symbol", "status"), names(miss))
  # Reuse the value tidier verbatim rather than reimplementing the labelling:
  # the missing table has exactly the coordinate columns of `cells`, so hand
  # ivt_tidy() a stand-in `cells` carrying a dummy value and drop that column
  # again. Identical labelling on both tables is the whole point -- it is what
  # makes the sidecar joinable to the data it accompanies.
  y <- x
  y$cells <- miss[setdiff(names(miss), status_cols)]
  y$cells$value <- NA_real_
  out <- ivt_tidy_impl(y, labels = labels, trim_labels = trim_labels,
                  dim_names = dim_names, language = language, depth = depth,
                  unique_labels = unique_labels)
  out$value <- NULL
  for (nm in status_cols) out[[nm]] <- miss[[nm]]
  leg <- attr(miss, "legend", exact = TRUE)
  # `status` is decoded in English; the legend carries the French wording too,
  # so swap it in per row (falling back to English where the file states none,
  # as everywhere else in the language handling).
  if (language == "fr" && !is.null(out$status) && !is.null(leg$text_fr) &&
      !anyDuplicated(leg$text_en)) {
    fr <- leg$text_fr[match(out$status, leg$text_en)]
    out$status[!is.na(fr)] <- fr[!is.na(fr)]
  }
  attr(out, "legend") <- leg
  attr(out, "pages") <- attr(miss, "pages", exact = TRUE)
  out
}

# On the compact id path (`labels = FALSE`) there is no member label in the
# output to read indentation from, so recompute depth from each dimension's
# member list and insert a `<col>_depth` column immediately after its column,
# matching the labelled path. `data_cols`/`out_names` are aligned to the
# non-geography dimensions in declaration order.
ivt_tidy_add_depth <- function(cells, out_names, meta, language) {
  data_dims <- Filter(function(d) !d$is_geography, meta$dimensions)
  id_cols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
  for (j in seq_along(id_cols)) {
    d <- if (j <= length(data_dims)) data_dims[[j]] else NULL
    if (is.null(d)) next
    labs <- if (language == "fr" && !is.null(d$members_fr) &&
                length(d$members_fr) == length(d$members)) d$members_fr
            else d$members
    if (is.null(labs)) next
    dcol <- paste0(out_names[j], "_depth")
    cells[[dcol]] <- ivt_label_depth(labs)[cells[[id_cols[j]]]]
    # move the depth column to sit right after its dimension column
    ord <- names(cells)
    ord <- ord[ord != dcol]
    at <- match(out_names[j], ord)
    cells <- cells[, append(ord, dcol, after = at)]
  }
  cells
}

#' @export
print.ivt <- function(x, ...) {
  m <- ivt_lang_slots(x$metadata, x$metadata$languages)
  cli::cli_h1("IVT table {m$product_id}")
  cli::cli_text(m$title_en)
  cli::cli_text("{nrow(x$cells)} cells | {m$n_geographies} geographies | {length(m$dimensions)} dimensions | {length(m$footnotes)} footnotes")
  geo_msg <- if (length(m$geographies$member_id) == 0L)
      "no geography dimension (all dimensions are ordinary data dimensions)"
    else if (!is.null(m$geographies[["geo_name"]]))
      "geography labelled by name + uid"
    else if (!is.null(m$geographies[["geo_uid"]]))
      "geography labelled by uid (the file declares no names)"
    else
      "geography keyed by member id (the file declares no names or uids)"
  cli::cli_text(cli::col_grey(geo_msg))
  # An absent cell is a zero or a missing value; say which form this table is
  # in, so a store-only read does not look like a published table with no
  # missings.
  cli::cli_text(cli::col_grey(if (!is.null(x$cells[["symbol"]])) {
      nf <- sum(is.na(x$cells$value))
      "published grid: {nrow(x$cells) - nf} value{?s}, {nf} flagged as missing"
    } else if (is.null(x$missing))
      "stored cells only (read_ivt(complete=TRUE) for the published grid)"
    else "{nrow(x$missing)} missing cell{?s} decoded (the rest of the absences are zeros)"))
  # What the file did about zero-versus-missing, from its own page tails.
  cs <- x$cell_status
  if (!is.null(cs)) {
    sym <- if (is.null(cs$legend)) "no status legend declared"
           else paste0("legend ", paste(cs$legend$symbol, collapse = " "))
    cli::cli_text(cli::col_grey("cell status: {cs$verdict}; {sym}"))
  }
  invisible(x)
}
