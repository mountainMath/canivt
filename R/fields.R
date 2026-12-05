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
IVT_FIELD_TEXT <- 8L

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

# Which label column is the English and which the French one, `c(en, fr)` as
# rows of the dictionary `f` (NA where there is none).
#
# The dimension's NAME RECORDS say so (`ivt_f2_name_pointers()`, records.R):
# each language's record names the dictionary row holding its labels. Row 1 --
# the `Code` / time column -- means the dimension has no label column (NA
# here: its codes or dates are the labels). Where both records name the same
# column there is one label, not two copies of it, and the French is NA.
#
# `ptr = NULL` (no name records, or a word that is not a pointer) leaves the
# dictionary's own language tags (1 English, 2 French): the first column of
# each. A dictionary that tags none is then not read at all -- the order of
# untagged columns says nothing about their language (that rule, "dictionary
# order, English first, if at most two hold values", was removed 2026-12-04:
# every corpus dimension has name records).
ivt_f2_label_pick <- function(f, lf, ptr = NULL) {
  none <- c(NA_integer_, NA_integer_)
  if (!is.null(ptr)) {
    en <- ptr$label[match("en", ptr$language)]
    fr <- ptr$label[match("fr", ptr$language)]
    if (!is.na(en) && en == 1L) en <- NA_integer_
    if (!is.na(fr) && (fr == 1L || identical(fr, en))) fr <- NA_integer_
    return(c(en, fr))
  }
  if (!length(lf) || !any(f$lang[lf] > 0L)) return(none)
  c(lf[f$lang[lf] == 1L][1L], lf[f$lang[lf] == 2L][1L])
}

# English and French member labels of data dimension `k`, read through its
# field dictionary and addressed BY SLOT: the label of a member is the label
# column's value at the member's slot, so a deleted slot, a hole or a member
# list spread over several chunks needs no alignment step. Returns
# `list(en, fr, name_fr)` like `ivt_f2_dim_dir_label1()`, or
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
  pk <- ivt_f2_label_pick(f, ivt_f2_label_fields(f), ivt_f2_name_pointers(raw, k))
  en <- rd(pk[1L])
  if (is.null(en) || anyNA(en)) return(NULL)
  fr <- rd(pk[2L])
  name_fr <- if (!is.null(fr)) ivt_f2_total_name(fr) else NA_character_
  if ((is.null(name_fr) || is.na(name_fr)) && !is.null(dir) && !is.null(dim$name) &&
      !is.na(dim$name))
    name_fr <- tryCatch(ivt_f2_dim_name_fr_dir(raw, dim$name, dir),
                        error = function(e) NA_character_)
  list(en = en, fr = fr,
       name_fr = if (is.null(name_fr)) NA_character_ else name_fr)
}


# --- Per-member notes and descriptions ---------------------------------------
#
# A dimension's dictionary can carry two type-12 (u32) columns that hold, per
# member, the ENTRY NUMBER of a text in the same directory: `_Description` for
# the English text and `_ItemNotes2` for the French one. Neither carries a
# language tag (`lang` is 0 on both); the pairing is by field name, and over the
# corpus the texts bear it out (4,111 / 4,029 texts, the first never French but
# for 27 untranslated ones, the second never English).
#
# A chunk of such a column is stored one of two ways:
#
#   84 01 <u16 n slots> <bitmap> <u32 entry>...   sparse: one bit per slot
#       (pair-swapped, MSB-first, padded to a u16), then one entry number per
#       set bit -- the "member bitmap" of the footnote region
#   04 01 <u16 n slots> <u32 entry>...            dense: one entry number per
#       slot, 0 for none
#
# and chunks follow one another in slot order. The text an entry names is a
# member NOTE where it is framed `Footnote N` / `Renvoi N`, and the member's
# DESCRIPTION otherwise. Dimension-scope notes are named by no field.

IVT_FIELD_U32 <- 12L
IVT_NOTE_FIELDS <- c(en = "_Description", fr = "_ItemNotes2")

