# Geography, read through the dimension's FIELD DICTIONARY.
#
# A geography is a dimension like any other: its directory is a column store
# (`fields.R`), its `Code` column declares the member slots, and every attribute
# the file holds about a member -- display label, name, identifier, level, type,
# quality flag, non-response rate -- is a named text column addressed BY SLOT.
# Nothing here locates a block by what it looks like: the dictionary names the
# columns, the chunk index says where each one is, and the slot map says which
# record belongs to which member.
#
# What remains content-driven is DERIVATION, not location: several vintages
# store one combined display string per member ("Vancouver (5915022) CY 00000",
# "St. John's (001) ... / Bay Roberts (005) ...") and the name, code, type and
# flag are split out of that declared column (`ivt_f2_parse_inline()`,
# `ivt_f2_flow_sides()`). A declared column always wins over a parsed token.

# Every text column of dimension `k` at the member slots `pos`:
# `list(fields, cols)` -- `fields` the dictionary rows of the non-system text
# columns, `cols` one character vector per row (`NA` where a slot holds no
# value; an all-`NA` vector for a column that was never written). NULL when the
# dimension has no dictionary or a written chunk of any column does not parse:
# a column store is read whole or not at all.
ivt_f2_dim_field_table <- function(raw, k, pos) {
  f <- ivt_f2_dim_fields(raw, k)
  if (is.null(f) || !length(pos)) return(NULL)
  tf <- ivt_f2_label_fields(f)
  cols <- vector("list", length(tf))
  for (j in seq_along(tf)) {
    ch <- ivt_f2_field_chunks(raw, f, tf[j])
    if (is.null(ch)) return(NULL)
    if (!length(ch) || !any(ch > 0L)) {              # declared, never written
      cols[[j]] <- rep(NA_character_, length(pos)); next
    }
    v <- tryCatch(ivt_f2_field_text(raw, f, tf[j]), error = function(e) NULL)
    if (is.null(v)) return(NULL)
    cols[[j]] <- sub("[\r\n]+$", "", v[pos])         # NA past the written slots
  }
  fl <- f[tf, , drop = FALSE]
  attr(fl, "dir") <- NULL
  list(fields = fl, cols = cols)
}

# The canonical output column of one geography dictionary field, by the
# file's OWN field name: the modern schema's stems (`GEO_NAME`, `DGUID`,
# `DQF_CODE` ..., `ivt_f2_stem_col()`), else the older exports' vocabulary
# (`ivt_f2_geo_field_role()`). NA for a column that is not surfaced.
ivt_f2_geo_dict_role <- function(name) {
  vapply(name, function(nm) {
    stem <- sub("_(EN|FR)$", "", nm)
    if (startsWith(stem, "TNR_LONG")) return("tnr_long_form")
    r <- ivt_f2_stem_col(stem)
    if (!is.na(r)) return(if (r == "dguid") "geo_uid" else r)
    if (grepl("^type$", trimws(nm), ignore.case = TRUE)) return("geo_type_abbr")
    # "Unof. / Non-of.": the label column of the table's third, language-neutral
    # ("unofficial") language -- declared on every dimension, written only for
    # geography
    if (grepl("^unof", trimws(nm), ignore.case = TRUE)) return("geo_label_unof")
    ivt_f2_geo_field_role(nm)
  }, character(1), USE.NAMES = FALSE)
}

# The geography table of a file, from the geography dimension's field
# dictionary. Returns a tibble (`member_id` first) or NULL when the file has no
# geography dimension, the dimension has no dictionary, or a column fails to
# parse -- the caller's fallback chain then runs, loudly.
ivt_f2_geo_dict <- function(raw)
  ivt_memo(raw, "geo_dict", function() ivt_f2_geo_dict_impl(raw))

