# A dimension directory is a COLUMN STORE, and it says so itself.
#
# Entry 0 of every dimension directory (`ivt_slot_dir(raw, IVT_SLOT_DIM0 + k - 1)`)
# is the dimension's FIELD DICTIONARY, a zero-suppressed block of 34-byte
# records (`81 02 <n> 22 00`, `records.R`), one per stored column:
#
#   [u8 name length][name, 17 bytes]   "Code", "English Desc", "GEO_NAME_EN" ...
#   [u16 flags]                        @18
#   [u16 type]                         @20   10 code, 8 text, 12 u32, 13 numeric
#   [u16 language]                     @22   1 English, 2 French, 0 neither
#   [u16 0]                            @24
#   [u32 index entry]                  @26   an ENTRY NUMBER of this directory
#   [u16 width][u16]                   @30
#
# The index entry is a `04 01 <u16 n>` list of u32 ENTRY NUMBERS -- the field's
# CHUNKS, in slot order, 0 for a chunk that was never written. Every one of the
# corpus's 4,697 fields resolves this way; nothing about a column has to be
# found by scanning the directory for a block that looks like it.
#
# The `Code` field (type 10) is the dimension's member list. Its chunks are the
# `81 02 <alloc> 16 00` slot tables (`ivt_f2_slot_block()`), `alloc` slots each
# and at most 1024, so a dimension of `2^bits` slots (`ivt_f2_dim_bits()`) has
# `2^bits / alloc` of them -- 830 / 830 corpus dimensions. Read together they
# DECLARE, for the whole dimension, which slots hold a member: the member count
# and the slot map, with no chunk-run arithmetic, no stride measurement and no
# reconciliation. The "block-local allocation capped at 1024" that used to make
# a chunked dimension undeclared was one chunk read as the whole field.

IVT_FIELD_REC  <- 34L
IVT_FIELD_CODE <- 10L

# The field dictionary of dimension `k`: a data frame (name, flags, type, lang,
# index, width), with the positional directory as `attr(, "dir")`. NULL when
# the dimension's slot names no directory or its entry 0 is not a dictionary.
ivt_f2_dim_fields <- function(raw, k)
  ivt_memo(raw, paste0("dim_fields_", k), function() ivt_f2_dim_fields_impl(raw, k))

ivt_f2_dim_fields_impl <- function(raw, k) {
  dir <- ivt_slot_dir(raw, IVT_SLOT_DIM0 + as.integer(k) - 1L)
  if (is.null(dir) || !nrow(dir) || dir[1L, "off"] < 1L) return(NULL)
  off <- as.integer(dir[1L, "off"])
  if (off + 6L > length(raw) || raw[off + 1L] != as.raw(0x81) ||
      raw[off + 2L] != as.raw(0x02) || rd_u16(raw, off + 4L) != IVT_FIELD_REC)
    return(NULL)
  b <- ivt_zs_block(raw, off)
  if (is.null(b) || b$recbytes != IVT_FIELD_REC || b$nrec < 1L ||
      b$end != off + as.integer(dir[1L, "len"])) return(NULL)
  m <- b$m
  u16 <- function(r) as.integer(m[r, ]) + 256L * as.integer(m[r + 1L, ])
  nl <- as.integer(m[1L, ])
  if (any(nl > 17L)) return(NULL)
  idx <- as.numeric(u16(27L)) + 65536 * as.numeric(u16(29L))
  if (any(idx < 1 | idx >= nrow(dir))) return(NULL)
  f <- data.frame(
    name  = vapply(seq_len(b$nrec), function(i)
      raw_to_latin1(m[1L + seq_len(nl[i]), i]), character(1)),
    flags = u16(19L), type = u16(21L), lang = u16(23L),
    index = as.integer(idx), width = u16(31L), stringsAsFactors = FALSE)
  attr(f, "dir") <- dir
  f
}

# The chunk ENTRY NUMBERS of one field (row `i` of the dictionary), in slot
# order; 0 marks a chunk that was never written. NULL when the index entry is
# not a `04 01` list that fits its entry exactly.
ivt_f2_field_chunks <- function(raw, f, i) {
  dir <- attr(f, "dir", exact = TRUE)
  e <- dir[f$index[i] + 1L, ]
  off <- as.integer(e[["off"]]); len <- as.integer(e[["len"]])
  if (off < 1L || len < 4L || raw[off + 1L] != as.raw(0x04) ||
      raw[off + 2L] != as.raw(0x01)) return(NULL)
  n <- rd_u16(raw, off + 2L)
  if (len != 4L + 4L * n) return(NULL)
  if (!n) return(integer(0))
  ch <- rd_int_run(raw, off + 4L, n, 4L)
  if (anyNA(ch) || any(ch < 0 | ch >= nrow(dir))) return(NULL)
  as.integer(ch)
}

