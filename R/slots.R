#' The header's slot table: where every section of the file is
#'
#' The file header is two self-described tables. Bytes 4..23 declare them:
#'
#' ```
#' @@4   u32  offset of table 1                     (32)
#' @@8   u16  its entry count, u16 its record size  (64 x 8)
#' @@12  u32  offset of table 2                     (544)
#' @@16  u16  its entry count, u16 its record size  (32 x 14)
#' @@20  u32  directory chunk size, in entries      (4096)
#' ```
#'
#' Table 1 is the **free list**: up to 64 `[u32 off][u16 len][u16 0]` entries,
#' each a block the writer released and no directory refers to any more
#' (`ivt_free_blocks()`). It is NOT a set of pointers to live blocks. Its
#' entries 0, 1 and 2 were long read as "descriptor pointer `@32`" and "title
#' pointers `@40` / `@48`": a freshly written file frees an early copy of its
#' table record (and, on the older exports, of its two title strings) first, so
#' those entries usually hold blocks that look right -- and on a file edited
#' further they hold whatever was released next. Measured over the corpus
#' (2026-12-03): no free block is referenced by any directory; 144 files hold a
#' freed copy of the table record that differs from the live one in the same
#' single byte; and the header, the directories, the blocks they list and the
#' free blocks tile each file exactly, with no overlap -- the one remainder
#' being a zeroed 32,768-byte directory chunk on 44 files whose page directory
#' is chunked. Nothing may be read through this table.
#'
#' Table 2 is the **slot table**: one 14-byte record per section of the file,
#' `[u32 ptr][u32 alloc][u32 n][u16 chunked]`. `n` is how many 8-byte
#' `[u32 off][u16 used][u16 allocated]` entries the section's directory holds,
#' `alloc` is `nextpow2(n)` (never below 2), and `chunked` says how `ptr` is to be read:
#'
#' * `chunked == 0` -- `ptr` is the directory itself;
#' * `chunked == 1` -- the directory is longer than one chunk (`n > 4096`), and
#'   `ptr` addresses a table of u32 chunk offsets, one per 4096 entries.
#'
#' The slots have fixed roles (`IVT_SLOT_*` below): the master directory, the
#' PAGE DIRECTORY, the presentation blocks, the two legends, and one slot per
#' dimension. Nothing here is searched for: the page directory is where slot 1
#' says it is and exactly as long as slot 1 says, and a slot that does not read
#' as a slot record is an unsupported file, not something to recover by scanning.
#'
#' Every corpus file agrees with every statement above (192 / 192, 2026-12-03).
#' The single-field reads this replaces -- "`@558` holds the low 16 bits of the
#' directory offset", "`@552` is a geography field count" -- were this record
#' read one field at a time.
#'
#' @keywords internal
#' @noRd
NULL

IVT_HDR_FREE_TABLE <- 4L     # u32 offset, then u16 count + u16 record size
IVT_HDR_SLOT_TABLE <- 12L    # u32 offset, then u16 count + u16 record size
IVT_HDR_DIR_CHUNK  <- 20L    # u32 directory chunk size, in entries
IVT_SLOT_REC       <- 14L    # the slot record size this reader understands

# The free list as the header declares it: an (off, len) matrix of the released
# blocks, or NULL when the header does not declare a table of 8-byte records.
# For accounting only (byte coverage, the self-checks) -- a free block's bytes
# are stale by definition and no reader may follow one.
ivt_free_blocks <- function(raw) {
  n <- length(raw)
  if (n < 24L) return(NULL)
  off <- rd_u32(raw, IVT_HDR_FREE_TABLE)
  cnt <- rd_u16(raw, IVT_HDR_FREE_TABLE + 4L)
  rec <- rd_u16(raw, IVT_HDR_FREE_TABLE + 6L)
  if (is.na(off) || is.na(cnt) || is.na(rec) || rec != 8L || cnt < 1L ||
      off < 24 || off + cnt * rec > n) return(NULL)
  ix <- rep(off + 8 * (seq_len(cnt) - 1L), each = 8L) + 1:8
  b <- matrix(as.numeric(raw[ix]), nrow = 8L)
  o <- b[1L, ] + 256 * b[2L, ] + 65536 * b[3L, ] + 16777216 * b[4L, ]
  keep <- o > 0
  cbind(off = o[keep], len = (b[5L, ] + 256 * b[6L, ])[keep])
}

# Slot roles (0-based slot numbers).
IVT_SLOT_MASTER  <- 0L       # the master (whole-file section) directory
IVT_SLOT_PAGES   <- 1L       # the page directory
IVT_SLOT_VIEW    <- 2L       # presentation blocks (display order; not data)
IVT_SLOT_STATUS  <- 11L      # the cell-status legend
IVT_SLOT_DQF     <- 12L      # the data-quality-flag legend
IVT_SLOT_DIM0    <- 20L      # dimension 1; dimension k is slot 19 + k

# The slot table's own declaration: list(off, count, rec, chunk), or NULL when
# the header does not declare a table of 14-byte records that fits the file.
ivt_slot_table <- function(raw) {
  n <- length(raw)
  if (n < 24L) return(NULL)
  off <- rd_u32(raw, IVT_HDR_SLOT_TABLE)
  cnt <- rd_u16(raw, IVT_HDR_SLOT_TABLE + 4L)
  rec <- rd_u16(raw, IVT_HDR_SLOT_TABLE + 6L)
  chunk <- rd_u32(raw, IVT_HDR_DIR_CHUNK)
  if (is.na(off) || is.na(cnt) || is.na(rec) || is.na(chunk)) return(NULL)
  if (rec != IVT_SLOT_REC || cnt < IVT_SLOT_DIM0 + 1L || off < 24 ||
      off + cnt * rec > n || chunk < 1 || chunk > 1e6) return(NULL)
  list(off = as.integer(off), count = as.integer(cnt), rec = as.integer(rec),
       chunk = as.integer(chunk))
}