ivt_f2_geo_dict_impl <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  if (is.null(d) || !length(d$dims)) return(NULL)
  gk <- ivt_f2_geo_dim_index(raw, d)
  if (is.na(gk) || gk < 1L) return(NULL)
  dim <- d$dims[[gk]]
  n <- as.integer(dim$count)
  if (is.na(n) || n < 1L) return(NULL)
  pos <- if (is.null(dim$slots)) seq_len(n) else as.integer(dim$slots)
  if (length(pos) != n) return(NULL)
  tb <- ivt_f2_dim_field_table(raw, gk, pos)
  if (is.null(tb)) return(NULL)
  f <- tb$fields; cols <- tb$cols
  has <- vapply(cols, function(v) !all(is.na(v)), logical(1))
  role <- ivt_f2_geo_dict_role(f$name)
  # the first column carrying a role, preferring one that holds values and is
  # not the French copy of a bilingual attribute pair
  # `used` collects the columns an output column was read from: whatever is
  # left over is passed through under its own field name (`extras()`)
  used <- integer(0)
  pick <- function(r, lang = NULL) {
    i <- which(!is.na(role) & role == r & has)
    if (!is.null(lang)) i <- i[f$lang[i] == lang]
    else if (any(f$lang[i] != 2L)) i <- i[f$lang[i] != 2L]
    if (!length(i)) return(NULL)
    used <<- c(used, i[1L])
    cols[[i[1L]]]
  }
  # Every declared text column that holds a value and fed no output column,
  # verbatim: nothing the dictionary declares about a member is dropped
  # because its name is outside the vocabulary above. The French copy of a
  # surfaced attribute is `<column>_fr`; any other column is named by a slug
  # of the file's own field name. A column that repeats a surfaced one value
  # for value (the `_FR` copy of a code) carries nothing and is left out.
  extras <- function(g) {
    i <- setdiff(which(has), used)
    if (!length(i)) return(g)
    nms <- rep(NA_character_, length(i))
    for (j in seq_along(i)) {
      r <- role[i[j]]
      if (is.na(r) || f$lang[i[j]] != 2L || !(r %in% names(g))) next
      if (sum(role[i] == r & f$lang[i] == 2L, na.rm = TRUE) == 1L &&
          any(role[used] == r & f$lang[used] != 2L, na.rm = TRUE))
        nms[j] <- paste0(r, "_fr")
    }
    free <- is.na(nms)
    nms[free] <- ivt_f2_geo_extra_names(f$name[i[free]], c(names(g), nms[!free]))
    for (j in seq_along(i)) {
      v <- trimws(cols[[i[j]]])
      if (any(vapply(g, function(o) identical(as.character(o), v), logical(1)))) next
      g[[nms[j]]] <- v
    }
    g
  }
  # the member's display label: the column each language's NAME RECORD names
  # (`ivt_f2_name_pointers()`, records.R). A record naming the `Code` column
  # declares no label column (the codes are the geography); two records
  # naming one column declare one label, not an English and a French one.
  ptr <- ivt_f2_name_pointers(raw, gk)
  label_is_id <- FALSE
  if (!is.null(ptr)) {
    pk <- ivt_f2_label_pick(NULL, NULL, ptr)
    pk <- match(pk, as.integer(rownames(f)))
    pk[!is.na(pk) & !has[pmax(pk, 1L)]] <- NA_integer_
    en_i <- pk[1L]; fr_i <- pk[2L]
    label <- if (!is.na(en_i)) cols[[en_i]] else NULL
    # one column named by BOTH languages' records and declared a code: the
    # label is the member's identifier, and the column keeps that role
    w <- ptr$label[match(c("en", "fr"), ptr$language)]
    label_is_id <- !is.na(en_i) && !anyNA(w) && w[1L] == w[2L] &&
      role[en_i] %in% c("geo_code", "geo_uid")
  } else {
    # no name records: the dictionary's own language tags, else the column
    # its field name says is the name
    en_i <- which(f$lang == 1L & has)[1L]
    fr_i <- which(f$lang == 2L & has)[1L]
    label <- if (!is.na(en_i)) cols[[en_i]] else pick("geo_name")
    if (!is.null(label))
      ivt_fallback(paste(
        "The geography dimension's name records do not name its label column;",
        "it was taken from the dictionary's language tags / field names."),
        class = "canivt_geo_label_unnamed")
  }
  lab_fr <- if (!is.na(fr_i)) cols[[fr_i]] else NULL
  # the label columns are spoken for: they carry no attribute role
  li <- c(en_i, fr_i)[!is.na(c(en_i, fr_i))]
  if (!label_is_id) role[li] <- NA_character_
  used <- c(used, li)
  if (!isTRUE(dim$declared))
    ivt_fallback(paste(
      "The geography dimension's `Code` column does not declare its member",
      "slots; its {n} members were read from the first {n} slots of the",
      "dictionary's columns."), class = "canivt_geo_undeclared")
  g <- NULL
  if (is.null(label)) {
    # no text column at all: the member codes ARE the geography
    cs <- ivt_f2_dim_code_slots(raw, gk)
    if (is.null(cs) || length(cs$codes) != n || anyNA(cs$codes) ||
        isTRUE(cs$time)) return(NULL)
    return(tibble::tibble(member_id = seq_len(n), geo_name = cs$codes,
                          geo_uid = cs$codes))
  }
  if (any(startsWith(f$name, "GEO_NAME"))) {
    # the modern attribute schema: every output column is a dictionary column
    g <- list(geo_label = label, geo_label_fr = lab_fr,
              geo_name = pick("geo_name", 1L), geo_name_fr = pick("geo_name", 2L))
    for (r in c("geo_uid", "geo_level", "geo_type", "geo_type_abbr", "prov_abbr",
                "alt_geo_code", "pr_code", "dqf_code", "dqf_note", "tnr_short_form",
                "tnr_long_form"))
      g[[r]] <- pick(r) %||% rep(NA_character_, n)
    g <- g[!vapply(g, is.null, logical(1))]
    return(extras(tibble::as_tibble(c(list(member_id = seq_len(n)), g))))
  }
  uid_col <- pick("geo_uid")
  uid <- if (is.null(uid_col)) NULL else trimws(uid_col)
  # origin-destination flow: a column of "<code>/<code>" member identifiers
  flow_re <- "^[0-9]{3,9}/[0-9]{3,9}$"
  fl_i <- which(vapply(cols, function(v) {
    v <- trimws(v[!is.na(v)]); length(v) > 0L && mean(grepl(flow_re, v)) >= 0.9
  }, logical(1)))[1L]
  if (!is.na(fl_i)) {
    sides <- which(is.na(role) & f$lang == 0L & has & seq_along(cols) != fl_i &
                   vapply(cols, function(v)
                     mean(grepl("\\([0-9]{3,9}\\)", v[!is.na(v)])) >= 0.8 &&
                     !any(grepl(" / ", v, fixed = TRUE), na.rm = TRUE), logical(1)))
    used <- c(used, fl_i)       # the side columns stay: they are passed through
    return(extras(ivt_f2_flow_table(trimws(cols[[fl_i]]), trimws(label),
                             if (is.null(lab_fr)) rep(NA_character_, n) else trimws(lab_fr),
                             cols[sides])))
  }
  pe <- ivt_f2_parse_inline(label)
  seen <- !is.na(label)
  # The member's DECLARED identifier: the identifier column, else the `Code`
  # column. The code token of a combined label is this identifier wherever
  # the file declares one (every parenthesised and code-first label of the
  # corpus), so the split is checked against it: a token no column declares
  # is a reading of the label's text and says so (`undeclared()`).
  id <- if (is.null(uid)) rep(NA_character_, n) else uid
  cs <- ivt_f2_dim_code_slots(raw, gk)
  if (!is.null(cs) && length(cs$codes) == n && !isTRUE(cs$time)) {
    dc <- trimws(cs$codes)
    id <- ifelse(is.na(id) | !nzchar(id), dc, id)
  }
  undeclared <- function(code) {
    bad <- seen & !is.na(code) & (is.na(id) | code != id)
    if (any(bad))
      ivt_fallback(paste(
        "{sum(bad)} of {sum(seen)} geography code(s) were split out of the",
        "combined display label by its punctuation alone: no dictionary column",
        "declares them (first: \"{trimws(label[which(bad)[1L]])}\")."),
        class = "canivt_geo_label_code")
  }
  combined <- mean(!is.na(pe$code[seen])) >= 0.8
  # which combined form: the census vintages' "<name> (<code>) <type> <flag>"
  # carries the member's attributes, the "<name> [<code>]" / "<code> - <name>"
  # forms only a code
  paren <- combined && mean(grepl(IVT_F2_INLINE_PAT, label[seen], perl = TRUE) |
                            grepl(IVT_F2_INLINE_PAT2, label[seen], perl = TRUE)) >= 0.8
  gnr <- "\\(\\s*[0-9][0-9.]*\\s*%\\)\\s*$"
  na_n <- rep(NA_character_, n)
  if (paren) {
    nm <- pe$name; codes <- pe$code
    undeclared(codes)
    if (!is.null(uid)) codes <- ifelse(is.na(uid) | !nzchar(uid), codes, uid)
    nm_fr <- if (is.null(lab_fr)) na_n else ivt_f2_parse_inline(lab_fr)$name
    miss <- is.na(nm) & seen
    if (any(miss)) {
      # a label the positional split does not take (the code mid-name, or a
      # label that is only the code): the name is the label less the member's
      # tokens. Where the file DECLARES those tokens -- the label contains
      # "(<declared identifier>)", or is the identifier, and what trails it
      # is the member's own quality-flag column value -- every removed token
      # is checked against its column and the read is quiet; the rate
      # "(<n>%)" has no column on these tables and is read from the label as
      # on every other member. A token no column backs keeps it loud.
      nm[miss] <- ivt_f2_inline_name_subtract(label[miss], codes[miss])
      if (!is.null(lab_fr)) {
        mf <- is.na(nm_fr) & !is.na(lab_fr)
        nm_fr[mf] <- ivt_f2_inline_name_subtract(lab_fr[mf], codes[mf])
      }
      dq <- which(!is.na(role) & role == "dqf_code" & has)[1L]
      w <- which(miss)
      lb <- trimws(label[w])
      rate <- regmatches(lb, regexpr(gnr, lb))
      has_rate <- grepl(gnr, lb)
      body <- trimws(sub(gnr, "", lb))
      tail <- sub("^.*\\s([0-9]+)$", "\\1", body)
      tail[!grepl("\\s[0-9]+$", body)] <- NA_character_
      flag <- if (is.na(dq)) rep(NA_character_, length(w)) else trimws(cols[[dq]][w])
      ok <- !is.na(id[w]) & nzchar(id[w]) &
        (lb == id[w] | mapply(function(x, c) grepl(paste0("(", c, ")"), x, fixed = TRUE),
                              lb, id[w], USE.NAMES = FALSE)) &
        (is.na(tail) | (!is.na(flag) & tail == flag))
      # the rate the label states, like the positional split reports it
      r <- rep(NA_character_, length(w))
      r[has_rate] <- gsub("[^0-9.,]", "", rate)
      pe$tnr[w[ok]] <- r[ok]
      if (any(!ok))
        ivt_fallback(paste(
          "{sum(!ok)} geography display name(s) were recovered by subtracting the",
          "code / quality-flag tokens from the combined inline string (the positional",
          "parse found no name, and no dictionary column declares the tokens removed)."),
          class = "canivt_geo_name_subtracted")
    }
    g <- ivt_f2_inline_table(nm, nm_fr, codes, pe$flag, pe$type, pe$tnr)
    names(g)[names(g) == "geouid"] <- "geo_uid"
  } else if (combined) {
    # one form per dictionary: the one most labels take. A member that does
    # not take it keeps its whole label as its name -- a parenthesised word in
    # a "<code> - <name> (Part)" label is not a code.
    p3 <- grepl(IVT_F2_INLINE_PAT3, label[seen], perl = TRUE)
    p4 <- grepl(IVT_F2_INLINE_PAT4, label[seen], perl = TRUE)
    split1 <- function(v) {
      if (sum(p3) >= sum(p4))
        list(hit = grepl(IVT_F2_INLINE_PAT3, v, perl = TRUE),
             name = sub(IVT_F2_INLINE_PAT3, "\\1", v, perl = TRUE),
             code = sub(IVT_F2_INLINE_PAT3, "\\2", v, perl = TRUE))
      else
        list(hit = grepl(IVT_F2_INLINE_PAT4, v, perl = TRUE),
             name = sub(IVT_F2_INLINE_PAT4, "\\2", v, perl = TRUE),
             code = sub(IVT_F2_INLINE_PAT4, "\\1", v, perl = TRUE))
    }
    pe <- split1(label)
    pf <- if (is.null(lab_fr)) NULL else split1(lab_fr)
    code <- ifelse(pe$hit, pe$code, NA_character_)
    undeclared(code)
    g <- tibble::tibble(
      member_id = seq_len(n), geo_label = label,
      geo_name = ifelse(pe$hit, pe$name, trimws(label, "right")),
      geo_name_fr = if (is.null(pf)) na_n
                    else ifelse(pf$hit, pf$name, trimws(lab_fr, "right")),
      geo_uid = if (is.null(uid)) code else ifelse(is.na(uid) | !nzchar(uid), code, uid))
  } else {
    name <- label
    # the declared label is the member's code: the name is the column the
    # dictionary names as one, where it has one
    if (label_is_id) name <- pick("geo_name") %||% label
    # "<name> <flag> (<rate>%)" with the flag DECLARED: the label ends with
    # the member's own quality-flag column value, and the name is everything
    # before it -- nothing is read out of the name itself
    dq <- which(!is.na(role) & role == "dqf_code" & has)[1L]
    cut <- if (is.na(dq)) rep(NA_integer_, n) else
      ivt_f2_label_tail_cut(label, trimws(cols[[dq]]), gnr)
    if (any(seen) && !anyNA(cut[seen])) {
      name <- ifelse(seen, trimws(substr(label, 1L, cut)), label)
    } else if (mean(grepl(gnr, label[seen])) >= 0.5) {
      # "<name> <code> <flag> (<rate>%)": the name is what precedes the
      # trailing numeric tokens
      name <- trimws(sub("\\s+[0-9][0-9 ]*$", "", trimws(sub(gnr, "", label))))
      ivt_fallback(paste(
        "Geography names split by content from the custom-extract combined",
        "label (\"<name> <code> (gnr%)\")."), "canivt_geo_custom")
    }
    g <- tibble::tibble(member_id = seq_len(n), geo_label = label, geo_name = name,
                        geo_name_fr = if (is.null(lab_fr)) na_n else lab_fr,
                        geo_uid = if (is.null(uid)) na_n else uid)
  }
  # declared attribute columns win over anything parsed out of the label
  for (r in c("geo_code", "geo_level", "geo_type_abbr", "dqf_code", "tnr_short_form")) {
    u0 <- used
    v <- pick(r)
    if (is.null(v)) next
    v <- trimws(v)
    # a rate column that holds no numbers is not a rate (CRO0163850_CT6 keeps
    # a geography code under its "GNR (%)" heading); it is passed through
    if (r == "tnr_short_form" &&
        !all(grepl("^[0-9]+([.,][0-9]+)?$", v[!is.na(v) & nzchar(v)]))) {
      used <- u0; next
    }
    g[[r]] <- if (is.null(g[[r]])) v else ifelse(is.na(v) | !nzchar(v), g[[r]], v)
  }
  # the unofficial-language label, verbatim: what it holds is the table
  # author's choice (the bare name, the name and type, or a code), so it is
  # surfaced as declared and feeds no other column
  v <- pick("geo_label_unof")
  if (!is.null(v)) g$geo_label_unof <- trimws(v)
  # a dictionary that declares a code and no separate identifier column: the
  # code IS the member's identifier (one column, not two copies)
  if (is.null(uid) && !is.null(g[["geo_code"]]) && all(is.na(g$geo_uid))) {
    g$geo_uid <- g$geo_code; g$geo_code <- NULL
  }
  extras(g)
}

