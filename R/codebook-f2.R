#' The codebook: descriptor, slot declarations, geography entry points
#'
#' Every dimension -- geography included -- keeps its members in a block
#' directory that is a column store (`fields.R`). This file holds what sits
#' around that read: the dimension descriptor (the 82-byte records block, or the
#' `02` generation's codebook), the `16 00` / `08 00` slot declarations, the
#' count witnesses, the geography entry points (`ivt_f2_geo_read()` -- the
#' reader itself is `geography.R`) and the helpers that split a combined
#' geography display label into its parts.
#'
#' @keywords internal
#' @noRd
NULL

# The DGUID string shape: a 4-digit year, an upper-case level letter, then the
# geographic code. The code may carry a dot -- census-tract DGUIDs embed the dotted
# CT number (e.g. `2021S05079320001.00`) -- so `.` is allowed after the level
# letter. The numeric attribute codes (ALT_GEO_CODE, PR_CODE) have a digit, not a
# letter, in position 5, so they never match. Shared by the byte scan and the
# block detector to keep them in lock-step.
IVT_F2_DGUID_RE <- "^[0-9]{4}[A-Z][0-9A-Z.]+$"

# A codebook block is one DGUID array chunk when every entry has the DGUID shape
# `<YYYY><level letter><code>`. Vintage-agnostic (no "2021" literal): the numeric
# attribute codes (ALT_GEO_CODE, PR_CODE) carry no letter in position 5 and the
# name/description/note blocks carry spaces, so the DGUID chunks are the only
# all-`<4 digits + level letter>` blocks -- the structural anchor used to segment
# the codebook into attribute groups.
ivt_f2_is_dguid_block <- function(t)
  length(t) >= 2L && all(grepl(IVT_F2_DGUID_RE, t))

# Each dimension's member labels are anchored in the codebook by a doubled-name
# header marker -- the same `81 02 02 00` framing for every table -- that carries
# the dimension's display name (exactly as the header descriptor stores it) and
# sits immediately after that dimension's English member block (and before its
# "1..n" ordinal block). `ivt_f2_codebook_dim_markers()` returns those markers as
# (offset, name) so the labels can be located by NAME rather than by guessing from
# block adjacency. Validated on 98-10-0241 (7), 98-10-0077 (7), 98-10-0023 (2
# data-dim markers; geography sits earlier in the 18 MB codebook), 98-10-0662,
# 98-10-0129 and 1003011.
ivt_f2_codebook_dim_markers <- function(raw, search_start) {
  n <- length(raw)
  if (search_start >= n - 4L) return(data.frame(offset = integer(0), name = character(0)))
  # Materialise only the searched region. `search_start` is 1-indexed; clamp the low
  # end so a 0 search_start (small files, where length(raw) - tail_bytes underflows)
  # does not put index 0 in the window and drop an element, which would misalign the
  # v[j] / v[j + 1L] comparison. Offsets are mapped back to whole-file positions, so
  # this is identical to scanning `raw` entire -- the callers that pass a bounded
  # start (the unbounded geo-marker / label scans) no longer convert the whole file.
  s0 <- max(1L, as.integer(search_start))
  v <- as.integer(raw[s0:n]); m <- length(v)
  if (m < 5L) return(data.frame(offset = integer(0), name = character(0)))
  j <- which(v[1:(m - 4L)] == 0x81L & v[2:(m - 3L)] == 0x02L &
             v[3:(m - 2L)] == 0x02L & v[4:(m - 1L)] == 0x00L)
  if (!length(j)) return(data.frame(offset = integer(0), name = character(0)))
  off <- j + (s0 - 1L)                       # whole-file (1-based) marker positions
  # the name is the first printable run (length >= 3) after the marker + framing;
  # it stops at the 0x01 separator before the doubled copy, so it is a single name.
  nm <- vapply(j, function(m0) {
    seg <- v[(m0 + 4L):min(m, m0 + 120L)]
    pr <- seg >= 32L & seg <= 126L
    r <- rle(pr); ends <- cumsum(r$lengths); starts <- ends - r$lengths + 1L
    for (k in which(r$values))
      if (r$lengths[k] >= 3L) return(trimws(intToUtf8(seg[starts[k]:ends[k]])))
    NA_character_
  }, "")
  data.frame(offset = off, name = nm, stringsAsFactors = FALSE)
}

# The FRENCH dimension name from the dimension's doubled-name marker. The
# FACET / quantity dimensions of the `02 00 20 00` survey tables have no
# "Total - <name>" member for `ivt_f2_total_name()` to read; their French name
# lives only in the `81 02 02 00` block, a zero-suppressed pair of 86-byte
# records, EN and FR (`ivt_f2_namerec()`). The FR record's name is returned when
# it differs from the English one -- a modern census marker repeats the English
# ("Sex" / "Sex"), and that is not a French name. A block that decodes is the
# answer, NA included. (On 2021 tables the record may be cut at 15 characters,
# "Statistiques (3"; see `ivt_f2_namerec()`.)
#
# Only where no record block decodes does the old text read run, loudly: it
# strips the English name off the printable run that follows the marker
# ("QuantifierQuantificateur").
# `raw` is the dimension's own doubled-name DIRECTORY ENTRY window (located by
# `ivt_f2_dir_marker_entry()`; see `ivt_f2_dim_members_from_dir()`), not the whole
# file -- the marker is a directory row, so there is nothing to search the file for.
ivt_f2_dim_name_fr_marker <- function(raw, en_name) {
  if (is.null(en_name) || is.na(en_name) || nchar(en_name) < 3L) return(NA_character_)
  v <- as.integer(raw); n <- length(v)
  if (n < 8L) return(NA_character_)
  hits <- which(v[seq_len(n - 3L)] == 0x81L & v[2:(n - 2L)] == 0x02L &
                v[3:(n - 1L)] == 0x02L & v[4:n] == 0x00L)
  for (m in hits) {
    nr <- ivt_f2_namerec(raw, m - 1L)
    if (is.null(nr)) next
    fr <- nr$name[nr$lang == 2L]
    if (length(fr) != 1L || !nzchar(fr) || fr == en_name ||
        fr == nr$name[nr$lang == 1L][1L]) return(NA_character_)
    return(fr)
  }
  for (m in hits) {
    seg <- raw[(m + 4L):min(n, m + 200L)]
    b <- as.integer(seg)
    pr <- (b >= 32L & b <= 126L) | (b >= 160L)     # latin-1 printable (incl. accents)
    r <- rle(pr); ends <- cumsum(r$lengths); starts <- ends - r$lengths + 1L
    for (k in which(r$values)) {
      if (r$lengths[k] < nchar(en_name) + 3L) next
      run <- sub("^[^[:alpha:]]*", "",             # drop a leading digit/separator
                 raw_to_latin1(seg[starts[k]:ends[k]]))
      if (startsWith(run, en_name)) {
        fr <- trimws(substr(run, nchar(en_name) + 1L, nchar(run)))
        if (nchar(fr) >= 3L && fr != en_name && grepl("^[[:alpha:]]", fr) &&
            !grepl("[0-9]", fr)) {
          ivt_fallback(sprintf(
            "French name of dimension \"%s\" read as text after its doubled-name marker.",
            gsub("([{}])", "\\1\\1", en_name)), "canivt_name_fr_text")
          return(fr)
        }
      }
    }
  }
  NA_character_
}

# Match a codebook marker name to one of `dims` (descriptor records). The marker
# and the descriptor draw the name from the same doubled-name field, but one may be
# truncated harder than the other, so match when the shorter is a prefix of the
# longer (>= 4 shared characters). Returns the matched descriptor dimension or NULL.
ivt_f2_match_dim <- function(name, dims) {
  for (d in dims) if (ivt_f2_name_match(d$name, name)) return(d)
  NULL
}

# Member labels per data dimension, located by the codebook doubled-name markers
# (`ivt_f2_codebook_dim_markers()`). For each marker matched to a data dimension we
# take that dimension's English block -- the Pascal member block ending immediately
# before the marker -- and keep its trailing `count` records (the block can carry a
# few leading framing bytes the Pascal scan misreads as records, e.g. 98-10-0077's
# Ages). This is robust where the old ordinal/adjacency heuristics broke: it labels
# the 18-member Ages dimension whose English block has 2 leading garbage records,
# the 2-member reference-period "Year" dimension that has no trailing ordinal block,
# and -- because it keys on NAME -- two distinct same-count dimensions (98-10-0662's
# "French used at work" and "English used at work", both 6 members). Returns a list
# of list(name, count, labels), one per matched dimension, in codebook order.
ivt_f2_marker_labels <- function(raw, tail_bytes = 600000L) {
  d <- ivt_f2_descriptor(raw)
  data_dims <- if (!is.null(d) && length(d$dims) > 1L) {
    gi <- ivt_f2_geo_dim_index(raw, d)
    if (gi >= 1L) d$dims[-gi] else d$dims        # gi == 0: no geography dimension
  } else list()
  if (!length(data_dims)) return(list())
  start <- max(0L, length(raw) - tail_bytes)
  markers <- ivt_f2_codebook_dim_markers(raw, start)
  if (!nrow(markers)) return(list())
  # min_records = 2 so a 2-member reference period (e.g. "Year": 2020 / 2015) is
  # captured; we only ever read the block immediately before a matched marker.
  blocks <- ivt_find_member_blocks(raw, start, min_records = 2L)
  if (!length(blocks)) return(list())
  blocks <- blocks[order(vapply(blocks, function(b) b$start, 1))]
  bstart <- vapply(blocks, function(b) b$start, 1)
  out <- list()
  for (mi in seq_len(nrow(markers))) {
    dd <- ivt_f2_match_dim(markers$name[mi], data_dims)
    if (is.null(dd)) next
    cnt <- as.integer(dd$count)
    bi <- which(bstart < markers$offset[mi])
    if (!length(bi)) next
    t <- blocks[[bi[length(bi)]]]$texts
    if (length(t) < cnt) next
    cand <- t[(length(t) - cnt + 1L):length(t)]
    if (identical(cand, as.character(seq_len(cnt)))) next   # an ordinal block
    if (ivt_f2_is_dguid_block(cand)) next                   # a DGUID block
    out[[length(out) + 1L]] <- list(name = dd$name, count = cnt, labels = cand)
  }
  out
}

# Member labels for the (non-geography) data dimensions, keyed by member count.
# The codebook lays down, per dimension, a French label block, its English twin, a
# doubled-name header marker, and the member "1..n" ordinal block (plus a
# "Code"/"English Desc" sub-header). We recover the ENGLISH label block three ways,
# in order of robustness:
#   - primary: the doubled-name header marker names its dimension, so the English
#     block is the one ending right before it (`ivt_f2_marker_labels()`). This is
#     name-anchored and count-exact, so it handles leading-garbage English blocks
#     and ordinal-less short dimensions the heuristics below miss.
#   - fallback 1: the block immediately preceding a "1..n" ordinal block of the same
#     length is that dimension's English member list.
#   - fallback 2: the LAST dimension is truncated at EOF and so has no trailing
#     ordinal block (e.g. 98-10-0241's Age); recover it as the English (second) half
#     of an adjacent same-length pair of clean, whitespace-bearing label blocks.
# We only look for the member counts the descriptor declares (`want`), so unrelated
# blocks of other lengths -- geography names/types, data-quality note text -- are
# never considered. (Counts can collide; the count-keyed result keeps the first
# match. `ivt_f2_dimensions()` resolves collisions per dimension by NAME via
# `ivt_f2_marker_labels()`.) Validated exact for Age/Gender (98-10-0023), Age/Sex
# (1991), the six 98-10-0241 data dimensions and all six 98-10-0077 dimensions
# (incl. the formerly-empty Ages-18 and Year-2).
ivt_f2_dim_member_labels <- function(raw, want = NULL, tail_bytes = 600000L) {
  if (is.null(want)) want <- ivt_f2_data_dims(raw)$counts
  want <- unique(as.integer(want[!is.na(want)]))
  if (!length(want)) return(list())
  out <- list()
  put <- function(L, t) {
    k <- as.character(L)
    if (L %in% want && is.null(out[[k]])) out[[k]] <<- t  # keep first (member order)
  }
  for (ml in ivt_f2_marker_labels(raw, tail_bytes)) put(ml$count, ml$labels)  # primary
  if (all(as.character(want) %in% names(out))) return(out)
  # heuristic fallbacks for any count the markers did not resolve (and for tables
  # without the doubled-name markers).
  start <- max(0L, length(raw) - tail_bytes)
  blocks <- ivt_find_member_blocks(raw, start, min_records = 3L)
  if (!length(blocks)) return(out)
  B <- blocks[order(vapply(blocks, function(b) b$start, 1))]
  texts <- lapply(B, `[[`, "texts")
  len <- lengths(texts)
  ords <- vapply(texts, function(t) identical(t, as.character(seq_len(length(t)))),
                 logical(1))
  # a "clean label" block: real member labels are indented single-line strings, so
  # they carry whitespace and never embed control characters or repeat a single byte
  # (the latter two are how value-page noise shows up in the Pascal block scan).
  spaced <- vapply(texts, function(t)
    !any(grepl("[\r\n\t]", t)) && !any(grepl("^(.)\\1*$", t)) &&
      mean(grepl("[[:space:]]", t)) > 0.5, logical(1))
  for (i in seq_along(B))                       # fallback 1: precedes its 1..n block
    if (i > 1L && ords[i] && len[i - 1L] == len[i]) put(len[i], texts[[i - 1L]])
  for (i in seq_along(B))                       # fallback 2: English half of a pair
    if (i > 1L && spaced[i] && spaced[i - 1L] && len[i] == len[i - 1L])
      put(len[i], texts[[i]])
  out
}