# The DECLARED members of dimension `k`, from its `Code` field: every slot the
# field's chunks mark live, numbered across the whole dimension (1-based).
#
# Returns `list(alloc, live, used, codes, time)` -- `alloc` the dimension's
# slot capacity, `live` the member slots in member order, `used` the live and
# deleted slots, `codes` the member codes at `live` (NA for a time table, which
# stores dates), `time` TRUE when the field is a time-series table -- or NULL
# when the dimension has no such field, a chunk is not a slot table, or a
# chunk's code array is not consumed byte-exactly by the codes its own slot
# records predict (`codes_ok`): a declaration is adopted whole or not at all.
ivt_f2_dim_code_slots <- function(raw, k)
  ivt_memo(raw, paste0("dim_code_slots_", k), function()
    tryCatch(ivt_f2_dim_code_slots_impl(raw, k), error = function(e) NULL))

ivt_f2_dim_code_slots_impl <- function(raw, k) {
  f <- ivt_f2_dim_fields(raw, k)
  if (is.null(f)) return(NULL)
  i <- which(f$type == IVT_FIELD_CODE)
  if (length(i) != 1L) return(NULL)
  ch <- ivt_f2_field_chunks(raw, f, i)
  if (is.null(ch) || !length(ch) || !any(ch > 0L)) return(NULL)
  dir <- attr(f, "dir", exact = TRUE)
  live <- used <- group <- integer(0); codes <- character(0); csz <- NA_integer_
  time <- FALSE
  for (j in seq_along(ch)) {
    if (!ch[j]) next
    e <- dir[ch[j] + 1L, , drop = FALSE]
    st <- ivt_f2_slot_block(raw, as.integer(e[1L, "off"]), as.integer(e[1L, "len"]))
    if (is.null(st)) {
      # the time-series form of the same field: one `08 00` table
      if (length(ch) != 1L) return(NULL)
      tm <- ivt_f2_dim_time_declared(raw, e[, c("off", "len"), drop = FALSE])
      if (is.null(tm)) return(NULL)
      alloc <- rd_u16(raw, as.integer(e[1L, "off"]) + 2L)
      return(list(alloc = alloc, live = tm$live, used = tm$used,
                  codes = rep(NA_character_, length(tm$live)),
                  group = rep(NA_integer_, length(tm$live)), time = TRUE))
    }
    if (!isTRUE(st$codes_ok)) return(NULL)
    if (is.na(csz)) csz <- st$alloc else if (st$alloc != csz) return(NULL)
    base <- (j - 1L) * csz
    live <- c(live, base + st$live); used <- c(used, base + st$used)
    codes <- c(codes, st$codes[st$live]); group <- c(group, st$group[st$live])
  }
  list(alloc = as.integer(length(ch) * csz), live = live, used = used,
       codes = codes, group = group, time = time)
}