# One chunk: list(n = slots covered, slot = 1-based slots holding a text,
# entry = their entry numbers), or NULL when the entry is neither form or does
# not fit its length exactly.
ivt_f2_note_chunk <- function(raw, dir, e) {
  off <- as.integer(dir[e + 1L, "off"]); len <- as.integer(dir[e + 1L, "len"])
  if (off < 1L || len < 4L || off + len > length(raw)) return(NULL)
  n <- rd_u16(raw, off + 2L)
  if (raw[off + 1L] == as.raw(0x04) && raw[off + 2L] == as.raw(0x01)) {
    if (len != 4L + 4L * n) return(NULL)
    ent <- if (n) rd_int_run(raw, off + 4L, n, 4L) else integer(0)
    slot <- which(ent != 0L)
    return(list(n = n, slot = slot, entry = as.integer(ent[slot])))
  }
  if (raw[off + 1L] != as.raw(0x84) || raw[off + 2L] != as.raw(0x01) || n < 1L)
    return(NULL)
  nby <- as.integer(ceiling(n / 16) * 2L)
  if (4L + nby > len) return(NULL)
  slot <- ivt_f2_footnote_bitmap(raw[(off + 1L):(off + 4L + nby)])
  if (len != 4L + nby + 4L * length(slot)) return(NULL)
  ent <- if (length(slot)) rd_int_run(raw, off + 4L + nby, length(slot), 4L)
         else integer(0)
  list(n = n, slot = slot, entry = as.integer(ent))
}

# The declared per-member texts of dimension `k`: a data frame (language, slot,
# entry) -- `slot` 1-based, `entry` a row number of the positional directory
# (0-based) -- with zero rows where the dictionary has no such column. NULL
# when the dimension has no dictionary; FALSE, loudly, when a column is there
# and does not parse (the caller must not then guess which member a text
# belongs to).
ivt_f2_dim_notes <- function(raw, k)
  ivt_memo(raw, paste0("dim_notes_", k), function() ivt_f2_dim_notes_impl(raw, k))

ivt_f2_dim_notes_impl <- function(raw, k) {
  f <- ivt_f2_dim_fields(raw, k)
  if (is.null(f)) return(NULL)
  dir <- attr(f, "dir", exact = TRUE)
  decline <- function(why) {
    ivt_fallback(c(paste0("Dimension ", k, " declares per-member notes that do ",
                          "not parse (", why, "); its notes are reported ",
                          "without a member and its descriptions not at all.")),
                 class = "canivt_notes_declined")
    FALSE
  }
  out <- list()
  ptr <- ivt_f2_name_pointers(raw, k)
  # the columns to read, each with its language: first the one each
  # language's name record names ...
  todo <- list()
  for (l in names(IVT_NOTE_FIELDS)) {
    i <- if (is.null(ptr)) NA_integer_ else ptr$note[match(l, ptr$language)]
    if (!is.na(i)) todo[[length(todo) + 1L]] <- list(i = i, lang = l, loud = FALSE)
  }
  # ... then the note columns no record names. They are the dictionary's
  # system columns, identified by field name like `Code` and `_Sort`; what
  # no record states is their LANGUAGE. One such column beside one declared
  # language whose record names none is that language's (the file declares
  # two languages and two columns and names one pair). Otherwise the
  # language is not declared and is reported as NA -- a file that declares
  # English only can still carry the second column of its bilingual source.
  # Without name records at all the field name is the only evidence, loudly.
  named <- vapply(todo, function(x) x$i, 0L)
  rest <- setdiff(which(f$name %in% IVT_NOTE_FIELDS & f$type == IVT_FIELD_U32), named)
  if (anyDuplicated(f$name[rest])) return(decline("the column is declared twice"))
  if (length(rest)) {
    if (is.null(ptr)) {
      for (i in rest)
        todo[[length(todo) + 1L]] <- list(
          i = i, lang = names(IVT_NOTE_FIELDS)[match(f$name[i], IVT_NOTE_FIELDS)],
          loud = TRUE)
    } else {
      free <- setdiff(ptr$language[is.na(ptr$note)],
                      vapply(todo, function(x) x$lang, ""))
      for (i in rest)
        todo[[length(todo) + 1L]] <- list(
          i = i, loud = FALSE,
          lang = if (length(rest) == 1L && length(free) == 1L) free
                 else NA_character_)
    }
  }
  for (td in todo) {
    i <- td$i; l <- td$lang
    unnamed <- if (td$loud) l else NULL
    ch <- ivt_f2_field_chunks(raw, f, i)
    if (is.null(ch)) return(decline("the column's index is not a chunk list"))
    parts <- lapply(ch, function(e) if (e == 0L) NA else ivt_f2_note_chunk(raw, dir, e))
    if (any(vapply(parts, is.null, NA))) return(decline("a chunk is neither a bitmap nor a list"))
    written <- !vapply(parts, function(x) identical(x, NA), NA)
    if (!any(written)) next
    size <- vapply(parts[written], function(x) x$n, 0L)
    # an unwritten chunk ahead of a written one has to be sized by its peers
    if (any(!written[seq_len(max(which(written)))]) && length(unique(size)) != 1L)
      return(decline("an unwritten chunk of unknown size"))
    base <- 0L
    for (j in seq_along(parts)) {
      if (!written[j]) { base <- base + size[1L]; next }
      x <- parts[[j]]
      if (length(x$entry) && (anyNA(x$entry) || any(x$entry < 1L | x$entry >= nrow(dir)) ||
                              any(dir[x$entry + 1L, "off"] < 1L)))
        return(decline("a text entry that is not written"))
      if (length(x$slot)) {
        out[[length(out) + 1L]] <- data.frame(language = l, slot = base + x$slot,
                                              entry = x$entry, stringsAsFactors = FALSE)
        if (!is.null(unnamed)) {
          ivt_fallback(paste0(
            "Dimension ", k, "'s name record names no ",
            c(en = "English", fr = "French")[[unnamed]], " note column; its `",
            IVT_NOTE_FIELDS[[unnamed]], "` column was taken as that language's ",
            "by its field name."), class = "canivt_note_column_unnamed")
          unnamed <- NULL
        }
      }
      base <- base + x$n
    }
  }
  if (!length(out))
    return(data.frame(language = character(0), slot = integer(0), entry = integer(0),
                      stringsAsFactors = FALSE))
  do.call(rbind, out)
}

