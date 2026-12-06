#' The CSV bundle: one zip archive holding a table and its metadata
#'
#' A CSV file has room for the cells and nothing else, so the table written by
#' `ivt_write_csv()` is a zip archive: `data.csv` -- the same table the
#' Parquet file holds, a member id beside every label -- and, as CSV files
#' beside it, everything the Parquet file keeps in its metadata. A generated
#' `README.txt` says what each file is and how they join, so the archive
#' explains itself to somebody who has never heard of this package.
#'
#' @keywords internal
#' @noRd
NULL

# Bump on any change a reader of the archive could notice (a file renamed, a
# column dropped or given another meaning).
IVT_BUNDLE_LAYOUT <- 1L

ivt_is_zip_path <- function(path) grepl("\\.zip$", path, ignore.case = TRUE)

# The geography columns `data.csv` repeats on every row: the id, and beside it
# only what tells a reader which place a row is -- the identifier and the name.
# Every other attribute is in `geographies.csv`, once per geography. (The
# Parquet file writes them all: a column store pays almost nothing for a
# repeated value, a CSV pays for every byte.)
ivt_bundle_geo <- function(meta, language = "en") {
  g <- ivt_parquet_geo(meta, language)
  if (is.null(g) || !length(g$cols)) return(list(cols = list()))
  keep <- grep("(_uid|_name)$", names(g$cols))
  if (!length(keep)) keep <- 1L
  list(cols = g$cols[keep])
}

# The store-only table's missing cells in the shape of `data.csv`: the same
# coordinate columns, then `symbol` / `status`.
ivt_bundle_missing <- function(x, labels, dim_names, language, geo,
                               unique_labels) {
  mis <- ivt_tidy_missing_impl(x, labels = labels, dim_names = dim_names,
                               language = language,
                               unique_labels = unique_labels)
  status_cols <- intersect(c("symbol", "status"), names(x$missing))
  y <- x
  y$cells <- x$missing[setdiff(names(x$missing), status_cols)]
  y$cells$value <- NA_real_
  out <- ivt_parquet_table(y, labels = labels, dim_names = dim_names,
                           language = language, geo = geo,
                           unique_labels = unique_labels)
  out$value <- NULL
  for (nm in intersect(c("symbol", "status"), names(mis))) out[[nm]] <- mis[[nm]]
  out
}

# One row per column of `data.csv`: what it is and what it joins to. `x` is
# under the language slots.
ivt_bundle_columns <- function(x, labels, dim_names, language, geo) {
  meta <- x$metadata
  cells <- x$cells
  datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
  outnames <- ivt_data_colnames(datacols, meta, dim_names, language)
  has_geo <- !is.null(cells[["geo"]])
  tail_cols <- intersect(c("value", "symbol", "status"), names(cells))
  geo_id <- if (!has_geo) NULL else if (isTRUE(labels)) "geo_id" else "geo"
  geo_cols <- if (has_geo && isTRUE(labels)) names(geo$cols) else character(0)
  idn <- if (isTRUE(labels))
    ivt_parquet_id_names(outnames, c(geo_id, geo_cols, tail_cols)) else outnames
  data_dims <- Filter(function(d) !isTRUE(d$is_geography), meta$dimensions)
  dname <- function(j) if (j <= length(data_dims)) data_dims[[j]]$name else NA_character_
  geo_dim <- Filter(function(d) isTRUE(d$is_geography), meta$dimensions)
  geo_name <- if (length(geo_dim)) geo_dim[[1L]]$name else NA_character_
  rows <- list()
  add <- function(column, role, dimension, joins)
    rows[[length(rows) + 1L]] <<- data.frame(
      column = column, role = role, dimension = dimension, joins = joins)
  if (has_geo) {
    add(geo_id, "geography id", geo_name, "geographies.csv: member_id")
    for (c in geo_cols) add(c, "geography attribute", geo_name, NA_character_)
  }
  for (j in seq_along(outnames)) {
    if (isTRUE(labels)) add(outnames[j], "member label", dname(j), NA_character_)
    add(idn[j], "member id", dname(j),
        paste0("members.csv: id_column = \"", idn[j], "\", member_id"))
  }
  for (c in tail_cols)
    add(c, if (c == "value") "value" else paste("cell", c), NA_character_,
        if (c == "symbol") "status_legend.csv: symbol" else NA_character_)
  list(table = do.call(rbind, rows), outnames = outnames, id_names = idn,
       geo_id = geo_id)
}