# The member GROUPS a dimension declares: which members a member is made of.
#
# A slot record of the `Code` column may carry a u16 (`ivt_f2_slot_block()`,
# bits 18-19): the entry, in the dimension's own directory, of that member's
# group block -- one zero-suppressed record (`81 01`, `ivt_zs_block()`)
#
#   [u16 kind][u32 own slot, 0-based][u32 n][n x u32 member slot, 0-based]
#
# listing the members it groups. This is the hierarchy as the FILE states it,
# and it is not a tree: a member may sit in several groups ("Total offences",
# "Total Criminal Code" and "Crimes against the person" all list Homicide), and
# a table with no label indentation at all still declares it (5,880 census
# subdivisions under their divisions). `kind` is 1 or 9 over the corpus, one
# value per FILE. Measured over every group: under kind 1 the group's cell is
# exactly the sum of its members' cells (33 dimensions, 8.2 M cells, none
# failing, and never a member cell without its group cell) -- the group is an
# aggregate. Under kind 9 the group member carries values of its own (57 of 66
# dimensions disagree with the sum, in both directions): rates, rounded or
# suppressed counts, overlapping categories. So 9 = 1 + a bit that reads as
# "not an aggregate of its members". That is an observation, not a
# declaration we can verify, so `kind` is passed on and nothing is computed.
#
# Returns a data frame `member_id`, `child_id` (1-based member ids), `kind`,
# NULL when the dimension declares no group. Gated per dimension: every block
# must unpack exactly into its directory entry, name its own slot, and list
# only live members -- a block that does not is a refusal of the whole read
# (`canivt_groups_declined`), never a partial hierarchy.
ivt_f2_dim_groups <- function(raw, k, dim = NULL) {
  cs <- ivt_f2_dim_code_slots(raw, k)
  if (is.null(cs) || isTRUE(cs$time) || !any(!is.na(cs$group))) return(NULL)
  if (!is.null(dim) && length(cs$live) != as.integer(dim$count)) return(NULL)
  dir <- attr(ivt_f2_dim_fields(raw, k), "dir", exact = TRUE)
  decline <- function(why) {
    ivt_fallback(sprintf(paste(
      "Dimension %d declares member groups but %s -- no group is reported",
      "for it."), k, why), class = "canivt_groups_declined")
    NULL
  }
  out <- vector("list", sum(!is.na(cs$group))); q <- 0L
  for (i in which(!is.na(cs$group))) {
    e <- cs$group[i]
    if (e < 1L || e + 1L > nrow(dir)) return(decline("a group entry lies outside its directory"))
    off <- as.integer(dir[e + 1L, "off"]); len <- as.integer(dir[e + 1L, "len"])
    z <- ivt_zs_block(raw, off)
    if (is.null(z) || z$kind != 1L || z$end != off + len || z$recbytes < 10L ||
        (z$recbytes - 10L) %% 4L != 0L)
      return(decline("a group block does not unpack"))
    m <- z$m[, 1L]
    w <- colSums(matrix(m[-(1:2)], nrow = 4L) * 256^(0:3))
    if (w[1L] != cs$live[i] - 1L || w[2L] != length(w) - 2L)
      return(decline("a group block does not name its own member"))
    kid <- match(w[-(1:2)] + 1, cs$live)
    if (anyNA(kid) || anyDuplicated(kid))
      return(decline("a group lists a slot that is not a live member"))
    if (!length(kid)) next
    q <- q + 1L
    out[[q]] <- data.frame(member_id = i, child_id = kid,
                           kind = m[1L] + 256L * m[2L])
  }
  if (!q) return(NULL)
  do.call(rbind, out[seq_len(q)])
}

# One chunk of a TEXT field (type 8): the values of up to 256 consecutive
# slots, `NA` where a slot holds none. NULL when the entry is not one.
#
# The chunk's payload is `[u16 n_slots]` followed by one record per slot --
# `[u8 len][text][00]`, or `00 00` for an empty slot -- and it is stored in one
# of two ways that say the same thing:
#
#   01 01 [u16 bytes]            the payload as it is
#   81 01 [u16 bytes][mask]...   the payload ZERO-SUPPRESSED (`ivt_zs_block()`)
#
# The second is what used to be read as a "bit-headed dense array" opened by a
# "single-bit marker byte": that byte is the high byte of `n_slots` (0x01 for
# 256 slots, 0x80 for 128, 0x20 for 32 ...), the first non-zero byte of the
# payload, and the records after it had their terminators suppressed.
ivt_f2_text_chunk <- function(raw, off, len) {
  n <- length(raw)
  if (is.na(off) || is.na(len) || off < 1L || len < 6L || off + len > n) return(NULL)
  if (raw[off + 2L] != as.raw(0x01)) return(NULL)
  if (raw[off + 1L] == as.raw(0x01)) {
    if (rd_u16(raw, off + 2L) != len - 4L) return(NULL)
    p <- as.integer(raw[(off + 5L):(off + len)])
  } else if (raw[off + 1L] == as.raw(0x81)) {
    b <- ivt_zs_block(raw, off)
    if (is.null(b) || b$end != off + len) return(NULL)
    p <- as.integer(b$m)
  } else return(NULL)
  np <- length(p)
  if (np < 2L) return(NULL)
  ns <- p[1L] + 256L * p[2L]
  if (ns < 1L) return(NULL)
  # walk the record starts: each record is 2 + its length byte long
  st <- integer(ns); i <- 3L
  for (s in seq_len(ns)) {
    if (i + 1L > np) return(NULL)
    st[s] <- i
    i <- i + 2L + p[i]
  }
  # the records may stop short of the payload: a chunk rewritten with fewer
  # labels keeps its old length, the bytes past the last slot's record being
  # what was there before (PRVNAIC1dec1998's upper chunks -- 256 empty slots,
  # then stale text). Nothing addresses them.
  if (i > np + 1L) return(NULL)
  L <- p[st]
  if (any(p[st + L + 1L] != 0L)) return(NULL)
  out <- rep(NA_character_, ns)
  bytes <- as.raw(p)
  for (s in which(L > 0L)) out[s] <- raw_to_latin1(bytes[(st[s] + 1L):(st[s] + L[s])])
  out
}

