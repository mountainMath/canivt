#' Write an IVT table to Parquet
#'
#' Writes one Parquet file that holds the whole decoded table:
#'
#' * **the data**, one row per cell. Each data dimension is a label column
#'   and an integer `<column>_id` column (StatCan's member id); the geography
#'   is `geo_id` and one column per attribute the file declares for it. Then
#'   `value` and, on the published table, `symbol` / `status`.
#' * **the metadata**, as JSON in the file's key-value metadata, which any
#'   Parquet reader exposes: the canivt version, the source of the `.ivt`,
#'   titles, every dimension's members in both languages, footnotes and the
#'   cell-status legend. [ivt_parquet_metadata()] reads it back. Entries a
#'   reader that knows nothing of canivt can use sit beside it (`title_en`,
#'   `title_fr`, `language`, `languages`, `columns`, `primary_key`,
#'   `source_url`).
#'
#' Labels are written in one language, trimmed of their indentation and, by
#' default, made unique within their dimension: a name two members share is
#' qualified by its ancestors (`"Male > 0 to 4 years"`), then by its member
#' id. `unique_labels = FALSE` writes them as the file declares them. Either
#' way the declared label is in the metadata and the member id is beside the
#' label. Geography names are written as they are, and many repeat: tell
#' geographies apart by `geo_uid` or `geo_id`.
#'
#' What a geography column already determines is stored once, in the
#' metadata, instead of on every row: the quality notes (by `dqf_code`), the
#' area type (by `geo_level` and `geo_type_abbr`) and the other language's
#' names. [ivt_parquet_geography()] returns the complete geography table.
#'
#' Rows are written geography by geography, in member order, and within a
#' geography with any large dimension (more than 255 members) varying slower
#' than the small ones, whatever the order of the dimensions in the `.ivt`: columns then form long
#' runs, which can make the file several times smaller. A table without a
#' geography is written in the order it decodes. A file too large to sort in
#' memory is put in order by a second pass over the written file.
#'
#' @param x An `ivt` object from [read_ivt()], or the path to an `.ivt` file.
#'   A file is decoded and written a chunk at a time, so a table larger than
#'   memory converts; the written file is the same either way.
#' @param path Output `.parquet` path. Defaults to `<product_id>.parquet` in
#'   the data cache ([ivt_cache_dir("data")][ivt_cache_dir]).
#' @param labels Write labelled columns with their ids (`TRUE`, default) or
#'   the compact integer-id table of [ivt_tidy()]`(labels = FALSE)`.
#' @param members Also write [ivt_members()] as `<name>_members.parquet` next
#'   to `path`. Default `FALSE`: the file carries its members in its metadata.
#' @param missing Only for a store-only table, read with
#'   `read_ivt(missing = TRUE, complete = FALSE)`: also write its missing
#'   cells ([ivt_tidy_missing()]) as `<name>_missing.parquet` next to `path`
#'   (`TRUE`, default). The published table needs none: its flagged cells are
#'   rows of the data.
#' @param dim_names,language Passed to [ivt_tidy()]. The metadata carries both
#'   languages whatever `language` is.
#' @param options Only when `x` is a file path: reader options from
#'   [ivt_options()].
#' @param chunk_cells Only when `x` is a file path: how many grid rows to
#'   decode and write at a time (default: the `chunk_cells` of `options`,
#'   5e6). Chunks follow the dimension the file pages on, usually geography;
#'   a table that pages on none is held whole, within `max_cells`.
#' @param source Where the `.ivt` came from, if known: a named list recorded
#'   as it is in the metadata, e.g. `list(kind = "statcan", catalogue =
#'   "98-10-0044-01")`. [get_statcan_ivt()] fills it in. The file's name, size
#'   and MD5 are always recorded, never its directory.
#' @param unique_labels Make the labels of each dimension unique (`TRUE`,
#'   default) or write them as the file declares them (`FALSE`), in which
#'   case two members of a dimension can share a label and are told apart by
#'   their ids. See [ivt_tidy()].
#' @param ... Passed to [arrow::write_parquet()]. Compression is zstd at level
#'   9 unless `compression` / `compression_level` are given; member-id columns
#'   are written without dictionary encoding unless `use_dictionary` is; and
#'   column statistics are written for `geo_id`, the geography's identifier
#'   and name, the dimension labels and the values unless `write_statistics`
#'   is.
#' @return `path`, invisibly.
#' @seealso [ivt_parquet_metadata()], [ivt_parquet_geography()],
#'   [ivt_coordinate()], [collect_ivt()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' if (requireNamespace("arrow", quietly = TRUE)) {
#'   out <- ivt_write_parquet(ivt, file.path(tempdir(), "98100044.parquet"))
#'   file.exists(out)
#'   # the same file, without holding the completed table in memory
#'   ivt_write_parquet(path, file.path(tempdir(), "streamed.parquet"))
#' }
#' @export
ivt_write_parquet <- function(x, path = NULL, labels = TRUE, members = FALSE,
                              missing = TRUE, dim_names = c("slug", "label"),
                              language = "en",
                              options = ivt_options(),
                              chunk_cells = options$chunk_cells,
                              source = NULL, unique_labels = TRUE,
                              ...) {
  ivt_local_options(options)
  if (!requireNamespace("arrow", quietly = TRUE)) {
    cli::cli_abort("Package {.pkg arrow} is required to write Parquet.")
  }
  dim_names <- match.arg(dim_names)
  if (is.character(x))
    return(ivt_write_stream(x, path, "parquet", labels = labels,
                            members = members, missing = missing,
                            dim_names = dim_names, language = language,
                            chunk_cells = chunk_cells, source = source,
                            unique_labels = unique_labels, ...))
  # from here on the metadata and `language` are under the language slots
  # (lang.R); what is written is named by the declared languages
  langs <- x$metadata$languages
  language <- ivt_norm_lang(language, langs)
  x <- ivt_slot_meta(x)
  # the default cache path carries the language marker so the English and French
  # Parquets of one table coexist (`<pid>_en.parquet` / `<pid>_fr.parquet`).
  if (is.null(path))
    path <- ivt_data_cache_file(x, paste0("_", ivt_lang_code(language, langs), ".parquet"))
  geo <- ivt_parquet_geo(x$metadata, language)
  kv <- ivt_parquet_kv(x, labels = labels, dim_names = dim_names,
                       language = language, source = source, geo = geo,
                       unique_labels = unique_labels)
  tab <- ivt_parquet_table(x, labels = labels, dim_names = dim_names,
                           language = language, geo = geo,
                           unique_labels = unique_labels)
  tab <- ivt_rows_sorted(tab, ivt_parquet_sort_keys(x, labels = labels,
                                                    dim_names = dim_names,
                                                    language = language,
                                                    geo = geo))
  do.call(arrow::write_parquet,
          c(list(ivt_arrow_with_kv(tab, kv), path),
            ivt_parquet_columns(tab, ivt_parquet_args(...))))
  if (isTRUE(members)) {
    mem <- ivt_lang_declare(
      ivt_members_impl(x, dim_names = dim_names, language = language,
                       unique_labels = unique_labels), langs)
    if (nrow(mem)) arrow::write_parquet(mem, ivt_members_path(path))
  }
  # The published table holds its flagged cells as rows (`value = NA` with
  # `symbol` / `status`); only the store-only table needs them beside it.
  if (isTRUE(missing) && !is.null(x$missing) && is.null(x$cells[["symbol"]])) {
    arrow::write_parquet(
      ivt_tidy_missing_impl(x, labels = labels, dim_names = dim_names,
                            language = language, unique_labels = unique_labels),
      ivt_missing_path(path))
  }
  invisible(path)
}