# Everything but the data, written into `dir`. `x` is an `ivt` (or one chunk
# of one) under the language slots; the files are written under the DECLARED
# languages (lang.R). Returns the facts the README needs.
ivt_bundle_metadata <- function(x, dir, labels, dim_names, language, geo,
                                unique_labels, source = NULL) {
  meta <- x$metadata
  langs <- meta$languages
  has_geo <- !is.null(x$cells[["geo"]])
  wr <- function(df, name)
    utils::write.csv(df, file.path(dir, name), row.names = FALSE, na = "")

  # the metadata files `ivt_write_metadata()` writes ... (`has_data` is
  # `read_ivt()`'s own tally of the cells, not something the file declares)
  meta$geographies$has_data <- NULL
  ivt_write_metadata_impl(meta, dir, na = "")
  # ... of which the member table is replaced by one that names the data
  # columns it belongs to, and a geography table is kept only where the table
  # has a geography
  unlink(file.path(dir, "dimension_members.csv"))
  if (!has_geo) unlink(file.path(dir, "geographies.csv"))

  cols <- ivt_bundle_columns(x, labels, dim_names, language, geo)
  wr(cols$table, "columns.csv")

  mem <- ivt_members_impl(x, dim_names = dim_names, language = language,
                          unique_labels = unique_labels)
  if (nrow(mem)) {
    idc <- cols$id_names[match(mem$column, cols$outnames)]
    mem <- cbind(data.frame(id_column = idc), as.data.frame(mem))
    if (!isTRUE(labels)) mem$column <- NA_character_
    # a column no member fills says nothing
    keep <- !vapply(mem, function(v) all(is.na(v)), NA) |
      names(mem) %in% c("id_column", "column", "member_id", "label", "level")
    wr(ivt_lang_declare(mem[keep], langs), "members.csv")
  }

  legend <- attr(x$cells, "legend", exact = TRUE)
  if (!is.null(legend) && NROW(legend))
    wr(ivt_lang_declare(as.data.frame(legend), langs), "status_legend.csv")

  # how the archive was written and where the `.ivt` came from, as further
  # rows of `table_info.csv`
  src <- ivt_source_record(x$path, source)
  flat <- function(l, prefix) {
    out <- list()
    for (nm in names(l)) {
      v <- l[[nm]]
      key <- paste0(prefix, nm)
      if (is.list(v)) out <- c(out, flat(v, paste0(key, "_")))
      else if (length(v) == 1L && !is.na(v)) out[[key]] <- as.character(v)
    }
    out
  }
  written <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  extra <- c(
    list(canivt_version = as.character(utils::packageVersion("canivt")),
         bundle_layout = as.character(IVT_BUNDLE_LAYOUT),
         written = written,
         languages = paste(ivt_lang_codes(langs), collapse = ";"),
         language = ivt_lang_code(language, langs),
         labels = as.character(isTRUE(labels)),
         unique_labels = as.character(isTRUE(unique_labels)),
         dim_names = dim_names,
         complete = as.character(!is.null(x$cells[["symbol"]]))),
    if (length(meta$decimals) == 1L && !is.na(meta$decimals))
      list(decimals = as.character(meta$decimals)),
    flat(src, "source_"))
  info <- utils::read.csv(file.path(dir, "table_info.csv"),
                          colClasses = "character", na.strings = "",
                          encoding = "UTF-8")
  info <- rbind(info, data.frame(field = names(extra),
                                 value = unlist(extra, use.names = FALSE)))
  wr(info, "table_info.csv")

  list(columns = cols$table, source = src, written = written,
       title = c(meta$title_en, meta$title_fr), legend = legend,
       language = ivt_lang_code(language, langs),
       labels = isTRUE(labels), unique_labels = isTRUE(unique_labels),
       complete = !is.null(x$cells[["symbol"]]), decimals = meta$decimals)
}

# What each file of the archive is, in the order the README lists them.
IVT_BUNDLE_FILES <- c(
  "data.csv" = "the table, one row per cell",
  "missing.csv" = paste("the cells the file flags as missing, with the reason",
                        "it states (same coordinate columns as data.csv)"),
  "columns.csv" = "one row per column of data.csv: what it is, what it joins to",
  "members.csv" = paste("the members of every dimension: id, label as the file",
                        "declares it (indentation kept), label as written in",
                        "data.csv ('level'), position in the hierarchy the",
                        "indentation implies (depth, parent_id), descriptions",
                        "and every other attribute the file declares"),
  "geographies.csv" = paste("one row per geography: every identifier, name,",
                            "level, type and quality attribute the file declares"),
  "footnotes.csv" = paste("the footnotes, with what each is attached to",
                          "(scope: table, dimension or member)"),
  "status_legend.csv" = "the file's own legend of cell-status symbols",
  "dqf_legend.csv" = "the legend of the geography data-quality flags",
  "dimension_groups.csv" = paste("member groups the file declares: one row per",
                                 "(group member, member it lists)"),
  "dimension_texts.csv" = "the text the file attaches to a dimension as a whole",
  "table_info.csv" = paste("field / value: titles, reference period, the source",
                           ".ivt (name, size, MD5) and how this archive was written"),
  "table_record.csv" = "the file's table record, verbatim (offset, width, value)",
  "view.csv" = paste("the view saved in the file: which dimensions were shown",
                     "as rows and columns, and in what order"))

