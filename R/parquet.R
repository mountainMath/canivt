# The single-file Parquet layout.
#
# One Parquet file carries the whole decoded table: the data, a member id
# beside every label, every per-member geography attribute as a column, and
# the rest of the metadata as PLAIN JSON in the file's key-value metadata, so
# any Parquet reader can get at it. Four keys:
#
#   canivt             the writer (package version, layout version, when), the
#                      source of the .ivt, how the file was written (language,
#                      column naming), the table-level metadata and the map of
#                      the file's columns
#   canivt_dimensions  one entry per dimension: names, texts, groups and the
#                      member list in both languages, each member's label as
#                      the file declares it beside the label as written
#   canivt_footnotes   the footnote table
#   canivt_geography   what was taken OUT of the geography columns because it
#                      is a function of a column that stays: the quality notes
#                      by quality flag, the area types by level and
#                      abbreviation, the French copies by value or by member
#
# `IVT_PARQUET_LAYOUT` numbers this layout. A reader branches on it, never on
# the package version; bump it with any change a reader could notice.

IVT_PARQUET_LAYOUT <- 1L
IVT_PARQUET_KEYS <- c("canivt", "canivt_dimensions", "canivt_footnotes",
                      "canivt_geography")

# Is `y` a function of the key columns `k` (a data frame)? NA counts as a
# value on both sides.
ivt_is_function_of <- function(k, y) {
  key <- do.call(paste, c(lapply(k, function(v) ifelse(is.na(v), "\001", as.character(v))),
                          sep = "\002"))
  val <- ifelse(is.na(y), "\001", as.character(y))
  !anyDuplicated(unique(data.frame(key, val))$key)
}

# The geography of the Parquet file, from `metadata$geographies`: the
# per-member columns that are WRITTEN (`cols`, one row per member, in the
# file's language) and the dictionaries holding what was taken out (`dict`).
#
# A column `X` is in the file's language; the other language's copy is
# `X_<other>` (`X_fr` in an English file, `X_en` in a French one, where `X` is
# the French copy with the English filling any member the French lacks).
#
# Nothing declared is lost. A column leaves the data only where it is a
# function of columns that stay, checked on this table's own members -- a
# table that breaks one of the rules keeps the column:
#   * an other-language copy that is the same number with the other decimal
#     mark is dropped (it says nothing the column does not);
#   * `dqf_note` / its other-language copy / `dqf_note_truncated` ->
#     `quality_flags`, keyed by `dqf_code`;
#   * `geo_type` and the other-language copies of the level, the type and its
#     abbreviation -> `area_types`, keyed by `geo_level` + `geo_type_abbr`;
#   * any other other-language copy of `X` -> `translations$X`: the pairs
#     that differ, by value where the copy is a function of `X`, else by
#     member (`geo_id`).
# `ivt_parquet_geography()` puts it back together.
ivt_parquet_geo <- function(meta, language = "en") {
  g <- meta$geographies
  if (is.null(g) || !length(g)) return(NULL)
  # the per-member columns; `member_id` is the row number and `has_data` is
  # worked out from the cells, so neither is something the file declares
  n <- max(lengths(g))
  g <- g[lengths(g) == n & vapply(g, is.atomic, NA)]
  g <- as.data.frame(g[setdiff(names(g), c("member_id", "has_data"))],
                     stringsAsFactors = FALSE, check.names = FALSE)
  if (!ncol(g)) return(NULL)
  id <- seq_len(n)
  for (c in c("geo_label", "geo_name", "geo_label_fr", "geo_name_fr"))
    if (!is.null(g[[c]])) g[[c]] <- trimws(g[[c]])
  other <- if (language == "fr") "en" else "fr"
  oth <- function(x) paste0(x, "_", other)
  if (language == "fr") {
    base <- sub("_fr$", "", grep("_fr$", names(g), value = TRUE))
    base <- base[base %in% names(g)]
    for (x in base) {
      en <- g[[x]]; fr <- g[[paste0(x, "_fr")]]
      g[[x]] <- if (is.character(en) && is.character(fr)) ifelse(is.na(fr), en, fr) else fr
      g[[paste0(x, "_fr")]] <- en
      names(g)[names(g) == paste0(x, "_fr")] <- oth(x)
    }
  }
  chr <- vapply(g, is.character, NA)
  out <- names(g)                       # columns still to be written
  dict <- list(language = language); dropped <- character(0)
  has <- function(x) x %in% names(g)

  # the other decimal mark
  for (x in out[has(oth(out))]) {
    f <- oth(x)
    if (chr[[x]] && chr[[f]] && !identical(g[[f]], g[[x]]) &&
        (identical(g[[f]], chartr(".", ",", g[[x]])) ||
         identical(g[[f]], chartr(",", ".", g[[x]])))) {
      dropped <- c(dropped, if (language == "fr") x else f)
      out <- setdiff(out, f)
    }
  }
  # a dictionary: the columns of `vals` that are a function of `keys`
  take <- function(keys, vals) {
    keys <- keys[has(keys)]; vals <- intersect(vals[has(vals)], out)
    if (!length(keys) || !length(vals)) return(NULL)
    vals <- vals[vapply(vals, function(v) ivt_is_function_of(g[keys], g[[v]]), NA)]
    if (!length(vals)) return(NULL)
    d <- unique(g[c(keys, vals)]); rownames(d) <- NULL
    out <<- setdiff(out, vals)
    d[do.call(order, unname(d[keys])), , drop = FALSE]
  }
  dict$quality_flags <- take("dqf_code",
                             c("dqf_note", oth("dqf_note"), "dqf_note_truncated"))
  if (has("geo_type_abbr"))
    dict$area_types <- take(c("geo_level", "geo_type_abbr"),
                            c(oth("geo_level"), oth("geo_type_abbr"), "geo_type",
                              oth("geo_type")))
  # the remaining other-language copies
  tr <- list()
  for (x in out[has(oth(out))]) {
    f <- oth(x)
    if (!f %in% out) next
    differs <- !is.na(g[[f]]) & (is.na(g[[x]]) | g[[f]] != g[[x]])
    if (ivt_is_function_of(g[x], g[[f]])) {
      d <- unique(g[differs, c(x, f), drop = FALSE])
      tr[[x]] <- stats::setNames(list("value", d[[x]], d[[f]]),
                                 c("by", language, other))
    } else {
      # by member: every member whose copy is not the column's own value
      differs <- !(is.na(g[[f]]) & is.na(g[[x]])) &
        (is.na(g[[f]]) | is.na(g[[x]]) | g[[f]] != g[[x]])
      tr[[x]] <- stats::setNames(list("geo_id", id[differs], g[[f]][differs]),
                                 c("by", "geo_id", other))
    }
    out <- setdiff(out, f)
  }
  if (length(tr)) dict$translations <- tr
  if (length(dropped)) dict$dropped <- dropped
  if (!is.null(meta$dqf_legend) && NROW(meta$dqf_legend))
    dict$dqf_legend <- meta$dqf_legend

  first <- c("geo_uid", "geo_name", "geo_label", "geo_level", "geo_type_abbr")
  list(id = id, cols = g[c(intersect(first, out), setdiff(out, first))],
       dict = dict)
}

