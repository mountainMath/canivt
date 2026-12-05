#' The page cell-status tail: which absent cells are ZEROS and which are MISSING
#'
#' The value store keeps only non-zero cells, so an absent cell was long read as
#' a published zero. That is **false**: absence splits into genuine zeros and
#' true missings (`x` suppressed, `...`/`N` not available), and the file says
#' which is which in a block appended to the page AFTER the dense value run.
#'
#' Two forms, selected by the page marker's `b0` HIGH nibble:
#'
#' - `0x8` -> a bare **1-bit absent mask**, decoded here. It is a strict SUBSET
#'   of the absent cells: a masked absent cell is a genuine zero, an UNMASKED
#'   absent cell is MISSING. Where a table publishes no missings the two sets
#'   coincide and the mask looks like the presence complement, which is why it
#'   read as redundant for so long. Proven against the Beyond 20/20 viewer on
#'   97F0020XCB2001070 (gap exactly 4 on all 104 pages of geographies 1-13, where
#'   the viewer prints 2 `N` per earning member, and exactly 0 on all 8 pages of
#'   Nunavut, which publishes `0` at the same coordinates), and confirmed from
#'   the other side by the CMHC crosstabs (0 unflagged absent cells; their B20/20
#'   CSV exports publish no missings at all).
#' - `0xa` -> a self-describing status ARRAY carrying the reason codes
#'   themselves. Its header is `[form][02][W]` (+ a `[u16 count]` when
#'   `form == 02`) followed by a two-byte `[01][W]` array intro, so the code
#'   array starts at byte 5 (form 01) or byte 7 (form 02). Codes are `W` bits
#'   wide, MSB-first and -- like the mask -- NOT pair-swapped, addressed at the
#'   SAME padded presence-grid bit as the presence record.
#'
#'   `W` is a STORAGE choice, not a dialect: it changes how many bits a code
#'   occupies, never what the code means.
#'
#'   What a code MEANS is **declared per file**, by the status legend at header
#'   slot 698 (`ivt_f2_status_legend()`): symbol plus bilingual wording, one
#'   record per code, in code order. There is no universal vocabulary: seven
#'   distinct legends over the 115 corpus tables that declare one. The NDM
#'   census tables number `..` / `X` / `...` as 1 / 2 / 3; the profile,
#'   `98-400-X` and 2021-custom lineage puts `-` (default missing value) first
#'   and shifts all three up by one; the Borealis survey lineage declares eight
#'   or nine codes including `0 s`, `®` and `z`; and the Borealis justice tables
#'   decline to distinguish, naming codes 2--8 `#2`..`#8`, all "Missing value".
#'   Code `0` is always a value or a genuine
#'   zero, and code `1` is always the file's own "nothing here": at a padded
#'   grid position it is filler, at a real cell it is whatever symbol the legend
#'   names it. Every corpus table that writes a `0xa` array declares a legend
#'   (47 / 47); `IVT_STATUS_VOCAB` survives only as a LOUD fallback for a file
#'   that does not.
#'
#'   The three "incompatible packings" once recorded here (98-10-0655/0658 at
#'   the grid index, 98-10-0040 packing tighter, 98-10-0128 in per-member
#'   sub-blocks) were all the same thing read without the sparse rebuild: the
#'   dropped all-zero words shift everything after them. Rebuild the block first
#'   and one rule covers the corpus.
#'
#'   The evidence, all corpus-wide unless noted. Structural: the length gate
#'   below passes on 1,273,173 / 1,273,173 `0xa` pages; a PRESENT cell carries
#'   code 0 at every width; code 1 covers the decoder's padding set exactly
#'   (166,965,381 cells, computed from descriptor/slot geometry alone) at every
#'   width, and lands on a real cell only 68,850 times; and two files
#'   (`ord-08035_ct1_2021`, `SP_U649IE_optab13`) mix `W = 2` and `W = 4` pages,
#'   so the width cannot be carrying meaning. Published: over ten NDM tables
#'   every symbol count matches the code count in BOTH directions -- `..` on
#'   98-10-0002 (612, all code 1, on `W = 1` and `W = 2` pages) and 98-10-0013
#'   (330), none on 98-10-0010 (0); `x` on 98-10-0023 (913,992), 98-10-0040
#'   (10), 98-10-0128 (389,888), 98-10-0129 (1,485,120), 98-10-0478 (6,853);
#'   `...` on 98-10-0655 (2,600), 98-10-0658 (1,348), 98-10-0040 (49),
#'   98-10-0128 (1,466,488), 98-10-0002 (735), 98-10-0013 (212). (`E` and `r`
#'   attach to cells that carry values, so they are not in this array at all.)
#'
#'   The formerly uninterpreted codes 4/5/7/8 -- 2,106,327 absent cells over 13
#'   tables whose published symbol counts are unobtainable (98-400-X2016203's
#'   viewer is retired; the Borealis deposits ship the `.ivt` alone) -- are read
#'   from those files' own legends and need no external truth at all. The same
#'   legends reproduce every one of the published counts above, which is what
#'   validates the per-file numbering rather than the other way round.
#'
#' **The tail is a sparse array of `width`-byte words, addressed by an index
#' bitmap that occupies the WHOLE pre-value region.** That region is the `b2`
#' trailer plus the `32 * (b3 - 8)` head (`ivt_value_trailer()`) -- `b3` is in
#' effect an index-size code, since a page needs a bigger index exactly when it
#' has more words to address. The bitmap is read in the container's usual
#' convention (byte-pair-swapped, MSB-first) with one bit per word of the
#' reconstructed block; all-zero words are simply not written, and the trailing
#' bytes of the index are zero when fewer words are needed. Writing the selected
#' words back to their indexed positions rebuilds the block.
#'
#' The length invariant `popcount(index) * width == tail length` is the gate: it
#' holds on **1,810,626 of 1,810,626 mask pages and 1,273,173 of 1,273,173
#' status-array pages of the 170-table corpus, 0 unreadable** (first measured
#' standalone at 20,322 / 20,322 tail-bearing pages). A page that fails it is
#' reported `"unreadable"` and contributes nothing rather than a guess.
#'
#' Unlike the presence record the mask bytes are **not** pair-swapped; they are
#' read MSB-first and addressed at the same padded presence-grid bit as the
#' presence record itself (`lay$grid$bit`) -- decisively, over the alternative of
#' packing by real-cell ordinal.
#'
#' **A dropped word is a statement, not a gap.** All-zero words are not written,
#' so the mask can stop well short of the grid -- but the index that addresses
#' those words is sized by the marker, and on every one of the corpus's
#' 1,810,626 mask pages it can address every word the grid spans. An unwritten
#' word inside that span is therefore the file declaring the word all-zero, i.e.
#' every absent cell it covers is MISSING. Only a word the index has no bit for
#' is genuinely unclassifiable, and `covered_bits` reports exactly that boundary
#' (`min(index words, mask words)`), so the caller's `beyond` count is a real
#' gap rather than a restatement of sparsity. Confirmed semantically by
#' `dev/mvalidate.R`: on the tables that report missings, coordinates whose
#' absent cells are all masked reproduce their own dimension's total to within
#' random rounding, while coordinates with unmasked absent cells fall short by
#' an amount that grows with how many of them there are.
#'
#' Two known limits, both reported by the caller rather than hidden:
#'
#' - **The overwritten bit of a NaN-shaped mask word.** On 8-byte (`width = 8`)
#'   pages a mask word whose exponent bits are all ones is a NaN when read as a
#'   double, and in SOME files its top mantissa bit (LSB bit 51; mask bit 52 of
#'   the word) is always 1 whatever the cell there holds -- one status bit per
#'   such word overwritten IN THE SOURCE FILE. The file itself says whether it
#'   is affected: where the cell at that bit holds a VALUE the bit must be 0,
#'   so a 1 there is the overwrite caught in the act (`nan_forced`) and a 0 is
#'   the bit seen working (`nan_verified`). Corpus-wide it is all or nothing
#'   per file: 9 tables have it wrong every time (30,352 cells), 4 right every
#'   time (82), none is mixed; nothing else in the file separates the two
#'   groups (both `FACET03` and `FACET04` revisions are affected). 4-byte pages
#'   are never affected (3,562 of 3,562 valued cells read correctly). An
#'   absent cell at such a bit that reads "zero" cannot be verified
#'   (`nan_open`); where the bit can be trusted (the 4 clean tables and every
#'   4-byte page) such a cell is missing 0 times in 105,345, so they are
#'   almost always the zeros they read as. `ivt_options(quieted_bit =
#'   "missing")` reports them missing instead. That the cause is an x87
#'   load/store quieting a signalling NaN is an inference from the bit's
#'   position, not something the file states. `nan_words` counts the
#'   NaN-shaped 8-byte mask words.
#' - **Words past the mask.** On 8 corpus tables some `b3 == 0x0c` pages set
#'   index bits PAST the mask's `rec_bytes / width` words. Such a word at index
#'   `j` is a 16-bit integer written as a number in the page's value type
#'   (sign-extended int32, or a double), and its bits are a subset of the mask's
#'   own bytes `2j, 2j + 1` -- 23,885 of 23,885 words; on 2,060 of the 2,108
#'   pages the words together are an exact bit-prefix of the mask from bit
#'   `16 * rec_bytes / width` on. They are an earlier copy of the mask in
#'   16-bit words, carried along when the page's values were widened, and say
#'   nothing the mask does not. A word that passes that test is counted as
#'   `stale_words`, quietly; one that does not is counted as `extra_words` and
#'   reported loudly (0 corpus-wide). See `inst/notes/ivt-format.md`, "Words
#'   past the mask".
#'
#' @keywords internal
#' @noRd
NULL