# Byte offset of slot `i`'s record (0-based slot number), or NA.
ivt_slot_offset <- function(raw, i) {
  st <- ivt_slot_table(raw)
  if (is.null(st) || i < 0L || i >= st$count) return(NA_integer_)
  st$off + as.integer(i) * st$rec
}

# Slot `i` as the record it is: list(slot, ptr, alloc, n, chunked), or NULL for
# an empty slot or one whose fields contradict each other. The self-check is the
# record's own redundancy -- `alloc == max(2, nextpow2(n))` and `chunked` exactly when
# the directory outgrows one chunk -- so a pointer that means something else on
# an unknown layout is refused rather than followed.
ivt_slot <- function(raw, i) {
  st <- ivt_slot_table(raw)
  if (is.null(st) || i < 0L || i >= st$count) return(NULL)
  o <- st$off + as.integer(i) * st$rec
  ptr <- rd_u32(raw, o); alloc <- rd_u32(raw, o + 4L); n <- rd_u32(raw, o + 8L)
  chunked <- rd_u16(raw, o + 12L)
  if (is.na(ptr) || is.na(n) || is.na(alloc) || is.na(chunked)) return(NULL)
  if (ptr < 1 || n < 1 || ptr >= length(raw)) return(NULL)
  if (alloc != max(2L, ivt_f2_nextpow2(n)) || n > .Machine$integer.max %/% 8L)
    return(NULL)
  if (!chunked %in% 0:1 || (chunked == 1L) != (n > st$chunk)) return(NULL)
  list(slot = as.integer(i), ptr = ptr, alloc = alloc, n = as.integer(n),
       chunked = chunked == 1L, chunk = st$chunk)
}

# Where slot `i`'s directory chunks start: a vector of byte offsets, one per
# chunk of `chunk` entries (length 1 for an unchunked directory). NULL when a
# chunk lies outside the file.
ivt_slot_chunks <- function(raw, sl) {
  if (is.null(sl)) return(NULL)
  n <- length(raw)
  if (!sl$chunked) {
    if (sl$ptr + 8 * sl$n > n) return(NULL)
    return(sl$ptr)
  }
  nc <- (sl$n - 1L) %/% sl$chunk + 1L
  if (sl$ptr + 4 * nc > n) return(NULL)
  ch <- vapply(seq_len(nc) - 1L, function(c) rd_u32(raw, sl$ptr + 4L * c),
               numeric(1))
  last <- sl$n - (nc - 1L) * sl$chunk
  if (anyNA(ch) || any(ch < 1) || any(ch[-nc] + 8 * sl$chunk > n) ||
      ch[nc] + 8 * last > n) return(NULL)
  ch
}

# Byte offset of every entry of slot `i`'s directory, in entry order.
ivt_slot_entry_offsets <- function(raw, sl) {
  ch <- ivt_slot_chunks(raw, sl)
  if (is.null(ch)) return(NULL)
  k <- seq_len(sl$n) - 1L
  ch[k %/% sl$chunk + 1L] + 8 * (k %% sl$chunk)
}

# Slot `i`'s directory, POSITIONALLY: an `n x 3` matrix (off, len, alloc) with
# one row per declared entry, unwritten entries as zero rows. Entry numbers are
# what the file's own indices refer to (a field's chunk list, a legend's code
# index), so nothing may be dropped or compacted here. NULL when the slot does
# not resolve or an entry cannot be a block of this file.
ivt_slot_dir <- function(raw, i)
  ivt_memo(raw, paste0("slot_dir_", i), function() ivt_slot_dir_impl(raw, i))

ivt_slot_dir_impl <- function(raw, i) {
  sl <- ivt_slot(raw, i)
  eo <- ivt_slot_entry_offsets(raw, sl)
  if (is.null(eo)) return(NULL)
  n <- length(raw)
  # one vectorised read of the 8-byte records
  ix <- rep(eo, each = 8L) + 1:8
  b <- matrix(as.numeric(raw[ix]), nrow = 8L)
  off <- b[1L, ] + 256 * b[2L, ] + 65536 * b[3L, ] + 16777216 * b[4L, ]
  len <- b[5L, ] + 256 * b[6L, ]
  alloc <- b[7L, ] + 256 * b[8L, ]
  blank <- off == 0 & len == 0
  if (any(!blank & (off < 1 | len < 1 | off + len > n | alloc < len)))
    return(NULL)
  cbind(off = off, len = len, alloc = alloc)
}

# The page directory, as slot 1 declares it: list(base, n), or NULL.
#
# `base` is the byte offset of entry 0 and `n` the number of entry slots the
# file allocated -- the bound of every directory walk. A chunked directory is
# usable through `base + 8 * k` only when its chunks are written back to back,
# which is how every corpus file writes them; one that is not would need
# per-chunk addressing the decoder does not do, so it is refused here.
ivt_page_dir <- function(raw)
  ivt_memo(raw, "page_dir", function() {
    sl <- ivt_slot(raw, IVT_SLOT_PAGES)
    ch <- ivt_slot_chunks(raw, sl)
    if (is.null(ch)) return(NULL)
    if (length(ch) > 1L && any(diff(ch) != 8 * sl$chunk)) return(NULL)
    if (ch[1L] < 1024 || ch[1L] > .Machine$integer.max) return(NULL)
    list(base = as.integer(ch[1L]), n = sl$n)
  })