# The table as the Parquet file holds it: `ivt_tidy()` with a member id beside
# every label and the geography's attribute columns. `labels = FALSE` is the
# compact id table, which is ids already and is written as it is.
ivt_parquet_table <- function(x, labels = TRUE, dim_names = "slug",
                              language = "en", geo = NULL,
                              unique_labels = TRUE) {
  td <- ivt_tidy_impl(x, labels = labels, dim_names = dim_names, language = language,
                      unique_labels = unique_labels)
  if (!isTRUE(labels)) return(td)
  cells <- x$cells
  tail_cols <- intersect(c("value", "symbol", "status"), names(td))
  datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
  outnames <- ivt_data_colnames(datacols, x$metadata, dim_names, language)
  out <- list()
  if (!is.null(cells[["geo"]])) {
    out$geo_id <- as.integer(cells$geo)
    if (is.null(geo)) geo <- ivt_parquet_geo(x$metadata, language)
    if (!is.null(geo)) {
      for (c in names(geo$cols)) out[[c]] <- geo$cols[[c]][cells$geo]
    }
  }
  idn <- ivt_parquet_id_names(outnames, c(names(out), tail_cols))
  for (j in seq_along(datacols)) {
    out[[outnames[j]]] <- td[[outnames[j]]]
    out[[idn[j]]] <- as.integer(cells[[datacols[j]]])
  }
  for (c in tail_cols) out[[c]] <- td[[c]]
  tibble::as_tibble(out, .name_repair = "minimal")
}

# The id column of a label column: `<name>_id`, made unique against every
# other column of the file.
ivt_parquet_id_names <- function(outnames, other = character(0)) {
  idn <- paste0(outnames, "_id")
  taken <- c(outnames, other)
  for (j in seq_along(idn)) {
    while (idn[j] %in% taken) idn[j] <- paste0(idn[j], "_")
    taken <- c(taken, idn[j])
  }
  idn
}

# Where the .ivt came from, as far as is known: what the caller knows (the
# getter's catalogue row, a URL) and what the file itself says (its name, size
# and MD5 -- never its directory, which is the user's own).
ivt_source_record <- function(file = NULL, source = NULL) {
  out <- if (is.list(source)) source else list()
  if (is.character(file) && length(file) == 1L && !is.na(file) && file.exists(file))
    out$file <- list(name = basename(file), bytes = unname(file.size(file)),
                     md5 = unname(tools::md5sum(file)))
  if (!length(out)) NULL else out
}

# A catalogue row as a source record: its scalar columns, as they are.
ivt_source_from_row <- function(kind, row) {
  out <- list(kind = kind)
  if (is.null(row)) return(out)
  for (nm in names(row)) {
    v <- row[[nm]]
    if (is.atomic(v) && length(v) == 1L && !is.na(v))
      out[[nm]] <- if (inherits(v, c("Date", "POSIXt"))) format(v) else v
  }
  out
}

ivt_to_json <- function(x) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null",
                                dataframe = "columns", digits = NA,
                                Date = "ISO8601", POSIXt = "ISO8601",
                                force = TRUE))
}