# The FALLBACK reason-code vocabulary of the `0xa` status array, used only where
# the file declares no legend of its own (`ivt_f2_status_legend()` below is the
# primary, metadata-driven path). It is the NDM census lineage's legend, the one
# validated cell-exact in both directions against ten published tables; it is
# NOT universal -- the 2016 `98-400-X` and Borealis survey lineages number the
# same symbols differently -- so supplying it is a loud fallback.
#
# Code 0, absent from this table, is a value or a genuine zero. Code 1 is
# "nothing here", and which nothing depends on the GRID, not on the code: at a
# padded grid position -- one the layout says is no cell at all -- it is filler,
# and at a real cell it is the legend's first symbol. The caller separates the
# two with the padding set it already computes from the descriptor and slot
# geometry.
IVT_STATUS_VOCAB <- c(                               # codes 1, 2, 3
  "not available",                                   # `..`
  "suppressed",                                      # `x`
  "not applicable")                                  # `...`
IVT_STATUS_SYMBOLS <- c("..", "x", "...")

# Codes a `W = 8` array can express -- the size of the caller's code tally, not
# a claim that any code up to 255 occurs (the corpus tops out at 9).
IVT_STATUS_NCODE <- 256L

# The header slot addressing the status legend's 8-byte entry array. Slot 712
# (`ivt_f2_dqf_legend()`) is a DIFFERENT legend -- the per-cell data-quality
# flags A-E / R / P -- laid out the same way.
IVT_HDR_STATUS_LEGEND <- 698L