# Decode a metadata block directory that STARTS at absolute offset `ptr`: a run of
# 8-byte entries `[u32 off][u16 len][u16 len]` (null `(0,0)` slots tolerated). The
# second length is normally a copy of the first; the 1991 profile exports (98F0172X
# / 95F0170X) store the 4-byte-ALIGNED allocation there (205 -> 208). That
# `len2 == len || len2 == 4*ceiling(len/4)` rule is the default: it doubles as the
# end-of-table sentinel (random trailing bytes rarely satisfy it), so relaxing it
# globally over-reads garbage on some tables. `relaxed = TRUE` accepts any `len2 >=
# len` (the block's true ALLOCATED size, which the 2006 custom-order crosstabs
# cro0172986_ct.7/8 store larger than the content: 3024 -> 3078, 367 -> 903) --
# used only by `ivt_f2_dim_dir()` as a bounded fallback (capped to the slot's
# declared entry count) when the strict read comes up short. The content length is
# always the first field. Returns a two-column matrix (off, len), or NULL when
# `ptr` is not a well-formed table.
ivt_f2_read_dir_at <- function(raw, ptr, max_entries = 100000L, relaxed = FALSE) {
  n <- length(raw)
  if (is.na(ptr) || ptr < 1L || ptr + 8L > n) return(NULL)
  offs <- integer(0); lens <- integer(0)
  for (i in seq_len(max_entries)) {
    base <- as.integer(ptr) + (i - 1L) * 8L
    if (base + 8L > n) break
    off <- rd_u32(raw, base); a <- rd_u16(raw, base + 4L); b <- rd_u16(raw, base + 6L)
    if (is.na(off) || is.na(a) || is.na(b)) break
    if (off == 0 && a == 0) next                       # null slot
    len2_ok <- if (relaxed) b >= a
               else b == a || b == (a + 3L) %/% 4L * 4L
    if (!len2_ok || a <= 0L || off < 1 || off > n) break   # end of table
    offs <- c(offs, off); lens <- c(lens, a)
  }
  if (!length(offs)) return(NULL)
  cbind(off = offs, len = lens)
}

# Strict positional parse of one directory VALUE entry, driven by the entry's own
# block header (the two value-block framings, byte-exact):
#
#   [01 01][u16 payload_len][u16 n_slots] <records>   plain member array: exactly
#       `n_slots` records `[len][text][00]`, where an ABSENT member is stored as an
#       explicit EMPTY record `00 00` -- which the run-scanner above misreads as a
#       separator, splitting the array (98-10-0662 member 26, "Canada outside
#       Quebec and New Brunswick", carries no geography attributes) -- and long
#       records (e.g. the DQF_NOTE suppression texts) parse exactly where the
#       run-scanner fragments. Empties come back as NA so the member positions stay
#       aligned. `n_slots` is the chunk size padded to a power of two (91 members
#       -> 128 slots, trailing slots empty; the 256-member chunks of the big tables
#       carry n_slots = 256), so the caller trims the all-NA tail back to the
#       chunk size.
#   [81 01][u16 nbits][bitstream, u16-padded: 2*ceil(nbits/16) bytes][80|01|10|20]
#       <records>   bit-headed DENSE array: records are unterminated `[len][text]`
#       and absent members are skipped entirely, so the caller re-aligns the dense
#       values with the NA pattern of the entry's plain siblings. The bitstream is
#       NOT a per-member presence map (unlike the `[84 01]` footnote bitmap):
#       measured on 98-10-0662's dense arrays, `nbits` >> the member count and the
#       popcount == the records-region byte length + 1, i.e. it is a per-BYTE map
#       of the packed records region, not a per-member one -- so it cannot supply
#       member positions and the sibling NA pattern is the right alignment (see
#       refactor-plan.md section 6.1). The one-byte marker before the records is
#       0x80/0x01 (modern chunked tables), 0x10 (the `02 00 20 00` survey
#       generation) or 0x20 (the `04`-gen long-time-series survey lineage);
#       semantics unknown, all observed.
#
# Returns list(values, dense) -- `values` with NA holes for a plain array, the
# packed values for a dense one -- or NULL when the entry does not carry either
# framing or does not parse exactly to its declared payload end (the caller falls
# back to the run-scanner). Validated byte-identical to the run-scanner on every
# clean array (no empties) of the chunked reference tables.
ivt_f2_dir_entry_members <- function(raw, off, len) {
  n <- length(raw)
  if (len < 8L || off + len > n) return(NULL)
  b0 <- as.integer(raw[off + 1L]); b1 <- as.integer(raw[off + 2L])
  if (b1 != 0x01L || !(b0 %in% c(0x01L, 0x81L))) return(NULL)
  u16 <- rd_u16(raw, off + 2L)
  vals <- character(512L); k <- 0L
  add <- function(x) { if (k == length(vals)) length(vals) <<- 2L * k
                       k <<- k + 1L; vals[k] <<- x }
  if (b0 == 0x01L) {                                   # plain, NUL-terminated
    if (is.na(u16) || u16 != len - 4L) return(NULL)
    n_slots <- rd_u16(raw, off + 4L)
    if (is.na(n_slots) || n_slots < 1L) return(NULL)
    i <- off + 6L; end <- off + len                    # payload [i, end)
    while (i < end && k < n_slots) {
      L <- as.integer(raw[i + 1L])
      if (L == 0L) {                                   # empty record: 00 00
        if (i + 2L > end || as.integer(raw[i + 2L]) != 0x00L) return(NULL)
        add(NA_character_); i <- i + 2L
      } else {
        if (i + 1L + L + 1L > end || as.integer(raw[i + 1L + L + 1L]) != 0x00L)
          return(NULL)
        add(raw_to_latin1(raw[(i + 2L):(i + 1L + L)])); i <- i + 2L + L
      }
    }
    if (k != n_slots || i != end) return(NULL)         # must parse exactly n_slots
    return(list(values = vals[seq_len(k)], dense = FALSE))
  }
  # 0x81: bit-headed dense array
  if (is.na(u16) || u16 < 1L || u16 > 8L * len) return(NULL)
  i <- off + 4L + 2L * as.integer(ceiling(u16 / 16))   # skip the u16-padded bitstream
  # the one-byte marker before the records is always a SINGLE-BIT byte: 0x80 /
  # 0x01 on the modern chunked tables, 0x10 on the earlier `02 00 20 00` survey
  # generation (PRSIC1dec1999's "Employment size ranges"), 0x20 on the `04`-gen
  # long-time-series lineage (LFHR Table-023's "Hours worked"), 0x08 on the
  # criminal-court lineage (accs's 6-slot "Sex"), 0x04 on Table-023's "Sex"
  # ("Both sexes"/Males/Females). Each new lineage surfaced another power of
  # two, so the recognizer accepts the CLASS (exactly one bit set) rather than
  # the enumeration; the flag's semantics stay unknown and the records parse
  # self-validatingly regardless.
  mkb <- if (i + 1L <= off + len) as.integer(raw[i + 1L]) else 0L
  if (mkb == 0L || bitwAnd(mkb, mkb - 1L) != 0L) return(NULL)
  i <- i + 1L; end <- off + len
  while (i < end) {
    L <- as.integer(raw[i + 1L])
    if (L == 0L) break                                 # trailing padding
    if (i + 1L + L > end) break
    add(raw_to_latin1(raw[(i + 2L):(i + 1L + L)]))
    i <- i + 1L + L
  }
  if (k < 1L) return(NULL)
  list(values = vals[seq_len(k)], dense = TRUE)
}

ivt_f2_geo_read <- function(raw, full = FALSE) {
  n_geo <- ivt_f2_geo_count(raw)
  # 0. THE DECLARED READ: the geography dimension's field dictionary names every
  #    per-member column and the Code column declares the member slots
  #    (`ivt_f2_geo_dict()`, geography.R). One read for the light and the full
  #    path. Everything below is the loud fallback for a file whose dictionary
  #    does not parse.
  g <- ivt_f2_geo_dict(raw)
  if (!is.null(g) && (is.na(n_geo) || nrow(g) == n_geo)) return(g)
  # No geography dimension: nothing to read, and nothing to report.
  if (isTRUE(n_geo == 0L)) return(NULL)
  # A dictionary that does not parse leaves the members unlabelled, loudly. It
  # is never re-read by content: every geography in the corpus is served by the
  # declared read, and a guess here would be a hidden parsing path.
  ivt_fallback(paste(
    "The geography dimension's field dictionary could not be read; the",
    "geography members carry no labels or identifiers."),
    "canivt_geo_dict_declined")
  NULL
}


# Map a geography field-dictionary name to a canonical geography role. The file's OWN
# field name decides -- the same principle as the modern DGUID attribute schema
# (GEO_NAME/DGUID via `ivt_f2_stem_col()`), here for the `81 02` custom-export
# vocabulary ("English Desc", "Desc Francais", "Geo Code", "DQ", "Level/Niveau",
# "UID/IDU", "GNR (%)", "_Sort"). Returns a role string per field, or NA for an
# auxiliary field not surfaced (`_Sort`, the internal ordering key; `Unof.`, the
# unofficial-name flag). Test ORDER matters: "Geo Code" is caught before the
# DESC/NAME test so it maps to geo_code (not geo_name), and "Desc Francais" before
# the generic DESC test so it maps to geo_name_fr.
ivt_f2_geo_field_role <- function(field) {
  vapply(field, function(f) {
    u <- toupper(trimws(f))
    if (grepl("UID|IDU", u)) "geo_uid"
    else if (grepl("FRAN", u)) "geo_name_fr"           # "Desc Francais" / "Francais"
    else if (grepl("LEVEL|NIVEAU", u)) "geo_level"
    else if (grepl("ALT.?GEO|GEO[A-Z]*.?CODE", u)) "geo_code"   # "Geo Code" / "Geography code"
    else if (grepl("DESC|NAME|NOM", u)) "geo_name"
    else if (grepl("^DQ|DQF", u)) "dqf_code"
    else if (grepl("GNR|TGN|TNR", u)) "tnr_short_form"
    else NA_character_
  }, character(1), USE.NAMES = FALSE)
}

ivt_f2_geo_light <- function(raw, n_geo) {
  g <- ivt_f2_geo_read(raw, full = FALSE)
  # the metadata contract: a list of per-member columns (all-NA columns dropped
  # downstream when packed into metadata$geographies), without `member_id`.
  if (is.data.frame(g)) g <- as.list(g[setdiff(names(g), "member_id")])
  g
}

# Extract the contiguous run of `[len][ascii-digits]` Pascal records that a
# Business Patterns geography chunk stores in its tail (after a packed 22-bit
# attribute field). `len` in 5..11 covers the 8-digit DA GEOUIDs with headroom.
# Scans byte-by-byte through the binary prefix, then reads the code array until
# the first non-record byte. Returns the codes in storage order, or character(0).
ivt_f2_scan_digit_records <- function(raw, off, len) {
  end <- off + len; i <- off
  acc <- vector("list", 2048L); k <- 0L; run <- FALSE
  while (i + 1L < end) {
    L <- as.integer(raw[i + 1L])
    if (L >= 5L && L <= 11L && i + 1L + L <= end &&
        all(raw[(i + 2L):(i + 1L + L)] >= as.raw(0x30) &
            raw[(i + 2L):(i + 1L + L)] <= as.raw(0x39))) {
      k <- k + 1L; acc[[k]] <- rawToChar(raw[(i + 2L):(i + 1L + L)])
      i <- i + 1L + L; run <- TRUE
    } else {
      if (run) break                    # end of the tail code array
      i <- i + 1L
    }
  }
  if (k == 0L) character(0) else unlist(acc[seq_len(k)], use.names = FALSE)
}

# Backfill `geo_name` from the display `geo_label` for members that carry a label
# but no schema GEO_NAME. Synthetic AGGREGATE geographies -- 98-10-0662's member 26,
# "Canada outside Quebec and New Brunswick" -- are constructed at tabulation time and
# store only the human-readable display label; the schema attribute arrays (GEO_NAME,
# DGUID, level, type, ...) hold nothing for them, so those columns decode NA. The
# member has a real, meaningful name (the label), so we use it for `geo_name` rather
# than leave the row nameless downstream. This is metadata-driven -- the label is
# what the file stores for the member -- and applies to any table with such
# aggregates, not a hard-coded member. The uid / level / type genuinely have no value
# in the file and stay NA (an aggregate has no DGUID). Loud: the value is derived, not
# read from its own attribute slot. `g$geo_name_fr` is filled from `geo_label_fr` the
# same way when both are present.
ivt_f2_geo_fill_label <- function(g) {
  if (is.null(g$geo_name) || is.null(g$geo_label)) return(g)
  miss <- is.na(g$geo_name) & !is.na(g$geo_label)
  if (!any(miss)) return(g)
  g$geo_name[miss] <- g$geo_label[miss]
  if (!is.null(g$geo_name_fr) && !is.null(g$geo_label_fr)) {
    mf <- is.na(g$geo_name_fr) & !is.na(g$geo_label_fr)
    g$geo_name_fr[mf] <- g$geo_label_fr[mf]
  }
  ivt_fallback(paste(
    "{sum(miss)} geography member(s) carry a display label but no schema GEO_NAME",
    "(synthetic aggregate geographies); `geo_name` was derived from `geo_label`.",
    "Their `geo_uid`/`geo_level` remain NA -- an aggregate has none in the file."))
  g
}

# The DQF_NOTE suppression text is stored in a Pascal record whose length prefix
# is a SINGLE byte, so the container cannot hold a note longer than 252 chars
# (0xFC -- the maximum record length observed across the corpus). StatCan's own
# writer stores longer notes truncated at that ceiling (2,448 members on 98-10-0129,
# 90 on 98-10-0478). Confirmed at the byte level: a truncated record is
# `[FC][252 text bytes][00]`, the text cut mid-word, and the byte immediately after
# the 0x00 terminator opens the NEXT member's record (a fresh `[len][text]`) -- there
# is NO continuation record, so the tail is genuinely absent from the file, not
# something we fail to read. Our read is therefore byte-exact: this is a container
# limitation, not a decode gap -- but it IS silent data loss, so we mark which
# members carry a note sitting at the ceiling (presumed truncated -- the ceiling is
# the only signal the format offers; a complete note that happens to be exactly 252
# chars is an unavoidable false positive) and warn loudly
# (`ivt_f2_flag_dqf_note_truncation()`). The UNtruncated text is not in the .ivt but
# IS in StatCan's authoritative metadata (WDS `getCubeMetadata` `geoAttribute.valueEn`,
# or the table's CSV-download metadata) -- confirmed: 98-10-0478 CT 0010.00 is 252
# chars here vs the WDS's full 375. We do not fetch it (per the metadata-driven,
# no-external-ground-truth rule); the flag tells a consumer where to look if needed.
IVT_DQF_NOTE_CAP <- 252L