#' Write an IVT table to CSV
#'
#' A CSV file holds the cells of a table and nothing else, so by default the
#' table is written as a **zip archive** of CSV files that together hold what
#' the `.ivt` file does:
#'
#' * `data.csv` -- one row per cell: for each dimension a label column and a
#'   `<column>_id` column, for the geography `geo_id` with its identifier and
#'   name, then `value` and, on the published table, `symbol` / `status`;
#' * `members.csv`, `geographies.csv`, `footnotes.csv`, `status_legend.csv`
#'   and the other files of [ivt_write_metadata()] -- the members of every
#'   dimension in every declared language, every geography attribute, the
#'   footnotes and what they are attached to, the legends;
#' * `columns.csv` -- what each column of `data.csv` is and what it joins to;
#' * `table_info.csv` -- titles, reference period, the name, size and MD5 of
#'   the source file, and how the archive was written;
#' * `README.txt` -- generated for the table: what each file is, how they
#'   join and how to read the values, for a reader who does not have this
#'   package.
#'
#' The archive is the CSV counterpart of the file [ivt_write_parquet()]
#' writes. What it cannot keep is what CSV has no place for: column types and
#' the order of a dimension's members, which a reader restores from
#' `members.csv`.
#'
#' A `path` ending in `.csv` or `.csv.gz` writes the tidy data table alone
#' instead ([ivt_tidy()]: labels without ids), gzipped by default. Its
#' metadata can be written beside it with [ivt_write_metadata()].
#'
#' @inheritParams ivt_write_parquet
#' @param path Output path. One ending in `.zip` writes the archive; so does
#'   the default, `<product_id>_<language>.zip` in the data cache
#'   ([ivt_cache_dir("data")][ivt_cache_dir]). Any other path writes the data
#'   table alone.
#' @param compress Only for the data table alone: gzip it (`TRUE`, default).
#'   `.gz` is appended to a `path` that lacks it, and a `path` ending in
#'   `.gz` is always compressed.
#' @param missing For the archive, and only for a store-only table read with
#'   `read_ivt(missing = TRUE, complete = FALSE)`: add its missing cells as
#'   `missing.csv` (`TRUE`, default). For the data table alone: also write
#'   the missing cells ([ivt_tidy_missing()]) as `<name>_missing.csv.gz` next
#'   to `path` when `x` was read with `read_ivt(missing = TRUE)`.
#' @param source For the archive: where the `.ivt` came from, as for
#'   [ivt_write_parquet()]; written to `table_info.csv`.
#' @param ... Passed to [readr::write_csv()] if available, else
#'   [utils::write.table()].
#' @return The path written, invisibly.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' \donttest{
#' # the archive: data, metadata and a README
#' out <- ivt_write_csv(ivt, file.path(tempdir(), "98100044.zip"))
#' utils::unzip(out, list = TRUE)$Name
#' # the same archive, decoded and written a chunk at a time
#' ivt_write_csv(path, file.path(tempdir(), "streamed.zip"))
#' }
#' # the data table alone
#' out <- ivt_write_csv(ivt, file.path(tempdir(), "98100044.csv"))
#' basename(out)                       # .gz appended
#' head(readLines(out), 3)             # ... and read back transparently
#' @export
ivt_write_csv <- function(x, path = NULL, labels = TRUE, missing = TRUE,
                          dim_names = c("slug", "label"), language = "en",
                          compress = TRUE,
                          options = ivt_options(),
                          chunk_cells = options$chunk_cells,
                          source = NULL, unique_labels = TRUE,
                          ...) {
  ivt_local_options(options)
  dim_names <- match.arg(dim_names)
  # the extension is the truth about the file: `.zip` (and the default) is
  # the archive, anything else the data table alone
  if (is.null(path) || ivt_is_zip_path(path))
    return(ivt_write_bundle(x, path, labels = labels, missing = missing,
                            dim_names = dim_names, language = language,
                            unique_labels = unique_labels,
                            chunk_cells = chunk_cells, source = source, ...))
  if (is.character(x))
    return(ivt_write_stream(x, path, "csv", labels = labels, members = FALSE,
                            missing = missing, dim_names = dim_names,
                            language = language, compress = compress,
                            chunk_cells = chunk_cells,
                            unique_labels = unique_labels, ...))
  langs <- x$metadata$languages
  language <- ivt_norm_lang(language, langs)
  x <- ivt_slot_meta(x)
  path <- ivt_csv_path(path, compress)
  # Both the whole-table and the chunked path write through the same sink, so
  # the two files are identical by construction rather than by agreement.
  wr <- function(df, p) {
    s <- ivt_sink_open(p, "csv", ...)
    on.exit(ivt_sink_close(s), add = TRUE)
    ivt_sink_write(s, df)
  }
  wr(ivt_tidy_impl(x, labels = labels, dim_names = dim_names, language = language,
                   unique_labels = unique_labels),
     path)
  if (isTRUE(missing) && !is.null(x$missing)) {
    wr(ivt_tidy_missing_impl(x, labels = labels, dim_names = dim_names,
                             language = language,
                             unique_labels = unique_labels),
       ivt_csv_missing_path(path))
  }
  invisible(path)
}