# The README, generated from what was written.
ivt_bundle_readme <- function(dir, info, rows = NULL) {
  wrap <- function(s, indent = 0L, exdent = indent)
    strwrap(s, width = 78L, indent = indent, exdent = exdent)
  item <- function(name, text, pad = 22L)
    strwrap(text, width = 78L, exdent = pad,
            initial = formatC(name, width = -pad))
  present <- intersect(names(IVT_BUNDLE_FILES), list.files(dir))
  titles <- info$title[!is.na(info$title) & nzchar(info$title)]
  src <- info$source$file
  head <- c(
    if (length(titles)) c(unlist(lapply(titles, wrap)), ""),
    wrap(paste0(
      "This archive holds one data table, decoded from a file in the '.ivt' ",
      "format by the R package canivt ", utils::packageVersion("canivt"),
      " (https://github.com/mountainMath/canivt) and written as plain CSV ",
      "files. Everything in it was read from that file; nothing was added ",
      "from another source.")),
    "",
    if (!is.null(src)) paste0("Source file : ", src$name, " (", src$bytes,
                              " bytes, MD5 ", src$md5, ")"),
    paste0("Written     : ", info$written),
    paste0("Layout      : ", IVT_BUNDLE_LAYOUT, " (the 'bundle_layout' of table_info.csv)"),
    "")
  desc <- IVT_BUNDLE_FILES[present]
  if (!is.null(rows) && "data.csv" %in% present)
    desc[["data.csv"]] <- paste0(desc[["data.csv"]], " (",
                                 format(rows, big.mark = ",", scientific = FALSE),
                                 " rows)")
  files <- c("FILES", "",
             unlist(Map(item, names(desc), unname(desc)), use.names = FALSE),
             "",
             wrap(paste(
               "All files are UTF-8, comma separated, with a header row;",
               "text is quoted and a quote inside it is doubled. An empty",
               "field is a missing value. Read identifier columns (geo_uid",
               "and other codes) as text: many have leading zeros.")), "")
  ct <- info$columns
  what <- vapply(seq_len(nrow(ct)), function(i) {
    d <- if (is.na(ct$dimension[i])) "" else paste0(" of \"", ct$dimension[i], "\"")
    j <- if (is.na(ct$joins[i])) "" else paste0("; joins ", ct$joins[i])
    paste0(ct$role[i], d, j)
  }, "")
  pad <- min(30L, max(nchar(ct$column)) + 2L)
  columns <- c("COLUMNS OF data.csv", "",
               unlist(Map(function(n, t) item(n, t, pad), ct$column, what),
                      use.names = FALSE), "")
  notes <- c("READING IT", "")
  bullet <- function(s) notes <<- c(notes, wrap(paste("-", s), exdent = 2L))
  if (info$labels) {
    bullet(paste0(
      "Labels are in the language '", info$language, "'. members.csv has ",
      "every language the file declares."))
    bullet(if (info$unique_labels) paste(
      "Labels are trimmed of their indentation and made unique within their",
      "dimension: a name two members share is qualified by its ancestors",
      "(\"Male > 0 to 4 years\"), then by its member id. The label as the",
      "file declares it is the 'label' column of members.csv.")
      else paste(
        "Labels are trimmed of their indentation and otherwise as the file",
        "declares them, so two members of one dimension can share a label.",
        "Tell members apart by the id columns."))
  } else {
    bullet("The table holds member ids only; members.csv has their labels.")
  }
  bullet(paste(
    "Member ids count from 1 in the file's own order. The ids of a row,",
    "joined by '.', are its coordinate."))
  bullet(if (info$complete) paste(
    "Every cell of the table is a row. A value of 0 is a published zero. An",
    "empty value is a cell with no published number: 'symbol' is the mark the",
    "table shows there and 'status' the reason the file states",
    "(status_legend.csv).")
    else paste(
      "This is the store-only table: only cells that hold a non-zero value",
      "are rows. A cell that is not a row is a zero unless missing.csv lists",
      "it."))
  if (length(info$decimals) == 1L && !is.na(info$decimals))
    bullet(paste0("The file declares ", info$decimals,
                  " decimal place(s) for the table; values are written as ",
                  "stored, not rounded."))
  notes <- c(notes, "")
  lost <- c("WHAT A CSV CANNOT HOLD", "",
            wrap(paste(
              "CSV has no column types, so numbers, codes and text are told",
              "apart only by the reader, and the order of a dimension's",
              "members is in members.csv rather than in the data. The Parquet",
              "file the same package writes (ivt_write_parquet()) keeps both",
              "in one file. Neither holds the physical layout of the '.ivt'",
              "file (its pages and bit widths), which carries no data.")), "")
  writeLines(enc2utf8(c(head, files, columns, notes, lost)),
             file.path(dir, "README.txt"), useBytes = TRUE)
  invisible(NULL)
}

