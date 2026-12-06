# Zero-suppressed fixed-width records: the storage of every `81 01` / `81 02`
# block the master directory lists (ivt-format.md, "Zero-suppressed records").
#
#     81 01 <u16 nbytes>               <mask> <stored bytes>    one record
#     81 02 <u16 nrec> <u16 recbytes>  <mask> <stored bytes>    nrec records
#
# The mask carries one bit per record byte (`nrec * recbytes` of them), in the
# same order as the presence bitmap of a value page: bytes PAIR-SWAPPED, bits
# MSB-first, the mask padded to a whole number of 16-bit words. A set bit means
# the byte is stored; a clear bit means the byte is zero and was not written. The
# stored bytes follow the mask in record order.
#
# So a block's length is a function of its content, and three things can be
# checked exactly: the padding bits past the last record byte are zero, no
# stored byte is zero (it would have been suppressed), and the block ends where
# its directory entry says. Over the corpus all 790 such blocks fit (313 `81 02`,
# 477 `81 01`).
#
# What looked like free-form text with irregular framing is this storage seen
# without its mask: a title block's three strings run together because the NULs
# between them are suppressed; a dimension record's "doubled name" is two
# separate fixed fields; a u16-looking count is a u32 whose high bytes are zero;
# the "missing `01` separator" of a geography record is a label-field number that is 0
# (the codes are the labels).

# Unpack `nbytes` zero-suppressed bytes whose mask starts at 0-based `off`.
# Returns list(bytes = <integer nbytes>, end = <0-based offset past the stored
# bytes>), or NULL when the block does not fit exactly (truncated, a padding bit
# set, or a stored zero).
ivt_zs_unpack <- function(raw, off, nbytes) {
  n <- length(raw)
  if (is.na(off) || is.na(nbytes) || off < 0L || nbytes < 1L) return(NULL)
  mlen <- 2L * as.integer(ceiling(nbytes / 16))
  if (off + mlen > n) return(NULL)
  m <- as.integer(raw[(off + 1L):(off + mlen)])
  m <- m[bitwXor(seq_along(m) - 1L, 1L) + 1L]              # pair-swap
  bits <- as.integer(rbind(m %/% 128L %% 2L, m %/% 64L %% 2L, m %/% 32L %% 2L,
                           m %/% 16L %% 2L, m %/% 8L %% 2L, m %/% 4L %% 2L,
                           m %/% 2L %% 2L, m %% 2L))        # MSB-first
  if (length(bits) > nbytes && any(bits[-seq_len(nbytes)] == 1L)) return(NULL)
  bits <- bits[seq_len(nbytes)]
  k <- sum(bits)
  if (off + mlen + k > n) return(NULL)
  out <- integer(nbytes)
  if (k > 0L) {
    st <- as.integer(raw[(off + mlen + 1L):(off + mlen + k)])
    if (any(st == 0L)) return(NULL)
    out[bits == 1L] <- st
  }
  list(bytes = out, end = off + mlen + k)
}

# The record block at 0-based `off`: list(kind = 1|2, nrec, recbytes, m = integer
# matrix [recbytes x nrec], end), or NULL when `off` does not open an `81 01` /
# `81 02` block that unpacks exactly. `max_bytes` bounds the declared size so a
# stray `81 0x` cannot allocate megabytes.
ivt_zs_block <- function(raw, off, max_bytes = 65536L) {
  n <- length(raw)
  if (is.null(off) || is.na(off) || off < 0L || off + 6L > n) return(NULL)
  if (raw[off + 1L] != as.raw(0x81)) return(NULL)
  kind <- as.integer(raw[off + 2L])
  if (kind == 1L) {
    nrec <- 1L; recbytes <- rd_u16(raw, off + 2L); hdr <- 4L
  } else if (kind == 2L) {
    nrec <- rd_u16(raw, off + 2L); recbytes <- rd_u16(raw, off + 4L); hdr <- 6L
  } else return(NULL)
  if (is.na(nrec) || is.na(recbytes) || nrec < 1L || recbytes < 1L ||
      as.numeric(nrec) * recbytes > max_bytes) return(NULL)
  u <- ivt_zs_unpack(raw, off + hdr, nrec * recbytes)
  if (is.null(u)) return(NULL)
  list(kind = kind, nrec = nrec, recbytes = recbytes,
       m = matrix(u$bytes, nrow = recbytes), end = u$end)
}

# A NUL-terminated string field of an unpacked record (Windows-1252 text).
ivt_zs_string <- function(b) {
  z <- which(b == 0L)
  if (length(z)) b <- b[seq_len(z[1L] - 1L)]
  if (!length(b)) return("")
  trimws(raw_to_latin1(as.raw(b)))
}