# The file's OWN statement of what its `0xa` reason codes mean.
#
# Header slot `@698` points at an 8-byte entry array `[u32 off][u16 len][u16
# len]`, exactly like a block directory. Entry 0 is the code INDEX array,
# `[04 02][u16 n_codes][u16 per_code]` followed by `n_codes * per_code` u32
# entry indices: `per_code` records per code, English first, French (where
# stored) second. Code `k` is therefore whatever record index
# `(k - 1) * per_code + 1` names -- the numbering is the file's, not a constant,
# which is why the same symbol sits at code 2 in one lineage and code 3 in the
# next.
#
# Each record is `[82 01 | 02 01][u16][flag bytes][u8 sym_len incl NUL][symbol]
# [00][u16 text_len][text]`, latin-1. The flag run is 1, 5 or 7 bytes long
# depending on the vintage, so the symbol is found structurally rather than at a
# fixed offset: the first position that carries a plausible length byte, closes
# its symbol with the NUL the length promises, holds printable bytes either
# side, and declares a text that FITS the record. A record may carry a second
# string after the first (the survey lineage appends its default-missing-value
# wording), so the text is bounded by the record, not required to fill it.
#
# Returns a tibble with `code` / `symbol` / `text_en` / `text_fr`, or NULL where
# the slot addresses no index array (the pre-legend generations write 0 there).
# A legend directory's INDEX entry: `04 02 <u16 n codes> <u16 n languages>` then
# one u32 directory-entry number per code and language (0 = no such record).
# Shared by the cell-status legend (slot 11) and the data-quality-flag legend
# (slot 12). `b` is the entry's bytes; returns the codes x languages matrix, or
# NULL unless the array fills the entry exactly.
ivt_legend_index <- function(b) {
  v <- as.integer(b)
  if (length(v) < 6L || v[1] != 0x04L || v[2] != 0x02L) return(NULL)
  nc <- v[3] + 256L * v[4]; per <- v[5] + 256L * v[6]
  if (nc < 1L || nc > 64L || per < 1L || per > 4L) return(NULL)
  u <- v[-(1:6)]
  if (length(u) != 4L * per * nc) return(NULL)       # length gate: the whole array
  matrix(colSums(matrix(u, nrow = 4L) * c(1, 256, 65536, 16777216)),
         nrow = nc, ncol = per, byrow = TRUE)
}