ivt_f2_dqf_note_truncated <- function(note) {
  if (is.null(note)) return(NULL)
  out <- nchar(note) >= IVT_DQF_NOTE_CAP
  out[is.na(note)] <- NA
  out
}

# Attach a `dqf_note_truncated` companion flag beside `dqf_note` (works on the
# geography list of the default path and the attribute tibble of
# `ivt_f2_geographies()`) and, when any note is truncated at the container ceiling,
# raise a loud classed notice. A no-op when the object carries no `dqf_note`
# (most tables: only the modern attribute schema declares the column).
ivt_f2_flag_dqf_note_truncation <- function(g) {
  note <- g[["dqf_note"]]
  if (is.null(note)) return(g)
  trunc <- ivt_f2_dqf_note_truncated(note)
  g[["dqf_note_truncated"]] <- trunc
  n <- sum(trunc, na.rm = TRUE)
  n_notes <- sum(!is.na(note)); cap <- IVT_DQF_NOTE_CAP
  if (n > 0L)
    ivt_source_truncation(c(
      paste("{n} of {n_notes} DQF_NOTE value(s) are stored TRUNCATED in the file at",
            "the container's {cap}-character single-byte record ceiling."),
      i = paste("The read is byte-exact -- this is a container limit, not a decode",
                "gap; `dqf_note_truncated` marks the affected geography members.")),
      class = "canivt_dqf_note_truncated")
  g
}

# The modern attribute schema's field stems and the output column each feeds.
# Field names may be stored truncated (`GEO_LEVEL_DES`, `TNR_SHORT_FOR`), so
# they are matched by prefix in either direction (`ivt_f2_stem_col()`).
IVT_F2_ATTR_FIELD <- c(
  geo_name = "GEO_NAME", geo_type = "GEO_TYPE_DESC", geo_type_abbr = "GEO_TYPE_ABBR",
  geo_level = "GEO_LEVEL", prov_abbr = "PROV_ABBR", dguid = "DGUID",
  alt_geo_code = "ALT_GEO_CODE", pr_code = "PR_CODE", dqf_code = "DQF_CODE",
  dqf_note = "DQF_NOTE", tnr_short_form = "TNR_SHORT")

# Output column for one schema field stem, by prefix match in either direction
# (stems may be stored truncated: GEO_LEVEL_DES vs GEO_LEVEL, TNR_SHORT_FOR).
# NA for a field outside the attribute set (e.g. TNR_LONG_FORM).
ivt_f2_stem_col <- function(stem) {
  hit <- which(startsWith(stem, IVT_F2_ATTR_FIELD) | startsWith(IVT_F2_ATTR_FIELD, stem))
  if (length(hit)) names(IVT_F2_ATTR_FIELD)[hit[1L]] else NA_character_
}

# --- Language scoring (fallback label reads) -----------------------------------
#
# The field dictionary tags a column's language; these score it by content for
# the positional label fallback, where no tag is available.
IVT_F2_FR_TOK <- paste0("(^|[ '-])(et|de|des|du|de-la|la|le|les|aux?|sur|sous|",
                        "ouest|est|nord|sud|sainte?|nouveau|nouvelle|colombie|",
                        "\u00eele|rivi\u00e8re|lac|baie)([ '-]|$)")
IVT_F2_EN_TOK <- paste0("(^|[ '-])(and|of|new|west|east|north|south|saint|island|",
                        "river|lake|bay)([ '-]|$)")
IVT_F2_ACCENT <- "[^\u00e0\u00e2\u00e4\u00e7\u00e9\u00e8\u00ea\u00eb\u00ee\u00ef\u00f4\u00f6\u00f9\u00fb\u00fc\u00c0\u00c2\u00c4\u00c7\u00c9\u00c8\u00ca\u00cb\u00ce\u00cf\u00d4\u00d6\u00d9\u00db\u00dc\u0153]"

# A French-ness score over the members where two candidate name blocks differ:
# accented-character count + French-connective tokens - English tokens. Used per
# group to pick the English of the two language runs (the physical language order
# is EN-first in most groups but FR-first in the root group, so this is decided
# per group, not once per file). Ties mean the two runs are identical (code-only
# geographies), so either is correct.
ivt_f2_frscore <- function(v) {
  v <- v[!is.na(v)]
  if (!length(v)) return(0)
  sum(nchar(gsub(IVT_F2_ACCENT, "", v))) +
    sum(grepl(IVT_F2_FR_TOK, v, ignore.case = TRUE)) -
    sum(grepl(IVT_F2_EN_TOK, v, ignore.case = TRUE))
}

# Assign languages to a pair of parallel member-value runs (the EN and FR
# copies of one attribute / label block): English is the run with the lower
# French-ness score over the members where the two DIFFER -- identical members
# carry no signal, and a tie means the runs are identical (code-only
# geographies), so either assignment is correct (English first). This is the
# one shared implementation of the idiom formerly inlined at every
# language-pair site. Returns list(en, fr, en_first).
#
# LOUDNESS PHILOSOPHY (refactor-plan.md section 5.3). Content scoring is the PRIMARY,
# correct language decider for the geography per-group paths (`geo_attrs_dir`,
# `geo_names`, `geo_root_dir`, `dqf_legend`) and is SILENT there by design: the
# physical block language order is not fixed per file -- most groups are EN-first
# but the geography root group is FR-first -- so there is no schema-declared order
# to prefer and nothing to warn about; frscore is the read, not a fallback from
# one. That is the opposite of `ivt_f2_dim_dir_label1()`, whose dictionary schema
# block (`English Desc` before `Desc Fran...`) DOES fix the order: there frscore
# is a genuine fallback for when the schema block is absent, so it warns
# (`ivt_f2_label_lang_fallback()`). Same function, different status by context.
ivt_f2_pick_en <- function(a, b) {
  d <- which(!is.na(a) & !is.na(b) & a != b)
  en_first <- ivt_f2_frscore(a[d]) <= ivt_f2_frscore(b[d])
  if (en_first) list(en = a, fr = b, en_first = TRUE)
  else list(en = b, fr = a, en_first = FALSE)
}

# Do two stored name copies refer to the same dimension? The descriptor and
# the codebook markers draw the name from the same doubled-name field, but
# either copy may be truncated (the first descriptor copy caps at ~14 chars),
# so match when the shorter is a prefix of the longer, sharing at least
# `min_chars` characters. NA/empty never matches.
ivt_f2_name_match <- function(a, b, min_chars = 4L) {
  if (is.null(a) || is.null(b) || is.na(a) || is.na(b) ||
      !nzchar(a) || !nzchar(b)) return(FALSE)
  k <- min(nchar(a), nchar(b))
  k >= min_chars && substr(a, 1L, k) == substr(b, 1L, k)
}

# --- Chunk geometry of the positional label fallback ---------------------------

# Chunk-count sequence of the geography attribute groups, derived from the member
# count: two singleton chunk-groups then powers of two (1,1,2,4,8,...), the last
# group trimmed to the remaining chunks (e.g. 63,404 members -> 1,1,2,4,8,16,32,64,120; 6,297 -> 1,1,2,4,8,9).
ivt_f2_geo_group_sizes <- function(n_geo, chunk = 256L) {
  total <- as.integer(ceiling(n_geo / chunk))
  if (total <= 1L) return(total)
  sizes <- c(1L, 1L)
  while (sum(sizes) < total) {
    nxt <- sizes[length(sizes)] * 2L
    if (sum(sizes) + nxt >= total) { sizes <- c(sizes, total - sum(sizes)); break }
    sizes <- c(sizes, nxt)
  }
  sizes
}

# Chunk-group geometry of the positional chunk walker
# (`ivt_f2_dim_dir_label_chunks()`, the fallback under the field dictionary's
# chunk index). The chunked codebook stores a dimension's members in GROUPS of
# `G` 256-member chunks (`G` follows `ivt_f2_geo_group_sizes()`), and every
# attribute / language run within a group is `G` blocks. Returns per group:
#   G      chunk count;
#   start  1-based member id of the group's first member;
#   size   members in the group (<= G*256);
#   chunk  integer[G], members in each chunk (256 except a trailing partial).
# The member index of chunk `c` (1-based within the group) is
# `start + 256*(c-1) + (0 .. chunk[c]-1)`. Also carries `$sizes` (the group-size
# vector) and `$n_chunks` (= `sum(sizes)`).
ivt_f2_chunk_layout <- function(n, chunk = 256L) {
  sizes <- ivt_f2_geo_group_sizes(n, chunk)
  starts <- cumsum(c(1L, utils::head(sizes, -1L) * chunk))
  groups <- lapply(seq_along(sizes), function(gi) {
    G <- sizes[gi]; s <- starts[gi]
    M <- min(G * chunk, n - s + 1L)
    list(G = G, start = s, size = M,
         chunk = pmin(chunk, M - chunk * (seq_len(G) - 1L)))
  })
  list(sizes = sizes, n_chunks = sum(sizes), groups = groups)
}

# Is a member-array block a consecutive-integer ordinal delimiter (1,2,3,... or
# 2049,2050,...)?  These sit between groups and must be skipped so they don't shift
# positional block indexing.
#
# `n` bounds it by what an ordinal MEANS: a position in the member list, so it
# cannot exceed the member count. Without that bound a chunk of consecutive
# numeric CODES reads as an ordinal delimiter and is dropped from the positional
# walk -- the 2001 census DA codebook (95f0437xcb01001) stores runs of
# geographically consecutive dissemination areas, and two of its 256-member code
# chunks are perfectly consecutive (`35210433, 35210434, ...`). Dropping them
# left the chunk walk two blocks short of the group geometry, so the whole
# geography fell to the dedup/regex scan and came back misordered. Pass it
# wherever the member count is known; unbounded callers keep the old behaviour.
ivt_f2_is_ordinal <- function(t, n = NULL) {
  iv <- suppressWarnings(as.integer(t))
  if (anyNA(iv) || length(iv) < 3L || !all(diff(iv) == 1L)) return(FALSE)
  is.null(n) || is.na(n) || max(iv) <= n
}

# Is a directory entry a single free-text blob (a footnote/note record) rather than
# a member value array?  A footnote stored in a block directory reuses the plain-
# array header `[01 01][u16 len-4]` but its payload is a lone un-terminated latin1
# text `[01]<text>` (e.g. "Renvoi 1 / Ne comprend pas les donn\u00e9es du recensement
# pour ...") -- no per-member records, no NUL terminators. These sit in the
# geography directory's TAIL, one per member that cites a note (98-10-0010 carries
# 37, 98-10-0019 one), and the run-scanner fragments each into a few text pieces
# that otherwise inflate the value-block count and defeat the regular-layout gate.
# Distinguished structurally from a member array by the two things that framing
# guarantees.  A member array opens its payload with a u16 RECORD COUNT and then
# tiles the payload with `[u8 len]<text> 00` records, so the count must fit
# (>= 2 bytes each) and every record but the last leaves an INTERIOR NUL.  A text
# blob opens with the text itself: its first two bytes read as a u16 of at least
# 0x2000 (latin1 text is >= 0x20), impossibly large for the payload, and it holds
# no NUL before its own terminator.  The leading `[01]` single-record byte is
# OPTIONAL -- the survey lineage stores a per-DIMENSION documentation blob
# (`Table_6_c-2009`: the UCR "Mandatory reading" HTML, repeated in EVERY
# dimension's directory) whose text starts immediately after the length, and
# which is NUL-terminated, so neither that byte nor a blanket no-NUL scan can
# decide.  Returns FALSE for anything that is not this framing.
ivt_f2_dir_is_text_block <- function(raw, off, len) {
  if (len < 6L || off + len > length(raw)) return(FALSE)
  if (raw[off + 1L] != as.raw(0x01L) || raw[off + 2L] != as.raw(0x01L)) return(FALSE)
  if (isTRUE(rd_u16(raw, off + 2L) != len - 4L)) return(FALSE)   # plain-array payload len
  if (2L * rd_u16(raw, off + 4L) + 2L <= len - 4L) return(FALSE) # a record count that fits
  !any(raw[(off + 5L):(off + len - 1L)] == as.raw(0x00L))        # no INTERIOR NUL
}

# --- Combined geography display labels (pre-DGUID vintages) --------------------
#
# Tables older than the 2016 DGUID schema declare one display-label column per
# language whose text combines several attributes:
#     "<name> (<GEOUID>) [<type_abbr>] <dqf_code> [(<pct>%)]"
# <GEOUID> is the bare geographic code (it may be dotted, e.g. a census-tract
# code "0010001.00", or carry letters, so it is character), <type_abbr> a short
# geography-type abbreviation and <dqf_code> the data-quality flag. The column
# is located by the dictionary (`geography.R`); the patterns below only split
# its text.

# Fixed-header field offsets (0-based). The header carries a dimension descriptor
# pointer and, in the legacy export format, out-of-line title-string pointers.
IVT_HDR_DESCRIPTOR_PTR <- 32L   # u32 -> dimension descriptor block
IVT_HDR_TITLE_FR_PTR   <- 40L   # u32 -> French title (0 in the modern inline format)
IVT_HDR_TITLE_EN_PTR   <- 48L   # u32 -> English title (0 in the modern inline format)
IVT_DESC_GEO_COUNT     <- 52L   # u16 within the descriptor: geography member count

# Geography member count, read straight from the header dimension descriptor
# (no need to count by parsing the codebook). Validated: 63,404 (98-10-0023),
# 41,859 (1003011).
ivt_f2_header_geo_count <- function(raw) {
  desc <- rd_u32(raw, IVT_HDR_DESCRIPTOR_PTR)
  if (is.na(desc) || desc < 1 || desc + IVT_DESC_GEO_COUNT + 2 > length(raw)) return(NA_integer_)
  rd_u16(raw, as.integer(desc) + IVT_DESC_GEO_COUNT)
}

