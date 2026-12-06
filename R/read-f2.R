#' Read a family-2 Beyond 20/20 IVT file
#'
#' The second container family (single contiguous page directory; e.g. the 2021
#' table 98-10-0023, Age x Gender across Canada down to dissemination areas).
#' This reader decodes every cell exactly (validated cell-for-cell against the
#' StatCan CSV for all 63,404 geographies of 98-10-0023) and attaches the table
#' identity, dimension names, geography DGUIDs and the data-dimension member
#' labels from the codebook (~18 MB from EOF). Geography *names* are not yet
#' decoded for this family, so [ivt_tidy()] labels geography by its DGUID (the
#' canonical StatCan geography key) and labels Age/Gender by their member names.
#'
#' @keywords internal
#' @noRd
NULL

# The table's own dimension names: the identity text's "Variable List:" /
# "Liste de variables :" lines. The 2021-era writer cuts every dimension RECORD
# name (the 82-byte descriptor record and the 86-byte doubled-name record, both
# fields) to 15 characters, so these two lines are the only place the file states
# the full names -- with the member-count suffix the StatCan column names carry
# ("Statistics (3C)", "Gender (3a)"; a one-member dimension may carry none:
# "Percent"). Names are kept WITH the suffix.
#
# Nothing in the list addresses a dimension (it is in display order, not
# descriptor order), so an entry is tied to its dimension by what the dimension's
# own record says about it:
#   * the record's member count equals the entry's suffix number, and
#   * the record name IS the writer's cut of the entry: its first 15 characters,
#     trailing spaces trimmed ("Population and" for "Population and dwelling
#     counts (7)"). Where two names would cut alike (on 14 characters), the writer
#     inserts one "." into one of them before cutting ("Economic. famil",
#     "Ethni.c or cult", "Census. family"); such a record, the "." removed, is the
#     entry's first 14 characters.
#   * an entry without a suffix must EQUAL a record name.
# The pairing must be one-to-one over every entry, or the list is not adopted.
# Dimensions the list does not name (Geography, sometimes another) keep their
# record name. The French line pairs POSITIONALLY with the English one (the two
# lines carry the same entries in the same order); gated on identical suffixes.
IVT_VL_SUFFIX <- "\\(([0-9]+)[A-Za-z]*\\)$"
IVT_VL_CUT <- 15L

# The two list lines, decoded as Windows-1252 (the writer's code page: its
# apostrophe is 0x92). Each is read from the text entries the language table
# names for its language (`ivt_f2_language_texts()`, records.R) -- the English
# line from the English record's texts, the French from the French record's --
# never from a byte window over the file head, where a released block can hold
# a superseded copy. NULL entries when absent.
ivt_f2_vl_lines <- function(raw) {
  lt <- ivt_f2_language_texts(raw)
  out <- list(en = NULL, fr = NULL)
  if (is.null(lt)) return(out)
  lab <- c(en = "Variable List:[ \t]*", fr = "Liste de variables[ \t]*:[ \t]*")
  for (i in seq_len(nrow(lt))) {
    l <- lt$language[i]
    if (!is.null(out[[l]]) || lt$len[i] < 5 || lt$off[i] + lt$len[i] > length(raw)) next
    b <- raw[(lt$off[i] + 5L):(lt$off[i] + lt$len[i])]
    b[b == as.raw(0L)] <- as.raw(0x20)
    txt <- rawToChar(b); Encoding(txt) <- "bytes"
    m <- regmatches(txt, regexpr(paste0(lab[[l]], "[^\r\n]*"), txt, useBytes = TRUE))
    if (!length(m)) next
    v <- iconv(sub(paste0("^", lab[[l]]), "", m, useBytes = TRUE), "CP1252", "UTF-8")
    if (is.na(v) || !nzchar(trimws(v))) next
    out[[l]] <- trimws(v)
  }
  out
}

# Split a list line into entries. A name may itself contain ", " ("Highest
# certificate, diploma or degree (6A)"), so a comma ends an entry only after a
# count suffix, or after text that is exactly the record name of a ONE-member
# dimension (`closers`) -- the only kind that can go without a suffix ("Percent,
# Census year (2)" is two entries). Longer record names are not closers: they
# may be cuts, and a cut can end at a comma ("Âge (en années)"). NULL when the
# line does not end on an entry boundary.
ivt_f2_vl_split <- function(s, closers) {
  out <- character(0); cur <- NULL
  for (x in strsplit(s, ", ", fixed = TRUE)[[1]]) {
    cur <- if (is.null(cur)) x else paste(cur, x, sep = ", ")
    t <- trimws(cur)
    if (grepl(IVT_VL_SUFFIX, t) || t %in% closers[!is.na(closers)]) { out <- c(out, t); cur <- NULL }
  }
  if (!is.null(cur) && nzchar(trimws(cur))) return(NULL)
  out
}

# Is record name `rec` the writer's cut of entry `ent`?
ivt_f2_vl_cut_match <- function(rec, ent) {
  if (is.null(rec) || is.na(rec) || !nzchar(rec)) return(FALSE)
  if (!grepl(IVT_VL_SUFFIX, ent)) return(rec == ent)
  if (rec == trimws(substr(ent, 1L, IVT_VL_CUT), "right")) return(TRUE)
  d <- gregexpr(".", rec, fixed = TRUE)[[1]]
  head14 <- trimws(substr(ent, 1L, IVT_VL_CUT - 1L), "right")
  any(vapply(d[d > 0L], function(i)
    paste0(substr(rec, 1L, i - 1L), substring(rec, i + 1L)) == head14, logical(1)))
}