# Where a combined label's declared tail begins: the label is
# `<name> <flag>[ (<rate>%)]`, `flag` being the member's value in the
# dictionary's quality-flag column. Returns, per member, the length of the
# name part, or NA where the label does not end with the declared flag.
ivt_f2_label_tail_cut <- function(label, flag, rate_pat) {
  body <- sub(rate_pat, "", label)
  body <- sub("\\s+$", "", body)
  ok <- !is.na(body) & !is.na(flag) & nzchar(flag) & endsWith(body, flag)
  at <- nchar(body) - nchar(flag)
  ok <- ok & at >= 1L & substr(body, at, at) == " "
  ifelse(ok, at, NA_integer_)
}

# Output column names for passed-through dictionary columns: `geo_` + the
# field name lower-cased, accents folded, every run of other characters one
# underscore (`"GNR2AL (%)"` -> `geo_gnr2al`), kept distinct from each other
# and from the columns already there (`taken`).
ivt_f2_geo_extra_names <- function(name, taken = character(0)) {
  s <- ivt_field_slug(name)
  s <- ifelse(startsWith(s, "geo"), s, paste0("geo_", s))
  utils::tail(make.unique(c(taken, s), sep = "_"), length(s))
}

# The origin-destination flow table from the dictionary's columns: `uids` the
# "<residence>/<work>" member identifiers, `label` / `lab_fr` the combined
# English / French display strings, `sides` the single-side "Name (code) ..."
# columns (the source of a side name the combined string does not yield).
ivt_f2_flow_table <- function(uids, label, lab_fr, sides = list()) {
  n_geo <- length(uids)
  label[is.na(label)] <- lab_fr[is.na(label)]
  upart    <- strsplit(uids, "/", fixed = TRUE)
  res_uid  <- vapply(upart, function(x) if (length(x) >= 1L) x[1L] else NA_character_, "")
  work_uid <- vapply(upart, function(x) if (length(x) >= 2L) x[2L] else NA_character_, "")
  en <- ivt_f2_flow_sides(label);  fr <- ivt_f2_flow_sides(lab_fr)
  name_dict <- new.env(hash = TRUE, parent = emptyenv())
  from_dict <- function(nm, code) {
    miss <- is.na(nm) & !is.na(code)
    if (!any(miss)) return(nm)
    if (!length(ls(name_dict))) for (s in sides) {
      p <- ivt_f2_parse_inline(trimws(s))
      ok <- !is.na(p$code) & !is.na(p$name) & !grepl("^[0-9)([:space:]]", p$name)
      for (i in which(ok & !duplicated(p$code)))
        if (is.null(name_dict[[p$code[i]]])) name_dict[[p$code[i]]] <- p$name[i]
    }
    nm[miss] <- vapply(code[miss], function(cc) {
      v <- name_dict[[cc]]; if (is.null(v)) NA_character_ else v }, "")
    nm
  }
  res_name  <- from_dict(en$res,  res_uid)
  work_name <- from_dict(en$work, work_uid)
  res_fr  <- fr$res;  res_fr[is.na(res_fr)]   <- res_name[is.na(res_fr)]
  work_fr <- fr$work; work_fr[is.na(work_fr)] <- work_name[is.na(work_fr)]
  join <- function(a, b) ifelse(is.na(a) & is.na(b), NA_character_,
            paste(ifelse(is.na(a), "", a), ifelse(is.na(b), "", b), sep = " / "))
  synth <- is.na(label) & !is.na(res_name) & !is.na(work_name)
  label[synth] <- paste0(res_name[synth], " (", res_uid[synth], ") / ",
                         work_name[synth], " (", work_uid[synth], ")")
  gaps <- sum(is.na(res_name) | is.na(work_name) | is.na(res_uid) | is.na(work_uid))
  if (gaps > 0L)
    ivt_fallback(paste(
      "{gaps} of {n_geo} commuting-flow geographies did not fully decode",
      "(missing residence/work name or code); those members carry NA geography",
      "metadata."), class = "canivt_geo_flow_gap")
  tibble::tibble(member_id = seq_len(n_geo), geo_label = label,
                 geo_name = join(res_name, work_name),
                 geo_name_fr = join(res_fr, work_fr), geo_uid = uids,
                 geo_res_name = res_name, geo_res_name_fr = res_fr, geo_res_uid = res_uid,
                 geo_work_name = work_name, geo_work_name_fr = work_fr, geo_work_uid = work_uid)
}