# The key-value metadata of the Parquet file: a named list of JSON strings.
# `x`'s metadata and `language` are under the language slots (lang.R); every
# entry is written under the DECLARED languages (`title_es`, `label_es`,
# `language = "es"`), which `table$languages` lists.
ivt_parquet_kv <- function(x, labels = TRUE, dim_names = "slug", language = "en",
                           source = NULL, geo = NULL, unique_labels = TRUE) {
  meta <- x$metadata
  cells <- x$cells
  datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
  outnames <- ivt_data_colnames(datacols, meta, dim_names, language)
  has_geo <- !is.null(cells[["geo"]])
  if (has_geo && is.null(geo)) geo <- ivt_parquet_geo(meta, language)
  tail_cols <- intersect(c("value", "symbol", "status"), names(cells))
  idn <- if (isTRUE(labels))
    ivt_parquet_id_names(outnames, c(if (has_geo) "geo_id", names(geo$cols), tail_cols))
  else outnames
  geo_id <- if (!has_geo) NULL else if (isTRUE(labels)) "geo_id" else "geo"

  mem <- ivt_members_impl(x, dim_names = dim_names, language = language,
                          unique_labels = unique_labels)
  dl <- function(v) ivt_lang_declare(v, meta$languages)
  data_dims <- Filter(function(d) !isTRUE(d$is_geography), meta$dimensions)
  k_data <- 0L
  dims <- lapply(seq_along(meta$dimensions), function(k) {
    d <- meta$dimensions[[k]]
    e <- list(index = k, name = d$name, name_fr = d$name_fr,
              text = d$text, text_fr = d$text_fr,
              is_geography = isTRUE(d$is_geography), count = d$count)
    if (isTRUE(d$is_geography)) {
      e$id_column <- geo_id
      return(e)
    }
    k_data <<- k_data + 1L
    j <- k_data
    if (j > length(outnames)) return(e)
    e$column <- if (isTRUE(labels)) outnames[j] else NULL
    e$id_column <- idn[j]
    m <- mem[mem$column == outnames[j], , drop = FALSE]
    if (nrow(m)) {
      m <- as.list(m[setdiff(names(m), c("column", "dimension", "dimension_fr"))])
      # `label` is the file's own member name, indentation and all; `level` /
      # `level_fr` are the labels as written (trimmed, made unique)
      if (!is.null(d$members_fr) && length(d$members_fr) == length(d$members))
        m$label_fr <- d$members_fr
      e$members <- m[!vapply(m, function(v) all(is.na(v)), NA) |
                       names(m) %in% c("member_id", "label", "level")]
    }
    if (!is.null(d$groups)) e$groups <- d$groups
    e
  })
  legend <- attr(cells, "legend", exact = TRUE)
  table_keys <- setdiff(names(meta), c("dimensions", "geographies", "footnotes",
                                       "dqf_legend"))
  head <- list(
    layout = IVT_PARQUET_LAYOUT,
    canivt_version = as.character(utils::packageVersion("canivt")),
    written = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    language = language, dim_names = dim_names, labels = isTRUE(labels),
    unique_labels = isTRUE(unique_labels),
    complete = !is.null(cells[["symbol"]]),
    source = ivt_source_record(x$path, source),
    table = meta[table_keys],
    status_legend = if (is.null(legend)) NULL else legend,
    columns = list(
      geography_id = geo_id,
      geography = names(geo$cols),
      dimensions = if (isTRUE(labels)) outnames else NULL,
      dimension_ids = idn,
      # StatCan's COORDINATE is these ids joined by "."
      coordinate = c(geo_id, idn),
      value = tail_cols))
  c(ivt_parquet_conventional(meta, dims, head$columns, language, head$source),
    list(canivt = ivt_to_json(dl(head)),
       canivt_dimensions = ivt_to_json(dl(dims)),
       canivt_footnotes = ivt_to_json(lapply(dl(meta$footnotes), function(r) {
         # always an array, however many members a note refers to
         if (is.list(r) && !is.null(r$member_refs)) r$member_refs <- I(r$member_refs)
         r
       })),
       canivt_geography = ivt_to_json(if (is.null(geo)) NULL else geo$dict)))
}

# The writer arguments: the caller's, with zstd as the compression where they
# name none and this arrow build has the codec, at level 9 where they name no
# level. Measured over the corpus, level 9 is 1-9% smaller than arrow's
# default (1) for at most a tenth more writing time and no change in reading
# time; higher levels gain little and cost several times the writing time.
ivt_parquet_args <- function(...) {
  args <- list(...)
  if (is.null(args[["compression"]]) && arrow::codec_is_available("zstd"))
    args$compression <- "zstd"
  if (identical(args[["compression"]], "zstd") &&
      is.null(args[["compression_level"]]))
    args$compression_level <- 9L
  args
}

# The integer columns -- the member ids, which are the table's coordinate --
# are written PLAIN, not dictionary-encoded, unless the caller says. In the
# published grid an id column is exactly periodic; as dictionary indices it is
# bit-packed at a width that is not a whole byte, which hides the period from
# the compressor (a 5,161-member dimension cycling inside the geography: 4x
# larger). Measured on twelve tables: up to 31% smaller, at worst 1.4% larger,
# read time unchanged. Label columns stay dictionary-encoded (plain is larger).
ivt_parquet_dict <- function(df, args) {
  if (!is.null(args[["use_dictionary"]])) return(args)
  int <- if (inherits(df, "ArrowTabular"))
    vapply(df$schema$fields, function(f) f$type$ToString() == "int32", NA)
  else vapply(df, is.integer, NA)
  args$use_dictionary <- stats::setNames(!int, names(df))
  args
}