ivt_f2_vl_suffix <- function(x)
  ifelse(grepl(IVT_VL_SUFFIX, x), sub(paste0(".*", IVT_VL_SUFFIX), "\\0", x), "")

# Per-dimension full names from the list: list(en, fr), character vectors over
# ALL descriptor dimensions, NA where the list names no dimension. NULL when the
# table has no list. `rec_fr` holds each dimension's French record name (the
# doubled-name record), used to close a French entry without a suffix. The
# French entries are tied to dimensions by POSITION and identical suffixes only:
# their text is the file's own and need not agree with the record (98-10-0660's
# list reads "Première lange officielle parlée (5)" over a "Première langue"
# record).
ivt_f2_vl_names <- function(raw, d, gd, rec_fr = NULL) {
  ln <- ivt_f2_vl_lines(raw)
  if (is.null(ln$en)) return(NULL)
  n <- length(d$dims)
  idx <- setdiff(seq_len(n), gd)
  rn <- vapply(d$dims, function(x) if (is.null(x$name)) NA_character_ else x$name, "")
  rc <- vapply(d$dims, function(x) as.numeric(x$count), 0)
  if (is.null(rec_fr)) rec_fr <- rep(NA_character_, n)
  out <- list(en = rep(NA_character_, n), fr = rep(NA_character_, n))
  one <- idx[rc[idx] == 1]                    # the dimensions that may lack a suffix
  ee <- ivt_f2_vl_split(ln$en, rn[one][!is.na(rn[one])])
  fail <- function(why) {
    ivt_fallback(paste0("The Variable List was not adopted (", why, "); dimension ",
                        "names stay as the records write them."), "canivt_vl_names")
    NULL
  }
  if (!length(ee)) return(fail("no entry boundary"))
  cand <- lapply(ee, function(e) {
    num <- if (grepl(IVT_VL_SUFFIX, e))
      as.numeric(sub(paste0(".*", IVT_VL_SUFFIX), "\\1", e)) else NA
    idx[vapply(idx, function(i) (is.na(num) || rc[i] == num) &&
                 ivt_f2_vl_cut_match(rn[i], e), logical(1))]
  })
  a <- rep(NA_integer_, length(ee))
  repeat {
    s <- which(is.na(a) & lengths(cand) == 1L)
    if (!length(s)) break
    for (j in s) if (is.na(a[j]) && length(cand[[j]]) == 1L) {
      a[j] <- cand[[j]]
      cand[-j] <- lapply(cand[-j], setdiff, a[j])
    }
  }
  if (anyNA(a) || anyDuplicated(a))
    return(fail(sprintf("%d of %d entries pair one-to-one with a dimension record",
                        sum(!is.na(a)), length(ee))))
  out$en[a] <- ee
  if (!is.null(ln$fr)) {
    ff <- ivt_f2_vl_split(ln$fr, c(rec_fr[one], rn[one]))
    ff <- ff[!is.na(ff)]
    ok <- length(ff) == length(ee) &&
      identical(ivt_f2_vl_suffix(ff), ivt_f2_vl_suffix(ee))
    if (ok) out$fr[a] <- ff
    else ivt_fallback(paste("The French Variable List does not pair with the",
                            "English one; French dimension names stay as before."),
                      "canivt_vl_names")
  }
  out
}