ivt_f2_status_legend <- function(raw) {
  n <- length(raw)
  base <- rd_u32(raw, IVT_HDR_STATUS_LEGEND)
  if (is.na(base) || base < 1024 || base + 8 > n) return(NULL)
  ent <- function(k) {
    if (k < 0 || base + k * 8 + 6 > n) return(NULL)
    o <- rd_u32(raw, base + k * 8L); l <- rd_u16(raw, base + k * 8L + 4L)
    if (is.na(o) || is.na(l) || l < 6L || o < 0 || o + l > n) return(NULL)
    list(off = o, len = l, v = as.integer(raw[(o + 1L):(o + l)]))
  }
  ix <- ent(0L)
  if (is.null(ix)) return(NULL)
  im <- ivt_legend_index(raw[(ix$off + 1L):(ix$off + ix$len)])
  if (is.null(im)) return(NULL)
  nc <- nrow(im); per <- ncol(im)
  idx <- as.vector(t(im))                            # code-major, language within

  # One legend record -> symbol + text, or NULL.
  rec <- function(k) {
    e <- ent(k)
    if (is.null(e)) return(NULL)
    w <- e$v; ll <- e$len
    if (!(w[1] == 0x82L || w[1] == 0x02L) || w[2] != 0x01L) return(NULL)
    for (i in 5:min(32L, ll - 3L)) {
      sl <- w[i]
      if (is.na(sl) || sl < 1L || sl > 16L || i + sl + 3L > ll) next
      if (w[i + sl] != 0x00L) next                   # the promised terminator
      if (sl > 1L && any(w[(i + 1L):(i + sl - 1L)] < 0x20L)) next   # printable
      tl <- w[i + sl + 1L] + 256L * w[i + sl + 2L]
      if (is.na(tl) || tl < 1L) next
      # the text must FIT the record (a dropped trailing NUL leaves it one short,
      # and a second appended string leaves room to spare)
      if (i + sl + 2L + tl > ll + 1L) next
      if (w[i + sl + 3L] < 0x20L) next               # text starts printable
      sym <- if (sl > 1L) raw[(e$off + i + 1L):(e$off + i + sl - 1L)] else raw(0)
      txt <- raw[(e$off + i + sl + 3L):(e$off + min(i + sl + 2L + tl, ll))]
      txt <- txt[txt != as.raw(0L)]
      return(list(sym = raw_to_latin1(sym), txt = raw_to_latin1(txt)))
    }
    NULL
  }
  recs <- lapply(idx, rec)
  pick <- function(k, j) {
    if (j > per) return(NA_character_)
    r <- recs[[per * (k - 1L) + j]]
    if (is.null(r)) NA_character_ else r$txt
  }
  sym <- vapply(seq_len(nc), function(k) {
    r <- recs[[per * (k - 1L) + 1L]]
    if (is.null(r)) NA_character_ else r$sym
  }, "")
  out <- tibble::tibble(
    code    = seq_len(nc),
    symbol  = sym,
    text_en = vapply(seq_len(nc), pick, "", 1L),
    text_fr = vapply(seq_len(nc), pick, "", 2L))
  if (all(is.na(out$text_en))) return(NULL)
  out
}