# Column statistics (min / max per row group and page) are written only for
# the columns a reader filters on: the geography id (the rows are sorted by
# it, so its statistics are what lets a reader skip row groups), the
# geography's identifier and name, the dimensions' label columns and the
# value / symbol / status. Not for the data dimensions' member ids or the
# geography's other attributes: 0.25-3.7% smaller on five tables. A file
# written without labels (no `geo_id` column: the ids are all there is to
# filter on) keeps them all, as does a caller who passes `write_statistics`.
ivt_parquet_stats <- function(df, args) {
  nm <- names(df)
  if (!is.null(args[["write_statistics"]]) || !"geo_id" %in% nm) return(args)
  int <- if (inherits(df, "ArrowTabular"))
    vapply(df$schema$fields, function(f) f$type$ToString() == "int32", NA)
  else vapply(df, is.integer, NA)
  geo_attr <- startsWith(nm, "geo_") & !paste0(nm, "_id") %in% nm &
    !grepl("(^|_)(uid|name)(_|$)", nm)
  args$write_statistics <- stats::setNames(nm == "geo_id" | !(int | geo_attr), nm)
  args
}

# Both column rules above.
ivt_parquet_columns <- function(df, args)
  ivt_parquet_stats(df, ivt_parquet_dict(df, args))

# The row order of the Parquet file: GEOGRAPHY-MAJOR -- all rows of one
# geography together, the geographies in member order -- and within a
# geography the data dimensions in descriptor order, except that a LARGE
# dimension (more than 255 members) goes outside the small ones, the largest
# slowest. Both are about runs. The geography carries many columns
# (identifier, name, level, ...), each a function of `geo_id`; where it is the
# fastest-varying dimension (the profile lineage) none of them forms a run and
# the file is five to eight times the size. Within a geography, a large
# dimension that varies fastest changes its label on every row; moved outward
# its label repeats once per cell of the smaller dimensions (Business
# Patterns 2008, 929 industries inside employment size: 44% smaller;
# 98100179, 331 mother tongues: 53%). Small dimensions are left as the file
# has them: sorting them by member count too was measured 5-20% LARGER on
# twelve census cross-tabulations (no dimension above 28 members) -- a label
# of at most 255 values is a one-byte index whatever its period, and the
# file's own order keeps the values' runs. No table in the corpus has a
# dimension of 29 to 330 members next to a geography; 255 is where the index
# stops fitting a byte. A table WITHOUT a geography is written as decoded:
# sorting it by member count moves a time dimension outward and was measured
# 9-23% larger on time-series tables.
ivt_dim_sort_order <- function(n) {
  big <- which(n > 255)
  c(big[order(-n[big])], which(!n > 255))          # order(): ties keep their place
}

# Returns the key columns of `ivt_parquet_table()`'s table, or NULL.
ivt_parquet_sort_keys <- function(x, labels = TRUE, dim_names = "slug",
                                  language = "en", geo = NULL) {
  cells <- x$cells
  if (is.null(cells[["geo"]])) return(NULL)
  datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
  outnames <- ivt_data_colnames(datacols, x$metadata, dim_names, language)
  if (!isTRUE(labels)) {
    gcol <- "geo"; idn <- outnames
  } else {
    gcol <- "geo_id"
    if (is.null(geo)) geo <- ivt_parquet_geo(x$metadata, language)
    tail_cols <- intersect(c("value", "symbol", "status"), names(cells))
    idn <- ivt_parquet_id_names(outnames, c("geo_id", names(geo$cols), tail_cols))
  }
  n <- vapply(Filter(function(d) !isTRUE(d$is_geography), x$metadata$dimensions),
              function(d) as.numeric(d$count %||% NA), 0)
  if (length(n) != length(idn) || anyNA(n)) return(gcol)
  c(gcol, idn[ivt_dim_sort_order(n)])
}

ivt_rows_sorted <- function(td, keys) {
  keys <- intersect(keys, names(td))
  if (!length(keys)) return(td)
  o <- do.call(order, c(unname(as.list(td[keys])), list(method = "radix")))
  if (!is.unsorted(o)) return(td)
  td[o, , drop = FALSE]
}

# A footer entry as r2parquet writes one: a single value as it is, anything
# else -- and a string that would read back as JSON -- as JSON.
ivt_kv_entry <- function(v) {
  if (is.atomic(v) && length(v) == 1L && !inherits(v, "AsIs") &&
      !grepl("^\\s*[\\[{\"]", v)) as.character(v) else ivt_to_json(v)
}