#' Write the table metadata to CSV files
#'
#' Writes everything but the data as CSV files in `dir`:
#' `table_info.csv` (identity, reference period), `dimension_members.csv`,
#' `geographies.csv`, `footnotes.csv`, `table_record.csv` and, where the file
#' has them, `dimension_groups.csv`, `dimension_texts.csv`, `dqf_legend.csv`
#' and `view.csv`. [read_ivt()] describes their content.
#'
#' @param x An `ivt` object or a metadata list from [ivt_metadata()].
#' @param dir Output directory (created if needed). Defaults to
#'   `<product_id>_metadata` in the data cache
#'   ([ivt_cache_dir("data")][ivt_cache_dir]).
#' @return The output directory, invisibly.
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' ivt <- read_ivt(path)
#' out <- ivt_write_metadata(ivt, file.path(tempdir(), "98100044_metadata"))
#' list.files(out)
#' @export
ivt_write_metadata <- function(x, dir = NULL) {
  ivt_write_metadata_impl(x, dir)
}

# `na` is how a missing value is written: `NA` in the stand-alone files (as
# they always were), an empty field in the CSV bundle (bundle.R).
ivt_write_metadata_impl <- function(x, dir = NULL, na = "NA") {
  meta <- if (inherits(x, "ivt")) x$metadata else x
  if (is.null(dir)) dir <- ivt_data_cache_file(meta, "_metadata")
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  # worked on under the language slots, written under the declared languages
  # (lang.R): `label_fr` is `label_es` on an English / Spanish table
  langs <- meta$languages
  meta <- ivt_lang_slots(meta, langs)
  codes <- ivt_lang_codes(langs)

  wr <- function(df, name) {
    df <- ivt_lang_declare(df, langs)
    for (c in intersect(c("field", "language"), names(df))) {
      v <- as.character(df[[c]])
      for (i in seq_along(codes))
        v <- sub(paste0("(^|_)", IVT_LANG_SLOTS[i], "$"), paste0("\\1", codes[i]), v)
      df[[c]] <- v
    }
    utils::write.csv(df, file.path(dir, name), row.names = FALSE, na = na)
  }

  members <- lapply(meta$dimensions, function(d) {
    if (!length(d$members)) return(NULL)
    ord <- d$ordinal
    if (is.null(ord) || length(ord) != length(d$members))
      ord <- seq_along(d$members)
    fr <- d$members_fr                              # NULL when only EN resolved
    label_fr <- if (!is.null(fr) && length(fr) == length(d$members))
      trimws(fr) else NA_character_
    data.frame(dimension = d$name,
               dimension_fr = if (is.null(d$name_fr)) NA_character_ else d$name_fr,
               member_id = seq_along(d$members),
               ordinal = as.integer(ord), label = trimws(d$members),
               label_fr = label_fr, depth = ivt_label_depth(d$members),
               parent_id = ivt_label_parent(d$members),
               decimals = if (length(d$decimals) == length(d$members))
                 as.integer(d$decimals) else NA_integer_,
               sort = if (length(d$sort) == length(d$members))
                 as.integer(d$sort) else NA_integer_,
               order = if (length(d$order) == length(d$members))
                 as.integer(d$order) else NA_integer_)
  })
  members <- Filter(Negate(is.null), members)
  for (j in seq_along(members)) {
    d <- Filter(function(d) length(d$members) > 0L, meta$dimensions)[[j]]
    for (a in names(d$attributes)) if (length(d$attributes[[a]]) == length(d$members))
      members[[j]][[paste0("attr_", a)]] <- as.character(d$attributes[[a]])
  }
  mcols <- unique(unlist(lapply(members, names)))
  members <- do.call(rbind, lapply(members, function(o) {
    for (a in setdiff(mcols, names(o))) o[[a]] <- NA_character_
    o[mcols]
  }))
  wr(members, "dimension_members.csv")

  # the member groups the file declares (`ivt_f2_dim_groups()`): one row per
  # (group member, member it lists), geography included
  grp <- do.call(rbind, lapply(meta$dimensions, function(d) {
    if (is.null(d$groups) || !nrow(d$groups)) return(NULL)
    cbind(data.frame(dimension = d$name), d$groups)
  }))
  if (!is.null(grp)) wr(grp, "dimension_groups.csv")

  # the dimensions' own texts (their definitions), verbatim
  one <- function(v) if (is.null(v) || !length(v)) NA_character_ else as.character(v)[1L]
  txt <- do.call(rbind, lapply(meta$dimensions, function(d)
    data.frame(dimension = one(d$name), dimension_fr = one(d$name_fr),
               text = one(d$text), text_fr = one(d$text_fr))))
  if (!is.null(txt) && any(!is.na(txt$text) | !is.na(txt$text_fr)))
    wr(txt[!is.na(txt$text) | !is.na(txt$text_fr), , drop = FALSE],
       "dimension_texts.csv")

  # every decoded geography column travels: bilingual labels/names, uid, then
  # whatever attributes the vintage stores (aggregation level, geography type /
  # municipal status, quality flag + note, non-response rate, presence). The
  # `geo_` prefix is dropped for the name-like columns (established file schema);
  # attribute columns keep their metadata names.
  geos <- meta$geographies
  geo_df <- data.frame(member_id = geos$member_id)
  renames <- c(geo_label = "label", geo_label_fr = "label_fr",
               geo_name = "name", geo_name_fr = "name_fr", geo_uid = "uid")
  for (col in names(renames))
    if (!is.null(geos[[col]])) geo_df[[renames[[col]]]] <- geos[[col]]
  for (col in setdiff(names(geos), c("member_id", names(renames))))
    if (!is.null(geos[[col]]) && length(geos[[col]]) == nrow(geo_df))
      geo_df[[col]] <- geos[[col]]
  wr(geo_df, "geographies.csv")

  if (length(meta$footnotes)) {
    na_chr <- function(x) if (is.null(x)) NA_character_ else x
    na_int <- function(x) if (is.null(x)) NA_integer_ else x
    fn <- do.call(rbind, lapply(meta$footnotes, function(f)
      data.frame(language = f$language, number = f$number,
                 scope = na_chr(f$scope), dimension = na_chr(f$dimension),
                 member_id = na_int(f$member_id),
                 # the full set of member ids a note annotates (";"-joined; a
                 # single legacy "(N)" note can cite many members)
                 member_refs = if (length(f$member_refs))
                                 paste(f$member_refs, collapse = ";") else NA_character_,
                 text = f$text)))
    wr(fn, "footnotes.csv")
  }

  # the data-quality-flag legend (code -> EN/FR text), when the table carries one
  if (!is.null(meta$dqf_legend) && nrow(meta$dqf_legend))
    wr(meta$dqf_legend, "dqf_legend.csv")

  # the table record, verbatim (offset / width / value)
  if (!is.null(meta$table_record) && nrow(meta$table_record))
    wr(meta$table_record, "table_record.csv")

  # the saved view: one row per dimension (placement and order)
  if (!is.null(meta$view) && nrow(meta$view)) wr(meta$view, "view.csv")

  # a title block no language record names is written too, one row each
  und <- as.character(meta$title_undeclared)
  # ... and the reference period of a time-series table (ISO dates)
  rp <- meta$reference_period
  rpf <- if (is.null(rp)) character() else
    c("reference_first", "reference_last", "periods_per_year")
  rpv <- if (is.null(rp)) character() else
    c(format(rp$first), format(rp$last), as.character(rp$periods_per_year))
  wr(data.frame(field = c("product_id", "title_en", "title_fr", "universe",
                          rep("title_undeclared", length(und)), rpf),
                value = c(meta$product_id, meta$title_en, meta$title_fr,
                          meta$universe, und, rpv)),
     "table_info.csv")
  invisible(dir)
}