# Does this file use the inline (pre-DGUID) geography codebook? This is read from
# the file header, not inferred from the codebook: the modern DGUID-era export
# inlines its identity text ("Product ID:", "Reference Period:") in the header and
# leaves the out-of-line title-string pointers (header u32 @40/@48) zero, whereas
# the legacy export stores titles out-of-line (those pointers are non-zero) and
# uses the inline "name (GEOUID) flag" geography codebook. Confirmed on both
# reference tables (98-10-0023 modern; 1003011 legacy).
ivt_f2_geo_is_inline <- function(raw) {
  if (length(raw) < IVT_HDR_TITLE_EN_PTR + 4L) return(FALSE)
  rd_u32(raw, IVT_HDR_TITLE_EN_PTR) != 0 || rd_u32(raw, IVT_HDR_TITLE_FR_PTR) != 0
}

# The inline geography entry: "<name> (<code>) [<type_abbr>] <dqf_code> [(<pct>%)]".
# The code group allows dots and letters (census-tract codes are dotted, e.g.
# "0010001.00") so GEOUIDs are read as character; the optional type-abbreviation
# token is any space-delimited run that does NOT start with a digit (so it is the
# abbreviation, not the numeric flag) -- this admits "T" and the accented Quebec
# "ME"; and an optional trailing parenthesised group carries the non-response rate
# that the 2016 single-census-year tables append (e.g. "Canada (01) 20000 ( 4.0%)").
# A comma may follow the code group: a few unorganised CSDs in the ord custom
# export invert the order to "<name> (<code>), <type_abbr> <flag>" (e.g. "Central
# Kootenay D (5903039), CSD 01010 ( 14.4%)"), so the code/name still resolve.
# The type-abbreviation token and the trailing group are CAPTURED (groups 3 and
# 5): the type is the geography's municipal / census-subdivision status and the
# trailing group, when it is a percentage, the total non-response rate -- both
# structural token positions of the combined record, exposed as geo_type_abbr /
# tnr_short_form.
IVT_F2_INLINE_PAT <- paste0(
  "^(.*) \\(([0-9A-Za-z.]+)\\)(?:,\\s*|\\s+)(?:([^0-9\\s]\\S*)\\s+)?([0-9]+)",
  "(?:\\s*\\(([^)]*)\\))?\\s*$")

# A second inline layout stores the code LAST, inside the trailing parentheses, with
# NO data-quality flag: "<name>[, <type_abbr>] (<code>)" -- the 2006 custom-order
# crosstabs (cro0172986_ct.7/8) use it (e.g. "East Kootenay, RD (5901)", "Elkford,
# DM (5901003)"). The name (which keeps its ", <type>" suffix as StatCan displays it)
# is everything before the final "(code)"; there is no flag. Tried only AFTER
# `IVT_F2_INLINE_PAT` (which the 1991/2006/2011 "<name> (<code>) <flag>" blocks match),
# so those vintages are unaffected.
IVT_F2_INLINE_PAT2 <- "^(.*?)\\s*\\(([0-9A-Za-z.]+)\\)\\s*$"

# A third inline layout stores the code LAST in SQUARE brackets, with no flag --
# "<name> [<code>]" -- the Census of Agriculture 2016 crosstabs (00040200/00040207)
# use it (e.g. "Canada [000000000]", "Census Agricultural Region 1, Newfoundland
# and Labrador [CAR100100000]"). Same shape as `IVT_F2_INLINE_PAT2` but with
# brackets; tried after both paren forms, so no paren-coded vintage is affected
# (none stores its code in brackets).
IVT_F2_INLINE_PAT3 <- "^(.*?)\\s*\\[([0-9A-Za-z.]+)\\]\\s*$"

# A fourth layout puts the code FIRST, separated by a dash -- "<code> - <name>"
# ("1001101 - Division No.  1, Subd. V", "3520 - Toronto Division"): the
# Business-Register CD/CSD lineage (`CDCSDNAIC3dec2006`) stores its geography
# that way. The code must be at least three digits, so an ordinary name that
# happens to carry a dash ("Region 1 - North") cannot be mistaken for one; tried
# last, after all three code-trailing forms, so no vintage that stores its code at
# the end is affected.
IVT_F2_INLINE_PAT4 <- "^\\s*([0-9]{3,12})\\s+-\\s+(.*?)\\s*$"

# A geography-type abbreviation stored as a NAME SUFFIX: the custom-order
# exports (cro/ord) append it to the display name as ", <ABBR>" ("East Kootenay,
# RD", "Elkford, DM", "British Columbia, PR") instead of the token position the
# census tables use. The abbreviation is a short upper-case token (accented
# caps admitted for the Quebec types, hyphen for "S-E"-style forms); the suffix is only
# READ, never stripped -- the stored display name (which StatCan shows with the
# suffix) stays the join key.
IVT_F2_TYPE_SUFFIX_PAT <- ",\\s*([A-Z\u00c0-\u00dc][A-Z\u00c0-\u00dc-]{0,3})$"

# The trailing parenthesised group as a total non-response rate: "  4.0%" /
# "  4,0 %" (the French copies use a comma decimal) -> "4.0" (the decimal-point
# form the modern schema'd tables store in TNR_SHORT_FORM). NA when the group is
# not a percentage.
ivt_f2_parse_tnr <- function(g) {
  m <- regmatches(g, regexec("^\\s*([0-9]+(?:[.,][0-9]+)?)\\s*%\\s*$", g,
                             perl = TRUE))
  vapply(m, function(x)
    if (length(x) >= 2L) gsub(",", ".", x[2], fixed = TRUE) else NA_character_, "")
}

# Parse a vector of inline geography member strings into name / code / flag /
# type / tnr columns, trying the flag-trailing form (`IVT_F2_INLINE_PAT`) first
# and the code-trailing form (`IVT_F2_INLINE_PAT2`) for whatever it misses.
# `type` is the geography-type abbreviation (municipal / CSD status), from the
# token position when present, else the ", <ABBR>" name suffix of the custom
# exports; `tnr` the trailing percentage (total non-response rate, 2016+).
# Returns a list of five character vectors (NA where a pattern / field is
# absent; `flag` and `tnr` are always NA for the second form).
ivt_f2_parse_inline <- function(v) {
  nm <- code <- fl <- ty <- tnr <- rep(NA_character_, length(v))
  # perl = TRUE: under the default TRE engine `\s` inside a bracket class is not
  # a whitespace escape ("[^0-9\\s]" reads as not-digit/backslash/'s'), which let
  # a leading space into the captured type token.
  m1 <- regmatches(v, regexec(IVT_F2_INLINE_PAT, v, perl = TRUE))
  ok1 <- vapply(m1, function(g) length(g) >= 6L, logical(1))
  if (any(ok1)) {
    nm[ok1]   <- vapply(m1[ok1], `[`, "", 2L)
    code[ok1] <- vapply(m1[ok1], `[`, "", 3L)
    ty[ok1]   <- trimws(vapply(m1[ok1], `[`, "", 4L))
    fl[ok1]   <- vapply(m1[ok1], `[`, "", 5L)
    tnr[ok1]  <- ivt_f2_parse_tnr(vapply(m1[ok1], `[`, "", 6L))
  }
  miss <- !ok1 & !is.na(v)
  if (any(miss)) {
    m2 <- regmatches(v[miss], regexec(IVT_F2_INLINE_PAT2, v[miss], perl = TRUE))
    ok2 <- vapply(m2, function(g) length(g) >= 3L, logical(1))
    idx <- which(miss)[ok2]
    nm[idx]   <- vapply(m2[ok2], `[`, "", 2L)
    code[idx] <- vapply(m2[ok2], `[`, "", 3L)
  }
  miss <- is.na(code) & !is.na(v)                      # square-bracket "<name> [<code>]"
  if (any(miss)) {
    m3 <- regmatches(v[miss], regexec(IVT_F2_INLINE_PAT3, v[miss], perl = TRUE))
    ok3 <- vapply(m3, function(g) length(g) >= 3L, logical(1))
    idx <- which(miss)[ok3]
    nm[idx]   <- vapply(m3[ok3], `[`, "", 2L)
    code[idx] <- vapply(m3[ok3], `[`, "", 3L)
  }
  miss <- is.na(code) & !is.na(v)                      # code-first "<code> - <name>"
  if (any(miss)) {
    m4 <- regmatches(v[miss], regexec(IVT_F2_INLINE_PAT4, v[miss], perl = TRUE))
    ok4 <- vapply(m4, function(g) length(g) >= 3L, logical(1))
    idx <- which(miss)[ok4]
    code[idx] <- vapply(m4[ok4], `[`, "", 2L)
    nm[idx]   <- vapply(m4[ok4], `[`, "", 3L)
  }
  ty[!is.na(ty) & ty == ""] <- NA_character_
  # suffix-stored type (cro/ord): fill only where the token position carried none
  sfx <- is.na(ty) & !is.na(nm) & grepl(IVT_F2_TYPE_SUFFIX_PAT, nm, perl = TRUE)
  if (any(sfx))
    ty[sfx] <- sub(paste0("^.*", IVT_F2_TYPE_SUFFIX_PAT), "\\1", nm[sfx],
                   perl = TRUE)
  list(name = nm, code = code, flag = fl, type = ty, tnr = tnr)
}

# Recover a geography display name from its combined inline string by SUBTRACTING
# the structural tokens we already hold from the file's own dedicated arrays -- the
# geographic code (parenthesised) and the trailing data-quality flag / non-response
# rate. The positional regexes (`ivt_f2_parse_inline`) key on the code sitting at a
# FIXED position (just before the flag); this helper does not, so it recovers the
# two shapes those regexes miss:
#   * the code embedded MID-name on some dual-official-name CSDs
#     ("Kootenay Boundary D (5905052) / Rural Grand Forks, CSD 00000 (5.9%)");
#   * a code-only geography whose whole string is the bare code (1996 enumeration
#     areas: the display name IS the code, exactly as the named members already read).
# `code` is the member's uid (from the dedicated code array), so the subtraction is
# metadata-driven, not a content guess. Returns the remaining display text, or the
# code itself when nothing but the code (and the stripped tokens) remained. Used
# ONLY to fill members the positional parse left NA, so validated output is
# unchanged. Vectorised over `s` / `code`.
ivt_f2_inline_name_subtract <- function(s, code) {
  out <- s
  has <- !is.na(out) & !is.na(code) & nzchar(code)
  # drop the parenthesised code wherever it sits (code is digits/letters -> a
  # literal, so escape any regex metacharacters defensively before substituting)
  out[has] <- mapply(function(x, c)
    gsub(paste0("\\s*\\(\\Q", c, "\\E\\)\\s*"), " ", x, perl = TRUE),
    out[has], code[has], USE.NAMES = FALSE)
  # drop a trailing "(pct%)" then a trailing data-quality flag (a run of digits)
  out <- sub("\\s*\\([^)]*%\\)\\s*$", "", out, perl = TRUE)
  out <- sub("\\s+[0-9]+\\s*$", "", out, perl = TRUE)
  out <- trimws(gsub("\\s+", " ", out))
  # code-only geography: the whole string collapsed to nothing (or to the bare
  # code). Guard `out == code` against NA codes -- a member without a uid can't be
  # a code-only geography, and an NA in the logical index throws on assignment.
  empty <- !is.na(out) & !is.na(code) & (!nzchar(out) | out == code)
  out[empty] <- code[empty]
  out
}

# Split the inline vintages' bilingual display names into their English and
# French halves. The combined block stores ONE display string per member, and
# geographies whose two official names differ carry both, joined by the
# vintage's separator -- " | " on the 1991 exports, " / " on the 1996-2016 ones
# ("Newfoundland | Terre-Neuve", "Prince Edward Island / Ile-du-Prince-Edouard").
# A name is a split candidate only when it carries exactly ONE separator outside
# parentheses (parenthesised qualifiers embed slashes: "(Ontario part / partie
# de l'Ontario)"). The two separators differ in how much they prove:
#   " | " is the 1991 exports' dedicated language separator -- a candidate
#         always splits;
#   " / " also joins DUAL English place names ("Kootenay Boundary B / Lower
#         Columbia-Old-Glory" is one official CSD name, not a language pair), so
#         a candidate splits only when its French half actually reads French --
#         `ivt_f2_frscore(fr) > frscore(en)` per member. Language-neutral pairs
#         ("Greater Sudbury / Grand Sudbury") stay combined, which matches how
#         a dual official name should be treated when the file gives no
#         language signal.
# Which half is English is decided ONCE PER RUN by `ivt_f2_frscore()` over all
# candidates (the halves' order is a property of the export, not of a member),
# so a single short name cannot flip languages. Returns list(en, fr); members
# that do not split return the whole string for both languages.
ivt_f2_split_bilingual <- function(nm) {
  en <- fr <- nm
  # positions of " | " / " / " at parenthesis depth 0, per name
  halves <- lapply(nm, function(s) {
    if (is.na(s) || !grepl(" [|/] ", s)) return(NULL)
    cs <- strsplit(s, "", fixed = TRUE)[[1]]
    depth <- cumsum((cs == "(") - (cs == ")"))
    sep <- which(cs %in% c("|", "/"))
    sep <- sep[sep > 1L & sep < length(cs) & cs[sep - 1L] == " " &
               cs[sep + 1L] == " " & depth[sep] == 0L]
    if (length(sep) != 1L) return(NULL)
    a <- trimws(substr(s, 1L, sep - 1L)); b <- trimws(substr(s, sep + 1L, nchar(s)))
    if (!nzchar(a) || !nzchar(b)) return(NULL)
    c(a, b, cs[sep])
  })
  hit <- which(!vapply(halves, is.null, logical(1)))
  if (!length(hit)) return(list(en = en, fr = fr))
  a <- vapply(halves[hit], `[`, "", 1L)
  b <- vapply(halves[hit], `[`, "", 2L)
  bar <- vapply(halves[hit], `[`, "", 3L) == "|"
  first_en <- ivt_f2_frscore(a) <= ivt_f2_frscore(b)   # per run, not per member
  ea <- if (first_en) a else b
  fb <- if (first_en) b else a
  # per-member acceptance: "|" always; "/" needs POSITIVE French evidence in
  # the FR half (accents / French tokens), not merely a less-English EN half --
  # "Kootenay Boundary E / West Boundary" must not split just because "West"
  # reads English. Language-neutral dual names stay combined (conservative:
  # e.g. "British Columbia / Colombie-Britannique" carries no scoring signal).
  keep <- bar | vapply(seq_along(ea), function(i) {
    s <- ivt_f2_frscore(fb[i])
    s > 0 && s > ivt_f2_frscore(ea[i])
  }, logical(1))
  en[hit[keep]] <- ea[keep]
  fr[hit[keep]] <- fb[keep]
  list(en = en, fr = fr)
}