# The CONVENTIONAL footer entries, beside canivt's own keys: the ones the
# r2parquet package reads and writes (its `data_to_parquet()`, "Metadata" and
# "Languages"), so a file written here is described by `parquet_metadata()` /
# `collect_parquet()` there, and by any tool that follows the same convention,
# without knowing canivt. Text is stored per language under a declared
# suffix (`title_en` / `title_fr`, `label_en` / `label_fr`); `languages` is
# every language the file holds text in and `language` the one its plain
# columns are written in; `columns` labels a column; `primary_key` names the
# columns that identify a row. Nothing here is new information -- each entry
# restates something the `canivt*` keys hold -- and nothing is written that
# the file does not say (no licence, no attribution).
ivt_parquet_conventional <- function(meta, dims, cols, language, source) {
  other <- if (identical(language, "fr")) "en" else "fr"
  txt <- function(v) if (is.character(v) && length(v) == 1L && !is.na(v) &&
                         nzchar(v)) v
  out <- list()
  out$title_en <- txt(meta$title_en)
  out$title_fr <- txt(meta$title_fr)
  url <- NULL
  for (k in c("url", "download_url", "ivt_url", "http_url"))
    if (is.null(url)) url <- txt(source[[k]])
  out$source_url <- url
  out$language <- language
  columns <- list()
  has_fr <- !is.null(out$title_fr)
  for (d in dims) {
    lab <- list(label_en = txt(d$name), label_fr = txt(d$name_fr))
    lab <- lab[!vapply(lab, is.null, NA)]
    if (!length(lab)) next
    has_fr <- has_fr || !is.null(lab$label_fr)
    if (isTRUE(d$is_geography)) {
      if (!is.null(d$id_column)) columns[[d$id_column]] <- lab
      next
    }
    if (!is.null(d$column)) columns[[d$column]] <- lab
    if (!is.null(d$id_column) && !identical(d$id_column, d$column))
      columns[[d$id_column]] <- lab
    if (!is.null(d$members$label_fr) || !is.null(d$members$level_fr))
      has_fr <- TRUE
  }
  out$languages <- I(unique(c(language, if (has_fr || identical(language, "fr"))
    c("en", "fr"))))
  # named by the declared languages (lang.R); the keys of `columns` are column
  # names and stay as they are
  dl <- function(v) ivt_lang_declare(v, meta$languages)
  out <- dl(out)
  if (length(columns)) out$columns <- lapply(columns, dl)
  if (length(cols$coordinate)) out$primary_key <- I(cols$coordinate)
  out <- out[!vapply(out, is.null, NA)]
  lapply(out, ivt_kv_entry)
}

# An Arrow table of `df` carrying the key-value metadata `kv`.
ivt_arrow_with_kv <- function(df, kv) {
  tbl <- arrow::as_arrow_table(df)
  md <- tbl$metadata
  md[names(kv)] <- kv
  tbl$metadata <- md
  tbl
}

# The raw key-value metadata of a Parquet file (a named list of strings), or
# NULL when it cannot be read.
ivt_parquet_kv_read <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path) ||
      !file.exists(path) || !requireNamespace("arrow", quietly = TRUE))
    return(NULL)
  tryCatch(arrow::open_dataset(path)$schema$metadata, error = function(e) NULL)
}

# The layout number a Parquet file was written with; 0 for a file from before
# the single-file layout (or one that is not canivt's).
ivt_parquet_layout <- function(path) {
  kv <- ivt_parquet_kv_read(path)
  if (is.null(kv$canivt)) return(0L)
  l <- tryCatch(jsonlite::fromJSON(kv$canivt, simplifyVector = FALSE)$layout,
                error = function(e) NULL)
  if (is.null(l)) 0L else as.integer(l)
}

#' Read the metadata a canivt Parquet file carries
#'
#' Reads back the metadata [ivt_write_parquet()] and [get_statcan_ivt()]
#' store in the Parquet file itself.
#'
#' @param x A Parquet path, the Arrow connection [get_statcan_ivt()] returns,
#'   a dplyr query on it, or a collected table that still has its `path`
#'   attribute.
#' @return A list, or `NULL` for a file without this metadata (one written by
#'   an older canivt):
#'   * `layout`, `canivt_version`, `written` -- the layout number of the file
#'     (what a reader should branch on), the version that wrote it, and when;
#'   * `source` -- the catalogue entry or URL the `.ivt` was fetched from, as
#'     far as known, and the file's name, size and MD5;
#'   * `language`, `dim_names`, `labels`, `complete` -- how it was written;
#'   * `table` -- the table-level metadata of [read_ivt()];
#'   * `status_legend` -- the file's cell-status legend;
#'   * `columns` -- which column is what, and `coordinate`: the id columns in
#'     the order StatCan's `COORDINATE` joins them;
#'   * `dimensions` -- per dimension its names and texts in both languages,
#'     its columns, its declared groups and its `members` (`member_id`,
#'     `label` / `label_fr` as the file declares them, `level` / `level_fr` as
#'     written, plus hierarchy, descriptions and attributes);
#'   * `footnotes`;
#'   * `geography` -- what was taken out of the geography columns (see
#'     [ivt_write_parquet()]); [ivt_parquet_geography()] puts the table back
#'     together.
#'
#'   It prints as a summary and is otherwise an ordinary list.
#' @seealso [ivt_write_parquet()], [ivt_parquet_geography()], [ivt_coordinate()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' if (requireNamespace("arrow", quietly = TRUE)) {
#'   out <- ivt_write_parquet(path, file.path(tempdir(), "98100044.parquet"))
#'   m <- ivt_parquet_metadata(out)
#'   m
#'   m$canivt_version
#'   m$table$title_en
#' }
#' @export
ivt_parquet_metadata <- function(x) {
  kv <- ivt_parquet_kv_read(ivt_data_path(x))
  if (is.null(kv$canivt)) return(NULL)
  out <- jsonlite::fromJSON(kv$canivt, simplifyVector = TRUE)
  dims <- jsonlite::fromJSON(kv$canivt_dimensions, simplifyVector = FALSE)
  out$dimensions <- lapply(dims, function(d) {
    if (!is.null(d$members)) d$members <- ivt_json_columns(d$members)
    if (!is.null(d$groups))
      d$groups <- jsonlite::fromJSON(ivt_to_json(d$groups), simplifyVector = TRUE)
    d
  })
  fn <- jsonlite::fromJSON(kv$canivt_footnotes, simplifyVector = FALSE)
  out$footnotes <- if (length(fn)) ivt_json_records(fn) else NULL
  geo <- jsonlite::fromJSON(kv$canivt_geography, simplifyVector = FALSE)
  if (length(geo)) {
    for (k in c("quality_flags", "area_types", "dqf_legend"))
      if (!is.null(geo[[k]])) geo[[k]] <- ivt_json_columns(geo[[k]])
    geo$translations <- lapply(geo$translations, function(t) {
      by <- t$by; t$by <- NULL
      # a single pair is a scalar in the JSON
      structure(ivt_json_columns(lapply(t, as.list)), by = by)
    })
    if (!is.null(geo$dropped)) geo$dropped <- unlist(geo$dropped)
    out$geography <- geo
  }
  structure(out, class = c("ivt_parquet_metadata", "list"))
}