ivt_zs_u32 <- function(b) sum(b * 256^(0:3))

# ---- the title block ---------------------------------------------------------
#
# One `81 01` record: a 7-byte signature string ("FACET04" on the `04`
# generation; the `02 00 20 00` survey generation writes its own), then three
# fixed text fields -- the table title, the source ("Statistics Canada"), and the
# series / survey name. Two record sizes exist, one per container generation:
#
#     772 bytes   sig[7]  title[255]  source[255]  series[255]
#     195 bytes   sig[7]  title[60]   source[64]   series[64]
#
# The master directory lists one per language; WHICH entry is which language's
# is declared by the language table (`ivt_f2_languages()` below), never by the
# order the blocks come in.
IVT_TITLE_LAYOUTS <- list(
  `772` = c(7L, 255L, 255L, 255L),
  `195` = c(7L, 60L, 64L, 64L)
)

# Every title block the master directory lists, in directory order: a list of
# list(entry, off, signature, title, source, series), `entry` the block's
# 0-based master-directory entry number. Empty when there is no master
# directory or it names no title block. Each is accepted only when the block
# unpacks to end exactly where its directory entry ends.
ivt_f2_title_blocks <- function(raw)
  ivt_memo(raw, "title_blocks", function() ivt_f2_title_blocks_impl(raw))

ivt_f2_title_blocks_impl <- function(raw) {
  md <- tryCatch(ivt_slot_dir(raw, IVT_SLOT_MASTER), error = function(e) NULL)
  out <- list()
  if (is.null(md)) return(out)
  n <- length(raw)
  for (r in seq_len(nrow(md))) {
    off <- as.integer(md[r, "off"]); len <- as.integer(md[r, "len"])
    if (is.na(off) || is.na(len) || off < 1L || off + 4L > n) next
    if (raw[off + 1L] != as.raw(0x81) || raw[off + 2L] != as.raw(0x01)) next
    lay <- IVT_TITLE_LAYOUTS[[as.character(rd_u16(raw, off + 2L))]]
    if (is.null(lay)) next
    b <- ivt_zs_block(raw, off)
    if (is.null(b) || b$end != off + len) next
    ends <- cumsum(lay); starts <- ends - lay + 1L
    f <- vapply(seq_along(lay),
                function(i) ivt_zs_string(b$m[starts[i]:ends[i], 1L]), "")
    f[!nzchar(f)] <- NA_character_
    out[[length(out) + 1L]] <- list(entry = r - 1L, off = off,
                                    signature = f[1L], title = f[2L],
                                    source = f[3L], series = f[4L])
  }
  out
}

# ---- the language table ------------------------------------------------------
#
# Master-directory entry 7 is one `81 02 <n> 20 00` block of 32-byte records,
# one per LANGUAGE the table is published in (markers.md, D.0a):
#
#     bytes  0- 3   u32   language: 1 English, 2 French (the numbering of the
#                         field dictionary's `lang` tag)
#     bytes  4- 7   u32   master-directory entry of the language's title block
#     bytes  8-11   u32   master-directory entry of its notes / identity text
#     bytes 12-15   u32   master-directory entry of a second text, or 0
#     bytes 16-31         zero on every corpus record
#
# So which title block is the French one, and which text blob carries the
# French notes, is DECLARED: 193 / 193 corpus files carry the table, 185 with
# two records and 8 (custom extracts) with the English one only. It replaces
# "the first title block is English, the second French" and the content score
# that told the two identity texts apart. A block no record names belongs to no
# language: four single-language extracts still list a second title block, and
# one survey file a superseded French copy.
#
# The language word is an id of the writer's, not a name: 1 is English and 2
# French on every StatCan file, 6 Spanish on the JODI oil tables (whose label
# columns are named "English" / "Espa\u00f1ol"). `IVT_LANG_IDS` holds the ids seen;
# any other is reported as `l<id>` -- the file says there is such a language
# and which blocks are its, and the reader does not guess what it is called
# (the name of its label column, `ivt_f2_language_names()`, is the file's own
# word for it).
#
# A data frame, one row per record:
#   language  the SLOT the readers file this language's text under, "en" or
#             "fr" -- by id where the table holds only English / French, else
#             by record position (first record "en", second "fr"). The slots
#             are internal names for "first" and "second" language; what the
#             user sees is named by `code` (lang.R)
#   id, code  the declared id and its language code
#   title, text, text2   0-based entry numbers, NA for none
# or NULL when the entry is not such a block, does not unpack on an exact fit,
# names a language twice, holds more than two records (the name records hold
# two at most) or addresses an entry the directory does not hold. There is no
# second reader behind a NULL: such a file reports no declared title or identity.
IVT_MASTER_LANGS <- 7L        # 0-based master-directory entry
IVT_LANGREC_BYTES <- 32L
IVT_LANG_IDS <- c(en = 1, fr = 2, es = 6)