# The text of one `01 01` single-record text entry (`[01 01][u16 len - 4][01]`
# then Windows-1252 text, NUL-padded), or NA where the entry is not one.
ivt_f2_note_text <- function(raw, dir, e) {
  off <- as.integer(dir[e + 1L, "off"]); len <- as.integer(dir[e + 1L, "len"])
  if (off < 1L || len < 6L || off + len > length(raw) ||
      raw[off + 1L] != as.raw(0x01) || raw[off + 2L] != as.raw(0x01) ||
      !isTRUE(rd_u16(raw, off + 2L) == len - 4L) || raw[off + 5L] != as.raw(0x01))
    return(NA_character_)
  b <- raw[(off + 6L):(off + len)]
  z <- which(b == as.raw(0x00))
  if (length(z)) b <- b[seq_len(z[1L] - 1L)]
  trimws(raw_to_latin1(b))
}

# Per-member DESCRIPTIONS of dimension `k` -- the declared texts that are not
# framed as footnotes -- as list(en, fr), one value per member of `dim` (NA
# where a member has none), or NULL where the dimension declares none.
ivt_f2_dim_descriptions <- function(raw, k, dim) {
  nt <- ivt_f2_dim_notes(raw, k)
  if (!is.data.frame(nt) || !nrow(nt)) return(NULL)
  dir <- attr(ivt_f2_dim_fields(raw, k), "dir", exact = TRUE)
  cnt <- as.integer(dim$count)
  slots <- if (is.null(dim$slots)) seq_len(cnt) else as.integer(dim$slots)
  nt$member <- match(nt$slot, slots)
  nt <- nt[!is.na(nt$member), , drop = FALSE]
  if (!nrow(nt)) return(NULL)
  nt$text <- vapply(nt$entry, function(e) ivt_f2_note_text(raw, dir, e), "")
  nt <- nt[!is.na(nt$text) & nzchar(nt$text) &
             !grepl("^(Footnote|Renvoi|FOOTNOTE|RENVOI)\\b", nt$text), , drop = FALSE]
  if (!nrow(nt)) return(NULL)
  col <- function(l) {
    v <- rep(NA_character_, cnt); x <- nt[nt$language %in% l, , drop = FALSE]
    v[x$member] <- x$text; v
  }
  # a description in a column whose language the file does not declare has
  # no `description` / `description_fr` to go to (no corpus dimension)
  und <- sum(is.na(nt$language))
  if (und)
    ivt_fallback(paste0(
      und, " member description(s) of dimension ", k, " sit in a note column ",
      "whose language the file does not declare; they are not reported."),
      class = "canivt_description_language")
  list(en = col("en"), fr = col("fr"))
}