# A string cut to a display width, with an ellipsis where it was cut.
ivt_cut_width <- function(x, width) {
  x <- gsub("[[:space:]]+", " ", as.character(x))
  x[is.na(x)] <- ""
  long <- nchar(x, type = "width") > width
  x[long] <- paste0(substr(x[long], 1L, max(0L, width - 3L)), "...")
  x
}

# Rows of left-aligned cells, each column as wide as its widest cell; the last
# column takes what is left of `width` and is cut to it.
ivt_text_table <- function(cols, width, indent = "  ") {
  cols <- lapply(cols, function(v) { v <- as.character(v); v[is.na(v)] <- ""; v })
  w <- vapply(cols, function(v) max(nchar(v, type = "width")), 1L)
  n <- length(cols)
  left <- nchar(indent) + sum(w[-n]) + 2L * (n - 1L)
  cols[[n]] <- ivt_cut_width(cols[[n]], max(10L, width - left))
  pad <- function(v, k) paste0(v, strrep(" ", pmax(0L, k - nchar(v, type = "width"))))
  out <- indent
  for (j in seq_len(n))
    out <- paste0(out, if (j < n) pad(cols[[j]], w[j]) else cols[[j]],
                  if (j < n) "  " else "")
  sub("\\s+$", "", out)
}

#' @rdname ivt_parquet_metadata
#' @param width Width of the printed lines; longer text is cut to it.
#' @param ... Passed from `print()` to `format()`; otherwise unused.
#' @return `format()` returns the printed lines as a character vector,
#'   `print()` its argument, invisibly.
#' @export
format.ivt_parquet_metadata <- function(x, width = getOption("width"), ...) {
  x <- unclass(x)
  second <- ivt_lang_codes(x$table$languages)[2L]
  x <- ivt_lang_slots(x, x$table$languages)
  tb <- x$table
  one <- function(v) if (length(v) && !is.na(v[[1]])) as.character(v[[1]]) else NULL
  lines <- paste0("<canivt Parquet metadata",
                  if (!is.null(one(tb$product_id))) paste0(": ", one(tb$product_id)), ">")

  # the table: one labelled entry per fact, English and French on their own
  facts <- list(
    title       = one(tb$title_en),
    `title (fr)` = one(tb$title_fr),
    universe    = one(tb$universe),
    source      = if (!is.null(x$source$file)) paste0(
      x$source$file$name, " (", format(x$source$file$bytes, big.mark = ","),
      " bytes, md5 ", x$source$file$md5, ")"),
    written     = paste0(
      "canivt ", one(x$canivt_version), ", layout ", one(x$layout),
      if (!is.null(one(x$written))) paste0(", ", one(x$written))),
    contents    = paste0(
      if (isTRUE(x$complete)) "the published table (zeros and flagged cells written out)"
      else "the stored cells only",
      "; ", if (isTRUE(x$labels)) paste0("labels in ", ivt_lang_code(one(x$language), tb$languages)) else "ids only, no labels",
      "; columns named by ", one(x$dim_names)),
    decimals    = one(tb$decimals),
    period      = if (length(tb$reference_period)) paste(
      vapply(tb$reference_period, function(v) paste(format(v), collapse = " "), ""),
      collapse = " / "))
  facts <- Filter(Negate(is.null), facts)
  names(facts)[names(facts) == "title (fr)"] <- paste0("title (", second, ")")
  # wrapped, not cut: the title is what the reader came for
  key <- max(nchar(names(facts))) + 2L
  for (k in names(facts)) {
    txt <- strwrap(gsub("[[:space:]]+", " ", facts[[k]]), width = max(20L, width - key))
    lines <- c(lines, paste0(formatC(c(k, rep("", length(txt) - 1L)), width = -key), txt))
  }

  # the dimensions, one row each
  d <- x$dimensions
  if (length(d)) {
    f <- function(k) vapply(d, function(e) {
      v <- e[[k]]; if (is.null(v) || !length(v) || is.na(v[[1]])) "" else as.character(v[[1]])
    }, "")
    geo <- vapply(d, function(e) isTRUE(e$is_geography), NA)
    name <- f("name"); fr <- f("name_fr")
    both <- ifelse(nzchar(fr) & fr != name, paste0(name, " / ", fr), name)
    lines <- c(lines, "", paste0("dimensions (", length(d), "), in `$dimensions`"),
      ivt_text_table(list(
        c("", f("index")),
        c("members", format(as.integer(f("count")), big.mark = ",")),
        c("column", ifelse(geo & !nzchar(f("column")), "(geography)", f("column"))),
        c("id column", f("id_column")),
        c("name", both)), width))
  }

  # the columns of the data
  cl <- x$columns
  if (length(cl)) {
    rows <- list(
      geography  = cl$geography,
      value      = cl$value,
      coordinate = if (length(cl$coordinate)) paste(cl$coordinate, collapse = " . "))
    rows <- Filter(length, rows)
    if (length(rows))
      lines <- c(lines, "", "columns, in `$columns`",
        ivt_text_table(list(names(rows),
          vapply(rows, paste, "", collapse = ", ")), width))
  }

  # everything else, by where to look and how much is there
  n <- function(v) if (is.data.frame(v)) nrow(v) else length(v)
  more <- c(
    if (n(x$footnotes)) paste0("`$footnotes` (", n(x$footnotes), ")"),
    if (length(x$status_legend)) paste0("`$status_legend` (",
      length(x$status_legend[[1]]), " codes)"),
    if (length(x$geography)) {
      g <- x$geography[setdiff(names(x$geography), "language")]
      g <- g[vapply(g, n, 1L) > 0L]
      if (length(g)) paste0("`$geography`: ", paste0(names(g), " (", vapply(g, n, 1L), ")",
                                                    collapse = ", "))
    },
    if (length(tb$view)) "`$table$view`",
    if (length(d)) "`$dimensions[[k]]$members`")
  if (length(more))
    lines <- c(lines, "", strwrap(paste0("also: ", paste(more, collapse = "; ")),
                                  width = width, exdent = 6L))
  lines
}