# The values of TEXT field `i` of a dictionary, one per slot of the dimension
# (`NA` where the slot holds none). The chunks all cover the same number of
# slots -- the first written chunk says how many -- and a chunk that was never
# written is that many empty slots. NULL unless every written chunk parses.
ivt_f2_field_text <- function(raw, f, i) {
  ch <- ivt_f2_field_chunks(raw, f, i)
  if (is.null(ch) || !length(ch) || !any(ch > 0L)) return(NULL)
  dir <- attr(f, "dir", exact = TRUE)
  vals <- vector("list", length(ch)); csz <- NA_integer_
  for (j in which(ch > 0L)) {
    e <- dir[ch[j] + 1L, ]
    v <- ivt_f2_text_chunk(raw, as.integer(e[["off"]]), as.integer(e[["len"]]))
    if (is.null(v)) return(NULL)
    if (is.na(csz)) csz <- length(v) else if (length(v) != csz) return(NULL)
    vals[[j]] <- v
  }
  for (j in which(ch == 0L)) vals[[j]] <- rep(NA_character_, csz)
  unlist(vals, use.names = FALSE)
}

# One chunk of a NUMERIC field (`_Decimals`, `_Sort`, `Order`): one unsigned
# word per slot, 0 where the slot holds none. NULL when the entry is not one.
#
#   02 01 [u16 n][n x u16]            04 01 [u16 n][n x u32]
#   82 01 [u16 n][mask][words]        84 01 [u16 n][mask][words]
#
# The `8x` forms are the same array ZERO-SUPPRESSED by the word: the mask has
# one bit per slot, in u16 units, pair-swapped and MSB-first like every other
# mask in the file, and only the non-zero words follow. Gate: the entry ends
# exactly where the words do.
ivt_f2_num_chunk <- function(raw, off, len) {
  if (is.na(off) || is.na(len) || off < 1L || len < 4L || off + len > length(raw))
    return(NULL)
  b <- as.integer(raw[(off + 1L):(off + len)])
  if (b[2L] != 1L) return(NULL)
  w <- switch(as.character(b[1L] %% 128L), "2" = 2L, "4" = 4L, NULL)
  if (is.null(w) || !(b[1L] %/% 128L) %in% 0:1) return(NULL)
  n <- b[3L] + 256L * b[4L]
  if (n < 1L) return(NULL)
  words <- function(p, m) {
    if (!m) return(numeric(0))
    x <- matrix(b[p + seq_len(m * w)], nrow = w)
    as.numeric(crossprod(256^(seq_len(w) - 1L), x))
  }
  if (b[1L] < 128L) {
    if (len != 4L + n * w) return(NULL)
    return(words(4L, n))
  }
  mb <- 2L * ((n + 15L) %/% 16L)
  if (len < 4L + mb) return(NULL)
  mk <- b[4L + bitwXor(seq_len(mb) - 1L, 1L) + 1L]
  bits <- as.integer(vapply(7:0, function(s) bitwAnd(bitwShiftR(mk, s), 1L),
                            integer(mb)))
  bits <- as.integer(t(matrix(bits, nrow = mb)))
  if (any(bits[-seq_len(n)] != 0L)) return(NULL)
  bits <- bits[seq_len(n)]
  if (len != 4L + mb + sum(bits) * w) return(NULL)
  v <- numeric(n)
  v[bits == 1L] <- words(4L + mb, sum(bits))
  v
}