ivt_f2_languages <- function(raw)
  ivt_memo(raw, "languages", function() ivt_f2_languages_impl(raw))

ivt_f2_languages_impl <- function(raw) {
  md <- tryCatch(ivt_slot_dir(raw, IVT_SLOT_MASTER), error = function(e) NULL)
  if (is.null(md) || nrow(md) <= IVT_MASTER_LANGS) return(NULL)
  off <- as.integer(md[IVT_MASTER_LANGS + 1L, "off"])
  len <- as.integer(md[IVT_MASTER_LANGS + 1L, "len"])
  if (is.na(off) || off < 1L || off + 6L > length(raw)) return(NULL)
  if (raw[off + 1L] != as.raw(0x81) || raw[off + 2L] != as.raw(0x02)) return(NULL)
  b <- ivt_zs_block(raw, off)
  if (is.null(b) || b$recbytes != IVT_LANGREC_BYTES || b$end != off + len)
    return(NULL)
  u32 <- function(i) colSums(b$m[i + 0:3, , drop = FALSE] * 256^(0:3))
  lang <- u32(1L); title <- u32(5L); text <- u32(9L); text2 <- u32(13L)
  if (anyDuplicated(lang) || any(lang < 1) || length(lang) > 2L) return(NULL)
  # an entry number must address a WRITTEN entry of this directory, except the
  # texts, which may name an entry the file left unwritten (no notes)
  if (any(c(title, text, text2) >= nrow(md)) || any(md[title + 1L, "off"] == 0))
    return(NULL)
  none <- function(e) { e[e == 0] <- NA; as.integer(e) }
  code <- names(IVT_LANG_IDS)[match(lang, IVT_LANG_IDS)]
  code[is.na(code)] <- paste0("l", lang[is.na(code)])
  data.frame(language = if (all(code %in% IVT_LANG_SLOTS)) code
                        else IVT_LANG_SLOTS[seq_along(code)],
             id = as.integer(lang), code = code,
             title = as.integer(title), text = none(text), text2 = none(text2),
             stringsAsFactors = FALSE)
}

# ---- the dimension name index ------------------------------------------------
#
# Master-directory entry 8 is `04 01 <ndim>` + one u32 per dimension: the entry
# number, in that dimension's OWN directory, of its name-record block
# (`81 02 <n languages> 00 56 00`, `ivt_f2_namerec()`; markers.md, D.0a). It is
# 3 on 822 of the corpus's 834 dimensions -- dictionary, `Code` index, first
# `Code` chunk, name records -- and elsewhere wherever the writer put the block
# (27 on a dimension rewritten after its labels; 8 / 10 / 14 on SP3_GPVU3L_00060221,
# whose entry 3 is a superseded copy). The entry names such a block on 834 of
# 834, so the name records are a declared read, not "the directory row that
# looks like a name marker".
#
# A data frame (entry -- 0-based, off, len), one row per dimension, or NULL
# when the entry is not such a list, does not fit exactly, or names anything
# but a name-record block.
IVT_MASTER_NAMES <- 8L        # 0-based master-directory entry

ivt_f2_name_entries <- function(raw)
  ivt_memo(raw, "name_entries", function() ivt_f2_name_entries_impl(raw))

ivt_f2_name_entries_impl <- function(raw) {
  md <- tryCatch(ivt_slot_dir(raw, IVT_SLOT_MASTER), error = function(e) NULL)
  if (is.null(md) || nrow(md) <= IVT_MASTER_NAMES) return(NULL)
  off <- as.integer(md[IVT_MASTER_NAMES + 1L, "off"])
  len <- as.integer(md[IVT_MASTER_NAMES + 1L, "len"])
  if (is.na(off) || off < 1L || off + len > length(raw) || len < 8L) return(NULL)
  if (raw[off + 1L] != as.raw(0x04) || raw[off + 2L] != as.raw(0x01)) return(NULL)
  n <- rd_u16(raw, off + 2L)
  if (n < 1L || len != 4L + 4L * n) return(NULL)
  out <- data.frame(entry = integer(n), off = numeric(n), len = numeric(n))
  for (k in seq_len(n)) {
    e <- rd_u32(raw, off + 4L * k)
    dir <- tryCatch(ivt_slot_dir(raw, IVT_SLOT_DIM0 + k - 1L), error = function(e) NULL)
    if (is.null(dir) || e < 1 || e >= nrow(dir)) return(NULL)
    o <- dir[e + 1L, "off"]
    if (o < 1 || o + 6 > length(raw) ||
        !identical(as.integer(raw[o + c(1L, 2L, 5L, 6L)]), c(0x81L, 0x02L, 0x56L, 0x00L)))
      return(NULL)
    out$entry[k] <- as.integer(e); out$off[k] <- o; out$len[k] <- dir[e + 1L, "len"]
  }
  out
}