# Zip the files of `dir` (flat, the README first) into `path`.
ivt_bundle_zip <- function(dir, path) {
  files <- list.files(dir)
  first <- c("README.txt", "data.csv")
  files <- c(intersect(first, files), setdiff(files, first))
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  path <- file.path(normalizePath(dirname(path)), basename(path))
  if (file.exists(path)) unlink(path)
  if (requireNamespace("zip", quietly = TRUE)) {
    zip::zip(path, files, root = dir, mode = "mirror")
  } else {
    if (!nzchar(Sys.which("zip")))
      cli::cli_abort(c(
        "Writing a {.file .zip} archive needs the {.pkg zip} package or a {.code zip} program.",
        i = "Install {.pkg zip}, or give a {.file .csv} / {.file .csv.gz} path to write the data table alone."))
    old <- setwd(dir)
    on.exit(setwd(old), add = TRUE)
    status <- utils::zip(path, files, flags = "-q")
    if (!identical(status, 0L) || !file.exists(path))
      cli::cli_abort("Could not write {.path {path}}.")
  }
  path
}

# The bundle writer behind `ivt_write_csv()`. `x` is an `ivt` object or the
# path of an `.ivt` file (streamed: `stream.R`).
ivt_write_bundle <- function(x, path, labels, missing, dim_names, language,
                             unique_labels, chunk_cells, source = NULL, ...) {
  dir <- tempfile("ivt_bundle_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  data <- file.path(dir, "data.csv")
  info <- NULL; rows <- NULL
  # a missing value is an empty field in every file of the archive
  csv_args <- list(...)
  if (is.null(csv_args[["na"]])) csv_args$na <- ""

  if (is.character(x)) {
    hook <- list(
      first = function(x1, geo) {
        info <<- ivt_bundle_metadata(x1, dir, labels, dim_names,
                                     ivt_norm_lang(language, x1$metadata$languages),
                                     geo, unique_labels, source)
        if (is.null(path))
          path <<- ivt_data_cache_file(x1$metadata,
                                       paste0("_", info$language, ".zip"))
      },
      rows = function(n) rows <<- n)
    do.call(ivt_write_stream,
            c(list(x, data, "csv", labels = labels, members = FALSE,
                   missing = FALSE, dim_names = dim_names, language = language,
                   chunk_cells = chunk_cells, compress = FALSE,
                   unique_labels = unique_labels, ids = TRUE, hook = hook),
              csv_args))
  } else {
    langs <- x$metadata$languages
    language <- ivt_norm_lang(language, langs)
    x <- ivt_slot_meta(x)
    geo <- ivt_bundle_geo(x$metadata, language)
    wr <- function(df, p) {
      s <- do.call(ivt_sink_open, c(list(p, "csv"), csv_args))
      on.exit(ivt_sink_close(s), add = TRUE)
      ivt_sink_write(s, df)
    }
    tab <- ivt_parquet_table(x, labels = labels, dim_names = dim_names,
                             language = language, geo = geo,
                             unique_labels = unique_labels)
    rows <- nrow(tab)
    wr(tab, data)
    # only the store-only table has missing cells that are not its own rows
    if (isTRUE(missing) && !is.null(x$missing) && is.null(x$cells[["symbol"]]))
      wr(ivt_bundle_missing(x, labels, dim_names, language, geo, unique_labels),
         file.path(dir, "missing.csv"))
    info <- ivt_bundle_metadata(x, dir, labels, dim_names, language, geo,
                                unique_labels, source)
    if (is.null(path))
      path <- ivt_data_cache_file(x, paste0("_", info$language, ".zip"))
  }
  ivt_bundle_readme(dir, info, rows)
  invisible(ivt_bundle_zip(dir, path))
}