# The values of NUMERIC field `i` of a dictionary, one per slot of the
# dimension; a chunk that was never written is that many zero slots. NULL
# unless every written chunk parses and they all cover the same slot count.
ivt_f2_field_num <- function(raw, f, i) {
  ch <- ivt_f2_field_chunks(raw, f, i)
  if (is.null(ch) || !length(ch) || !any(ch > 0L)) return(NULL)
  dir <- attr(f, "dir", exact = TRUE)
  vals <- vector("list", length(ch)); csz <- NA_integer_
  for (j in which(ch > 0L)) {
    e <- dir[ch[j] + 1L, ]
    v <- ivt_f2_num_chunk(raw, as.integer(e[["off"]]), as.integer(e[["len"]]))
    if (is.null(v)) return(NULL)
    if (is.na(csz)) csz <- length(v) else if (length(v) != csz) return(NULL)
    vals[[j]] <- v
  }
  for (j in which(ch == 0L)) vals[[j]] <- numeric(csz)
  unlist(vals, use.names = FALSE)
}

# The per-member NUMERIC columns of dimension `k`, at its member slots:
# `list(decimals, sort, order)`, each an integer vector or NULL when the dictionary
# does not declare the column or it does not parse.
#   decimals  `_Decimals` -- the number of decimals the member is displayed with
#   sort      `_Sort` -- the member's display rank
#   order     `Order` -- a second, user-level rank some tables carry beside it
ivt_f2_dim_field_nums <- function(raw, k, dim) {
  out <- list(decimals = NULL, sort = NULL, order = NULL)
  f <- ivt_f2_dim_fields(raw, k)
  n <- as.integer(dim$count)
  if (is.null(f) || is.na(n) || n < 1L) return(out)
  pos <- if (is.null(dim$slots)) seq_len(n) else as.integer(dim$slots)
  rd <- function(nm) {
    i <- which(f$name == nm & f$type %in% c(12L, 13L))[1L]
    if (is.na(i)) return(NULL)
    v <- ivt_f2_field_num(raw, f, i)
    if (is.null(v) || max(pos) > length(v)) return(NULL)
    as.integer(v[pos])
  }
  out$decimals <- rd("_Decimals")
  out$sort <- rd("_Sort")
  out$order <- rd("Order")
  out
}

# Every OTHER text column of data dimension `k`: the declared text columns
# that hold a value for some member and are not its label columns -- a
# classification code (`NOC-S 2001`, `NAICS 2002`), a unit of measure (`UOM`,
# `Scalar`), a CANSIM id, a parent-region name. A named list of character
# vectors at the member slots, named by a slug of the file's own field name;
# empty when there are none. `labels` are the dimension's surfaced label
# vectors: a column that repeats one value for value is left out. Nothing is
# interpreted -- the columns are passed through verbatim.
ivt_f2_dim_field_attrs <- function(raw, k, dim, labels = list()) {
  f <- ivt_f2_dim_fields(raw, k)
  n <- as.integer(dim$count)
  if (is.null(f) || is.na(n) || n < 1L) return(list())
  pos <- if (is.null(dim$slots)) seq_len(n) else as.integer(dim$slots)
  key <- function(v) { v <- trimws(v); v[is.na(v)] <- ""; v }
  labels <- lapply(Filter(function(v) length(v) == n, labels), key)
  out <- list()
  for (i in ivt_f2_label_fields(f)) {
    v <- tryCatch(ivt_f2_field_text(raw, f, i), error = function(e) NULL)
    if (is.null(v) || length(v) < max(pos)) next
    v <- sub("[\r\n]+$", "", v[pos])
    kv <- key(v)
    if (!any(nzchar(kv))) next
    if (any(vapply(c(labels, lapply(out, key)), identical, NA, kv))) next
    out[[length(out) + 1L]] <- v
    names(out)[length(out)] <- f$name[i]
  }
  if (length(out)) names(out) <- make.unique(ivt_field_slug(names(out)), sep = "_")
  out
}

# A column name for a dictionary field: the file's own field name, lower-cased
# ASCII with every other run of characters an underscore.
ivt_field_slug <- function(name) {
  # accents folded here, not by iconv: its transliteration is platform-specific
  # (macOS writes an accent as a separate quote character)
  s <- chartr("\u00e0\u00e2\u00e4\u00e7\u00e8\u00e9\u00ea\u00eb\u00ee\u00ef\u00f4\u00f6\u00f9\u00fb\u00fc\u00c0\u00c2\u00c4\u00c7\u00c8\u00c9\u00ca\u00cb\u00ce\u00cf\u00d4\u00d6\u00d9\u00db\u00dc",
              "aaaceeeeiioouuuAAACEEEEIIOOUUU", enc2utf8(name))
  s <- iconv(s, "UTF-8", "ASCII", sub = "")
  s[is.na(s)] <- ""
  s <- gsub("^_+|_+$", "", gsub("[^a-z0-9]+", "_", tolower(s)))
  s[!nzchar(s)] <- "field"
  s
}

