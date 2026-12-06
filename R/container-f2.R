# The page directory's entries and the page-marker byte model.
#
# The page directory (`ivt_page_dir()`, slots.R) is one table of 8-byte records
# `[u32 page_offset][u16 used][u16 allocated]`; a page is
# `[4-byte marker][presence record][index][value run][cell-status tail]`
# (decode.R, status.R). Which entry holds which coordinates is the layout's
# business (`ivt_layout()`), never a fixed geographies-per-page.

# A family-2 page marker is `[b0] 01 [b2] [b3]` where b0's high nibble is 0x8 or
# 0xa (the plain vs 0xFF-run variants, as in family 1) and its low nibble is the
# value-width code (2/4/8). Markers seen in 98-10-0023: 88 01 20 08, a8 01 41 08,
# a2 01 03 09.
#
# The fourth byte `b3` ENCODES the size of an auxiliary head block between the
# trailer and the dense value run: `32 * (b3 - 8)` bytes (see
# `ivt_value_trailer()`, decode.R). `0x08`/`0x09` are the modern values (no
# head / the 32-byte block formerly attributed to the 0xa2 marker); the 2006
# census vintage (97-563-XCB2006072) uses `0x0a`/`0x0c` (64/128-byte heads,
# whose pages also append per-(geo, outer-dim) suppression-mask records AFTER
# the value run -- see ivt-format.md, "The page").
#
# A ZERO high nibble is the DENSE page variant (the 1991 profile tables
# 98F0172X / 95F0170X): `[b0] 01 [u16 count]` followed immediately by `count`
# little-endian values, one per in-page grid position in grid order (absent
# cells stored as literal zeros; `count` may exceed the grid for zero padding).
# No presence record, no trailer, no head -- bytes 3-4 are the value COUNT, not
# b2/b3, so the whole-marker test cannot constrain them beyond count > 0.
# The marker byte model, single-sourced: b0's LOW nibble is the value-width
# code (int16 / int32 / float64), its HIGH nibble the page variant -- 0x8
# plain, 0xa the 0xFF-run/mask-tail variant, 0x0 the dense variant. The sets
# below are DERIVED from that decomposition, and `ivt_value_trailer()`
# (decode.R) validates the same nibbles, so the two can never drift.
IVT_MARKER_WIDTHS <- c(2L, 4L, 8L)
ivt_f2_marker_b0 <- as.integer(outer(IVT_MARKER_WIDTHS, c(0x80L, 0xa0L), "+"))
ivt_f2_marker_b0_dense <- IVT_MARKER_WIDTHS
# The head is a contiguous run of 32-byte blocks, so this is the observed span:
# `0x0f` (224 bytes) is the JODI oil tables' int16 pages, whose status tail
# needs that many index bits (ivt-format.md, "The cell-status block").
ivt_f2_marker_b3 <- 0x08L:0x0fL
# Whole-marker test at a 0-based page offset.
ivt_f2_is_marker <- function(raw, off) {
  b0 <- as.integer(raw[off + 1L])
  if (as.integer(raw[off + 2L]) != 0x01L) return(FALSE)
  if (b0 %in% ivt_f2_marker_b0_dense) return(rd_u16(raw, off + 2L) > 0L)
  b0 %in% ivt_f2_marker_b0 && as.integer(raw[off + 4L]) %in% ivt_f2_marker_b3
}

# The per-page value parameters (value width, trailer, value-run start) are
# derived structurally from the marker in `ivt_value_trailer()` (decode.R): the
# low nibble is the width code, the high nibble selects the pad formula. The
# former hard-coded six-marker trailer table lived here; the formula reproduces
# it exactly.

# Read + validate the 8-byte page-directory entry at 0-based offset `o`:
# `[u32 off][u16 used][u16 allocated]`, both sizes positive, used <= allocated,
# the offset in range. Returns list(off, size, marker) -- `size` the USED size
# (the extent the decoder checks a page against), `marker` telling whether
# `off` points at a page marker, which callers that must distinguish "invalid
# entry" from "valid entry at an undecodable page" (`ivt_decode()`'s loud skip)
# check separately -- or NULL when the entry does not validate.
#
# The two sizes are equal on most files (the writer allocates what it uses),
# which is why they were long read as "[size][size], agreeing". They are the
# same `[used][allocated]` pair as every other directory's entries
# (`ivt_slot_dir()`): the `02` generation, the UCR survey crosstabs (16-32 bytes
# of slack) and the Business Register establishment counts (up to 6,736 bytes --
# a page rewritten shorter keeps its block) all write used < allocated. A bound
# on the slack (256 bytes until 2026-12-06) dropped every page past it WITHOUT A
# WORD: an entry that failed here read as an unwritten one. Only used >
# allocated is not an entry, and the decode walk reports a written entry that
# fails (`ivt_dir_entry_written()`, `canivt_dir_entry_rejected`).
ivt_dir_entry <- function(raw, o, n = length(raw)) {
  if (o + 8L > n) return(NULL)
  off <- rd_u32(raw, o)
  s1 <- rd_u16(raw, o + 4L); s2 <- rd_u16(raw, o + 6L)
  if (is.na(off) || s1 <= 0L || s2 <= 0L || off < 1L || off + 4L > n) return(NULL)
  if (s1 > s2) return(NULL)
  list(off = off, size = s1, marker = ivt_f2_is_marker(raw, off))
}

# Is the entry at `o` WRITTEN -- any of its eight bytes non-zero? An unwritten
# entry is an absence (a window the file holds no page for); a written one that
# `ivt_dir_entry()` rejects is a page the reader cannot reach, and is counted.
ivt_dir_entry_written <- function(raw, o, n = length(raw))
  o + 8L <= n && any(raw[o + 1:8] != as.raw(0L))