# The declared text entries of every language, in record order then field order:
# a data frame (language, entry, off, len) of the WRITTEN `01 01` text blobs the
# language table names, or NULL. `off` is 0-based, `len` the entry's used length.
ivt_f2_language_texts <- function(raw) {
  lt <- ivt_f2_languages(raw)
  if (is.null(lt)) return(NULL)
  md <- ivt_slot_dir(raw, IVT_SLOT_MASTER)
  out <- data.frame(language = rep(lt$language, each = 2L),
                    entry = as.vector(rbind(lt$text, lt$text2)),
                    stringsAsFactors = FALSE)
  out <- out[!is.na(out$entry), , drop = FALSE]
  out$off <- md[out$entry + 1L, "off"]; out$len <- md[out$entry + 1L, "len"]
  ok <- out$off > 0 & out$len >= 4 &
    vapply(seq_len(nrow(out)), function(i) out$off[i] + 2 <= length(raw) &&
      raw[out$off[i] + 1L] == as.raw(0x01) && raw[out$off[i] + 2L] == as.raw(0x01),
      NA)
  out <- out[ok, , drop = FALSE]
  rownames(out) <- NULL
  out
}

# The table title as the title blocks declare it: list(en, fr, undeclared). `en`
# and `fr` are the titles of the blocks the language table names for English and
# French (NA where it names none, or there is no language table). `undeclared`
# holds the title of every title block NO language record names, verbatim --
# the file states them without saying what language they are in -- less any
# that only repeats a declared title.
ivt_f2_declared_title <- function(raw) {
  tb <- ivt_f2_title_blocks(raw)
  lt <- ivt_f2_languages(raw)
  out <- list(en = NA_character_, fr = NA_character_, undeclared = character())
  if (is.null(lt) || !length(tb)) return(out)
  entry <- vapply(tb, `[[`, 0L, "entry")
  title <- vapply(tb, `[[`, "", "title")
  for (l in c("en", "fr")) {
    i <- match(lt$title[match(l, lt$language)], entry)
    if (!is.na(i)) out[[l]] <- title[i]
  }
  u <- title[!entry %in% lt$title]
  out$undeclared <- unique(u[!is.na(u) & !u %in% c(out$en, out$fr)])
  out
}

# ---- the dimension records block ---------------------------------------------
#
# One `81 02 <nrec> 52 00` block of 82-byte records, one per dimension, in
# descriptor order:
#
#     bytes  0- 3   u32   member count
#     bytes  4- 5   u16   type tag (a storage / classification tag, not identity)
#     bytes  6- 7   u16   class word, the dimension's kind: 2 = a TIME dimension
#                         (exactly the 19 corpus dimensions whose member column
#                         is a time table), 1 on 14 regional dimensions of
#                         survey extracts, 0 otherwise. Carried as `class`, read
#                         by nothing: the dictionary's `Time` column already says
#                         2, and most geographies leave it 0.
#     bytes  8- 9   u16   the dictionary field number of the dimension's label
#                         column, 0 = the `Code` / `Time` column: the same
#                         number the English name record carries in bytes 18-19
#                         (834 / 834 corpus dimensions). Not read here -- the
#                         name records give it per language. (This was the
#                         "flag": 1 on most records because the label is
#                         usually field 1.)
#     bytes 10-11   u16   0; 1 on six dimensions of two LFHR tables (Table-024,
#                         Table-051) -- not understood
#     bytes 12-27   char  short name, NUL-terminated (so at most 15 characters)
#     bytes 28-77   char  description, NUL-terminated
#     bytes 78-81   u32   directory entry of the dimension's own text, 0 = none:
#                         the same number the English name record carries in
#                         bytes 22-23 (834 / 834 corpus dimensions). Not read
#                         here -- the name records give it per language.
IVT_DIMREC_BYTES <- 82L

