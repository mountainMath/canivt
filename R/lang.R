# Which language is which.
#
# A table holds its text in up to two languages, and its language table
# (`ivt_f2_languages()`, records.R) declares which: English and French on every
# StatCan file, English and Spanish on the JODI oil tables. The readers file
# the text under two SLOTS, "en" and "fr" -- `members` / `members_fr`,
# `title_en` / `title_fr` -- which are only the package's internal names for
# the first and second language. What a user is handed is named by the
# DECLARED language: `title_es`, `members_es`, `level_es`, `language = "es"`.
#
# For an English / French table the two namings are the same and nothing here
# does anything. For any other pair, `ivt_f2_metadata()` renames the metadata
# it returns (`ivt_lang_declare()`), and every function that takes an `ivt`
# object or a Parquet file's metadata renames it back before working on it
# (`ivt_lang_slots()`), then declares what it returns.
IVT_LANG_SLOTS <- c("en", "fr")

# The declared codes of the two slots, from `metadata$languages` (a data frame
# with a `code` column, one row per declared language). English / French --
# one or both, or no table at all -- are their own slots; any other pair is
# positional, as in `ivt_f2_languages()`.
ivt_lang_codes <- function(langs) {
  code <- if (is.null(langs)) NULL else as.character(unlist(langs[["code"]]))
  if (!length(code) || all(code %in% IVT_LANG_SLOTS)) return(IVT_LANG_SLOTS)
  out <- IVT_LANG_SLOTS
  out[seq_along(code)] <- code
  # a single undeclared-pair language leaves slot 2 empty; keep its name off
  # the first one's
  if (anyDuplicated(out)) out[2L] <- setdiff(c(IVT_LANG_SLOTS, "l2"), out[1L])[1L]
  out
}

# Rename every `<name>_<from>` (and bare `<from>`) name in a nested list / data
# frame to `<name>_<to>`, and map the values of any character element named
# `language` / `languages`. Simultaneous over the pairs, so a swap is safe.
ivt_lang_rename <- function(x, from, to) {
  if (identical(from, to) || is.null(x)) return(x)
  ren <- function(nm) {
    if (is.null(nm)) return(nm)
    out <- nm
    for (i in seq_along(from)) {
      hit <- !is.na(nm) & (nm == from[i] | endsWith(nm, paste0("_", from[i])))
      out[hit] <- paste0(substr(nm[hit], 1L, nchar(nm[hit]) - nchar(from[i])), to[i])
    }
    out
  }
  val <- function(v) { m <- match(v, from); v[!is.na(m)] <- to[m[!is.na(m)]]; v }
  rec <- function(v, nm = "") {
    if (is.list(v)) {
      n <- names(v)
      if (length(v))
        v[] <- Map(rec, unclass(v), if (is.null(n)) rep("", length(v)) else n)
      if (!is.null(n)) names(v) <- ren(n)
      v
    } else if (is.character(v) && nm %in% c("language", "languages")) {
      a <- attributes(v); v <- val(v); attributes(v) <- a; v
    } else v
  }
  rec(x)
}

# Slot names -> declared names, and back. `langs` is `metadata$languages`.
ivt_lang_declare <- function(x, langs)
  ivt_lang_rename(x, IVT_LANG_SLOTS, ivt_lang_codes(langs))
ivt_lang_slots <- function(x, langs)
  ivt_lang_rename(x, ivt_lang_codes(langs), IVT_LANG_SLOTS)

# An `ivt` object with its metadata under slot names, for the functions that
# work on one.
ivt_slot_meta <- function(x) {
  langs <- x$metadata$languages
  if (identical(ivt_lang_codes(langs), IVT_LANG_SLOTS)) return(x)
  x$metadata <- ivt_lang_slots(x$metadata, langs)
  for (k in intersect(c("cells", "missing"), names(x)))
    x[[k]] <- ivt_lang_legend(x[[k]], langs, ivt_lang_slots)
  x
}

# The status legend a table carries as an attribute (`text_en` / `text_fr`),
# renamed by `f` (`ivt_lang_declare` / `ivt_lang_slots`).
ivt_lang_legend <- function(df, langs, f = ivt_lang_declare) {
  leg <- attr(df, "legend", exact = TRUE)
  if (is.null(leg) || identical(ivt_lang_codes(langs), IVT_LANG_SLOTS)) return(df)
  attr(df, "legend") <- f(leg, langs)
  df
}

# The languages of a member-level table (`ivt_members()`), read off its own
# column names: `level_<code>` names the second one.
ivt_members_langs <- function(members) {
  code <- sub("^level_", "", grep("^level_", names(members), value = TRUE))
  code <- setdiff(code, "fr")
  if (length(code) != 1L) return(NULL)
  data.frame(code = c("en", code), name = NA_character_, stringsAsFactors = FALSE)
}

# The declared code of a slot.
ivt_lang_code <- function(slot, langs)
  ivt_lang_codes(langs)[match(slot, IVT_LANG_SLOTS)]

# The languages a table declares, for `metadata$languages`: a data frame
# (code, name, id), one row per record of the language table, or NULL where
# the file has none. `name` is the file's own word for the language -- the
# name of the dictionary column its name records point at for that language's
# member labels ("English", "Français", "Español"), taken from the first
# dimension that has a label column; NA where none does.
ivt_f2_language_names <- function(raw, ndim) {
  lt <- ivt_f2_languages(raw)
  if (is.null(lt)) return(NULL)
  name <- rep(NA_character_, nrow(lt))
  for (k in seq_len(ndim)) {
    if (!anyNA(name)) break
    ptr <- tryCatch(ivt_f2_name_pointers(raw, k), error = function(e) NULL)
    f <- tryCatch(ivt_f2_dim_fields(raw, k), error = function(e) NULL)
    if (is.null(ptr) || is.null(f) || nrow(ptr) != nrow(lt)) next
    for (i in which(is.na(name) & ptr$label > 1L)) name[i] <- f$name[ptr$label[i]]
  }
  data.frame(code = lt$code, name = name, id = lt$id, stringsAsFactors = FALSE)
}