#' Split a combined geography label into its parts
#'
#' Many tables write a region as one display string that carries more than a
#' name: `"Vancouver (5915022) CY 00000"`, `"East Kootenay, RD (5901)"`,
#' `"Canada [000000000]"`, `"1001101 - Division No. 1, Subd. V"`. Where the file
#' also *declares* the identifier in a column of its own, [read_ivt()] reports
#' it as `geo_uid`. Where it does not -- a table with no geography dimension,
#' whose regional dimension is an ordinary data dimension -- the label is
#' reported whole, and this helper is the way to take it apart yourself.
#'
#' It recognises the four shapes seen in StatCan's files, tried in this order:
#'
#' * `"<name> (<code>) [<type>] <flag> [(<rate>%)]"` -- census tables;
#' * `"<name> (<code>)"` -- custom extracts;
#' * `"<name> [<code>]"` -- Census of Agriculture;
#' * `"<code> - <name>"` (a code of 3 to 12 digits) -- Business Register.
#'
#' This is pattern matching on text, **not** something the file states: nothing
#' checks the result against a declared column, and a label of another shape
#' comes back with `geo_uid = NA` and the whole (trimmed) label as its `name`.
#' Check `matched` and a few rows before relying on it.
#'
#' @param label A character vector of labels (leading indentation is ignored).
#' @return A tibble with one row per label: `label` (as given), `name`,
#'   `geo_uid` (the code, as text), `type` (the geography-type abbreviation,
#'   from its own token or a `", <ABBR>"` name suffix), `flag` (the data-quality
#'   flag), `tnr` (the non-response rate, as text) and `matched` (did a pattern
#'   apply).
#' @seealso [ivt_members()], which returns the labels of every dimension.
#' @examples
#' ivt_parse_geo_label(c("Vancouver (5915022) CY 00000",
#'                       "East Kootenay, RD (5901)",
#'                       "Canada [000000000]",
#'                       "3520 - Toronto Division",
#'                       "Atlantic provinces"))
#' @export
ivt_parse_geo_label <- function(label) {
  label <- as.character(label)
  v <- trimws(label)
  p <- ivt_f2_parse_inline(v)
  matched <- !is.na(p$code)
  name <- ifelse(matched, trimws(p$name), v)
  blank <- function(x) { x <- trimws(x); x[!is.na(x) & x == ""] <- NA_character_; x }
  tibble::tibble(label = label, name = name, geo_uid = p$code,
                 type = blank(p$type), flag = blank(p$flag), tnr = blank(p$tnr),
                 matched = matched)
}