# Locate and unpack the dimension records block: the master-directory entry that
# IS such a block and ends where its entry ends (entry 1 on every corpus file).
# Returns the `ivt_zs_block()` list or NULL. The master directory is the only
# place it is looked for -- the header's first table, which used to be read as a
# "descriptor pointer", is the free list (`slots.R`).
ivt_f2_dimrec_block <- function(raw) {
  n <- length(raw)
  is_rec <- function(o)
    !is.na(o) && o >= 0L && o + 6L <= n && raw[o + 1L] == as.raw(0x81) &&
      raw[o + 2L] == as.raw(0x02) && rd_u16(raw, o + 4L) == IVT_DIMREC_BYTES &&
      rd_u16(raw, o + 2L) >= 1L && rd_u16(raw, o + 2L) <= 32L
  md <- tryCatch(ivt_f2_master_dir(raw), error = function(e) NULL)
  if (is.null(md)) return(NULL)
  for (r in seq_len(nrow(md))) {
    off <- as.integer(md[r, "off"]); len <- as.integer(md[r, "len"])
    if (!is_rec(off)) next
    b <- ivt_zs_block(raw, off)
    if (!is.null(b) && b$end == off + len) return(b)
  }
  NULL
}

# ---- the table record ---------------------------------------------------------
#
# Master-directory entry 2 is one zero-suppressed 32-byte record about the table
# as a whole (192 / 192 corpus files, exact fit). Its fields are not named by
# the file; what the corpus shows:
#
#     bytes  2- 3   u16   3 on 165 files, 0 on 25, 1 on 3. Bit 1 goes with the
#                         cell-status tail: no page of the 28 tables without it
#                         carries one (283,139 pages on the largest), and 155
#                         of the 165 with it do (the other 10 are one- and
#                         two-page tables). Bit 0 is not understood
#     bytes  4- 5   u16   0 / 1 / 2: the table's decimal places. Where it is
#                         k > 0 the stored values carry exactly k decimals
#                         (47 of 48 tables; the other holds whole numbers);
#                         where it is 0 they are whole numbers (106) or their
#                         decimals come per member from a `_Decimals` column
#     bytes  6- 7   u16   periods per year: 0, or 1 / 12 on the 19 time-series tables
#     bytes  8-11   u32   first reference date, days since 0000-03-01
#                         (0x7fffffff = none)
#     bytes 12-15   u32   last reference date (0 = none)
#     bytes 16-19   u32   20 on every file: the slot of dimension 1
#     bytes 20-23   u32   periods per year again
#     bytes 24-27   u32   0 / 1; the bit the writer set last (see below)
#
# The dates and the frequency agree with the tables' time dimensions (annual
# 1976..2006, monthly 1987-01..2009-12, ...). On 144 files the free list holds
# an earlier copy of this record that differs in exactly byte 24 (0 where the
# live one has 1) -- which is what showed the header's first table to be a free
# list. The "descriptor signature" `81 01 20 00 f0 .. .. 80 [03|ff]` was this
# block's header, its mask and its first stored byte.
#
# Nothing in the decoder depends on the record. list(off, m) with `m` the 32
# record bytes, or NULL. `ivt_f2_table_record_fields()` is the same record as
# `metadata$table_record`: its ten little-endian words, each under its byte
# OFFSET -- the file names none of them, so neither does the reader, and no
# value is converted (a date stays a day count).
#
# `ivt_f2_reference_period()` is the one READING of it: the span and frequency
# as `metadata$reference_period`. The field names are the reader's -- but the
# dates are checked against the file: they equal the first and last date of
# the time dimension's own member table on 19 of 19 tables. NULL where the
# record holds no span (174 tables) or the three words do not form one.
# `ivt_f2_table_decimals()` reads bytes 4-5 the same way, as
# `metadata$decimals` where no dictionary column gives it.
IVT_TABLEREC_BYTES <- 32L
IVT_MASTER_TABLEREC <- 2L     # 0-based master-directory entry

ivt_f2_table_record <- function(raw) {
  md <- ivt_slot_dir(raw, IVT_SLOT_MASTER)
  if (is.null(md) || nrow(md) <= IVT_MASTER_TABLEREC) return(NULL)
  off <- as.integer(md[IVT_MASTER_TABLEREC + 1L, 1L])
  len <- as.integer(md[IVT_MASTER_TABLEREC + 1L, 2L])
  if (is.na(off) || off < 1L || off + 4L > length(raw)) return(NULL)
  if (raw[off + 1L] != as.raw(0x81) || raw[off + 2L] != as.raw(0x01)) return(NULL)
  b <- ivt_zs_block(raw, off)
  if (is.null(b) || b$nrec != 1L || b$recbytes != IVT_TABLEREC_BYTES ||
      b$end != off + len) return(NULL)
  list(off = off, m = as.integer(b$m[, 1L]))
}