# Uniform dimension model, driven by the header descriptor (present in BOTH
# formats). Every dimension is described the same way: `name`, `count`, `type`
# (0x07 age-type, 0x02 gender/sex-type; geography is the first dimension,
# identified positionally rather than by type byte), `is_geography`, and, for
# the non-geography data dimensions, the decoded member `members` (labels). The
# member labels are read by slot from each dimension's own directory
# (`ivt_f2_dim_dir_labels()`); a dimension whose directory yields none is
# reported without labels. Full dimension
# names come from the Variable List (ivt_f2_vl_names) when present, otherwise the
# descriptor's (truncated) display name. Data dimensions additionally carry
# `ordinal` (the codebook member-ordinal block, when the slot directory stores
# one) so member order is available for factor levels (`ivt_members()`), and the
# FRENCH copies `members_fr` (the Desc Francais label block) + `name_fr` (the
# French dimension name, from the French "Total - ..." member) -- both read
# through the slot directory's dictionary-schema order, NULL/NA where the
# directory holds none.
ivt_f2_dimensions <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  if (is.null(d) || !length(d$dims)) return(list())
  gd <- ivt_f2_geo_dim_index(raw, d)
  # primary: read each dimension's label pair positionally from its header slot
  # directory (dimdir.R) -- keyed by dimension INDEX, so same-name and same-count
  # dimensions cannot collide, and no tail-window scan is needed.
  dirlab <- ivt_f2_dim_dir_labels(raw)
  # the member-ordinal blocks (dimdir.R): the codebook's stored member order,
  # kept on each dimension so factor levels can honour it (collect_ivt()). A
  # dimension without an ordinal block (NULL) is ordered by member id.
  dirord <- ivt_f2_dim_dir_ordinals(raw)
  # A dimension whose labels its own directory does not yield has none. The
  # whole-file scans that used to stand in (name-anchored marker blocks,
  # count-keyed blocks, the plaintext "Variables:" list) were removed
  # 2026-12-04: one 1-member dimension in the corpus reached them, and what
  # they returned was a guess. Reported, loudly; member ids stay valid.
  data_idx <- setdiff(seq_along(d$dims), gd)
  miss <- data_idx[vapply(data_idx, function(i)
    is.null(dirlab) || length(dirlab) < i || is.null(dirlab[[i]]) ||
      is.null(dirlab[[i]]$en),
    logical(1))]
  if (length(miss)) {
    miss_names <- vapply(d$dims[miss], `[[`, "", "name")
    ivt_fallback(paste(
      "Member labels for {length(miss_names)} dimension{?s} ({.val {miss_names}})",
      "are not declared in {?its/their} own director{?y/ies}; {?it is/they are}",
      "reported without labels."), class = "canivt_labels_undeclared")
  }
  # the French doubled-name record of each dimension (dim-members.R / records.R)
  # (only read when the table carries a Variable List at all)
  vl <- if (!is.null(ivt_f2_vl_lines(raw)$en)) {
    rec_fr <- vapply(seq_along(d$dims), function(i)
      if (i == gd) NA_character_
      else ivt_f2_dim_namerec_fr(raw, i, d$dims[[i]]$name), "")
    ivt_f2_vl_names(raw, d, gd, rec_fr)
  } else NULL
  lapply(seq_along(d$dims), function(i) {
    dim <- d$dims[[i]]
    is_geo <- i == gd                       # the geography dimension (dimdir.R)
    dl <- if (!is.null(dirlab) && length(dirlab) >= i) dirlab[[i]] else NULL
    members <- if (is_geo) NULL else {
      dl$en                                 # the dimension's own directory
    }
    # French member labels + the French dimension name come from the slot
    # directory's second (Desc Francais) block; the scan fallbacks are English
    # only, so these are NULL/NA on a dimension the directories miss.
    members_fr <- if (is_geo) NULL else dl$fr
    name_fr <- if (is_geo || is.null(dl)) NA_character_ else dl$name_fr
    # the Variable List states the full names (with their count suffix); the
    # records and the "Total - <name>" member are the fallbacks
    if (!is.null(vl) && !is.na(vl$fr[i])) name_fr <- vl$fr[i]
    # `dl$name_fr` already covers both sources: the "Total - <name>" member and,
    # where that is absent (the 02-gen survey facet/quantity dimensions), the
    # doubled-name marker entry read from the dimension's own slot directory
    # (dim-members.R). No whole-file marker scan is needed here.
    ordinal <- if (!is_geo && !is.null(dirord) && length(dirord) >= i)
      dirord[[i]] else NULL
    # per-member `_Description` prose (the indicator definition), when the dimension
    # carries it; NULL/absent otherwise so existing outputs are unchanged.
    description    <- if (is_geo || is.null(dl)) NULL else dl$desc_en
    description_fr <- if (is_geo || is.null(dl)) NULL else dl$desc_fr
    name <- if (!is.null(vl) && !is.na(vl$en[i])) vl$en[i]
            else if (is_geo) "Geography" else dim$name
    # the dictionary's numeric member columns: display decimals and display
    # rank, as declared (absent where the dimension has no such column)
    nums <- ivt_f2_dim_field_nums(raw, i, dim)
    # ... and every text column it declares beside its labels, verbatim
    # (geography's are columns of `metadata$geographies` instead)
    attrs <- if (is_geo || is.null(members)) list() else
      ivt_f2_dim_field_attrs(raw, i, dim, list(members, members_fr))
    # the dimension's own text (its definition), as its name records name it
    txt <- ivt_f2_dim_text(raw, i)
    list(name = name, name_fr = name_fr,
         text = txt$en, text_fr = txt$fr,
         count = dim$count, type = dim$type, is_geography = is_geo,
         members = members, members_fr = members_fr, ordinal = ordinal,
         description = description, description_fr = description_fr,
         decimals = nums$decimals, sort = nums$sort, order = nums$order,
         attributes = if (length(attrs)) attrs else NULL,
         # the member groups the dimension declares (which members a member is
         # made of), geography included -- `ivt_f2_dim_groups()`
         groups = ivt_f2_dim_groups(raw, i, dim))
  })
}

# The table's identity -- product id, title in both languages, universe -- from
# the text blobs the LANGUAGE TABLE names (`ivt_f2_languages()`, records.R): the
# English record's texts give the English fields, the French record's the French
# title. Nothing is searched for outside those entries and no text is scored for
# its language. (This replaces a regex over the first 8,000 bytes of the file
# and, for the older exports, a content score that told the English identity
# blob from the French one.)
#
# Three shapes of text exist, all read here:
#   * labelled, inline -- "Product ID: <digits>", "Title: <title>",
#     "Universe: <universe>" (French "Titre : <titre>"); the `02 00 20 00`
#     survey blob is the same with the value on the next line
#     ("Title:\r\n<title>\r\nSource:\r\n<source>");
#   * bare -- "<product_id>\r\n<title>": a first line that is ONE token of at
#     most 40 characters is the id, the next line the title (the 1981 / 1991
#     exports). A first line with a space is a heading, not an id
#     ("TABLE SUMMARY\r\nQuality of data:" on SP3_ZQENRG_EMPLOY1).
# Returns list(product_id, title_en, title_fr, universe), each NA where the
# declared texts do not state it; NULL when the file has no language table.
ivt_f2_master_identity <- function(raw) {
  lt <- ivt_f2_language_texts(raw)
  if (is.null(lt)) return(NULL)
  out <- list(product_id = NA_character_, title_en = NA_character_,
              title_fr = NA_character_, universe = NA_character_)
  grab <- function(t, re) {
    m <- regmatches(t, regexec(re, t))[[1]]
    if (length(m) >= 2L && nzchar(trimws(m[2L]))) trimws(m[2L]) else NA_character_
  }
  bare <- function(t) {
    p <- trimws(strsplit(t, "\r\n", fixed = TRUE)[[1]])
    p <- p[nzchar(p)]
    if (length(p) >= 2L && nchar(p[1L]) <= 40L && !grepl("[[:space:]]", p[1L]) &&
        !grepl("^(Title|Titre)\\s*:?$", p[1L], ignore.case = TRUE)) p[1:2]
    else NULL
  }
  set <- function(k, v) if (is.na(out[[k]]) && !is.na(v)) out[[k]] <<- v
  for (i in seq_len(nrow(lt))) {
    if (lt$len[i] < 5) next
    t <- raw_to_latin1(raw[(lt$off[i] + 5L):(lt$off[i] + lt$len[i])])
    if (lt$language[i] == "en") {
      id <- grab(t, "Product ID:\\s*([0-9]+)")
      ti <- grab(t, "Title:\\s*([^\r\n]+)")
      set("universe", grab(t, "Universe:\\s*([^\r\n]+)"))
      if (is.na(id) && is.na(ti) && !is.null(b <- bare(t))) { id <- b[1L]; ti <- b[2L] }
      set("product_id", id); set("title_en", ti)
    } else {
      ti <- grab(t, "Titre\\s*:\\s*([^\r\n]+)")
      if (is.na(ti) && !is.null(b <- bare(t))) ti <- b[2L]
      set("title_fr", ti)
    }
  }
  out
}