# Split a flow's combined display string into its two side names: place of
# residence (the origin, before " / ") and place of work (the destination).
# Splitting on " / " can over-split a side whose own name carries a slash, so
# sides are re-merged greedily to one parenthesised code each; each side's name is
# the text before its "(code)".
ivt_f2_flow_sides <- function(label) {
  res <- rep(NA_character_, length(label)); work <- res
  for (i in seq_along(label)) {
    s <- label[i]; if (is.na(s)) next
    parts <- strsplit(s, " / ", fixed = TRUE)[[1]]
    sides <- character(0); cur <- ""
    for (p in parts) {
      cur <- if (nzchar(cur)) paste(cur, p, sep = " / ") else p
      if (grepl("\\([0-9]{3,9}\\)", cur)) { sides <- c(sides, cur); cur <- "" }
    }
    if (length(cur) && nzchar(cur)) sides <- c(sides, cur)
    nmn <- trimws(sub("\\s*\\([0-9]{3,9}\\).*$", "", sides))
    if (length(nmn) >= 1L) res[i]  <- nmn[1L]
    if (length(nmn) >= 2L) work[i] <- nmn[2L]
  }
  list(res = res, work = work)
}

# Assemble the inline geography tibble from the parsed combined-record fields:
#   geo_label      the stored combined display string, verbatim apart from
#                  whitespace trim (what the B2020 viewer shows -- the
#                  member-order join key for viewer validation);
#   geo_name(_fr)  its English / French halves (`ivt_f2_split_bilingual()`; the
#                  same string in both when the member has one name). When a
#                  DISTINCT French combined run exists AND its differing names
#                  actually read French, its split French half wins for
#                  geo_name_fr -- the aggregate-frscore gate keeps the custom
#                  exports' second run (an alternate ENGLISH display copy, e.g.
#                  cro's type-suffix-less duplicate) out of the French column;
#   geouid / dqf_code / geo_type_abbr / tnr_short_form  as parsed (the last two
#                  all-NA on vintages that store neither).
ivt_f2_inline_table <- function(nm, nm_fr, codes, fl, ty, tnr) {
  label <- trimws(nm)
  sp <- ivt_f2_split_bilingual(label)
  name_fr <- sp$fr
  lab_fr <- trimws(nm_fr)
  d <- which(!is.na(lab_fr) & !is.na(label) & lab_fr != label)
  if (length(d) && ivt_f2_frscore(lab_fr[d]) > ivt_f2_frscore(label[d]))
    name_fr[d] <- ivt_f2_split_bilingual(lab_fr[d])$fr
  tibble::tibble(member_id = seq_along(label), geo_label = label,
                 geo_name = sp$en, geo_name_fr = name_fr, geouid = codes,
                 geo_type_abbr = ty, dqf_code = fl, tnr_short_form = tnr)
}

# Validate a decoded geography count against the header's declared count. The
# header dimension descriptor states the geography member count explicitly
# (`ivt_f2_header_geo_count()`), so we never have to trust the parser's own tally:
# a mismatch means the codebook stitch dropped or duplicated a chunk. Raised
# through `ivt_fallback()` (subclass `canivt_geo_count`) so a short/duplicated
# read is an ERROR under `options(canivt.strict = TRUE)` -- 98-10-0013's scan
# path delivered 5,191 of 5,447 members with only a plain warning before this
# was classed.
ivt_f2_check_geo_count <- function(raw, got) {
  want <- ivt_f2_geo_count(raw)
  if (!is.na(want) && !is.na(got) && got != want) {
    ivt_fallback(c(
      "Decoded {got} geographies but the header declares {want}.",
      i = "The geography codebook stitch may have dropped or duplicated a chunk."
    ), class = "canivt_geo_count")
  }
  invisible(want)
}

# SAFETY NET against silent parser truncation: after every geography name-fill, no
# member should be nameless. A residual NA `geo_name` means a codebook block was
# mis-parsed and a member dropped or truncated -- surface it LOUDLY (`canivt_fallback`,
# a strict-mode ERROR) rather than emit a nameless geography, the failure mode the
# loud-fallback design exists to prevent. Every table in the corpus decodes a complete
# `geo_name`, so this never fires on a clean read; it is a tripwire for regressions and
# new vintages. `nvals` counts real members even when the count matches by coincidence.
ivt_f2_check_geo_names <- function(geo_name) {
  if (is.null(geo_name)) return(invisible(0L))
  nmiss <- sum(is.na(geo_name)); nvals <- length(geo_name)
  if (nmiss > 0L)
    ivt_fallback(c(
      paste("{nmiss} of {nvals} geographies decoded with no name -- a codebook",
            "block may have been mis-parsed and members dropped."),
      i = "The affected members carry NA geo_name; inspect the geography codebook."),
      class = "canivt_geo_name_gap")
  invisible(nmiss)
}

#' Decode the geography table, driven by the header metadata.
#'
#' Single metadata-driven entry point that consolidates the two codebook layouts:
#' it prefers the marker-anchored inline parser (`ivt_f2_geo_inline()`, the pre-DGUID
#' "name (code) flag" codebook found in 1991/2006/2011) and otherwise falls to the
#' modern DGUID attribute parser (`ivt_f2_geo_attributes()`), validates the row count
#' against the header, and returns a tibble whose leading columns are always
#' `member_id`, `geo_name` and `geo_uid` (the DGUID for 2016+ tables, the bare
#' GEOUID for older ones), followed by any layout-specific attribute columns.
#'
#' The FULL attribute table (the `read_ivt(geo_attributes = TRUE)` path): a tibble
#' keeping every column, including all-NA ones (a tested contract). Intentionally
#' distinct from the lean `ivt_f2_geo_light()` default -- see refactor-plan.md section 5.1.
#'
#' @keywords internal
#' @noRd
# Lift a light-style geography column list (what the custom / bare / uid-only
# readers return -- the full path now reaches them via `ivt_f2_geo_read()`) to the
# full tibble contract: a 1-based `member_id` then the columns the reader actually
# produced. NULL columns (the uid-only reader's absent `geo_name`) are dropped, as
# they carry no member data.
ivt_f2_geo_list_to_tibble <- function(g) {
  g <- g[!vapply(g, is.null, logical(1))]
  n <- if (length(g)) max(lengths(g)) else 0L
  tibble::as_tibble(c(list(member_id = seq_len(n)), g))
}

ivt_f2_geographies <- function(raw) {
  g <- ivt_f2_geo_read(raw, full = TRUE)
  # the schema / inline / flow readers return a tibble already; the custom / bare /
  # uid readers return a list of columns -- lift it to a member-ordered tibble.
  if (!is.data.frame(g)) g <- ivt_f2_geo_list_to_tibble(g)
  g <- ivt_f2_flag_dqf_note_truncation(g)
  g[, ivt_geo_col_order(names(g))]
}

# --- Header dimension descriptor ----------------------------------------------
#
# The descriptor is the dimension RECORDS block (`records.R`): one 82-byte
# zero-suppressed record per dimension, read on an exact fit
# (`ivt_f2_descriptor_declared()`). What follows locates the descriptor block
# for the `02` generation, whose counts come from the codebook.

# The dimension-descriptor block opens with an invariant 9-byte signature on
# EVERY known layout (family-1, family-2, legacy and profile): `81 01 20 00 f0`
# then `.. .. 80 03` (`81 01` block marker, u16 len 0x20, then `f0<XX>00 80 03`;
# the fifth/sixth bytes vary `20`/`28`). The Canadian Business Patterns lineage
# closes the signature with `80 ff` instead of `80 03` (`f0 00 00 80 ff` /
# `f0 00 80 80 ff`), so b9 is accepted as either. This lets the descriptor be
# located structurally rather than trusting a single header pointer -- some
# custom-order exports (ord-08035, the cro crosstabs) point the `@32` field at
# the identity / title block instead, while still listing the descriptor in the
# master directory; Business Patterns points `@32` at a zero-filled slot and the
# descriptor is recovered only by this signature scan.
ivt_f2_is_descriptor <- function(raw, off) {
  if (is.null(off) || is.na(off) || off < 1L || off + 18L > length(raw)) return(FALSE)
  b <- as.integer(raw[(off + 1L):(off + 9L)])
  b[1] == 0x81L && b[2] == 0x01L && b[3] == 0x20L && b[4] == 0x00L &&
    b[5] == 0xf0L && b[8] == 0x80L && (b[9] == 0x03L || b[9] == 0xffL)
}

#' Locate the dimension-descriptor block.
#'
#' `@32` points at it on the standard tables. Custom-order exports point `@32` at
#' the title/identity block instead; the descriptor is then found from the master
#' directory (whose entries carry `(off, len)` in the same 8-byte shape as the
#' page directory) or, failing that, a signature scan -- both loud fallbacks.
#' @keywords internal
#' @noRd
ivt_f2_descriptor_offset <- function(raw) {
  n <- length(raw)
  D <- rd_u32(raw, IVT_HDR_DESCRIPTOR_PTR)
  if (ivt_f2_is_descriptor(raw, D)) return(as.integer(D))
  # The master directory is itself a positional, header-anchored structure and
  # every candidate is confirmed by the strict descriptor signature, so this
  # relocation is not a content heuristic and stays quiet (custom-order exports
  # legitimately point @32 at the identity block). Only the signature scan below,
  # a content search, is a loud fallback.
  # (The 1986 EA profiles' descriptor head is a `[14 used][120 allocated]` entry;
  # the master directory reads allocations as such, so it is listed like any
  # other -- see `IVT_MASTER_SLOTS`.)
  md <- tryCatch(ivt_f2_master_dir(raw), error = function(e) NULL)
  for (r in seq_len(if (is.null(md)) 0L else nrow(md))) {
    off <- as.integer(md[r, "off"])
    if (ivt_f2_is_descriptor(raw, off)) {
      rec <- ivt_f2_detached_records(raw, md, r)
      return(if (is.na(rec)) off else rec)
    }
  }
  hit <- ivt_f2_scan_descriptor(raw)
  if (!is.na(hit)) {
    ivt_fallback(
      "Descriptor pointer @32 does not resolve; located by signature scan.",
      "canivt_descriptor_reloc")
    return(hit)
  }
  if (!is.na(D) && D >= 1L && D + 18L <= n) as.integer(D) else NULL
}

# The descriptor is TWO master-directory blocks: a 14-16 byte HEAD (the
# `81 01 20 00 f0 ..` signature) and the dimension RECORDS block
# (`81 02 <ndim> 00 <u16 len>`, the doubled names), listed in that directory as
# rows [3] and [2]. On nearly every file the records start where the head ends,
# so "the descriptor offset" and "where the record walk starts" coincide. A
# rewritten file can relocate the head alone: the 1981 EA profile 2A keeps its
# records block at 1433 while the directory's head row points at a copy near the
# end of the file, followed by codebook bytes, and `@32` is zero. A walk from
# that head reads no dimension at all.
#
# So when master-directory row `r` is a head-only block (its directory length is
# no more than 16) with no `81 02` block where it ends, and the row before it is
# an `81 02 <ndim> 00` block, the walk origin is that records block -- returned
# as `records - 15`, the offset a head of the usual length would have, so every
# caller's "window from D" reads the same bytes it reads on an attached layout.
# Both blocks are named by the master directory, so this is structural and quiet.
# NA when the head is attached or the row before it is not a records block.
ivt_f2_detached_records <- function(raw, md, r) {
  n <- length(raw)
  off <- as.integer(md[r, "off"]); len <- as.integer(md[r, "len"])
  if (r < 2L || is.na(len) || len > 16L) return(NA_integer_)
  is_rec <- function(o) {
    if (is.na(o) || o < 0L || o + 6L > n) return(FALSE)
    nd <- as.integer(raw[o + 3L])
    raw[o + 1L] == as.raw(0x81) && raw[o + 2L] == as.raw(0x02) &&
      raw[o + 4L] == as.raw(0x00) && nd >= 1L && nd <= 32L
  }
  for (a in 14:16) if (is_rec(off + a)) return(NA_integer_)      # attached
  rec <- as.integer(md[r - 1L, "off"])
  if (!is_rec(rec) || rec < 15L) return(NA_integer_)
  rec - 15L
}

# First offset whose 9-byte prefix is the descriptor signature, else NA.
ivt_f2_scan_descriptor <- function(raw) {
  n <- length(raw)
  hits <- which(raw[seq_len(n - 8L)] == as.raw(0x81) &
                raw[2:(n - 7L)]      == as.raw(0x01) &
                raw[3:(n - 6L)]      == as.raw(0x20) &
                raw[4:(n - 5L)]      == as.raw(0x00) &
                raw[5:(n - 4L)]      == as.raw(0xf0))
  for (h in hits) if (ivt_f2_is_descriptor(raw, h - 1L)) return(h - 1L)
  NA_integer_
}