IVT_TABLEREC_WORDS <- data.frame(
  offset = c(0L, 2L, 4L, 6L, 8L, 12L, 16L, 20L, 24L, 28L),
  width  = c(2L, 2L, 2L, 2L, 4L, 4L, 4L, 4L, 4L, 4L))

ivt_f2_table_record_fields <- function(raw) {
  tr <- tryCatch(ivt_f2_table_record(raw), error = function(e) NULL)
  if (is.null(tr)) return(NULL)
  w <- IVT_TABLEREC_WORDS
  w$value <- vapply(seq_len(nrow(w)), function(i)
    sum(tr$m[w$offset[i] + seq_len(w$width[i])] * 256^(seq_len(w$width[i]) - 1L)),
    0)
  w
}

ivt_f2_reference_period <- function(raw) {
  tr <- tryCatch(ivt_f2_table_record(raw), error = function(e) NULL)
  if (is.null(tr)) return(NULL)
  first <- ivt_zs_u32(tr$m[9:12]); last <- ivt_zs_u32(tr$m[13:16])
  ppy <- tr$m[7L] + 256L * tr$m[8L]
  if (first == 2147483647 || last == 0) return(NULL)
  # the time table's own bounds (years ~1600-2200), in order, and the two
  # copies of the frequency agreeing
  if (first < 584000 || last > 804000 || first > last || ppy < 1L ||
      ppy != ivt_zs_u32(tr$m[21:24])) return(NULL)
  list(first = ivt_day_date(first), last = ivt_day_date(last),
       periods_per_year = as.integer(ppy))
}

# The table's decimal places: the record's bytes 4-5, where they are set (1 or
# 2 on 48 corpus tables, whose stored values carry exactly that many decimals
# on 47 -- the other holds whole numbers). NULL where the word is 0, which
# says nothing: such a table holds whole numbers or declares its decimals per
# member in a `_Decimals` column. The name is the reader's.
ivt_f2_table_decimals <- function(raw) {
  tr <- tryCatch(ivt_f2_table_record(raw), error = function(e) NULL)
  if (is.null(tr)) return(NULL)
  k <- tr$m[5L] + 256L * tr$m[6L]
  if (k < 1L || k > 15L) NULL else as.integer(k)
}

# A day count in the files' epoch (days since 0000-03-01, proleptic Gregorian;
# 306 days before RD day 1) as a Date.
ivt_day_date <- function(days) as.Date(days - 306 - 719163, origin = "1970-01-01")

# ---- the saved view -----------------------------------------------------------
#
# Slot 2 (`@572`) is a directory of two zero-suppressed blocks: an 18-byte
# header record and one 14-byte record per dimension, in descriptor order --
# the layout the table was last saved in (markers.md, D.0a):
#
#     byte  10      u8   placement: 0 / 1 / 2
#     bytes 12-13   u16  order within the placement, from 0
#
# Exactly one dimension at 0 and one at 1 on 158 of 160 files, every other at
# 2 with orders 0..k-1: the row dimension, the column dimension and the ones
# held fixed. Those three NAMES are the reader's -- nothing in the file spells
# them. data.frame(dimension, placement, order) -- `order` as the file counts
# it, from 0 -- or NULL: no view (33 of the 34 `02`-generation files), or a
# block that is not one record per dimension on an exact fit. Presentation
# only; no cell, label or count depends on it.
IVT_VIEWREC_BYTES <- 14L
IVT_VIEW_PLACEMENT <- c("row", "column", "other")

ivt_f2_view <- function(raw, ndim) {
  v <- tryCatch(ivt_slot_dir(raw, IVT_SLOT_VIEW), error = function(e) NULL)
  if (is.null(v) || nrow(v) < 2L) return(NULL)
  off <- as.integer(v[2L, 1L]); len <- as.integer(v[2L, 2L])
  if (is.na(off) || off < 1L) return(NULL)
  b <- ivt_zs_block(raw, off)
  if (is.null(b) || b$kind != 2L || b$recbytes != IVT_VIEWREC_BYTES ||
      b$nrec != ndim || b$end != off + len) return(NULL)
  data.frame(dimension = seq_len(ndim),
             placement = IVT_VIEW_PLACEMENT[b$m[11L, ] + 1L],
             order = as.integer(b$m[13L, ] + 256L * b$m[14L, ]))
}

# A record's name from its two text fields: the description when the short name
# is empty or a leading copy of it, otherwise the short name (the rule is spelled
# out at `ivt_f2_dimrec_dims()`; the doubled-name records use it too).
ivt_zs_name_pick <- function(short, desc) {
  if (!nzchar(short)) desc
  else if (nzchar(desc) && startsWith(desc, short)) desc
  else short
}