# Default output path in the data cache for an ivt object (or metadata list),
# named by its StatCan product id. `suffix` is the extension (".parquet"/".csv")
# or a directory suffix ("_metadata"). Falls back to "table" when no product id.
ivt_data_cache_file <- function(x, suffix) {
  meta <- if (inherits(x, "ivt")) x$metadata else x
  pid <- meta$product_id
  if (is.null(pid) || is.na(pid) || !nzchar(pid)) pid <- "table"
  file.path(ivt_cache_dir("data"), paste0(pid, suffix))
}

# Leading-space count of each label (NA/empty -> 0, so the depth vector stays
# free of NAs for ivt_label_parent()).
ivt_label_indent <- function(labels) {
  lead <- nchar(labels) - nchar(sub("^ +", "", labels))
  lead[is.na(lead)] <- 0L
  as.integer(lead)
}

# Spaces per hierarchy level, read off the label set itself: the GCD of the
# observed indents. Most vintages indent two spaces per level, but not all --
# the census-of-agriculture geography axis (00040200/00040207/00040231) indents
# ONE, running Canada / province / CAR / CD / CCS at 0..4 spaces, where a fixed
# unit of 2 collapses five levels into three and makes each CD a sibling of the
# CAR that contains it. Returns 0 for a flat set (no indent anywhere).
ivt_label_indent_unit <- function(lead) {
  lead <- lead[lead > 0L]
  if (!length(lead)) return(0L)
  g <- lead[1L]
  for (x in lead[-1L]) { while (x) { t <- g %% x; g <- x; x <- t }; if (g == 1L) break }
  as.integer(g)
}