# Read the status tail of one page. Returns a list with `kind`:
#
#   "none"       the page carries no status tail (dense page, unrecognised
#                marker, or no bytes past the value run)
#   "status"     a `0xa` self-describing reason-code array; `codes` holds one
#                code per padded grid position when the header parses, and is
#                NULL otherwise
#   "unreadable" a tail is present but the index does not account for it
#   "mask"       decoded; `mask_bytes` holds the reconstructed 1-bit absent mask
#
# plus `nan_words` (8-byte mask words whose bytes are NaN-shaped, so one status
# bit may have been overwritten by the writer) with `nan_bits`, the 0-based mask
# bit each such word may have lost, `stale_words` (index bits addressing
# words past the mask that restate the mask, `ivt_status_stale()`) and
# `extra_words` (words past the mask that do not).
ivt_page_status <- function(raw, off, lay, size = NA_integer_, nvf = NULL) {
  none <- list(kind = "none", nan_words = 0L, extra_words = 0L, stale_words = 0L)
  n <- length(raw)
  b0 <- as.integer(raw[off + 1L])
  if (b0 < 0x80L) return(none)                    # dense variant: no tail at all
  b2 <- as.integer(raw[off + 3L]); b3 <- as.integer(raw[off + 4L])
  w <- bitwAnd(b0, 0x0FL); hi <- bitwAnd(b0, 0xF0L)
  if (!w %in% IVT_MARKER_WIDTHS) return(none)
  tr <- tryCatch(ivt_value_trailer(b0, b2, b3), error = function(e) NA_integer_)
  if (is.na(tr)) return(none)
  rb <- lay$rec_bytes
  # The value decode needs the same popcount; the caller passes it in so the
  # record is counted once per page rather than once per reader.
  if (is.null(nvf)) nvf <- ivt_f2_record_popcount(raw, off + 4L, rb)
  ts <- 4L + rb + tr + nvf * w                    # first byte past the value run
  if (is.na(size)) return(none)
  tl <- size - ts
  # `tl > 0` is required, not merely tolerated: a lineage that writes no tail at
  # all would otherwise read as "every absent cell is missing".
  if (tl <= 0L || off + ts + tl > n) return(none)
  bad <- list(kind = "unreadable", nan_words = 0L, extra_words = 0L,
              stale_words = 0L)
  if (tr <= 0L) return(bad)

  # THE INDEX IS THE WHOLE PRE-VALUE REGION, not a prefix of it: bits past the
  # last written word are simply zero. (Sizing it `rec_bytes / (8 * width)` --
  # exactly the words a full mask needs -- truncates the index on every page
  # that also carries the second block, and the length invariant then failed on
  # 6 of the 106 tables of the ledger it was first measured on.)
  reg <- as.integer(raw[off + 4L + rb + seq_len(tr)])
  sel <- ivt_bits_pairswap_all(reg)
  if (sum(sel) * w != tl) return(bad)
  wi <- which(sel) - 1L                           # 0-based word indices, ascending
  tail <- as.integer(raw[off + ts + seq_len(tl)])
  if (hi == 0xa0L) return(ivt_status_array(wi, tail, w, tr, lay))
  nw <- rb %/% w                                  # words the mask itself spans
  inmask <- wi < nw

  # 8-byte words whose bytes are NaN-shaped (exponent all ones): in some files
  # the writer forced their top mantissa bit, which is mask bit 52 of the word.
  # Only the MASK words count (the words past it are reported separately), and
  # only 8-byte ones: a 4-byte word is never altered (3,562 of 3,562 valued
  # cells at the float32 quiet bit read correctly corpus-wide). Whether THIS
  # file is affected is for the caller to measure against the stored values.
  nanb <- integer(0)
  if (w == 8L && any(inmask)) {
    m <- matrix(tail, nrow = 8L)[, inmask, drop = FALSE]
    nn <- bitwAnd(m[8L, ], 0x7FL) == 0x7FL & bitwAnd(m[7L, ], 0xF0L) == 0xF0L
    nanb <- wi[inmask][nn] * 64L + 52L
  }

  buf <- ivt_status_scatter(wi, tail, w, rb)
  # How far the mask SPEAKS -- which is the index's reach, not the last word the
  # page happens to write. A dropped word inside the index's span is the file
  # saying "no genuine zeros here" (so every absent cell there is missing); only
  # a word the index has no bit for is a cell the file could not classify. The
  # two are opposite in meaning and only the second is a gap, so `covered_bits`
  # measures the second. Corpus-wide the index always reaches the whole grid
  # (1,810,626 / 1,810,626 mask pages), so nothing is ever past it.
  cov_bits <- min(tr * 8L, nw) * w * 8L
  stale <- 0L
  if (!all(inmask))
    stale <- sum(ivt_status_stale(wi[!inmask],
                                  matrix(tail, nrow = w)[, !inmask, drop = FALSE],
                                  w, buf))
  list(kind = "mask", mask_bytes = buf, nan_words = length(nanb),
       nan_bits = nanb, extra_words = sum(!inmask) - stale, stale_words = stale,
       covered_bits = cov_bits)
}