# Footnotes for the legacy format. Unlike the modern framed "Footnote N" / "Renvoi
# N" records, the legacy notes block is one text blob (header `01 01 <u16 len>`)
# with sections; the footnotes are "(N) <text>" lines under a "Footnotes" section
# header ("Footnote(s)" on the 1991 profile exports), ending at the next section
# header ("Abbreviations"). The blob is a
# MASTER-directory entry the language table names (`ivt_f2_language_texts()`,
# records.R), recognised by its section header and tagged with that record's
# language -- never a raw byte window, never an entry no language names, and
# never through the header's first table (the free list, `slots.R`). No such
# entry: no legacy footnotes.
# Validated against 1003011 (40 footnotes, 1..40).
ivt_f2_legacy_footnotes <- function(raw) {
  span <- NULL; lang <- NA_character_
  lt <- ivt_f2_language_texts(raw)
  if (is.null(lt)) return(list())
  for (r in seq_len(nrow(lt))) {
    off <- lt$off[r]; ln <- lt$len[r]
    if (ln < 64L || off + ln > length(raw)) next
    txt <- raw_to_latin1(raw[(off + 1L):(off + ln)])
    if (grepl("(^|\r\n)Footnote(s|\\(s\\))\r\n", txt)) {
      span <- c(off + 1L, off + ln); lang <- lt$language[r]; break
    }
  }
  if (is.null(span)) return(list())
  lines <- strsplit(raw_to_latin1(raw[span[1]:span[2]]), "\r\n", fixed = TRUE)[[1]]
  lines <- trimws(lines)
  # the section header is "Footnotes" on the 1991 crosstab exports (1003011) but
  # "Footnote(s)" on the 1991 profile exports (98F0172X / 95F0170X)
  fh <- which(lines %in% c("Footnotes", "Footnote(s)"))
  if (!length(fh)) return(list())
  out <- list()
  for (i in (fh[length(fh)] + 1L):length(lines)) {
    L <- lines[i]
    if (!nzchar(L)) next
    m <- regmatches(L, regexec("^\\(([0-9]+)\\)\\s*(.*)$", L))[[1]]
    if (length(m) != 3L) break             # reached the next section header
    out[[length(out) + 1L]] <- list(language = lang,
                                    number = as.integer(m[2]), text = trimws(m[3]))
  }
  out
}

# The legacy "(N)" footnotes (`ivt_f2_legacy_footnotes()`) are a table-wide numbered
# note list; a member CITES a note by embedding its number as a "(N)" marker in the
# member label (the 1991/2001 profiles: `"1307 Other non-university ... (19) (20)"`
# cites notes 19 and 20; `"2604 Average value of dwelling (26) $"` cites 26 before a
# unit suffix). This parses those references from the member labels of every
# dimension (geography included -- its names come from `geo_names`), returning a
# data frame (dimension, member_id, note). Only numeric parens whose value is a
# valid footnote number (1..n_notes) are references -- so the leading profile line
# number (not parenthesised) and non-numeric parentheticals like
# "(non-institutional)" are ignored, and a modern table (whose data-dim labels carry
# no numeric parens at all) yields nothing. `dims` is the metadata dimension list.
ivt_f2_note_refs <- function(dims, geo_names, n_notes) {
  if (is.na(n_notes) || n_notes < 1L) return(NULL)
  rows <- list()
  for (d in dims) {
    labs <- if (isTRUE(d$is_geography)) geo_names else d$members
    if (!length(labs)) next
    for (mid in seq_along(labs)) {
      L <- labs[[mid]]
      if (is.na(L) || !nzchar(L)) next
      nums <- regmatches(L, gregexpr("\\(([0-9]+)\\)", L))[[1]]
      if (!length(nums)) next
      nums <- as.integer(gsub("[()]", "", nums))
      nums <- unique(nums[!is.na(nums) & nums >= 1L & nums <= n_notes])
      for (nn in nums)
        rows[[length(rows) + 1L]] <- data.frame(dimension = d$name,
                                                member_id = mid, note = nn)
    }
  }
  if (!length(rows)) return(NULL)
  do.call(rbind, rows)
}