#' @rdname ivt_parquet_metadata
#' @export
print.ivt_parquet_metadata <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

# A JSON column store (a list of equal-length columns, `null` for NA) as a
# tibble. A column that holds lists (member note references) stays a list.
ivt_json_columns <- function(x) {
  cols <- lapply(x, function(v) {
    v <- lapply(v, function(e) if (is.null(e)) NA else e)
    # an empty column (a translation table with no differing pair)
    if (!length(v)) return(character(0))
    if (all(lengths(v) == 1L) && !any(vapply(v, is.list, NA))) unlist(v) else v
  })
  n <- max(lengths(cols), 0L)
  tibble::as_tibble(cols[lengths(cols) == n], .name_repair = "minimal")
}

# A JSON array of records (the footnotes) as a tibble, one row per record. A
# field that holds a vector (a note's member references) is a list column.
ivt_json_records <- function(x) {
  if (!is.null(names(x))) return(ivt_json_columns(x))
  nms <- unique(unlist(lapply(x, names)))
  cols <- lapply(stats::setNames(nms, nms), function(nm) {
    v <- lapply(x, function(r) {
      e <- r[[nm]]
      if (is.null(e)) NA else e
    })
    if (!any(vapply(v, is.list, NA))) unlist(v)
    else lapply(v, function(e) if (length(e)) unlist(e) else integer(0))
  })
  tibble::as_tibble(cols, .name_repair = "minimal")
}

# The member-level table (`ivt_members()`'s shape) rebuilt from a Parquet
# file's own metadata; NULL where the file carries none.
ivt_members_from_parquet <- function(path) {
  m <- tryCatch(ivt_parquet_metadata(path), error = function(e) NULL)
  if (is.null(m)) return(NULL)
  # the file names its text by the languages it declares; work under the slots
  langs <- m$table$languages
  m <- ivt_lang_slots(unclass(m), langs)
  parts <- lapply(m$dimensions, function(d) {
    if (is.null(d$members) || isTRUE(d$is_geography)) return(NULL)
    col <- if (is.null(d$column)) d$id_column else d$column
    mm <- d$members
    mm$label_fr <- NULL
    cbind(tibble::tibble(column = col, dimension = d$name,
                         dimension_fr = if (is.null(d$name_fr)) NA_character_
                                        else d$name_fr), mm)
  })
  parts <- parts[!vapply(parts, is.null, NA)]
  if (!length(parts)) return(NULL)
  std <- c(level_fr = NA_character_, depth = NA_integer_, parent_id = NA_integer_,
           description = NA_character_, description_fr = NA_character_,
           decimals = NA_integer_, sort = NA_integer_, order = NA_integer_)
  all_cols <- unique(c("column", "dimension", "dimension_fr", "member_id",
                       "ordinal", "label", "level", names(std),
                       unlist(lapply(parts, names))))
  parts <- lapply(parts, function(p) {
    for (c in setdiff(all_cols, names(p)))
      p[[c]] <- if (c %in% names(std)) std[[c]] else NA_character_
    p[all_cols]
  })
  out <- tibble::as_tibble(do.call(rbind, parts))
  for (c in c("member_id", "ordinal", "depth", "parent_id", "decimals", "sort", "order"))
    out[[c]] <- as.integer(out[[c]])
  ivt_lang_declare(out, langs)
}