# The TIME-SERIES member table of the survey generations: a
# `81 02 <alloc u16> 00 08 00` block in the reference-period dimension's slot
# directory (the `08 00` sub-marker distinguishes it from the field-schema
# `22 00`, name-marker `56 00` and member-code `16 00` blocks). Layout:
#
#   [81 02][u16 alloc][08 00]  <alloc one-byte slot flags>  ...  <u24 dates>
#
# - the ALLOC slot flags mark which member slots are populated (non-zero;
#   observed 0xe0/0xa0, with deleted holes -- LFHR Table-051 stores 35 members
#   across 36 slots). Member ids are the populated slots in slot order, so
#   `count = #nonzero flags` -- the member count for a dimension that stores NO
#   code or label array at all (tb611996's 3 years, LFHR's 35, EMPLOY1's 2).
# - the block TAIL holds one 3-byte little-endian DATE per populated slot, in
#   slot order: **days since 0000-03-01** (proleptic Gregorian -- the classic
#   computational-calendar epoch; verified on LFHR Table-051 1976-2010,
#   h2530002 1975-2010 and tb611996 1995-1997, each landing on January 1 of its
#   year). The run is right-aligned against the block end; a few leading bytes
#   may be clipped (h2530002 stores only 36 of its 37 dates -- the missing
#   LEADING period is extrapolated backward by the run's median step).
#
# Member LABELS are generated from the dates -- B2020 itself renders these
# dimensions from the date table (there is no label array to read): an annual
# series labels each member with its year, anything else with the ISO period
# start date. Returns list(count, dates (Date, NA where unrecoverable),
# labels), or NULL when the directory carries no such block.
ivt_f2_time_members <- function(raw, dir) {
  if (is.null(dir)) return(NULL)
  n <- length(raw)
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 10L || off + 6L > n || off + len > n) next
    if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        as.integer(raw[off + 5L]) != 0x08L ||
        as.integer(raw[off + 6L]) != 0x00L) next
    # `alloc` is a full u16 -- long series need >255 slots (LFHR Table-023's
    # 276-month Timeseries allocates 512), so the high byte at off+4 is NOT a
    # fixed 0x00; the `08 00` sub-marker at off+5/off+6 identifies the block.
    alloc <- rd_u16(raw, off + 2L)
    if (is.na(alloc) || alloc < 1L || bitwAnd(alloc, alloc - 1L) != 0L ||
        6L + alloc > len) next
    flags <- as.integer(raw[(off + 7L):(off + 6L + alloc)])
    cnt <- sum(flags != 0L)
    if (cnt < 1L) next
    # Member SLOT positions: the flag bytes are BYTE-PAIR-SWAPPED like every
    # other bitmap in the container; the swapped non-zero positions are the
    # member slots. Deleted members leave holes (tb611996's periods sit at
    # slots {1,2,4}), and the presence bitmap addresses members BY SLOT -- the
    # swap direction is self-validating: h2530002's raw flags read a hole at 37
    # + a member at 38, which the swap turns into the dense 1..37 its
    # fully-dense 296-cell store requires.
    sw <- flags
    if (alloc >= 2L && alloc %% 2L == 0L) {
      ev <- seq.int(1L, alloc, 2L); od <- ev + 1L
      sw[ev] <- flags[od]; sw[od] <- flags[ev]
    }
    slots <- which(sw != 0L)
    # the date run is right-aligned at the block end, 3 bytes per populated slot
    nd <- min(cnt, (len - 6L - alloc) %/% 3L)
    days <- integer(0)
    if (nd >= 1L) {
      p <- off + len - 3L * nd
      b <- as.integer(raw[(p + 1L):(off + len)])
      days <- b[seq(1L, by = 3L, length.out = nd)] +
        256L * b[seq(2L, by = 3L, length.out = nd)] +
        65536L * b[seq(3L, by = 3L, length.out = nd)]
      # sanity: every date within years ~1600-2200 (days since 0000-03-01),
      # else this is not a date table and the block is left alone
      if (any(days < 584000L | days > 804000L)) days <- integer(0)
    }
    dates <- rep(as.Date(NA), cnt)
    if (length(days)) {
      # days since 0000-03-01 -> R Date: RD(1970-01-01) = 719163 and the epoch
      # sits 306 days before RD day 1, so origin-relative days = stored-306-719163
      got <- as.Date(days - 306L - 719163L, origin = "1970-01-01")
      miss <- cnt - length(got)
      if (miss > 0L && length(got) >= 2L) {
        # leading period(s) clipped from the stored run (h2530002 stores 36 of
        # 37 dates): extrapolate backward by the run's median step
        step <- stats::median(diff(sort(as.integer(got))))
        got <- c(min(got) - step * (miss:1L), got)
      }
      if (length(got) == cnt) dates <- got
    }
    labels <- NULL
    if (!anyNA(dates)) {
      # frequency from the SORTED dates -- storage order is member order, which
      # need not be chronological (tb611996 appended its 1995 period last)
      step <- if (cnt >= 2L) stats::median(diff(sort(as.integer(dates)))) else 365
      labels <- if (cnt == 1L || (step >= 350 && step <= 380)) {
        format(dates, "%Y")                       # an annual series: the year
      } else {
        format(dates, "%Y-%m-%d")                 # anything else: period start
      }
    }
    return(list(count = as.integer(cnt), slots = slots, dates = dates,
                labels = labels))
  }
  NULL
}

# One `81 02 <alloc> 16 00` block (a chunk of a dimension's `Code` column;
# markers.md E.1a): 22 bits per allocated slot, then the member codes.
# NULL when the bytes at `off` are not one.
ivt_f2_slot_block <- function(raw, off, len) {
  n <- length(raw)
  if (is.na(off) || is.na(len) || len < 8L || off + len > n) return(NULL)
  if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
      as.integer(raw[off + 5L]) != 0x16L || as.integer(raw[off + 6L]) != 0x00L)
    return(NULL)
  alloc <- rd_u16(raw, off + 2L)
  if (is.na(alloc) || alloc < 1L || bitwAnd(alloc, alloc - 1L) != 0L) return(NULL)
  nb <- as.integer(ceiling(alloc * 22 / 8))
  if (nb %% 2L == 1L) nb <- nb + 1L
  if (6L + nb > len) return(NULL)

  b <- as.integer(raw[(off + 7L):(off + 6L + nb)])
  ev <- seq.int(1L, nb, 2L)
  sw <- b; sw[ev] <- b[ev + 1L]; sw[ev + 1L] <- b[ev]
  bits <- as.integer(intToBits(sw)[rep((seq_along(sw) - 1L) * 32L, each = 8L) +
                                     rep(8:1, length(sw))])
  bm <- matrix(bits[seq_len(alloc * 22L)], nrow = 22L)

  live <- bm[1L, ] == 1L
  used <- colSums(bm) > 0L
  # bits 18 and 19 are the zero-suppression mask of a u16 that follows the
  # slot's code -- low byte, high byte, each stored only when non-zero. It is
  # the directory entry of the member's GROUP block (`ivt_f2_dim_groups()`).
  extra_n <- bm[19L, ] + bm[20L, ]
  extra <- extra_n > 0L
  # the code length is unary over bits 1..17 (codes of 13 characters exist)
  cp <- bm[2:18, , drop = FALSE]
  for (i in 2:17) cp[i, ] <- cp[i, ] * cp[i - 1L, ]
  code_len <- as.integer(colSums(cp))

  # the member-code array: walking it is the validation
  tl <- if (6L + nb < len) as.integer(raw[(off + 7L + nb):(off + len)]) else integer(0)
  codes <- rep(NA_character_, alloc)
  xval <- rep(NA_integer_, alloc)
  p <- 1L; ok <- TRUE
  for (s in which(used)) {
    L <- code_len[s]
    if (L < 1L) { ok <- FALSE; break }
    if (live[s]) {
      if (p > length(tl) || tl[p] != L) { ok <- FALSE; break }
      p <- p + 1L
    }
    if (p + L - 1L > length(tl)) { ok <- FALSE; break }
    codes[s] <- raw_to_latin1(as.raw(tl[p:(p + L - 1L)]))
    p <- p + L
    if (extra[s]) {
      if (p + extra_n[s] - 1L > length(tl)) { ok <- FALSE; break }
      xb <- tl[p:(p + extra_n[s] - 1L)]
      if (any(xb == 0L)) { ok <- FALSE; break }
      xval[s] <- (if (bm[19L, s] == 1L) xb[1L] else 0L) +
        256L * (if (bm[20L, s] == 1L) xb[extra_n[s]] else 0L)
      p <- p + extra_n[s]
    }
  }
  if (ok && p - 1L != length(tl)) ok <- FALSE

  list(alloc = as.integer(alloc), used = which(used), live = which(live),
       deleted = which(used & !live), code_len = code_len, extra = which(extra),
       group = xval, codes = codes, codes_ok = ok)
}

# The DECLARED member-slot allocation of one dimension: the u16 that opens its
# member-code block `[81 02][u16 alloc][16 00]` or its time-series member table
# `[81 02][u16 alloc][08 00]` (`ivt_f2_time_members()`). Every dimension of
# every corpus table (all generations, census through survey) carries exactly
# one of the two, and `alloc` is the power-of-two SLOT CAPACITY the container
# allocated for the dimension's members -- the basis of the paging geometry
# (`ivt_layout()`): presence-bit nesting and page-directory strides pad each
# level to this allocation, NOT to nextpow2 of the member count. The two almost
# always coincide (nextpow2(count) slots), which is why the nextpow2 model
# decoded the corpus -- but they can differ: LFHR `Table-023`'s Hours dimension
# allocates 32 slots for 10 members, whose windows-of-4 then occupy 8 directory
# slots, the "doubled-window directory" the retired `ivt_survey_double()` probe
# used to infer from page sizes.
#
# Returns the allocation, or NA when the dimension declares none that can hold
# its members: a chunked >alloc-member dimension stores its codebook in
# 256-member chunks and this block's u16 is then a block-local allocation
# (observed 1024 on every >1024-member dimension), so a value below the slot
# extent is not the dimension's capacity -- the caller falls back to
# nextpow2(extent), which is exact for the chunked layouts. Non-power-of-two
# values are likewise rejected (the nesting is power-of-two by construction;
# no corpus block carries one).
ivt_f2_dim_slot_alloc <- function(raw, k, ext, slots = NULL) {
  dir <- tryCatch(ivt_f2_dim_dir(raw, k, slots), error = function(e) NULL)
  if (is.null(dir)) return(NA_integer_)
  n <- length(raw)
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 6L || off + 6L > n) next
    if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        !(as.integer(raw[off + 5L]) %in% c(0x16L, 0x08L)) ||
        as.integer(raw[off + 6L]) != 0x00L) next
    a <- rd_u16(raw, off + 2L)
    if (is.na(a) || a < 1L || bitwAnd(a, a - 1L) != 0L) next
    if (a < ext) next
    return(a)
  }
  NA_integer_
}

# One dimension's member count from its codebook block directory, WITHOUT the
# descriptor record -- the `02` generation's count source
# (`ivt_f2_descriptor_02()`). Priority:
#  1. the largest non-all-numeric `01 01`/`81 01` member-label array (the actual
#     member labels -- Geography "Canada" -> 1, Methods -> 8, Sex -> 3, ...);
#  2. a `81 02 <alloc> 00` per-member FLAG block where `alloc` is a power of two
#     >= 8 (the reference-period / "Timeseries" dimension of the older survey
#     tables stores its members as one flag byte each, alloc = nextpow2(count),
#     mostly a single repeated value; count = the non-zero flag bytes). Requiring a
#     near-uniform flag payload keeps it from mistaking a field dictionary
#     (`81 02 <nfields> 00`, whose payload is `[02][len][name]` records) for the
#     flag block -- and it is only reached when the dimension has NO member array.
# Returns the count, or NA when neither is present (the caller then declines to
# synthesize rather than guess).
ivt_f2_slot_member_count <- function(raw, dir) {
  if (is.null(dir)) return(NA_integer_)
  n <- length(raw); best <- 0L
  for (r in seq_len(nrow(dir))) {
    e <- tryCatch(ivt_f2_dir_entry_members(raw, dir[r, "off"], dir[r, "len"]),
                  error = function(e) NULL)
    if (is.null(e)) next
    v <- e$values; got <- v[!is.na(v)]
    if (length(got) > best && !all(grepl("^[0-9]+$", got))) best <- length(got)
  }
  if (best > 0L) return(best)
  # the time-series member table (`81 02 <alloc> 00 08 00`, flags + dates) is
  # the authoritative count for a reference-period dimension that stores no
  # member array at all (tb611996's alloc-4 table is too small for the generic
  # flag path below)
  tm <- ivt_f2_time_members(raw, dir)
  if (!is.null(tm)) return(tm$count)
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 8L || off + 4L > n) next
    if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        as.integer(raw[off + 4L]) != 0x00L) next
    alloc <- rd_u16(raw, off + 2L)
    if (is.na(alloc) || alloc < 8L || bitwAnd(alloc, alloc - 1L) != 0L) next  # pow2 >= 8
    if (off + 6L + alloc > n) next
    flags <- as.integer(raw[(off + 7L):(off + 6L + alloc)])
    nz <- flags[flags != 0L]
    if (length(nz) >= 1L && length(unique(nz)) <= 3L) return(length(nz))
  }
  # Last resort: a member label array that the strict `[01 01]` reader misses
  # because it sits EMBEDDED inside a block behind another marker -- the older
  # `02 00 20 00` survey generation stores its reference-period members (a year
  # list "1979-80" .. "1993-94") as a bare Pascal-string run AFTER a `81 02 <alloc>
  # 00` member-selection bitmap in the same directory block, with no `01 01`
  # entry framing of its own. Scan each block's byte extent for the largest run
  # of consecutive short Pascal strings (a member array is many short labels;
  # footnote prose does not form a clean u8-length-prefixed run). Bounded to the
  # block so it cannot wander into the following dimension's footnotes.
  # The `02 00 20 00` survey member CODE array: a `81 02 <alloc> 00 <b5> 00`
  # block that is neither the field schema (b5 == 0x22) nor the bilingual name
  # marker (b5 == 0x56). Its Pascal codes ARE the member list -- the only member
  # source for the reference-period dimension, whose years ("1979-80") have no
  # separate label array. The codes sit at the TAIL of the block after a short
  # binary header, so read the Pascal run whose end is closest to the block end
  # (a stray run inside the header ends earlier) and drop the trailing alloc
  # padding (empty / whitespace slots -- SEX's `81 02 04 00` array holds "0" "1"
  # "2" then one padding space; a 1-member dimension's array holds a single code
  # like "NUMBER" or "1996-97"). Reached only when the strict `01 01`/`81 01`
  # label reader above found nothing, so it never shrinks a dimension the (more
  # complete) label arrays already sized.
  codes <- ivt_f2_code_array_members(raw, dir)
  if (!is.null(codes)) return(length(codes))
  NA_integer_
}