# Attach the parsed "(N)" member references to the legacy footnote records: a note
# cited by members becomes scope = "member" (with `dimension`, `member_refs` = the
# cited member ids, and `member_id` when a single member cites it); a note no member
# cites stays scope = "table" (a general table note). Only records still carrying an
# unresolved scope (NA -- the legacy path) are touched, so modern column-attributed
# notes are never overwritten. This is QUIET (not an `ivt_fallback()`): the "(N)"
# marker is the file's OWN footnote-reference notation (the pre-DGUID analogue of the
# modern note columns -- Beyond 20/20 renders it as the superscript link), so
# reading it is the PRIMARY linkage read, not a heuristic fallback for a failed
# positional one, and it self-validates (every ref resolves to an existing note
# 1..n_notes) -- exactly like the quiet label-indentation `parent_id`/`depth`
# derivation. Every corpus legacy note cites members of a single dimension; a note
# spanning several dimensions keeps `dimension = NA` (member_refs still lists them).
ivt_f2_attach_legacy_refs <- function(footnotes, dims, geo_names) {
  if (!length(footnotes)) return(footnotes)
  n_notes <- suppressWarnings(max(vapply(footnotes, `[[`, 0L, "number"), na.rm = TRUE))
  refs <- ivt_f2_note_refs(dims, geo_names, n_notes)
  lapply(footnotes, function(f) {
    if (!is.na(f$scope)) return(f)                 # keep already-attributed notes
    r <- if (is.null(refs)) NULL else refs[refs$note == f$number, , drop = FALSE]
    if (is.null(r) || !nrow(r)) { f$scope <- "table"; return(f) }
    dref <- unique(r$dimension)
    f$scope <- "member"
    f$member_refs <- sort(unique(r$member_id))
    f$dimension <- if (length(dref) == 1L) dref else NA_character_
    f$member_id <- if (nrow(r) == 1L) r$member_id[[1]] else NA_integer_
    f
  })
}

# Canonical geography column order of `metadata$geographies`: the KEY columns first
# (member_id, display label, schema name, uid -- the documented leading
# schema), then the French copies, then the attribute set. Columns a vintage
# does not store are skipped; decoded columns outside the set (the flow sides
# geo_res_*/geo_work_*, has_data, and the dictionary columns passed through
# under their own field names) follow in their own order.
IVT_GEO_COLS <- c("member_id", "geo_label", "geo_name", "geo_uid",
                  "geo_label_fr", "geo_name_fr", "geo_label_unof", "geo_level",
                  "geo_level_fr", "geo_depth", "geo_parent_id", "geo_type", "geo_type_fr",
                  "geo_type_abbr", "geo_type_abbr_fr", "prov_abbr",
                  "prov_abbr_fr", "alt_geo_code", "pr_code",
                  "dqf_code", "dqf_note", "dqf_note_fr", "dqf_note_truncated",
                  "tnr_short_form", "tnr_short_form_fr", "tnr_long_form",
                  "tnr_long_form_fr")

ivt_geo_col_order <- function(nms)
  c(intersect(IVT_GEO_COLS, nms), setdiff(nms, IVT_GEO_COLS))

# Read the full codebook metadata for ANY supported family. The descriptor-driven
# dimension model and the codebook member/footnote scans are format-agnostic; only
# geography is a dimension like the others, read from its field dictionary
# (`geography.R`).
# `geographies` is a uniform list with `member_id`, an optional `geo_name`, and an
# optional `geo_uid` (the DGUID, or the bare GEOUID for pre-DGUID tables).
ivt_f2_metadata <- function(raw, dir = NULL) {
  out <- ivt_f2_metadata_slots(raw, dir)
  # the languages the file declares, and the metadata named by them: `_fr` is
  # only the second language's slot (lang.R)
  out$languages <- ivt_f2_language_names(raw, length(out$dimensions))
  ivt_lang_declare(out, out$languages)
}

