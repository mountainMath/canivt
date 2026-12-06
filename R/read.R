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

#' Read a Beyond 20/20 IVT file
#'
#' Parses a Statistics Canada Beyond 20/20 `.ivt` table straight from its bytes:
#' both the data cells and the codebook (dimension members, geographic
#' identifiers, footnotes). No companion CSV or metadata download is required.
#'
#' Every primary read is positional (header pointers, block directories, framed
#' value entries). When one does not resolve and a content-heuristic fallback
#' supplies values instead -- or when directory entries point at page variants
#' that cannot be decoded -- a classed warning (`canivt_fallback` /
#' `canivt_skipped_pages`) is raised naming the affected read. Pass
#' `options = ivt_options(strict = TRUE)` to turn these into errors: on a file layout
#' this package has not been validated against, the fallback paths are the ones
#' most likely to misread silently.
#'
#' @param path Path to an `.ivt` file.
#' @param missing If `TRUE` (default `FALSE`) also return the flagged cells on
#'   their own, as a `missing` tibble: the same member-id columns as `cells`, no
#'   `value`, plus `symbol` and `status`. On the completed table (the default)
#'   this is simply the `is.na(value)` rows, so it is a convenience view rather
#'   than extra work; with `complete = FALSE` it is decoded separately and is
#'   the only place the file's missing-value statement appears.
#' @param complete If `TRUE` (default) return the **published table**: one row
#'   per real grid coordinate, matching what StatCan's own CSV download
#'   publishes. Absent cells the file says nothing about become the published
#'   zero; cells the file flags carry `value = NA` plus the `symbol` and
#'   `status` it declares for them. `FALSE` returns the raw store instead --
#'   only the cells that carry a stored value, no `symbol`/`status` columns --
#'   which is smaller and faster but is *not* a table you can complete to a full
#'   grid yourself without turning every suppressed cell into a zero. Completion
#'   is refused above the `max_cells` of `options` (1e8 by default) grid cells.
#' @param options Reader options from [ivt_options()]: how the overwritten
#'   status bit is read (`quieted_bit`), the completion budget (`max_cells`)
#'   and strict mode (`strict`).
#' @section Missing values:
#'   Only non-zero cells are stored, so absence covers **both** genuine zeros
#'   and true missings (`x` suppressed, `...`/`N` not available). The two are
#'   separated by a block each page appends after its dense value run, in one of
#'   two forms selected by the page marker: a 1-bit **absent mask** -- a strict
#'   subset of the absent cells, where masked means a genuine zero and
#'   *unmasked* means missing -- or a self-describing **reason-code array**
#'   carrying the `..` / `x` / `...` distinction itself. Both are decoded, at
#'   every code width; only the array states a reason, so mask-derived rows
#'   carry `status = NA`.
#'
#'   That block is what makes the default `complete = TRUE` output safe. The
#'   rule it licenses, read off the file rather than off any published CSV, is:
#'   an absent cell is the **published zero** unless its page's cell-status
#'   block says otherwise. A page that writes no tail at all is a page with
#'   nothing to flag -- validated cell-for-cell against StatCan's published CSVs
#'   on tables covering every page class -- while a page whose tail cannot be
#'   read has its absences published as zeros *and counted*
#'   (`canivt_absent_unclassified`), never folded in silently.
#'
#'   The reason codes are **numbered by the file, not by the format**: each
#'   table declares its own legend -- symbol plus bilingual wording, in code
#'   order -- and the same symbol sits at different codes in different lineages
#'   (`x` is code 2 in the NDM census tables and code 3 in the 2016
#'   `98-400-X` crosstabs). `status` is read from that declaration, so it names
#'   whatever the file names, including symbols outside the census vocabulary
#'   (`F` too unreliable to be published, `0 s` rounded to zero, `®` not
#'   released yet, `z` frozen series). A code the legend does not name, or a
#'   table that declares no legend, is reported rather than guessed at
#'   (`canivt_status_code_unknown`, `canivt_status_legend`).
#'
#'   Two limits are reported rather than hidden. In some files the writer
#'   overwrote one status bit in every mask word that happens to be NaN-shaped
#'   as a double (8-byte pages only), so the cell at that bit reads as a zero
#'   whatever it was. The file shows whether it is affected -- a cell that
#'   holds a value there contradicts the bit -- and only then, or where it
#'   holds no value to check against, is the table reported
#'   (`canivt_status_nan_quieted`, with the number of cells that read as zero
#'   unverified). Where the bit can be checked and is right, such cells are
#'   practically never missing, so the default keeps them as the file reads.
#'   `options = ivt_options(quieted_bit = "missing")` reports them missing
#'   (reason unstated) instead, announced by a `canivt_status_nan_reassigned`
#'   message; a table [get_statcan_ivt()] has cached keeps the reading it was
#'   decoded under (`refresh = TRUE` re-decodes). Read a table both ways to compare. And on a few
#'   2001/2006 vintages the page's word index also addresses words past the
#'   mask: a stale 16-bit copy of part of it, which is checked against the mask
#'   and counted (`stale_words`); a word that is not such a copy is reported
#'   (`canivt_status_extra_block`).
#'
#'   The status travels out of the package with the data: [ivt_tidy_missing()]
#'   labels the missing-cell table exactly as [ivt_tidy()] labels the values,
#'   the published table written by [ivt_write_parquet()] /
#'   [get_statcan_ivt()] holds its flagged cells as rows, a store-only table
#'   (`complete = FALSE`) and [ivt_write_csv()] write them beside the data as
#'   a `_missing` sidecar, and [ivt_missing()] gets them back from any of
#'   those forms. Under `complete = FALSE` that sidecar is essential: the exported table then holds
#'   only the cells that have a value, so reconstructing the full grid from it
#'   alone fills every suppressed cell with a zero.
#'
#'   Whenever the tails are read (`missing = TRUE` or the default
#'   `complete = TRUE`) the result also carries `cell_status`, the table-level
#'   reading of them: `pages` (how many pages wrote a mask, a reason-code array,
#'   no tail, an unreadable or a contradictory one), `n_missing`,
#'   `reasons_stated`, the file's `legend`, `nan_words` (with `nan_forced`,
#'   `nan_verified`, `nan_open` and `nan_reassigned`: the cells behind the
#'   overwritten-bit report above), `extra_words`, `stale_words` and a
#'   one-line `verdict`. It is what separates "this file declares every absent
#'   cell a zero" from "this file was not read for status": a file whose every
#'   page carries a readable tail and yields no missing cell has *stated* that
#'   its absences are zeros -- the 1991 census profiles do exactly that for
#'   their suppressed income cells, so the suppression is lost at the source
#'   and no reader can recover it -- while unclassified pages are counted.
#' @return An object of class `ivt`: a list with `cells` (a tibble of one cell
#'   per row, keyed by 1-based member-id columns matching the StatCan metadata
#'   Member IDs; under the default `complete = TRUE` it spans the whole grid and
#'   carries `symbol`/`status` factors beside `value`), and `metadata` (table
#'   identity, `dimensions`, `geographies`,
#'   and `footnotes`). `metadata$geographies` carries, per member and where the
#'   vintage stores them: the bilingual display label (`geo_label`,
#'   `geo_label_fr`) and name (`geo_name`, `geo_name_fr` -- on pre-DGUID tables
#'   the EN/FR halves of the stored bilingual label), `geo_uid` (DGUID, or the
#'   bare GEOUID on pre-DGUID tables), the aggregation level (`geo_level`), the
#'   label hierarchy (`geo_depth`, `geo_parent_id` -- the indentation the display
#'   label carries, turned into a depth and the `member_id` of each member's
#'   nearest shallower ancestor; both absent when the geography axis is flat),
#'   the geography type / municipal status (`geo_type`, `geo_type_abbr`), province
#'   abbreviation and codes (`prov_abbr`, `alt_geo_code`, `pr_code`), the
#'   data-quality flag (`dqf_code`, with `dqf_note` and the table-level
#'   `dqf_legend`), and the total non-response rate (`tnr_short_form`).
#'   `metadata$title_en` / `title_fr` are the titles of the languages the file
#'   declares (its language table names each language's title block and notes
#'   text); a table published in one language has `title_fr = NA`.
#'   `metadata$title_undeclared` holds, verbatim, the title of any title block
#'   the file carries without assigning it a language (`character(0)` on almost
#'   every table).
#'   `metadata$table_record` is the file's 32-byte record about the table as a
#'   whole, verbatim: one row per stored word (`offset`, `width` in bytes,
#'   `value`). The file does not name these fields. Over the tables examined,
#'   offsets 8 and 12 hold the first and last reference date as days since
#'   0000-03-01 (2147483647 = none) and offsets 6 and 20 the periods per year,
#'   on time-series tables; no value is converted or interpreted.
#'   `metadata$reference_period` is that span read out, on a time-series
#'   table (`NULL` otherwise): `first` and `last`, the dates of the first and
#'   last period (as the time dimension dates its members: a period's start),
#'   and `periods_per_year` (1 annual, 12 monthly).
#'   `metadata$view` is the layout the table was saved in, where the file
#'   keeps one (`NULL` otherwise): one row per dimension with its `placement`
#'   -- `"row"`, `"column"` or `"other"` (held fixed) -- and its `order` within
#'   that placement, counted from 0 as the file does. The three placement
#'   names are the reader's reading of the file's codes 0 / 1 / 2. It is
#'   presentation only: the layout Beyond 20/20 opens the table in.
#'   `geo_label_unof` is the file's "unofficial language" label where it holds
#'   one (57 pre-2021 tables): a language-neutral short label whose content
#'   varies by product -- the bare name, the name and type, or a code.
#'   No declared geography column is dropped: the French copy of an attribute
#'   is `<column>_fr` (`geo_type_fr`, `dqf_note_fr`, `tnr_short_form_fr` ...),
#'   the long-form non-response rate is `tnr_long_form`, and a column whose
#'   field name is not one of the above is passed through verbatim as
#'   `geo_<name>`, a slug of the file's own field name (for example the
#'   per-side non-response rates of the commuting-flow tables). `geo_sort`
#'   (and `geo_order`) are the geography dictionary's `_Sort` and `Order` ranks where declared.
#'   `metadata$decimals` is the number of decimals the table's cells are
#'   published with, where the file gives one for the whole table: the
#'   geography dictionary's `_Decimals` column (the 2021 tables), else the
#'   table record's decimals word where it is set (1 or 2, on older tables);
#'   `NULL` otherwise. A dimension whose members differ carries
#'   it per member as `metadata$dimensions[[k]]$decimals`, beside `sort`.
#'   Values are never rounded by either. Any other text column a data
#'   dimension declares beside its labels (a classification code, a unit of
#'   measure) is `metadata$dimensions[[k]]$attributes`, a named list of
#'   per-member character vectors.
#'
#'   A dimension's own text -- its definition, where the file carries one --
#'   is `metadata$dimensions[[k]]$text` / `$text_fr`, verbatim (`NA` where
#'   the dimension has none; a text framed as a footnote is a dimension-scope
#'   entry of `metadata$footnotes` instead).
#'
#'   Where the file declares which members a member is made of,
#'   `metadata$dimensions[[k]]$groups` holds it (geography included): a data
#'   frame with one row per `member_id` and `child_id` it lists, and the
#'   file's `kind` tag. This is the declared hierarchy and it need not be a
#'   tree -- a member can be listed by several groups (a total, a subtotal
#'   and a cross-cutting aggregate), which the indentation-derived
#'   `parent_id` cannot express. `NULL` where the dimension declares none.
#'   On every table measured, `kind` 1 marks a group whose cells are exactly
#'   the sum of its members' cells, and `kind` 9 a group that holds values of
#'   its own (rates, rounded or suppressed counts, overlapping categories);
#'   canivt reports the tag and computes nothing from it. A declared group
#'   is not guaranteed complete: on the Census of Agriculture geographies it
#'   lists only the members that directly follow their parent, where
#'   `parent_id` gives all of them. Read the two together.
#'
#'   Where `dqf_note` is present it is accompanied by a `dqf_note_truncated`
#'   logical flag: StatCan's writer stores each note in a single-byte-length
#'   record, so notes longer than 252 characters are truncated **in the source
#'   file** (2,448 of 63,404 geographies in 98-10-0129, 90 of 6,297 in
#'   98-10-0478). The read is byte-exact -- this is a container limitation, not a
#'   decode gap, and there is no continuation to recover -- but the flag marks the
#'   affected members and a classed `canivt_dqf_note_truncated` warning is raised
#'   so the loss is never silent. (Unlike a heuristic fallback it is *not* upgraded
#'   to an error by `options(canivt.strict = TRUE)`: the bytes are exactly what the
#'   file holds.) The truncation is a container limit of the `.ivt` export only --
#'   StatCan's authoritative metadata (the WDS `getCubeMetadata` `geoAttribute` or
#'   the CSV-download metadata) stores the full untruncated note, so a consumer who
#'   needs the complete text can recover it there.
#'
#'   Each footnote in `metadata$footnotes` carries a `scope` (`"table"`,
#'   `"dimension"` or `"member"`), the owning `dimension` name and, for member
#'   notes, the `member_id`(s) it annotates -- `member_id` for a single member and
#'   `member_refs` for the full set (geography counts as a dimension). This matches
#'   StatCan's own footnote linkage on the modern tables; on the pre-DGUID profiles
#'   the same linkage is recovered from the `(N)` reference markers embedded in the
#'   member labels (a note there can be cited by many members, so `member_refs`
#'   lists them all). A footnote's `language` is `NA` where the file does not
#'   declare it: a note column that no name record names, in a file whose
#'   language table has no second language (the leftover notes of a bilingual
#'   source in an English-only extract).
#'
#'   `metadata$geographies$has_data`
#'   flags which geographies carry a published non-zero value; on the pre-DGUID
#'   tables
#'   `metadata$geographies$dqf_code` (the per-geography data-quality flag from
#'   the codebook) corroborates it (e.g. on the 2016 income table
#'   98-400-X2016120 the flag's last digit is `9` exactly for the 888
#'   geographies with no stored cells, which the Beyond 20/20 viewer renders
#'   as suppressed).
#'
#'   With `missing = TRUE` the list also holds `missing` (the flagged cells on
#'   their own), and whenever the status tails were read (`missing = TRUE` or
#'   `complete = TRUE`) `cell_status`, the table-level summary described under
#'   "Missing values".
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
      i = "This package decodes the two 2021-era Beyond 20/20 container families."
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
#' Joins the decoded cells to the codebook so each dimension column holds its
#' member label (and geography gains a `dguid` column), producing a long table
#' analogous to the StatCan CSV download.
#'
#' @param x An `ivt` object from [read_ivt()].
#' @param labels If `TRUE` (default) replace member-id columns with member
#'   labels; if `FALSE` return the compact integer-id table (member ids).
#' @param trim_labels If `TRUE` (default) strip the hierarchy-indentation spaces
#'   from member labels.
#' @param dim_names How to name the data-dimension columns: `"slug"` (default)
#'   uses the terse structural slug (e.g. `age`), which is compact and
#'   language-neutral; `"label"` uses the full dimension name (e.g.
#'   `Age of primary household maintainer`, or its French equivalent when
#'   `language = "fr"`). Slug output can be labelled afterwards with
#'   [label_ivt_columns()]. The choice applies to both `labels` values.
#' @param language Output language for labels and label-derived column names:
#'   `"en"` (default) or `"fr"`. Also accepts `"eng"`/`"fra"` and any case (it is
#'   lower-cased). French falls back to English wherever the file carries no
#'   French copy (e.g. the language-neutral `geo_uid`, or a dimension with no
#'   French name).
#' @param depth If `TRUE` (default `FALSE`) add a `<col>_depth` integer column
#'   after each data-dimension column giving that member's hierarchy depth (read
#'   from the label indentation, the same measure carried by [ivt_members()]).
#'   Opt-in, so the default output -- and hence the Parquet written by
#'   [ivt_write_parquet()] -- is unchanged.
#' @param missing If `TRUE` (default `FALSE`) append the table's **missing**
#'   cells -- the ones the file marks as not available rather than zero -- as
#'   rows with `value = NA`, and add `symbol` and `status` columns giving the
#'   reason the file states (`NA` on every cell that has a value, and on a
#'   missing cell whose page carries only the bare absent mask). Requires
#'   `read_ivt(path, missing = TRUE)`. This is the form to use when the result
#'   will be completed to a full grid, since an absent row is otherwise
#'   indistinguishable from a published zero; [ivt_tidy_missing()] returns the
#'   same cells on their own, which is what [ivt_write_parquet()] writes as a
#'   sidecar beside a store-only table.
#' @return A tibble.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' ivt_tidy(ivt)
#' ivt_tidy(ivt, dim_names = "label")
#' @export
ivt_tidy <- function(x, labels = TRUE, trim_labels = TRUE,
                     dim_names = c("slug", "label"), language = "en",
                     depth = FALSE, missing = FALSE) {
  stopifnot(inherits(x, "ivt"))
  dim_names <- match.arg(dim_names)
  language <- ivt_norm_lang(language)
  # On the published table (`read_ivt(complete = TRUE)`) the missing cells are
  # already rows of `cells`, carrying `symbol`/`status`: `missing = TRUE` asks
  # for a shape it already has, so binding again would duplicate them.
  if (isTRUE(missing) && is.null(x$cells[["symbol"]])) {
    return(ivt_tidy_bind_missing(x, labels = labels, trim_labels = trim_labels,
                                 dim_names = dim_names, language = language,
                                 depth = depth))
  }
  if (!labels) {
    cells <- x$cells
    datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
    out_names <- ivt_data_colnames(datacols, x$metadata, dim_names, language)
    names(cells)[match(datacols, names(cells))] <- out_names
    if (depth) cells <- ivt_tidy_add_depth(cells, out_names, x$metadata, language)
    return(ivt_tidy_status(cells, x, language))
  }
  ivt_tidy_status(ivt_f2_tidy(x, trim_labels, dim_names, language, depth),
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
                                  depth) {
  val <- ivt_tidy(x, labels = labels, trim_labels = trim_labels,
                  dim_names = dim_names, language = language, depth = depth)
  mis <- ivt_tidy_missing(x, labels = labels, trim_labels = trim_labels,
                          dim_names = dim_names, language = language,
                          depth = depth)
  val$symbol <- NA_character_
  val$status <- NA_character_
  mis$value <- NA_real_
  out <- rbind(val, mis[names(val)])
  attr(out, "legend") <- attr(mis, "legend", exact = TRUE)
  tibble::as_tibble(out)
}

#' Tidy the cell-status (missing-cell) table
#'
#' The companion of [ivt_tidy()] for `x$missing`: labels the coordinate columns
#' exactly as [ivt_tidy()] labels `x$cells`, so the two tables line up column for
#' column and the missing cells can be joined onto -- or unioned with -- the
#' values. Requires `read_ivt(path, missing = TRUE)`.
#'
#' The result has no `value` column (these cells have no value); in its place
#' are `symbol` and `status`, the reason the file states for the absence, or
#' `NA` where the page carries only the bare absent mask (missing, cause not
#' stated). The file's own reason-code legend rides along as
#' `attr(., "legend")`, and the per-page-class tally as `attr(., "pages")`.
#'
#' @inheritParams ivt_tidy
#' @return A tibble: the coordinate columns of [ivt_tidy()], then `symbol` and
#'   `status`.
#' @seealso [read_ivt()] (the "Missing values" section), [ivt_write_parquet()],
#'   which writes this table as a `_missing.parquet` sidecar beside a
#'   store-only table.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path, missing = TRUE)
#' ivt_tidy_missing(ivt)
#' @export
ivt_tidy_missing <- function(x, labels = TRUE, trim_labels = TRUE,
                             dim_names = c("slug", "label"), language = "en",
                             depth = FALSE) {
  stopifnot(inherits(x, "ivt"))
  dim_names <- match.arg(dim_names)
  language <- ivt_norm_lang(language)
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
  out <- ivt_tidy(y, labels = labels, trim_labels = trim_labels,
                  dim_names = dim_names, language = language, depth = depth)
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
  m <- x$metadata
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