#' StatCan's coordinate of each row
#'
#' StatCan identifies a cell by its `COORDINATE`: the member id of each
#' dimension, geography first, joined by `"."`. A canivt Parquet file stores
#' the ids as separate integer columns, which compress and filter far better;
#' this joins them.
#'
#' @param x A data frame read from a canivt Parquet file that still holds the
#'   id columns.
#' @param columns The id columns, in coordinate order. Defaults to
#'   `ivt_parquet_metadata(x)$columns$coordinate`, which needs `x` to carry
#'   its `path` attribute.
#' @return A character vector, one coordinate per row.
#' @seealso [ivt_parquet_metadata()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' if (requireNamespace("arrow", quietly = TRUE)) {
#'   out <- ivt_write_parquet(path, file.path(tempdir(), "98100044.parquet"))
#'   df <- arrow::read_parquet(out)
#'   head(ivt_coordinate(df, ivt_parquet_metadata(out)$columns$coordinate))
#' }
#' @export
ivt_coordinate <- function(x, columns = NULL) {
  if (is.null(columns)) {
    m <- ivt_parquet_metadata(x)
    columns <- m$columns$coordinate
  }
  if (!length(columns))
    cli::cli_abort(c(
      "No coordinate columns known for {.arg x}.",
      i = "Pass {.arg columns}, e.g. {.code ivt_parquet_metadata(path)$columns$coordinate}."))
  miss <- setdiff(columns, names(x))
  if (length(miss))
    cli::cli_abort("{.arg x} has no column{?s} {.field {miss}}.")
  do.call(paste, c(unname(lapply(columns, function(c) as.integer(x[[c]]))), sep = "."))
}

#' The geography table of a canivt Parquet file
#'
#' Puts back together what [ivt_write_parquet()] splits between the geography
#' columns and the metadata: one row per geography, every column the `.ivt`
#' declares, in both languages.
#'
#' @param x A Parquet path, or the Arrow connection [get_statcan_ivt()]
#'   returns.
#' @return A tibble with one row per geography in the file: `geo_id` and the
#'   geography columns, the other language's copies as `<column>_fr` (or
#'   `<column>_en` in a French file). `NULL` for a table without a geography.
#'   A store-only file (`complete = FALSE`) has rows only for the geographies
#'   that hold a value.
#' @seealso [ivt_parquet_metadata()]
#' @examples
#' path <- system.file("extdata", "98100044.ivt", package = "canivt")
#' if (requireNamespace("arrow", quietly = TRUE) &&
#'     requireNamespace("dplyr", quietly = TRUE)) {
#'   out <- ivt_write_parquet(path, file.path(tempdir(), "98100044.parquet"))
#'   ivt_parquet_geography(out)
#' }
#' @export
ivt_parquet_geography <- function(x) {
  path <- ivt_data_path(x)
  m <- ivt_parquet_metadata(path)
  if (is.null(m))
    cli::cli_abort("{.arg x} is not a Parquet file in canivt's single-file layout.")
  gid <- m$columns$geography_id
  if (is.null(gid)) return(NULL)
  if (!requireNamespace("dplyr", quietly = TRUE))
    cli::cli_abort("Package {.pkg dplyr} is required to read the geography table.")
  cols <- c(gid, m$columns$geography)
  g <- arrow::open_dataset(path)
  g <- dplyr::collect(dplyr::distinct(dplyr::select(g, dplyr::all_of(cols))))
  g <- as.data.frame(g[order(g[[gid]]), , drop = FALSE], stringsAsFactors = FALSE)
  ivt_geo_restore(g, m$geography, gid)
}

# Undo `ivt_parquet_geo()`: add back to the written geography columns `g`
# what the dictionaries `dict` hold.
ivt_geo_restore <- function(g, dict, gid = "geo_id") {
  lang <- if (is.null(dict$language)) "en" else dict$language
  other <- if (lang == "fr") "en" else "fr"
  key <- function(d, k) do.call(paste, c(lapply(d[k], function(v)
    ifelse(is.na(v), "\001", as.character(v))), sep = "\002"))
  for (nm in c("quality_flags", "area_types")) {
    d <- dict[[nm]]
    if (is.null(d)) next
    d <- as.data.frame(d, stringsAsFactors = FALSE)
    k <- intersect(if (nm == "quality_flags") "dqf_code"
                   else c("geo_level", "geo_type_abbr"), names(d))
    at <- match(key(g, k), key(d, k))
    for (v in setdiff(names(d), k)) g[[v]] <- d[[v]][at]
  }
  for (x in names(dict$translations)) {
    t <- dict$translations[[x]]
    by <- attr(t, "by", exact = TRUE)
    if (is.null(by)) { by <- t$by; t$by <- NULL }
    t <- as.data.frame(t, stringsAsFactors = FALSE)
    v <- g[[x]]
    at <- if (identical(by, "value")) match(key(g, x), key(t, lang))
          else match(g[[gid]], t$geo_id)
    v[!is.na(at)] <- t[[other]][at[!is.na(at)]]
    g[[paste0(x, "_", other)]] <- v
  }
  for (f in dict$dropped) {
    x <- sub("_fr$", "", f)
    if (lang == "fr") g[[paste0(x, "_en")]] <- chartr(",", ".", g[[x]])
    else g[[f]] <- chartr(".", ",", g[[x]])
  }
  tibble::as_tibble(g)
}