# The metadata under the two language SLOTS ("en" / "fr" = first / second
# declared language), as every reader below files it.
ivt_f2_metadata_slots <- function(raw, dir = NULL) {
  # Identity comes from the text blobs the language table names, in every
  # generation (`ivt_f2_master_identity()`); a file without one states none.
  info <- ivt_f2_master_identity(raw)
  if (is.null(info))
    info <- list(product_id = NA_character_, title_en = NA_character_,
                 title_fr = NA_character_, universe = NA_character_)
  # The title blocks (records.R) declare the table title per language; they fill
  # what the identity text did not supply (custom extracts, Business Patterns,
  # the survey generations). An identity "title" that is empty or holds control
  # bytes is not a title. Drop it so the declared one can stand.
  for (k in c("title_en", "title_fr")) {
    t <- info[[k]]
    if (!is.null(t) && !is.na(t) &&
        (!nzchar(trimws(t)) || grepl("[\001-\010\016-\037]", t, useBytes = TRUE)))
      info[[k]] <- NA_character_
  }
  tt <- ivt_f2_declared_title(raw)
  if (is.na(info$title_en) || is.na(info$title_fr)) {
    if (is.na(info$title_en)) info$title_en <- tt$en
    if (is.na(info$title_fr) && !identical(tt$fr, info$title_en))
      info$title_fr <- tt$fr
  }
  dims <- ivt_f2_dimensions(raw)
  n_geo <- ivt_f2_geo_count(raw)
  # `n_geo == 0`: the table has NO geography dimension (the survey generations'
  # regional dimensions carry no geographic identifiers and stay ordinary data
  # dimensions -- ivt_f2_geo_dim_index() returned 0). Skip the geography read;
  # `geographies` is left an empty member table.
  if (!is.na(n_geo) && n_geo == 0L) {
    g <- list()
  } else {
    g <- ivt_f2_geo_read(raw)
    g <- ivt_f2_geo_fill_label(g)
    g <- ivt_f2_flag_dqf_note_truncation(g)
    ivt_f2_check_geo_count(raw, length(g$geo_uid))
    ivt_f2_check_geo_names(g$geo_name)
  }
  # pack every decoded per-member geography column (bilingual labels/names, uid,
  # aggregation level, geography type / municipal status, quality flag + note,
  # non-response rate, ...), member_id first and all-NA columns dropped -- the
  # attribute set varies by vintage and only what the file stores is exposed.
  # A column is OMITTED (not stored as a NULL slot) when undecoded, so the result
  # is always RECTANGULAR (every present column has `member_id` length) and can be
  # coerced with `tibble::as_tibble()` / `as.data.frame()`. Callers test presence
  # with `geographies[["geo_name"]]` etc., which returns NULL for an absent column
  # just as it did for the old NULL slot.
  n_members <- if (!is.null(g$geo_uid)) length(g$geo_uid)
               else if (!is.null(g$geo_name)) length(g$geo_name)
               else if (!is.na(n_geo)) as.integer(n_geo) else 0L
  # The ROSTER is the descriptor's member count, not the codebook reader's tally.
  # `cells$geo` carries member ids 1..n_geo whatever the codebook yielded, so a
  # short read must leave those members present-but-unlabelled rather than absent,
  # or a join against the cells silently loses them. The shortfall is already LOUD
  # (`ivt_f2_check_geo_count()` above); this only keeps the table addressable.
  # Never the other way round -- a read LONGER than declared is left alone so the
  # extra members stay visible next to the warning.
  if (!is.na(n_geo) && n_geo > n_members) n_members <- as.integer(n_geo)
  geographies <- list(member_id = seq_len(n_members))
  for (col in ivt_geo_col_order(setdiff(names(g), "member_id"))) {
    v <- g[[col]]
    if (is.null(v)) next
    if (length(v) < n_members) length(v) <- n_members     # pad short columns to NA
    # all-NA attribute columns are dropped; geo_name / geo_uid are kept even
    # all-NA (their presence is the path marker downstream consumers key on)
    if (!col %in% c("geo_name", "geo_uid") && all(is.na(v))) next
    geographies[[col]] <- v
  }
  # The label HIERARCHY, from the leading-space indentation the display label
  # carries verbatim ("Canada" > "  British Columbia" > "    Vancouver"). This is
  # the one piece of per-member geography context that the member-level table
  # used to hold and nothing else did; it belongs here, one row per geography,
  # rather than repeated once per geography column in the factor levels. Read off
  # `geo_label` (the file's own display name, which keeps the indentation) and
  # fall back to `geo_name` for the vintages that store no separate label.
  # Skipped entirely when the axis is flat, like any other undecoded column --
  # a table with no indented members gains no all-zero columns.
  # The geography dimension's numeric dictionary columns. `_Sort` is a member
  # attribute like any other (`geo_sort`). `_Decimals` on geography is in
  # practice one value for the whole axis -- the precision of the table's cells
  # -- reported once as `metadata$decimals`; a file that varies it by member
  # gets a `geo_decimals` column instead.
  gdim <- Filter(function(d) isTRUE(d$is_geography), dims)
  geo_decimals <- NULL
  if (length(gdim)) {
    gs <- gdim[[1L]]$sort; gdec <- gdim[[1L]]$decimals
    if (!is.null(gs) && length(gs) == n_members) geographies$geo_sort <- gs
    go <- gdim[[1L]]$order
    if (!is.null(go) && length(go) == n_members) geographies$geo_order <- go
    if (!is.null(gdec) && length(gdec) == n_members) {
      if (length(unique(gdec)) == 1L) geo_decimals <- gdec[1L]
      else geographies$geo_decimals <- gdec
    }
  }
  # Where no geography column gives it, the table record's own decimals word
  # does, when it is set (records.R; 48 corpus tables, none of which has the
  # column's table-wide value, so the two cannot disagree).
  if (is.null(geo_decimals) && is.null(geographies$geo_decimals))
    geo_decimals <- ivt_f2_table_decimals(raw)
  # (kept once here, not twice: the geography dimension entry carries neither)
  dims <- lapply(dims, function(d) {
    if (isTRUE(d$is_geography)) d$decimals <- d$sort <- d$order <- NULL
    d
  })
  glab <- if (!is.null(geographies$geo_label)) geographies$geo_label
          else geographies$geo_name
  if (!is.null(glab)) {
    # spaces-per-level from the labels themselves rather than the data
    # dimensions' fixed 2 -- the census-of-agriculture geography axis indents one
    # space per level, which a fixed unit collapses (see ivt_label_indent_unit)
    unit <- ivt_label_indent_unit(ivt_label_indent(glab))
    gdepth <- ivt_label_depth(glab, unit = unit)
    if (any(gdepth > 0L)) {
      geographies$geo_depth <- gdepth
      geographies$geo_parent_id <- ivt_label_parent(glab, unit = unit)
      # re-apply the canonical order so the two land next to geo_level rather
      # than after the attribute set they are not part of
      geographies <- geographies[ivt_geo_col_order(names(geographies))]
    }
  }
  list(
    product_id        = info$product_id,
    title_en          = info$title_en,
    title_fr          = info$title_fr,
    universe          = info$universe,
    # titles of title blocks no language record names: stated by the file, in a
    # language it does not declare (character(0) on all but a few extracts)
    title_undeclared  = setdiff(tt$undeclared, c(info$title_en, info$title_fr)),
    dimensions        = dims,                                  # uniform per-dim model
    dimension_names   = vapply(dims, `[[`, "", "name"),
    dimension_names_fr = vapply(dims, function(d)
                          if (is.null(d$name_fr)) NA_character_ else d$name_fr, ""),
    dimension_counts  = vapply(dims, `[[`, NA_integer_, "count"),
    geographies       = geographies,
    decimals          = geo_decimals,
    n_geographies     = if (!is.na(n_geo)) n_geo else 0L,
    # the pre-DGUID exports keep their notes as "(N) <text>" lines in a
    # master-directory text blob; every other table as framed records in the
    # dimension directories. Which one a file has is read off the file: the
    # blob's "Footnotes" section, when the master directory lists one.
    footnotes         = {
      lf <- ivt_f2_legacy_footnotes(raw)
      if (length(lf))
        ivt_f2_attach_legacy_refs(
          ivt_f2_footnote_finalize(lf),
          dims, if (!is.null(geographies[["geo_name"]]))
                  geographies[["geo_name"]]
                else geographies[["geo_label"]])
      else ivt_f2_footnotes(raw, dims)
    },
    # the data-quality-flag legend (dimdir.R; NULL when the table carries none)
    dqf_legend        = ivt_f2_dqf_legend(raw),
    # the 32-byte table record, word by word under its byte offsets (records.R)
    table_record      = ivt_f2_table_record_fields(raw),
    # ... and its span read out: first / last reference date and periods per
    # year, on a time-series table (NULL otherwise)
    reference_period  = ivt_f2_reference_period(raw),
    # the layout the table was saved in: per dimension, row / column / other
    # and its order there (records.R; NULL where the file keeps none)
    view              = {
      vw <- ivt_f2_view(raw, length(dims))
      if (!is.null(vw))
        vw <- cbind(vw[1L], name = vapply(dims, `[[`, "", "name"), vw[-1L])
      vw
    }
  )
}