# Hierarchy depth implied by the leading-space indentation of a member label.
# `unit` is the spaces-per-level; the default of 2 is what every data dimension
# validated against, and callers that would rather let the labels declare it
# pass `ivt_label_indent_unit()`.
ivt_label_depth <- function(labels, unit = 2L) {
  lead <- ivt_label_indent(labels)
  if (unit < 1L) return(integer(length(lead)))
  as.integer(lead %/% as.integer(unit))
}

# Member labels made unique, for a column people filter and join on. Trimmed
# of their indentation, two members of one dimension can share a name ("0 to 4
# years" under "Male" and under "Female"); a filter on that name would then
# silently select both. A shared label is qualified by its ancestors in the
# indentation hierarchy, nearest first, one level at a time until it is unique
# ("Male > 0 to 4 years"); a label its whole path cannot tell apart gets its
# member id in parentheses. Labels that are unique already are returned as
# they are. The file's own label stays in the metadata (`ivt_members()$label`).
ivt_unique_labels <- function(labels, unit = 2L) {
  l <- trimws(labels)
  dd <- function(v) !is.na(v) & (duplicated(v) | duplicated(v, fromLast = TRUE))
  if (!any(dd(l))) return(l)
  par <- ivt_label_parent(ifelse(is.na(labels), "", labels), unit)
  cur <- l; anc <- par
  repeat {
    d <- dd(cur) & !is.na(anc) & !is.na(l[anc])
    if (!any(d)) break
    cur[d] <- paste(l[anc[d]], cur[d], sep = " > ")
    anc[d] <- par[anc[d]]
  }
  d <- dd(cur)
  cur[d] <- paste0(cur[d], " (", which(d), ")")
  # a label that already reads like one of the above
  while (any(d <- !is.na(cur) & duplicated(cur))) cur[d] <- paste0(cur[d], " (", which(d), ")")
  cur
}