# Recover the TRUE member count of a CHUNKED dimension whose codebook splits its
# members into 256-member chunks stored across many directory blocks -- the older
# `02 00 20 00` survey generation's large geography (the 1996 census / Census of
# Agriculture: b34csd_1, EDDTAB16). `ivt_f2_slot_member_count()` returns only the
# LARGEST single block (256), the first chunk, so a >256-member chunked dimension
# reads capped at 256 and the layout under-spans the page directory. This is the
# inverse of `ivt_f2_chunk_layout()`: the codebook lays each chunk down once per
# attribute*language RUN, so with `R` runs the directory holds `R` copies of every
# chunk -- `R` copies of the trailing PARTIAL chunk (< 256) and `R` copies of each
# full 256 chunk. Hence `R` = how many times the (single) partial size occurs, the
# chunk count = total member arrays / R, and the true member count is
# `(n_chunks-1)*256 + partial`. The arithmetic is over-determined (three
# consistency checks below), so a stray array or a non-chunked dimension yields NA
# rather than a wrong count. Returns the recovered count (> 256) or NA. LOUD at the
# call site (`canivt_chunked_count`) -- the count is INFERRED from the chunk-run
# geometry, not read from a declared field.
ivt_f2_slot_chunked_count <- function(raw, dir) {
  if (is.null(dir)) return(NA_integer_)
  sizes <- integer(0)
  for (r in seq_len(nrow(dir))) {
    e <- tryCatch(ivt_f2_dir_entry_members(raw, dir[r, "off"], dir[r, "len"]),
                  error = function(e) NULL)
    if (is.null(e)) next
    v <- e$values[!is.na(e$values)]
    if (length(v) >= 3L && !ivt_f2_is_ordinal(v)) sizes <- c(sizes, length(v))
  }
  full <- sum(sizes == 256L)
  if (full < 2L) return(NA_integer_)            # 0 or 1 chunk: not a chunked dim
  part <- sizes[sizes < 256L]
  # exactly one trailing partial chunk (all its copies the same size); an exact
  # multiple of 256 leaves no partial and cannot pin the tail -> decline
  if (!length(part) || length(unique(part)) != 1L)
    return(ivt_f2_slot_chunk_multiset(sizes))
  psz <- part[1L]; R <- length(part)
  if (R < 1L || length(sizes) %% R != 0L) return(NA_integer_)
  n_chunks <- length(sizes) %/% R
  if (full %% R != 0L || full %/% R != n_chunks - 1L) return(NA_integer_)
  (n_chunks - 1L) * 256L + psz
}

# The same chunk-run arithmetic where the run carries MORE THAN ONE partial
# chunk, so the "one trailing partial pins the tail" shortcut above cannot fire.
# `SP_VB0LLW_PROVSIC4dec1997`'s SIC-4 industry dimension writes its 1,255 members
# as `[94][256][256][256][256][137]` -- a LEADING partial (the "Total" + first
# division) as well as a trailing one. The run is still laid down once per
# attribute*language copy, so the multiset of array lengths must partition into
# `R` IDENTICAL runs: every distinct size occurs a multiple of `R` times, and the
# per-copy count is the size-weighted sum of those quotients. `R` is taken as the
# gcd of the multiplicities and required to be >= 2 (a bilingual codebook), which
# is what makes the partition an over-determined measurement rather than a guess:
# a dimension with a lone odd array, or a monolingual run, declines here and stays
# with the shortcut's verdict. Returns the recovered count (> 256) or NA. LOUD at
# the call site (`canivt_chunked_count`).
ivt_f2_slot_chunk_multiset <- function(sizes) {
  if (!length(sizes)) return(NA_integer_)
  tab <- table(sizes)
  mult <- as.integer(tab)
  szv <- as.integer(names(tab))
  R <- ivt_gcd(mult)
  if (is.na(R) || R < 2L) return(NA_integer_)
  per <- mult %/% R
  if (sum(per[szv == 256L]) < 2L) return(NA_integer_)  # < 2 full chunks: not chunked
  if (!any(per[szv < 256L] > 0L)) return(NA_integer_)  # no partial: tail unpinned
  cnt <- sum(szv * per)
  if (cnt <= 256L) return(NA_integer_)
  as.integer(cnt)
}

# gcd over a vector of positive integers.
ivt_gcd <- function(x) {
  x <- as.integer(x[!is.na(x) & x > 0L])
  if (!length(x)) return(NA_integer_)
  g <- x[1L]
  for (v in x[-1L]) { while (v) { r <- v; v <- g %% v; g <- r } }
  as.integer(g)
}

# The member CODES of a survey-generation code-array block (`81 02 <alloc> 00
# <b5> 00`, b5 not one of the schema/name/time sub-markers): the trailing Pascal
# run whose end is closest to the block end (a stray run inside the binary
# header ends earlier), with the alloc padding slots dropped. These codes ARE
# the member list for a reference-period dimension with no separate label array
# ("1979-80" .. "1993-94"); shared by the member-count and member-label reads.
# Returns the codes in storage order, or NULL.
ivt_f2_code_array_members <- function(raw, dir) {
  if (is.null(dir)) return(NULL)
  n <- length(raw)
  drop_pad <- function(x) {                          # trim trailing empty/space slots
    keep <- nzchar(trimws(x)); if (!any(keep)) return(character(0))
    x[seq_len(max(which(keep)))]
  }
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 8L || off + 6L > n) next
    if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        as.integer(raw[off + 4L]) != 0x00L) next
    if (as.integer(raw[off + 5L]) %in% c(0x22L, 0x56L, 0x08L)) next   # schema / name / time marker
    hi <- off + len; best <- NULL; end_best <- -1L
    i <- off + 6L
    while (i < hi) {
      if (is.null(rd_pascal(raw, i))) { i <- i + 1L; next }
      texts <- character(0); j <- i
      repeat {
        rec <- rd_pascal(raw, j)
        if (is.null(rec) || rec$end > hi) break
        texts <- c(texts, rec$text); j <- rec$end
      }
      t <- drop_pad(texts)
      if (length(t) >= 1L && max(nchar(t)) <= 64L && j > end_best) {
        best <- t; end_best <- j
      }
      i <- max(j, i + 1L)
    }
    if (length(best)) return(best)
  }
  NULL
}

# The number of populated header slot-directory entries (dimension 1 .. n): a
# leading run of slots with a plausible pointer and entry count, stopping at the
# first null / garbage slot (dims past the real dimensions carry random data).
# Shared by the slot-table descriptor builders.
ivt_f2_slot_ndim <- function(slots) {
  if (is.null(slots)) return(0L)
  ok <- vapply(slots, function(s) !is.na(s$ptr) && s$ptr > 0L &&
                 !is.na(s$n_entries) && s$n_entries > 0L && s$n_entries < 1e6L,
               logical(1))
  if (!length(ok) || !ok[1L]) return(0L)
  z <- which(!ok); if (length(z)) z[1L] - 1L else length(ok)
}

# The bilingual dimension NAME from a `02 00 20 00` survey dimension's codebook
# name marker `81 02 02 00 56 00`. That generation's directory carries TWO
# `81 02 02 00` blocks -- the member CODE array (`.. 16 00 <codes>`) and this
# name marker (`.. 56 00 <EN><sep><desc><FR><sep><desc>`) -- so the generic
# marker reader grabs the first (a code) as the name. The `56 00` sub-marker
# uniquely tags the name block; return the first printable run after it (the EN
# dimension name, e.g. "REGION", "Quantifier", "GEOGRAPHY"). NA when absent (the
# reference-period dimension sometimes carries no name marker).
ivt_f2_02_name_marker <- function(raw, dir) {
  if (is.null(dir)) return(NA_character_)
  n <- length(raw)
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 8L || off + 6L > n) next
    if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        as.integer(raw[off + 3L]) != 0x02L || as.integer(raw[off + 4L]) != 0x00L ||
        as.integer(raw[off + 5L]) != 0x56L) next
    m <- ivt_f2_codebook_dim_markers(raw[(off + 1L):min(n, off + len)], 0L)
    got <- m$name[!is.na(m$name) & nchar(m$name) >= 3L]
    if (length(got)) return(ivt_f2_02_name_clean(got[1L]))
  }
  NA_character_
}

# Clean a survey-generation name-marker run whose doubled-name splitter did not
# fire: the `56 00` marker stores `<name><'2'><name-or-format>` per language
# (space-padded on some files -- 00060117's "ANNUAL    2ANNUAL    ANNUELLE
# 2ANNUELLE", tb111996's "ANNUAL2yearANNUELLE2year", h2530002's
# "Date2DateDate2"), so when the run still contains a '2' separator the name is
# the trimmed text BEFORE the first '2'. Names without a '2' pass through
# untouched ("SEX", "REGION", "Quantifier", "COUNT/RATE").
ivt_f2_02_name_clean <- function(nm) {
  if (is.na(nm) || !grepl("2", nm, fixed = TRUE)) return(nm)
  pre <- trimws(sub("2.*$", "", nm))
  if (nchar(pre) >= 3L) pre else nm
}

# The dimension name carried by a `02 00 20 00` survey dimension's FIELD-SCHEMA
# block (`81 02 <nfields> 00 22 00 <field names>`). Every ordinary dimension's
# first field is literally "Code"; the reference-period / time dimension carries
# no name marker and instead names its single field after the dimension itself
# ("Timeseries"). Return that field name when it is NOT the generic "Code"
# placeholder, else NA.
ivt_f2_02_schema_name <- function(raw, dir) {
  if (is.null(dir)) return(NA_character_)
  n <- length(raw)
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 8L || off + 6L > n) next
    if (as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        as.integer(raw[off + 4L]) != 0x00L || as.integer(raw[off + 5L]) != 0x22L) next
    # the first field name follows a short binary header; scan for it. Skip the
    # generic column vocabulary ("Code" is always field 1 on an ordinary dimension);
    # only the reference-period dimension names its sole field after itself.
    generic <- c("Code", "Label", "Etiquette")
    hi <- off + len
    for (p in (off + 6L):(hi - 1L)) {
      rec <- rd_pascal(raw, p)
      if (is.null(rec) || rec$end > hi) next
      nm <- trimws(rec$text)
      if (nchar(nm) >= 3L && !grepl("^_", nm)) {
        if (!nm %in% generic) return(nm)
        break                                        # "Code" first -> ordinary dim
      }
    }
  }
  NA_character_
}

# The reference-period dimension name from the `02 00 20 00` survey DESCRIPTOR
# block, for the case where the codebook carries neither a name marker nor a
# named field (e.g. the Health Statistics "ANNUAL" year dimension). The
# descriptor stores each dimension name doubled or space-padded ("ANNUAL
# ANNUAL", "PeriodserPeriodser"); the reference dimension is the LAST such record
# before the value directory. Scan the descriptor region for printable runs that
# are an exact double or a space-separated repeat and return the trailing one's
# unit. Best-effort (NA on no match) -- names only, never counts.
ivt_f2_02_desc_reference_name <- function(raw, D) {
  n <- length(raw)
  vb <- tryCatch({
    a <- ivt_f2_find_directory(raw)
    if (is.null(a)) NA_integer_ else rd_u32(raw, a$lo)
  }, error = function(e) NA_integer_)
  hi <- if (!is.na(vb) && vb > D + 32L && vb <= n) vb else min(D + 2000L, n)
  v <- as.integer(raw[(D + 1L):hi])
  pr <- v >= 32L & v <= 126L
  r <- rle(pr); ends <- cumsum(r$lengths); starts <- ends - r$lengths + 1L
  unit <- function(s) {
    s <- trimws(s)
    if (grepl("\\s", s)) {                           # "ANNUAL    ANNUAL" -> first token
      tok <- strsplit(s, "\\s+")[[1]]
      if (length(tok) >= 2L && tok[1L] == tok[2L]) return(tok[1L])
      return(NA_character_)
    }
    L <- nchar(s)                                    # exact double "PeriodserPeriodser"
    if (L >= 6L && L %% 2L == 0L &&
        substr(s, 1L, L / 2L) == substr(s, L / 2L + 1L, L)) return(substr(s, 1L, L / 2L))
    NA_character_
  }
  best <- NA_character_
  for (k in which(r$values)) {
    if (r$lengths[k] < 6L) next
    u <- unit(intToUtf8(v[starts[k]:ends[k]]))
    if (!is.na(u) && nchar(u) >= 3L) best <- u       # keep the last match
  }
  best
}