# Ensure every footnote record carries the uniform field set (language, number,
# text, scope, dimension, member_id) and renumber `number` per language over the
# final ordered list. Keeps the output rectangular across every producing path
# (dir / table / legacy), so write.R and `as_tibble()` never see a
# ragged list. `default_scope` tags records a path cannot attribute (the
# legacy "(N)" list) -- NA there rather than a guessed scope.
ivt_f2_footnote_finalize <- function(fns, default_scope = NA_character_) {
  if (!length(fns)) return(fns)
  counts <- c(en = 0L, fr = 0L, und = 0L)
  lapply(fns, function(f) {
    lang <- f$language
    # NA: a note in a column whose language the file does not declare
    ci <- if (is.na(lang)) "und" else lang
    counts[[ci]] <<- counts[[ci]] + 1L
    member_id <- if (is.null(f$member_id)) NA_integer_ else f$member_id
    # `member_refs` is the full set of member ids a note annotates (within
    # `dimension`); modern member notes annotate exactly one (so it mirrors
    # member_id), the legacy "(N)" notes can annotate many (attached later).
    refs <- if (!is.null(f$member_refs)) f$member_refs
            else if (!is.na(member_id)) member_id else integer(0)
    list(language = lang, number = counts[[ci]], text = f$text,
         scope = if (is.null(f$scope)) default_scope else f$scope,
         dimension = if (is.null(f$dimension)) NA_character_ else f$dimension,
         member_id = member_id, member_refs = refs)
  })
}

# Footnotes for the modern (framed "Footnote N"/"Renvoi N") format, attributed to a
# scope. Table-level (cube) notes come from the text entries the language table
# names (`ivt_f2_table_footnotes()`); dimension- and member-level notes from the
# per-dimension slot directories (`ivt_f2_dir_footnotes()`, dimdir.R), which list
# each footnote as an entry of the dimension it annotates and split member vs
# dimension scope by the dimension's note columns. Every record carries `scope`
# ("table"/"dimension"/"member"), `dimension` and `member_id`. There is no text
# scan behind the two: the tail scan that used to stand here supplied nothing on
# any of the 193 corpus tables and was removed 2026-12-04.
ivt_f2_footnotes <- function(raw, dims = NULL) {
  dim_names <- if (length(dims)) vapply(dims, `[[`, "", "name") else NULL
  ivt_f2_footnote_finalize(c(ivt_f2_table_footnotes(raw),
                             ivt_f2_dir_footnotes(raw, dim_names = dim_names)))
}

# Output column name per data dimension. `datacols` is the cells' data-column
# order (the structural slugs, in descriptor order). `dim_names` selects "slug"
# (keep the terse structural names, e.g. `age`/`tenure`) or "label" (the full
# English dimension name from the metadata -- Variable List, count-stripped --
# e.g. `Age of primary household maintainer`). Both `ivt_tidy()` and
# `ivt_members()` name columns through this, so the tidy output and the level
# sidecar always agree. Names are made unique so two dimensions sharing a leading
# word (slug) or a display name (label) stay distinct. `language` picks the label:
# "fr" uses each dimension's French name (`name_fr`), falling back to the English
# name when the file carries none (e.g. the Statistics dimension).
ivt_data_colnames <- function(datacols, meta, dim_names = c("slug", "label"),
                              language = "en") {
  dim_names <- match.arg(dim_names)
  if (dim_names == "slug" || !length(datacols)) return(datacols)
  data_dims <- Filter(function(d) !d$is_geography, meta$dimensions)
  nm <- datacols
  for (j in seq_along(datacols)) {
    if (j > length(data_dims)) break
    d <- data_dims[[j]]
    v <- if (language == "fr" && !is.null(d$name_fr) && !is.na(d$name_fr) &&
             nzchar(d$name_fr)) d$name_fr else d$name
    if (!is.null(v) && !is.na(v) && nzchar(v)) nm[j] <- v      # else keep the slug
  }
  make.unique(nm, sep = "")
}