# Which of the words the index addresses PAST the mask merely restate it. Such
# a word, at index `j`, is a 16-bit integer stored as a NUMBER in the page's
# value type -- a sign-extended int32, or a double -- and its 16 bits are a
# subset of the mask's own bytes `2j, 2j + 1`: an earlier copy of the mask from
# when the page's values (and so its tail words) were 16 bits wide, converted
# with the values and never cleared from the index. All 23,885 such words of the
# corpus pass; one that does not is something else and stays loud. `m` holds the
# words as columns of `w` bytes, `buf` is the rebuilt mask.
ivt_status_stale <- function(j, m, w, buf) {
  u <- if (w == 4L) {
    neg <- m[2L, ] >= 128L
    ifelse(m[3L, ] == m[4L, ] & m[3L, ] == ifelse(neg, 255L, 0L),
           m[1L, ] + 256L * m[2L, ], NA_integer_)
  } else if (w == 8L) {
    v <- readBin(as.raw(as.vector(m)), "double", ncol(m), size = 8L,
                 endian = "little")
    ok <- is.finite(v) & v == round(v) & v >= -32768 & v <= 32767
    v[!ok] <- NA
    as.integer((v + 65536) %% 65536)
  } else rep(NA_integer_, length(j))
  inside <- 2L * j + 2L <= length(buf)
  a <- rep(0L, length(j))
  a[inside] <- buf[2L * j[inside] + 1L] + 256L * buf[2L * j[inside] + 2L]
  !is.na(u) & inside & bitwAnd(u, bitwNot(a)) == 0L
}

# Scatter the written words back to the byte positions their index bits name,
# into a buffer of `nbytes` bytes. Words addressed past the end are dropped --
# the caller counts them (the words past the mask) or sizes the buffer to hold
# them (the status array). An unwritten word stays zero, which is the file's own
# statement about it, not a gap.
#
# A word is `w` bytes and the destinations are word-aligned, so the scatter is a
# column assignment on a `w`-row matrix rather than two index vectors as long as
# the written region.
ivt_status_scatter <- function(wi, tail, w, nbytes) {
  nw <- nbytes %/% w
  keep <- wi < nw
  buf <- matrix(0L, w, nw)
  if (any(keep))
    buf[, wi[keep] + 1L] <- matrix(tail, nrow = w)[, keep, drop = FALSE]
  c(as.vector(buf), integer(nbytes - nw * w))
}

# Decode a `0xa` self-describing status array. `codes` comes back with one code
# per padded grid position (`lay$grid$bit` order) at EVERY declared width; on a
# header this does not recognise the page is reported present-but-unread
# (`codes = NULL`) rather than guessed at. Interpreting the codes is the
# caller's job -- `IVT_STATUS_VOCAB` covers 1..3, and anything above that is
# counted and reported, never translated.
ivt_status_array <- function(wi, tail, w, tr, lay) {
  out <- list(kind = "status", nan_words = 0L, extra_words = 0L,
              stale_words = 0L, codes = NULL)
  blk <- ivt_status_scatter(wi, tail, w, (max(wi) + 1L) * w)
  if (length(blk) < 8L) return(out)
  form <- blk[1L]; wid <- blk[3L]
  if (!form %in% c(1L, 2L) || blk[2L] != 0x02L) return(out)
  a0 <- if (form == 1L) 5L else 7L                # 0-based start of the code array
  if (blk[a0 - 1L] != 0x01L || blk[a0] != wid) return(out)  # the `[01][W]` intro
  if (!wid %in% IVT_STATUS_WIDTHS) return(out)
  out$status_form <- form; out$status_width <- wid
  gb <- lay$grid$bit
  need <- (a0 * 8L + (max(gb) + 1L) * wid + 7L) %/% 8L      # bytes the array spans
  # The index's reach is the epistemic boundary here exactly as it is for the
  # mask: an unwritten word INSIDE it is the file declaring those cells code 0,
  # a cell past it is one the file gave no bit to classify. Corpus-wide the
  # index always reaches the whole array.
  if (need > tr * 8L * w) return(out)
  if (need > length(blk)) blk <- c(blk, integer(need - length(blk)))
  ca <- lay$grid$code                             # precomputed for the whole table
  if (is.null(ca)) ca <- ivt_status_code_addr(gb)
  ca <- ca[[as.character(wid)]]
  out$codes <- bitwAnd(bitwShiftR(blk[a0 + ca$byte + 1L], ca$sh), ca$mask)
  out
}