# ---- the doubled-name records --------------------------------------------------
#
# A dimension's slot directory carries its NAME as one `81 02 <nrec> 56 00`
# block of TWO 86-byte records, English then French:
#
#     bytes  0-17   char  short name, NUL-terminated
#     bytes 18-19   u16   this language's LABEL column: its 0-based field
#                         number in the dimension's dictionary, 0 = the `Code` column (NOT
#                         a language code -- 1/2 is `Code | English | French`)
#     bytes 20-21   u16   this language's NOTE column, the same way
#     bytes 22-23   u16   directory entry of the dimension's own text, 0 = none
#                         (all three read by `ivt_f2_name_pointers()` below)
#     bytes 32-33   u16   50, the description field's width
#     bytes 34-83   char  description, NUL-terminated
#
# Read as text, the block's zero suppression and the bytes left in each field
# past its NUL ran together: "SEX\0ods" + "Sex\0ods\0nd Provinces" read as
# "SEXods", and stripping the English name off a combined run produced the
# French "erPériodes" (SP3_GPVU3L_00060129).
IVT_NAMEREC_BYTES <- 86L
# The 2021 writer cuts BOTH fields at 15 characters ("Statistics (3C)" /
# "Statistiques (3"), so a 15-character name with no longer description may be a
# prefix -- or complete ("Unité de mesure"): the block cannot tell them apart,
# and the name is returned as written.

# The records of the doubled-name block at `off`: a data frame (lang, name,
# short_name, description), or NULL when `off` is not such a block (one or two
# 86-byte records) or the block does not end at `end` (when given). `lang` is
# the record's POSITION: the block holds one record per language of the
# language table (776 corpus blocks hold two, English then French; the 58 of
# the eight single-language extracts hold the English one only).
ivt_f2_namerec <- function(raw, off, end = NULL) {
  b <- ivt_zs_block(raw, off)
  if (is.null(b) || b$recbytes != IVT_NAMEREC_BYTES || !b$nrec %in% 1:2) return(NULL)
  if (!is.null(end) && b$end != end) return(NULL)
  out <- lapply(seq_len(b$nrec), function(k) {
    r <- b$m[, k]
    lang <- k
    short <- ivt_zs_string(r[1:18]); desc <- ivt_zs_string(r[35:84])
    data.frame(lang = as.integer(lang), name = ivt_zs_name_pick(short, desc),
               short_name = short, description = desc, stringsAsFactors = FALSE)
  })
  do.call(rbind, out)
}

# The three POINTERS each name record carries (bytes 18-23), for dimension `k`:
# a data frame with one row per language record --
#
#   language  "en" / "fr", the record's language (the language table's order)
#   label     row of the dimension's dictionary (`ivt_f2_dim_fields()`) that
#             holds this language's member LABELS. Row 1 is the `Code` / time
#             column: the codes are the labels and there is no text column
#   note      row of the dictionary's per-member NOTE column for this
#             language, NA where the record names none
#   text      entry number (0-based) of the dimension's own text in this
#             language -- its definition or footnote -- NA where it has none
#
# Gated on what each word must be to mean that: the block is the dimension's
# declared name-record block and ends with its entry, the label word names
# row 1 or a text column, the note word a u32 column, the text word a written
# `01 01` entry. NULL where the block or the dictionary is not there or a word
# fails its gate (the callers then say what they fall back to).
ivt_f2_name_pointers <- function(raw, k)
  ivt_memo(raw, paste0("name_pointers_", k),
           function() ivt_f2_name_pointers_impl(raw, k))

ivt_f2_name_pointers_impl <- function(raw, k) {
  ne <- ivt_f2_name_entries(raw)
  if (is.null(ne) || k < 1L || k > nrow(ne)) return(NULL)
  b <- ivt_zs_block(raw, ne$off[k])
  if (is.null(b) || b$recbytes != IVT_NAMEREC_BYTES || !b$nrec %in% 1:2 ||
      b$end != ne$off[k] + ne$len[k]) return(NULL)
  f <- ivt_f2_dim_fields(raw, k)
  if (is.null(f)) return(NULL)
  dir <- attr(f, "dir", exact = TRUE)
  u16 <- function(o) as.integer(b$m[o + 1L, ] + 256L * b$m[o + 2L, ])
  label <- u16(18L); note <- u16(20L); text <- u16(22L)
  nf <- nrow(f)
  if (any(label >= nf) || any(label > 0L & f$type[pmin(label, nf - 1L) + 1L] != IVT_FIELD_TEXT))
    return(NULL)
  if (any(note >= nf) || any(note > 0L & f$type[pmin(note, nf - 1L) + 1L] != IVT_FIELD_U32))
    return(NULL)
  for (e in text[text > 0L]) {
    if (e >= nrow(dir)) return(NULL)
    o <- dir[e + 1L, "off"]
    if (o < 1 || o + 2 > length(raw) ||
        raw[o + 1L] != as.raw(0x01) || raw[o + 2L] != as.raw(0x01)) return(NULL)
  }
  lt <- ivt_f2_languages(raw)
  lang <- if (!is.null(lt) && nrow(lt) == b$nrec && !anyNA(lt$language))
    as.character(lt$language) else c("en", "fr")[seq_len(b$nrec)]
  data.frame(language = lang, label = label + 1L,
             note = ifelse(note > 0L, note + 1L, NA_integer_),
             text = ifelse(text > 0L, text, NA_integer_), stringsAsFactors = FALSE)
}