# A dimension's labels as a tidy table writes them: as the file has them
# (`trim = FALSE`), trimmed of their indentation, or trimmed and made unique
# (the default). Only trimmed labels are made unique -- the indentation is
# what tells two same-named members apart in the untrimmed form.
ivt_written_labels <- function(labels, trim = TRUE, unique = TRUE) {
  if (!isTRUE(trim)) return(labels)
  if (isTRUE(unique)) ivt_unique_labels(labels) else trimws(labels)
}

# Parent member (1-based member id) of each label in the hierarchy the
# indentation implies: the nearest PRECEDING member at a strictly smaller depth
# (robust to depth skips, e.g. 0 -> 2). NA for top-level (depth 0) members. This
# turns the flat depth sequence into a structured parent/child tree -- the
# family-2 analogue of the depth column, usable to roll members up to their
# aggregate ("Under $10,000" -> "With income" -> "Total - Income groups").
ivt_label_parent <- function(labels, unit = 2L) {
  d <- ivt_label_depth(labels, unit = unit)
  parent <- rep(NA_integer_, length(d))
  last_at <- integer(0)                         # last_at[k] = latest member at depth k-1
  for (i in seq_along(d)) {
    di <- d[i]
    if (di > 0L && length(last_at) >= 1L)       # nearest preceding SHALLOWER member:
      for (k in seq.int(min(di, length(last_at)), 1L))   # scan up from depth di-1
        if (!is.na(last_at[k])) { parent[i] <- last_at[k]; break }
    if (length(last_at) > di + 1L)              # returning to a shallower level:
      last_at[(di + 2L):length(last_at)] <- NA_integer_   # clear the stale deeper ids
    last_at[di + 1L] <- i
  }
  parent
}