# The dictionary rows of a dimension's LABEL columns: the text fields that are
# not `_`-prefixed system columns (`_Description`, `_ItemNotes2`).
ivt_f2_label_fields <- function(f) which(f$type == 8L & !startsWith(f$name, "_"))

# Which two label columns are the English and the French one, `c(en, fr)` (NA
# where there is none). The dictionary tags a column's language (1 English, 2
# French) and that tag decides. A dictionary that tags none of its columns
# (the `02 00 20 00` generation's `Description_E` / `Description_F`) is read in
# dictionary order, English first -- but only when that is unambiguous: `has`
# says which label columns hold a value for some member, and more than two of
# those is a table of attributes, not a label pair (EDDTAB16's
# Geocode2 / ProvName / CARName ...), which this declines.
ivt_f2_label_pick <- function(f, lf, has = rep(TRUE, length(lf))) {
  none <- c(NA_integer_, NA_integer_)
  if (!length(lf)) return(none)
  if (any(f$lang[lf] > 0L))
    return(c(lf[f$lang[lf] == 1L][1L], lf[f$lang[lf] == 2L][1L]))
  lf <- lf[has]
  if (!length(lf) || length(lf) > 2L) return(none)
  c(lf[1L], lf[2L])
}

# English and French member labels of data dimension `k`, read through its
# field dictionary and addressed BY SLOT: the label of a member is the label
# column's value at the member's slot, so a deleted slot, a hole or a member
# list spread over several chunks needs no alignment step. Returns
# `list(en, fr, name_fr, desc_en, desc_fr)` like `ivt_f2_dim_dir_label1()`, or
# NULL when the dimension's slots are not declared, it has no dictionary or no
# English label column, or that column is empty at one of its members.
ivt_f2_dim_field_labels <- function(raw, k, dim, dir = NULL) {
  f <- ivt_f2_dim_fields(raw, k)
  if (is.null(f)) return(NULL)
  cnt <- as.integer(dim$count)
  pos <- if (is.null(dim$slots)) seq_len(cnt) else as.integer(dim$slots)
  if (length(pos) != cnt || !cnt) return(NULL)
  # a slot-addressed read needs the slot map to be the file's statement
  if (!isTRUE(dim$declared)) return(NULL)
  rd <- function(i) {
    if (is.na(i)) return(NULL)
    v <- tryCatch(ivt_f2_field_text(raw, f, i), error = function(e) NULL)
    if (is.null(v) || length(v) < max(pos)) return(NULL)
    sub("[\r\n]+$", "", v[pos])
  }
  lf <- ivt_f2_label_fields(f)
  cols <- lapply(lf, rd)
  has <- vapply(cols, function(v) !is.null(v) && !all(is.na(v)), logical(1))
  pk <- match(ivt_f2_label_pick(f, lf, has), lf)
  en <- if (is.na(pk[1L])) NULL else cols[[pk[1L]]]
  if (is.null(en) || anyNA(en)) return(NULL)
  fr <- if (is.na(pk[2L])) NULL else cols[[pk[2L]]]
  name_fr <- if (!is.null(fr)) ivt_f2_total_name(fr) else NA_character_
  if ((is.null(name_fr) || is.na(name_fr)) && !is.null(dir) && !is.null(dim$name) &&
      !is.na(dim$name))
    name_fr <- tryCatch(ivt_f2_dim_name_fr_dir(raw, dim$name, dir),
                        error = function(e) NA_character_)
  # per-member `_Description` prose, read as before (`ivt_f2_dim_prose_texts()`)
  desc <- NULL
  if (!is.null(dir)) {
    sk <- ivt_f2_dim_slot_keep(dim, cnt)
    desc <- tryCatch(ivt_f2_dim_prose_texts(raw, dir, sk$n), error = function(e) NULL)
    if (!is.null(desc) && !is.null(sk$keep) && length(desc$en) == sk$n)
      desc <- list(en = desc$en[sk$keep], fr = desc$fr[sk$keep])
  }
  list(en = en, fr = fr,
       name_fr = if (is.null(name_fr)) NA_character_ else name_fr,
       desc_en = if (!is.null(desc)) desc$en else NULL,
       desc_fr = if (!is.null(desc)) desc$fr else NULL)
}
