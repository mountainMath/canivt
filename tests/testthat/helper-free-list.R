# The header's first table (`@4` -> `@32`, 8-byte records) is the writer's FREE
# LIST: blocks no directory refers to any more (markers.md B.1). The package
# never reads it -- a free block's bytes are stale by definition -- so its
# reader lives here, for the self-check that no live directory is listed in it.
ivt_free_blocks <- function(raw) {
  n <- length(raw)
  if (n < 24L) return(NULL)
  off <- rd_u32(raw, 4L)
  cnt <- rd_u16(raw, 8L)
  rec <- rd_u16(raw, 10L)
  if (is.na(off) || is.na(cnt) || is.na(rec) || rec != 8L || cnt < 1L ||
      off < 24 || off + cnt * rec > n) return(NULL)
  ix <- rep(off + 8 * (seq_len(cnt) - 1L), each = 8L) + 1:8
  b <- matrix(as.numeric(raw[ix]), nrow = 8L)
  o <- b[1L, ] + 256 * b[2L, ] + 65536 * b[3L, ] + 16777216 * b[4L, ]
  keep <- o > 0
  cbind(off = o[keep], len = (b[5L, ] + 256 * b[6L, ])[keep])
}