# The dimensions as the records block declares them: a list of
# list(name, count, type, short_name, description), or NULL
# when a record carries no usable name or count.
#
# `name` is chosen from the record's own two text fields, by their relation and
# nothing else:
#   * the description, when the short name is a leading copy of it -- the
#     ordinary census record, whose short name is the first 15 characters of the
#     full name ("Household Size " / "Household Size (3)");
#   * otherwise the short name -- a custom extract's display name beside an
#     unrelated description ("CondoStat/Type" / "Condominium status and
#     structural type"), or a survey variable beside its label ("REGION" /
#     "Canada, Provinces and Territories"). A short name that fills its field
#     (15 characters) may be cut; the dimension's slot-directory name marker
#     completes it when it begins with the same 15 characters.
ivt_f2_dimrec_dims <- function(raw, b) {
  if (is.null(b) || b$recbytes != IVT_DIMREC_BYTES) return(NULL)
  dims <- vector("list", b$nrec)
  for (k in seq_len(b$nrec)) {
    r <- b$m[, k]
    count <- ivt_zs_u32(r[1:4])
    # the type field is two u16 words: the storage tag the byte walk knew, and a
    # class word above it (see the record layout)
    type <- r[5L] + 256L * r[6L]; class <- r[7L] + 256L * r[8L]
    if (count > .Machine$integer.max) return(NULL)
    short <- ivt_zs_string(r[13:28]); desc <- ivt_zs_string(r[29:78])
    if (!nzchar(short) && !nzchar(desc)) return(NULL)
    name <- ivt_zs_name_pick(short, desc)
    if (identical(name, short) && sum(r[13:28] != 0L) >= 15L) {
      mk <- tryCatch(ivt_f2_dim_marker_name(raw, k),
                     error = function(e) NA_character_)
      if (!is.null(mk) && !is.na(mk) && nchar(mk) > nchar(short) &&
          startsWith(mk, short)) name <- trimws(mk)
    }
    dims[[k]] <- list(name = name, count = as.integer(count),
                      type = as.integer(type), class = as.integer(class),
                      short_name = if (nzchar(short)) short else NA_character_,
                      description = if (nzchar(desc)) desc else NA_character_)
  }
  dims
}

# Each dimension's DECLARED COORDINATE WIDTH, in bits -- the low u16 of the
# dimension record's type field -- or NULL when the file's master directory
# names no records block of exactly `m` dimensions.
#
# A cell address is the concatenation of one coordinate per dimension, and this
# is how wide the file made each one: the dimension owns `2^bits` member SLOTS
# (its `Code` field's chunks hold exactly that many, 830 / 830 corpus
# dimensions), whether or not that many members exist. It is therefore the
# padding of every nesting level, presence bits and directory strides alike.
# Usually `ceil(log2(count))`; where it is wider the file is saying so -- the
# Business-Register industry dimension declares 11 bits for a few hundred
# members, which is the "stride of 16" that used to be measured off the page
# directory, and Table-023's 10 hours classes sit in 5 bits.
#
# What used to be read as a set of "u16 count type tags" (0x10, 0x0d, 0x0b ...)
# is this field: a dimension with more than 255 members is one whose
# coordinate is wider than 8 bits.
ivt_f2_dim_bits <- function(raw, m) {
  b <- ivt_memo(raw, "dimrec_master", function()
    tryCatch(ivt_f2_dimrec_block(raw), error = function(e) NULL))
  if (is.null(b) || b$recbytes != IVT_DIMREC_BYTES || b$nrec != m) return(NULL)
  bits <- as.integer(b$m[5L, ]) + 256L * as.integer(b$m[6L, ])
  if (any(bits > 30L)) return(NULL)
  bits
}