# Dedicated dimension descriptor for the older `02 00 20 00` survey generation
# (file byte 0 == 0x02: Health Statistics at a Glance 1999, Census of Agriculture
# / Small Area Business 1996, provincial employment/training extracts). Its
# descriptor BLOCK is framed irregularly -- <display><description> name pairs and
# a reference-period record with no 0x01 name anchor and a garbage count byte --
# and its record count can exceed the member count. The per-dimension
# CODEBOOK, by contrast, is perfectly regular: the header slot table (@824) lists
# every dimension in order and each dimension's block directory carries a member
# CODE / label array (count = its entries) and a `81 02 02 00 56 00` bilingual
# name marker. Build the descriptor straight from that metadata: count from the
# codebook member array (`ivt_f2_slot_member_count()`), name from the name marker
# (falling back to a named schema field, then the descriptor's doubled reference
# name). Geography stays structural (`ivt_f2_geo_dim_index()`, whose header-name
# rule matches "REGION"/"GEOGRAPHY"). Returns the usual list(n_dim, dims, title),
# or NULL when the slot table does not resolve a usable dimension set (then the
# caller falls back to the generic descriptor walk). LOUD: a metadata-rebuilt
# descriptor is not the file's own descriptor block.
ivt_f2_descriptor_02 <- function(raw) {
  # the descriptor BLOCK is only an auxiliary NAME source in this gate (the
  # dimensions come from the codebook), so its offset lookup is a quiet probe --
  # a relocation scan (00060129's @32 does not resolve) is not a fallback here
  D <- ivt_quietly(tryCatch(ivt_f2_descriptor_offset(raw),
                            error = function(e) NA_integer_))
  slots <- ivt_f2_dim_slots(raw, m = 32L)
  ndim <- ivt_f2_slot_ndim(slots)
  if (ndim < 1L) return(NULL)
  dims <- vector("list", ndim); unsized <- integer(0)
  for (k in seq_len(ndim)) {
    dir <- ivt_f2_dim_dir(raw, k, slots)
    if (is.null(dir)) return(NULL)
    cnt <- ivt_f2_slot_member_count(raw, dir)
    # A CHUNKED dimension (large geography) reads capped at one 256-member chunk;
    # recover the true count from the chunk-run geometry (inverse of the codebook
    # chunk layout). Fires only when capped exactly at 256 and a >256 count is
    # recoverable, so it never touches a single-chunk dimension.
    # A dimension whose `Code` field declares its members (adopted below) has
    # no use for that arithmetic.
    if (!is.na(cnt) && cnt == 256L && is.null(ivt_f2_dim_code_slots(raw, k))) {
      cc <- ivt_f2_slot_chunked_count(raw, dir)
      if (!is.na(cc) && cc > 256L) {
        ivt_fallback(sprintf(paste(
          "Dimension %d has a chunked codebook capped at one 256-member block; its",
          "true member count (%d) was recovered from the chunk-run geometry."), k, cc),
          class = "canivt_chunked_count")
        cnt <- cc
      }
    }
    nm <- ivt_f2_02_name_marker(raw, dir)
    if (is.na(nm)) nm <- ivt_f2_02_schema_name(raw, dir)
    if (is.na(nm) && !is.na(D) && D >= 1L) nm <- ivt_f2_02_desc_reference_name(raw, D)
    if (is.na(cnt) || cnt < 1L) { cnt <- NA_integer_; unsized <- c(unsized, k) }
    dims[[k]] <- list(name = nm, count = as.integer(cnt), type = 0L, double01 = FALSE)
    # a time-series member table can place its members at non-contiguous SLOTS
    # (deleted holes); carry the slot positions so the layout addresses the
    # bitmap by slot while member ids stay compact
    tm <- ivt_f2_time_members(raw, dir)
    if (!is.null(tm) && !is.na(cnt) && tm$count == cnt &&
        !identical(tm$slots, seq_len(cnt)))
      dims[[k]]$slots <- tm$slots
  }
  # The dimension's own `Code` field is the declaration (`fields.R`): where it
  # parses, its live slots ARE the members, whatever the member-array lengths
  # above suggested.
  dims <- ivt_f2_dim_slot_declared(raw, dims, slots)
  unsized <- which(vapply(dims, function(d) is.na(d$count), logical(1)))
  # A reference-period / time dimension sometimes carries NO member array in its
  # codebook (no code list, no labels -- just a field-schema block), so its count
  # is absent from the metadata. It is recoverable from the VALUE DATA: the count
  # that makes the stored value pages self-consistent (extent- and capacity-exact
  # against the page directory, `ivt_page_preflight()`). Probe the plausible small
  # counts and adopt the one that uniquely validates; decline (return NULL, fall
  # back to the generic walk) when none or several do, or when more than one
  # dimension is unsized (two unknowns cannot be separated). LOUD -- the count
  # came from the value layout, not the codebook.
  if (length(unsized) == 1L) {
    k <- unsized; ok <- integer(0)
    for (c in 1:48L) {
      cand <- dims; cand[[k]]$count <- c
      # speculative: most candidate counts are wrong, so muffle any fallback the
      # trial layout fires (e.g. geo-by-name) -- the adopted count re-reads loud.
      lay <- ivt_quietly(tryCatch(ivt_layout_impl(raw, list(n_dim = ndim, dims = cand)),
                                  error = function(e) NULL))
      if (is.null(lay)) next
      if (isTRUE(tryCatch(ivt_page_preflight(raw, lay), error = function(e) FALSE)))
        ok <- c(ok, c)
    }
    if (length(ok) != 1L) return(NULL)
    dims[[k]]$count <- ok
    ivt_fallback(sprintf(paste(
      "Dimension %d (\"%s\") carries no member array in its codebook; its member",
      "count (%d) was recovered from the value-page layout (the unique count that",
      "the stored pages validate against)."), k,
      if (is.na(dims[[k]]$name)) "?" else dims[[k]]$name, ok),
      class = "canivt_descriptor_02_probe")
  } else if (length(unsized) > 1L) {
    return(NULL)
  }
  # This is the DESIGNED read for the generation, not a fallback: the container
  # byte gates it up front, and every count and name above came from the file's
  # own slot table and codebook blocks -- so it is quiet. Only the value-layout
  # count probe (above) is a heuristic and warns. `gen02` tags the descriptor so
  # downstream metadata reads (the header-name geography identification) know
  # they are on the survey generation's designed path too.
  list(n_dim = ndim, dims = dims, title = NA_character_, gen02 = TRUE)
}

ivt_f2_descriptor <- function(raw)
  ivt_memo(raw, "descriptor",
           function() ivt_f2_descriptor_impl(raw))

# The descriptor as the dimension records block declares it (records.R), or NULL
# when the file has no such block at the place asked: the master directory
# (`D = NULL`) or around the descriptor offset `D`. Quiet -- a declaration read
# on an exact fit is not a fallback. The counts still go through
# `ivt_f2_dim_count_reconcile()`, which is what reads each dimension's declared
# slot positions.
ivt_f2_descriptor_declared <- function(raw, D = NULL) {
  b <- tryCatch(ivt_f2_dimrec_block(raw, D), error = function(e) NULL)
  dims <- if (is.null(b)) NULL
          else tryCatch(ivt_f2_dimrec_dims(raw, b), error = function(e) NULL)
  if (is.null(dims) || !length(dims)) return(NULL)
  dims <- ivt_f2_dim_count_reconcile(raw, dims)
  out <- list(n_dim = length(dims), dims = dims,
              title = ivt_f2_declared_title(raw)$en, declared = TRUE)
  out
}

# Name the `02`-generation descriptor from the dimension records block. That
# generation's counts come from the codebook (`ivt_f2_descriptor_02()`), whose
# name read picks up neighbouring bytes ("SEXods", "Periodser"); the records
# block holds each name in a fixed field. Adopted only when the block declares
# exactly the dimensions the codebook read found, so the two are aligned by
# position; counts are never touched.
ivt_f2_descriptor_02_named <- function(raw, d02) {
  b <- tryCatch(ivt_f2_dimrec_block(raw), error = function(e) NULL)
  if (is.null(b)) {
    D <- ivt_quietly(tryCatch(ivt_f2_descriptor_offset(raw),
                              error = function(e) NULL))
    if (!is.null(D)) b <- tryCatch(ivt_f2_dimrec_block(raw, D),
                                   error = function(e) NULL)
  }
  rec <- if (is.null(b)) NULL
         else tryCatch(ivt_f2_dimrec_dims(raw, b), error = function(e) NULL)
  if (!is.null(rec) && length(rec) == length(d02$dims)) {
    for (k in seq_along(rec))
      d02$dims[[k]][c("name", "type", "short_name", "description")] <-
        rec[[k]][c("name", "type", "short_name", "description")]
    d02$declared_names <- TRUE
  }
  tt <- ivt_f2_declared_title(raw)$en
  if (!is.na(tt)) d02$title <- tt
  d02
}

ivt_f2_descriptor_impl <- function(raw) {
  n <- length(raw)
  # PRIMARY read: the dimension RECORDS block, a zero-suppressed table of 82-byte
  # records the master directory names (records.R). It declares every
  # dimension's count, type and both name fields in fixed positions, and is
  # accepted only on an exact fit.
  #
  # The `02 00 20 00` survey generation is the exception for COUNTS: its record
  # count can exceed the member count (the sub-A Business-Register files declare
  # PROV/CAN 15 where 13 members exist, CA/CMA 255 for 141), so the codebook read
  # below stays its count source and the records supply names and types only.
  gen02 <- length(raw) >= 1L && as.integer(raw[1L]) == 0x02L
  if (!gen02) {
    dec <- ivt_f2_descriptor_declared(raw)
    if (!is.null(dec)) return(dec)
  }
  # The older `02 00 20 00` survey generation (file byte 0 == 0x02) frames its
  # descriptor block irregularly; read its dimensions from the (regular) codebook
  # instead.
  if (length(raw) >= 1L && as.integer(raw[1L]) == 0x02L) {
    d02 <- tryCatch(ivt_f2_descriptor_02(raw), error = function(e) NULL)
    if (!is.null(d02) && length(d02$dims) >= 1L)
      return(ivt_f2_descriptor_02_named(raw, d02))
  }
  # Neither read resolved: the file carries no dimension records block (or one
  # that fails its exact fit). There is no content-driven recovery -- no corpus
  # file reaches this, and the support gate refuses a file with no descriptor.
  NULL
}

# The geography descriptor dimension record. Identified positionally as
# dimension `gd` (`ivt_f2_geo_dim_index()`, dimdir.R: dimension 1 in every
# layout except the profile-table lineage, which stores a 1-member "Values"
# placeholder first and geography LAST), NOT by a magic type byte: the
# geography descriptor *type* varies by format -- 0x10 in the modern 2021 family-2
# files (count stored as u16) but 0x08 in the family-1 reference table (count u8) --
# so a `type == 0x10` filter silently fails on other layouts (it falls through to
# the wrong fixed-offset count, e.g. 16383 for 98-10-0241). The count's byte width
# is still handled by `ivt_f2_descriptor()`.
ivt_f2_geo_dim <- function(dims, gd = 1L)
  if (gd >= 1L && length(dims) >= gd) dims[[gd]] else NULL   # gd == 0: no geography

# Geography member count, from the descriptor's geography record. Reliable for any
# dimensionality; the fixed-offset u16 `ivt_f2_header_geo_count()` is only correct
# for 3-dimension tables (it reads 16320 instead of 63404 for the 4-dimension
# 98-10-0129). Falls back to the fixed-offset reader when the descriptor cannot be
# parsed.
ivt_f2_geo_count <- function(raw)
  ivt_memo(raw, "geo_count", function() ivt_f2_geo_count_impl(raw))

ivt_f2_geo_count_impl <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  if (!is.null(d) && ivt_f2_geo_dim_index(raw, d) == 0L) return(0L)  # no geography
  geo <- if (is.null(d)) NULL
         else ivt_f2_geo_dim(d$dims, ivt_f2_geo_dim_index(raw, d))
  if (is.null(geo)) return(ivt_f2_header_geo_count(raw))
  as.integer(geo$count)
}

# The non-geography data dimensions, in descriptor (outer -> inner) order: their
# member `counts` (which drive the presence-bitmap nesting and the dense value
# order) and a short column `slug` for each. Geography is dimension
# `ivt_f2_geo_dim_index()` (dimension 1 outside the profile lineage), so the data
# dimensions are simply the rest. Slugs are a purely structural convenience: each
# is the lower-cased leading word of the dimension's metadata name (e.g.
# "Marital status" -> "marital"), falling back to "dim<i>", made unique. No code
# branches on a dimension's name or descriptor type byte -- dimensions are
# interchangeable and everything the decoder needs (geography position, member
# counts, value layout) is derived structurally. The human-readable labels come
# from the codebook at `tidy` time. Returns empty vectors when no descriptor /
# no data dimensions.
ivt_f2_data_dims <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  if (is.null(d) || length(d$dims) < 2L) return(list(counts = integer(0), slugs = character(0)))
  gd <- ivt_f2_geo_dim_index(raw, d)
  idx <- setdiff(seq_along(d$dims), gd)
  data <- d$dims[idx]
  if (!length(data)) return(list(counts = integer(0), slugs = character(0)))
  counts <- vapply(data, `[[`, 1L, "count")
  nms <- vapply(data, function(d)
    if (is.null(d$name)) NA_character_ else as.character(d$name), "")
  list(counts = as.integer(counts), slugs = ivt_dim_slugs(nms, idx))
}

# Column names `ivt_decode()` assigns outside the data-dimension slugs: the
# geography member-id column (`ivt_layout()` slugs the geography dimension
# "geo") and the cell value column appended after the id columns. A data
# dimension whose leading word slugs to one of these -- "Value of dwelling" ->
# "value" is a real census dimension -- would collide silently: `out$value <-`
# overwrites the member-id column and `ivt_f2_tidy()`'s
# `setdiff(names, c("geo", "value"))` then drops the dimension entirely.
IVT_RESERVED_SLUGS <- c("geo", "value")

# Slugs for the data dimensions at descriptor positions `idx`, made unique
# against the reserved output names above AND each other (a colliding slug
# gets a numeric suffix: "value" -> "value1").
ivt_dim_slugs <- function(names, idx = seq_along(names)) {
  slugs <- vapply(seq_along(names), function(i) ivt_dim_slug(names[[i]], idx[i]), "")
  nres <- length(IVT_RESERVED_SLUGS)
  make.unique(c(IVT_RESERVED_SLUGS, slugs), sep = "")[-seq_len(nres)]
}

# Generic, name-agnostic column slug for a data dimension at 1-based descriptor
# position `i` (the geography dimension's "geo" slug is assigned by the caller,
# which knows which dimension that is): the lower-cased leading alphabetic word
# of its metadata name, or "dim<i>" when that is not a clean word. This is
# presentation only -- no decoder logic depends on the result.
ivt_dim_slug <- function(name, i) {
  w <- tolower(sub("^[^A-Za-z]*([A-Za-z]+).*$", "\\1", name))
  if (!nzchar(w) || !grepl("^[a-z]+$", w)) paste0("dim", i) else w
}

# Is this a family-2 file the decoder can actually handle? Several other Beyond
# 20/20 products (the "F"-series, 1981 census, custom CT extracts) share the
# `04 00 20 00` signature and even expose a page-directory-like structure, but
# their header descriptor is a different, undecoded layout: `ivt_f2_descriptor()`
# then reads a garbage dimension count (hundreds/thousands) and recovers zero data
# dimensions. Require a plausible descriptor with at least one positively-sized
# data dimension, so such files are rejected cleanly rather than crashing the
# decoder on an empty dimension list.
ivt_f2_decodable <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  # judge by the RECOVERED doubled-name dimension records, not the header count
  # field: the count misreads on some vintages whose dimensions parse fine (the
  # 1996 EA table 95F0200XDB96003 reads n_dim = 1026 with 4 clean dimensions),
  # and the truly incompatible variants recover no data dimensions at all.
  if (is.null(d) || length(d$dims) < 2L || length(d$dims) > 32L) return(FALSE)
  dd <- ivt_f2_data_dims(raw)
  if (!(length(dd$counts) >= 1L && all(!is.na(dd$counts) & dd$counts >= 1L)))
    return(FALSE)
  # the layout must resolve AND the first pages must decode consistently under
  # it (extent pre-flight) -- this is what rejects the incompatible 2001
  # "F"-series variant, whose descriptor parses but whose pages overrun.
  ivt_page_preflight(raw)
}