# Code widths the array declares. A page uses the narrowest that holds its
# largest code, so the width is a STORAGE choice and carries no meaning of its
# own -- one file mixes several.
IVT_STATUS_WIDTHS <- c(1L, 2L, 4L, 8L)

# Read bit positions `bit` (0-based, or a cell grid) of a reconstructed mask:
# MSB-first, and -- unlike the presence record and every codebook bitmap -- NOT
# byte-pair-swapped.
ivt_mask_bits <- function(bytes, bit) {
  a <- ivt_bit_addr(bit)
  bitwAnd(bitwShiftR(bytes[a$bidx], a$bsh), 1L) == 1L
}

# Where each grid cell's status code sits, at each declared width: the byte it
# starts in (0-based, from the array's own start) and the shift and mask that
# lift it out. Every width divides 8 and the array starts byte-aligned, so a
# code never straddles a byte -- one shift and one mask reads it, instead of one
# bit read per bit of the width. A function of the grid bits alone, so the
# layout carries the whole table (`ivt_layout()`) and no page recomputes it.
ivt_status_code_addr <- function(bit) {
  out <- lapply(IVT_STATUS_WIDTHS, function(w) {
    b <- bit * w
    list(byte = b %/% 8L, sh = 8L - w - b %% 8L, mask = bitwShiftL(1L, w) - 1L)
  })
  names(out) <- as.character(IVT_STATUS_WIDTHS)
  out
}

# The table-level cell-status summary that `read_ivt(missing = TRUE)` and the
# completed grid expose as `x$cell_status`: what the file DID about the
# zero-versus-missing distinction, as one inspectable record rather than a
# warning the user has to catch. `tally` is the per-page-class count the decode
# keeps, `legend` the file's `@698` declaration (NULL where it makes none) and
# `n_missing` the cells the read classified as missing.
#
# `verdict` is the one-line reading of the tally: a file whose every page
# carries a readable tail has classified every absent cell -- so "0 missing"
# there is a STATEMENT by the file (every absent cell declared zero), not a gap
# -- while a file with tail-less, unreadable or contradictory pages leaves
# their absences unclassified under `complete = FALSE` (published as zeros and
# counted under `complete = TRUE`).
ivt_cell_status <- function(tally, legend, n_missing) {
  if (is.null(tally)) return(NULL)
  g <- function(k) if (k %in% names(tally)) as.integer(tally[[k]]) else 0L
  pages <- c(mask = g("mask"), array = g("status"), none = g("none"),
             unreadable = g("unreadable"), contradictory = g("contradictory"))
  n_un <- pages[["none"]] + pages[["unreadable"]] + pages[["contradictory"]]
  read <- pages[["mask"]] + pages[["array"]]
  verdict <- if (read == 0L && n_un == 0L)
    "no page carries a cell-status tail"
  else if (n_un == 0L)
    sprintf(paste("every absent cell is classified by the file (%d page%s with",
                  "a status tail): %d missing, every other absence a declared zero"),
            read, if (read == 1L) "" else "s", as.integer(n_missing))
  else
    sprintf(paste("%d of %d page%s classify their absent cells (%d missing);",
                  "%d page%s carry no readable tail, so their absences are",
                  "unclassified"),
            read, read + n_un, if (read + n_un == 1L) "" else "s",
            as.integer(n_missing), n_un, if (n_un == 1L) "" else "s")
  list(
    pages = pages,
    n_missing = as.integer(n_missing),
    # the mask only separates zero from missing; a reason needs the array form
    reasons_stated = pages[["array"]] > 0L,
    legend = legend,
    nan_words = g("nan_words"),
    # the overwritten-bit test, in cells: a value stored where the bit says
    # zero / where it does not, absent cells that read zero unverifiably, and
    # how many of those `canivt.quieted_bit = "missing"` reported missing
    nan_forced = g("nan_forced"), nan_verified = g("nan_verified"),
    nan_open = g("nan_open"), nan_reassigned = g("nan_reassigned"),
    extra_words = g("extra"),
    stale_words = g("stale"),
    verdict = verdict)
}