# Normalise a language argument to its SLOT, "en" or "fr" (lang.R). `langs` is
# the table's `metadata$languages`: the argument may be a declared code
# ("es"), the file's own name for the language ("Español") or a common alias
# (en/eng/english, fr/fra/fre/french/francais, es/spa/spanish/espanol),
# case-insensitive. Without `langs`, or on an English / French table, the
# slots are the languages. A language the table does not declare is an error
# -- never a quiet answer in another one.
IVT_LANG_ALIAS <- list(
  en = c("eng", "english"),
  fr = c("fra", "fre", "french", "francais", "fran\u00e7ais"),
  es = c("spa", "esp", "spanish", "espanol", "espa\u00f1ol"))
ivt_norm_lang <- function(language = "en", langs = NULL) {
  codes <- ivt_lang_codes(langs)
  l <- tolower(trimws(as.character(language)[1]))
  for (i in seq_along(codes)) {
    own <- if (is.null(langs)) NULL else
      tolower(as.character(langs$name[as.character(langs$code) == codes[i]]))
    if (l %in% c(codes[i], IVT_LANG_ALIAS[[codes[i]]], own[!is.na(own)]))
      return(IVT_LANG_SLOTS[i])
  }
  if (identical(codes, IVT_LANG_SLOTS))
    cli::cli_abort(c(
      "Unknown {.arg language} value {.val {language}}.",
      i = 'Use {.val en} / {.val eng} for English or {.val fr} / {.val fra} for French.'))
  cli::cli_abort(c(
    "Unknown {.arg language} value {.val {language}}.",
    i = "This table declares {.val {codes}}."))
}

# Label a decoded cell table (any family): geography by name and/or uid, each data
# dimension by its member name. Cells are keyed by 1-based member ids (`geo`, plus
# one column per data dimension), so labels join by direct indexing. Data columns
# are named by `dim_names` (the full dimension label by default, the terse
# structural slug when "slug"). `language` selects English ("en") or French
# ("fr") labels throughout -- geography names, member labels and the data column
# names -- falling back to English wherever the file carries no French copy (the
# language-neutral `geo_uid` is unaffected).
ivt_f2_tidy <- function(x, trim_labels = TRUE, dim_names = c("slug", "label"),
                        language = "en", depth = FALSE, unique_labels = TRUE) {
  dim_names <- match.arg(dim_names)
  cells <- x$cells
  meta <- x$metadata
  fix <- if (trim_labels) trimws else identity
  geo <- meta$geographies
  # language-aware geography getter: the French copy (`<key>_fr`) when
  # language == "fr" and it is present, else the English column.
  gval <- function(key) {
    if (language == "fr" && !is.null(geo[[paste0(key, "_fr")]]))
      geo[[paste0(key, "_fr")]] else geo[[key]]
  }
  # geography columns, included only when the file declares them: `geo_label`
  # (display Member Name), `geo_name` (schema GEO_NAME), `geo_uid`, `geo_level`.
  # If nothing is available, fall back to the bare member id.
  out <- tibble::tibble(.rows = nrow(cells))
  if (!is.null(geo[["geo_label"]])) out$geo_label <- fix(gval("geo_label"))[cells$geo]
  if (!is.null(geo[["geo_name"]]))  out$geo_name  <- fix(gval("geo_name"))[cells$geo]
  if (!is.null(geo[["geo_uid"]]))   out$geo_uid   <- geo[["geo_uid"]][cells$geo]
  if (!is.null(geo[["geo_level"]])) out$geo_level <- fix(gval("geo_level"))[cells$geo]
  # origin-destination flow tables (2011 NHS) decode geography as two geographies:
  # place of residence (`geo_res_*`) and place of work (`geo_work_*`).
  for (side in c("geo_res_name", "geo_res_uid", "geo_work_name", "geo_work_uid")) {
    if (!is.null(geo[[side]]))
      out[[side]] <- if (grepl("_uid$", side)) geo[[side]][cells$geo]
                     else fix(gval(side))[cells$geo]
  }
  # bare member-id fallback -- only when the table HAS a geography dimension
  # (a survey table without one has no `geo` cells column at all)
  if (ncol(out) == 0L && !is.null(cells[["geo"]])) out$geo <- cells$geo
  # the non-geography data columns of `cells` line up with the non-geography
  # dimensions in declaration order; label each from its dimension's member list.
  datacols <- setdiff(names(cells), c("geo", "value", "symbol", "status"))
  data_dims <- Filter(function(d) !d$is_geography, meta$dimensions)
  outnames <- ivt_data_colnames(datacols, meta, dim_names, language)
  for (j in seq_along(datacols)) {
    col <- datacols[j]
    d <- if (j <= length(data_dims)) data_dims[[j]] else NULL
    labs <- if (is.null(d)) NULL
      else if (language == "fr" && !is.null(d$members_fr) &&
               length(d$members_fr) == length(d$members)) d$members_fr
      else d$members
    # trimmed labels are made unique (`ivt_unique_labels()`) unless the caller
    # asks for them as declared: two members that share a name are told apart
    # by their ancestors, so a filter on a label never silently selects more
    # than one member
    out[[outnames[j]]] <- if (is.null(labs)) cells[[col]]
      else ivt_written_labels(labs, trim_labels, unique_labels)[cells[[col]]]
    # optional per-member hierarchy depth, read from the label indentation of the
    # (untrimmed) member list -- a `<col>_depth` integer column right after the
    # dimension. Opt-in so default output, parquet and members sidecar are unchanged.
    if (depth && !is.null(labs))
      out[[paste0(outnames[j], "_depth")]] <- ivt_label_depth(labs)[cells[[col]]]
  }
  out$value <- cells$value
  out
}
