#' A dimension's block directory
#'
#' Dimension `k`'s directory is slot `19 + k` of the header slot table
#' (`slots.R`): a list of 8-byte `[u32 off][u16 used][u16 allocated]` entries
#' naming that dimension's complete codebook in LOGICAL order -- its field
#' dictionary, the `Code` column, member ordinals, the doubled-name marker
#' block, the EN and FR member-label blocks, then that dimension's footnotes
#' (EN/FR pairs).
#'
#' TWO THINGS THIS DIRECTORY IS NOT (both have bitten a decode):
#'
#'  - **Its entry count is a BLOCK count, NOT the member count.** The members
#'    live *inside* one or two of the blocks; the rest are member-count
#'    independent. ucr2.2_3-2006: Offence 24 entries / 30 members, Geography
#'    12 / 1, Year 4 / 1. The member count comes from the descriptor and the
#'    `Code` column, never from here.
#'  - **A dimension's blocks are individually addressed, NOT one contiguous
#'    region.** They are non-adjacent and INTERLEAVED across dimensions, so a
#'    dimension's codebook is the exact SET of its blocks -- never treat
#'    `[min off, max off+len)` as one dimension's byte range.
#'
#' @keywords internal
#' @noRd
NULL

# A slot's directory with its unwritten entries dropped: the (off, len) matrix
# of the blocks it lists, in entry order, or NULL when the slot does not
# resolve or lists nothing. For readers that walk a directory's blocks by
# content; a reader that addresses entries BY NUMBER (a field's chunk list, a
# legend's code index) must use `ivt_slot_dir()`, which keeps the positions.
ivt_slot_blocks <- function(raw, i)
  ivt_memo(raw, paste0("slot_blocks_", i), function() {
    d <- ivt_slot_dir(raw, i)
    if (is.null(d)) return(NULL)
    d <- d[d[, "off"] > 0, c("off", "len"), drop = FALSE]
    if (nrow(d)) d else NULL
  })

# Dimension k's block directory (see the header of this file), or NULL.
ivt_f2_dim_dir <- function(raw, k) {
  if (is.na(k) || k < 1L) return(NULL)
  ivt_slot_blocks(raw, IVT_SLOT_DIM0 + as.integer(k) - 1L)
}

# Which of a dimension's two member-label blocks is English, decided by a
# STRUCTURAL marker rather than by scoring the text. Every data dimension carries
# a dictionary/schema block (`81 02 <nfields> 00` ...) that names its columns --
# `Code`, `English Desc`, `Desc Francais`/`Desc fran` (1991), `_Description`,
# `_ItemNotes2` -- and the member-label blocks are laid down in that schema order.
# So the language of the two blocks is fixed by whether `English Desc` precedes
# `Desc Fran...` in the schema (it does on every validated table). Returns TRUE
# (English block first), FALSE (French first), or NA when no schema block is
# found (the caller then falls back to `ivt_f2_frscore()`).
ivt_f2_dim_dict_en_first <- function(raw, dir) {
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; ln <- dir[r, "len"]
    if (ln < 12L || ln > 400L || off + ln > length(raw)) next
    if (as.integer(raw[off + 1L]) != 0x81L) next
    txt <- raw_to_latin1(raw[(off + 1L):(off + ln)])
    # case-insensitive: 98-10-* store "Desc Francais", 1991 "Desc fran"
    ie <- regexpr("English Desc", txt, ignore.case = TRUE)
    ifr <- regexpr("Desc Fran", txt, ignore.case = TRUE)
    if (ie > 0L && ifr > 0L) return(ie < ifr)
  }
  # The survey generations' dictionary uses different field vocabularies --
  # "Label" (EN) / "Etiquette" (FR) (00060117's Quantifier, stored in a schema
  # CONTINUATION block without the `81 02` tag), or the single-letter fields
  # "E" / "F" right after "Code" (tb611996's dimensions: Pascal records
  # `01 45` / `01 46` inside the `.. 22 00` schema block) -- so this second
  # pass scans every short entry and drops the tag gate. Same structural rule:
  # the language of the two member-label blocks is the dictionary's field order.
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; ln <- dir[r, "len"]
    if (ln < 12L || ln > 400L || off + ln > length(raw)) next
    win <- raw[(off + 1L):(off + ln)]
    txt <- raw_to_latin1(win)
    ie <- regexpr("\\bLabel\\b", txt)
    ifr <- regexpr("\\bEtiquette\\b", txt, ignore.case = TRUE)
    if (ie > 0L && ifr > 0L) return(ie < ifr)
    # PRSIC1dec1999's "English Label" / "Etiquette" pair: the EN field name is
    # immediately followed by binary bytes that decode to word chars ("English
    # Labelco", "...nd"), breaking the `\bLabel\b` trailing boundary above, so
    # anchor on the "English Label" phrase (leading boundary only).
    ie <- regexpr("English Label", txt)
    ifr <- regexpr("\\bEtiquette\\b", txt, ignore.case = TRUE)
    if (ie > 0L && ifr > 0L) return(ie < ifr)
    ie <- regexpr("Description_E", txt)                # 00060208-style field pair
    ifr <- regexpr("Description_F", txt)
    if (ie > 0L && ifr > 0L) return(ie < ifr)
    # EMPLOY1-style "Desc" / "Descf" pair ("_Description" has no word boundary
    # before "Desc", so it cannot shadow the standalone field name)
    ie <- regexpr("\\bDesc\\b", txt)
    ifr <- regexpr("\\bDescf\\b", txt)
    if (ie > 0L && ifr > 0L) return(ie < ifr)
    # the remaining survey-generation vocabularies live inside a tagged
    # `81 02 <n> 00 22 00` schema block; the tag gate keeps member-label text
    # (a language-of-instruction dimension's "English"/"French" members, say)
    # from ever matching these looser word pairs
    if (ln >= 8L && win[1] == as.raw(0x81) && win[2] == as.raw(0x02) &&
        win[5] == as.raw(0x22) && win[6] == as.raw(0x00)) {
      # the `04`-gen "Description" / "Description_FRA" pair (LFHR/agriculture/
      # justice: h2530002, table_5_c/_6_c, 00040200/07/31, ucr2.2). Leading
      # boundary only: the field-struct bytes after a name can decode to word
      # chars ("Descriptionarge" -- the "English Labelco" phenomenon above), so
      # a trailing `\b` misses bled names. The lookbehind excludes the sparse
      # "_Description" notes field; the English position is any occurrence that
      # is not the "Description_FRA" field itself.
      ifr <- regexpr("Description_FRA", txt)
      if (ifr > 0L) {
        starts <- gregexpr("(?<![_A-Za-z])Description", txt, perl = TRUE)[[1L]]
        en_pos <- setdiff(starts[starts > 0L], ifr)
        if (length(en_pos)) return(min(en_pos) < ifr)
      }
      # the accs justice-survey "English" / "French" | "Francais" pair
      # (leading-boundary only, bleed-tolerant as above)
      ie <- regexpr("(?<![A-Za-z])English", txt, perl = TRUE)
      ifr <- regexpr("(?<![A-Za-z])(French|Fran[\u00e7c]ais)", txt, perl = TRUE)
      if (ie > 0L && ifr > 0L) return(ie < ifr)
      # the single-letter E/F fields (the Pascal pair `01 45`/`01 46` is too
      # short to trust outside the tagged block)
      pe <- grepRaw(as.raw(c(0x01, 0x45)), win, fixed = TRUE)
      pf <- grepRaw(as.raw(c(0x01, 0x46)), win, fixed = TRUE)
      if (length(pe) && length(pf)) return(pe[1] < pf[1])
    }
  }
  NA
}

# The dimension name embedded in a "Total - <name>" member label (the first
# member of a dimension is almost always "Total - <dimension name>", in whichever
# language the block is). A fallback for the FRENCH dimension name where the
# identity text has no "Liste de variables" line (ivt_f2_vl_names() in
# read-f2.R) or it does not pair. Its wording can differ from the list's
# (98-10-0644: "Âge" vs "Âge et la première langue officielle parlée (10)"),
# so the list wins where it pairs. Returns NA when the first
# member is not a "Total - ..." label (e.g. the Statistics dimension, whose first
# member is "Number of private households" / "Nombre de menages prives").
ivt_f2_total_name <- function(labels) {
  if (!length(labels) || is.na(labels[1])) return(NA_character_)
  m <- regmatches(labels[1],
                  regexec("^\\s*Total\\s*[-\u2013\u2014]\\s*(.+?)\\s*$", labels[1]))[[1]]
  if (length(m) >= 2L && nzchar(trimws(m[2]))) trimws(m[2]) else NA_character_
}

# English AND French member labels for one data dimension, read positionally from
# its slot directory. The directory lists (among framing/separator entries) the
# dimension's doubled-name marker block followed by the two member-label blocks in
# dictionary-schema order (English Desc then Desc Francais). We take the first two
# clean member-array entries after the marker (each candidate's trailing `count`
# records; the block can carry a couple of leading framing bytes the Pascal scan
# misreads as records, e.g. 98-10-0077's Ages), then assign languages by the
# schema (`ivt_f2_dim_dict_en_first()`) -- a structural marker, not a content
# guess. `ivt_f2_frscore()` is used only when the schema block is absent (then a
# loud fallback fires). The marker entry is matched to the dimension NAME (prefix
# match), so a directory that belongs to something else on an unknown layout
# yields NULL rather than wrong labels. Returns `list(en, fr, name_fr)` (labels
# untrimmed, as stored; `fr`/`name_fr` NULL/NA when only one block is present) or
# NULL.
ivt_f2_dim_dir_label1 <- function(raw, dim, dir) {
  nm <- dim$name
  if (is.null(nm) || is.na(nm) || !nzchar(nm)) return(NULL)
  # delegate to the unified per-dimension member reader (dim-members.R): it collects
  # the clean member-value runs, isolates the ordinal (Code) run, and assigns the two
  # label runs EN/FR by the dictionary schema order -- the same logic this function
  # used to carry inline, now shared with the geography read. Repackage its tibble as
  # the historical `list(en, fr, name_fr)` the label consumers expect.
  m <- ivt_f2_dim_members_from_dir(raw, dim, dir, include_notes = FALSE)
  if (is.null(m) || is.null(m[["label_en"]])) return(NULL)
  # the per-member `_Description` prose (the indicator definition on the facet /
  # quantity dimension of the 02-gen survey tables); NULL on dimensions that carry none.
  sk <- ivt_f2_dim_slot_keep(dim, as.integer(dim$count))
  desc <- ivt_f2_dim_prose_texts(raw, dir, sk$n)
  if (!is.null(desc) && !is.null(sk$keep) && length(desc$en) == sk$n)
    desc <- list(en = desc$en[sk$keep], fr = desc$fr[sk$keep])
  list(en = m[["label_en"]],
       fr = m[["label_fr"]],                         # NULL when the column is absent
       name_fr = attr(m, "name_fr", exact = TRUE),
       desc_en = if (!is.null(desc)) desc$en else NULL,
       desc_fr = if (!is.null(desc)) desc$fr else NULL)
}

# Walk a dimension slot directory's entries for candidate member arrays of
# exactly `cnt` records, calling `accept(t)` on each candidate's values and
# collecting up to `max_keep` accepted results (in directory order). Shared by
# the label and ordinal readers, which differ only in the rows they walk and
# the predicate they accept with.
#
# Values are read STRICT-FIRST: the byte-exact entry parse
# (`ivt_f2_dir_entry_members()`, with the power-of-two slot padding trimmed
# back to `cnt`) supplies them whenever the entry carries a value-block
# framing -- the Pascal run-scanner can misread leading framing bytes as
# records (98-10-0077's Ages) and fragments dense blocks, so it is only the
# fallback. The scanner path keeps its established shape: the largest block of
# cnt..cnt+8 records, sliced to the trailing `cnt`.
#
# `slots` is the dimension's DECLARED used-slot positions
# (`ivt_f2_dim_slot_declared()`), when it has any. An array can be written one
# record per allocated SLOT rather than one per member, leaving the unallocated
# slots empty: `Table_6_c-2009`'s 225 offences occupy slots 1..107 and 109..226
# of 256, and its EN and FR label arrays are 256 long with NAs at slot 108 and
# at 227..256. The trailing-NA trim below cannot recover that -- the hole is
# INTERIOR -- so the run was rejected and the labels fell through to the ordinal
# array (members read "1", "2", "3", ...). Selecting `v[slots]` is exact and
# metadata-driven: it is accepted only when the non-NA positions are precisely
# the declared slots, so a coincidentally long array cannot pass.
ivt_f2_dir_member_arrays <- function(raw, dir, cnt, rows, accept,
                                     max_keep = .Machine$integer.max,
                                     slots = NULL) {
  if (!is.null(slots) && (length(slots) != cnt || anyNA(slots))) slots <- NULL
  out <- list()
  for (r in rows) {
    len <- dir[r, "len"]
    if (len <= 8L || len < cnt + 4L) next          # separators / tiny framing
    # footnote / note TEXT blobs (`[01 01][u16 len-4][01]<latin1, no NUL>`) reuse
    # the plain-array tag and can shed prose fragments that pass as a short
    # member run (00060123's 2-member ANNUAL grabbed two footnote halves) --
    # the same structural recognizer the geography attribute walk uses
    if (ivt_f2_dir_is_text_block(raw, dir[r, "off"], len)) next
    t <- NULL
    e <- tryCatch(ivt_f2_dir_entry_members(raw, dir[r, "off"], len),
                  error = function(e) NULL)
    if (!is.null(e)) {
      v <- e$values
      if (!e$dense && length(v) > cnt && all(is.na(v[(cnt + 1L):length(v)])))
        v <- v[seq_len(cnt)]                       # pow-2 slot padding
      if (length(v) == cnt && !anyNA(v)) t <- v
      # slot-addressed array: one record per allocated slot, empty at the rest
      else if (!is.null(slots) && length(v) >= slots[cnt] &&
               identical(which(!is.na(v)), slots)) t <- v[slots]
    }
    if (is.null(t)) {                              # run-scanner fallback
      win <- raw[(dir[r, "off"] + 1L):min(length(raw), dir[r, "off"] + len)]
      b <- ivt_find_member_blocks(win, 0L, min_records = 1L)
      if (!length(b)) next
      sz <- vapply(b, function(x) length(x$texts), 1L)
      bi <- which(sz >= cnt & sz <= cnt + 8L)      # + slack for leading framing
      if (!length(bi)) next
      tt <- b[[bi[length(bi)]]]$texts
      t <- tt[(length(tt) - cnt + 1L):length(tt)]  # trailing `cnt` records
    }
    v <- accept(t)
    if (is.null(v)) next
    out[[length(out) + 1L]] <- v
    if (length(out) >= max_keep) break
  }
  out
}

# Language order of a dimension's two member-label blocks when the dictionary
# schema block is absent: decided by content score (`ivt_f2_pick_en()`), loudly
# -- the schema order (English Desc before Desc Francais) is the primary read.
# This is the LOUD counterpart to the geography paths' SILENT primary use of the
# same score: here a schema order exists to prefer, so content scoring is a
# fallback and warns; there block order genuinely varies per group, so it is the
# correct primary read (the philosophy is stated once at `ivt_f2_pick_en()`).
ivt_f2_label_lang_fallback <- function(nm, a, b) {
  en_first <- ivt_f2_pick_en(a, b)$en_first
  ivt_fallback(paste(
    "Dimension {.val {nm}} carries no English Desc/Desc Fran schema block;",
    "its English vs French label blocks were told apart by content score,",
    "not the schema order."))
  en_first
}

# Index of the directory entry holding a dimension's doubled-name marker block.
# Identified STRUCTURALLY: within a slot directory already validated by index +
# `n_entries`, the marker is the entry that OPENS with `81 02 02 00` and carries a
# printable name. Across the whole corpus there is never more than one such entry
# per directory (152 of 155 dimension directories have exactly one; the other 3 --
# the ord-08035 custom export -- have none, exactly where the descriptor name also
# fails to recover), so the marker resolves WITHOUT the descriptor name. That
# demotes the descriptor-name recovery (since deleted) from load-bearing
# to a mere cross-check for label reads: a dimension whose name is misread still
# gets its labels as long as its slot directory carries the (unique) named marker.
# Some directories also carry a small (len ~16) `81 02 02 00` stub with no name --
# excluded because it yields no printable run. The descriptor name is kept only to
# disambiguate the (never-yet-observed) case of >1 named marker in one directory --
# prefix-matched, or a verbatim >=8-char hit for the SHORT/LONG cro name pair
# ("Characteristics" / "Selected Characteristics"). 0 when no named marker exists
# -- the caller then treats the directory as not resolving this dimension.
# The 2016 custom-extract lineage (CRO0163850 / CRO0166131) frames its
# per-dimension name marker with sub-code `81 02 01 00` (not `02`), storing the
# name TWICE as `<display name>[01 .. 32]<full description>` -- a short display
# label, then a `0x32`-tagged separator, then the long description. Locate that
# entry in a slot directory and return list(row, name = the display label), or
# NULL. The `0x32`-before-the-second-copy signature is required so this cannot
# match a one-field schema block (`81 02 01 00` "Code" ...): a genuine name
# marker always carries the doubled name. Used only as a fallback where the
# standard `81 02 02 00` marker is absent, so the validated `02` corpus is
# untouched.
ivt_f2_dir_name_marker01 <- function(raw, dir) {
  n <- length(raw)
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 20L || len > 4000L || off < 0L || off + len > n) next
    b <- as.integer(raw[(off + 1L):(off + 4L)])
    if (!(b[1L] == 0x81L && b[2L] == 0x02L && b[3L] == 0x01L && b[4L] == 0x00L)) next
    seg <- as.integer(raw[(off + 1L):(off + len)])
    pr <- seg >= 32L & seg <= 126L
    rl <- rle(pr); ends <- cumsum(rl$lengths); starts <- ends - rl$lengths + 1L
    runs <- which(rl$values & rl$lengths >= 3L)
    if (length(runs) < 2L) next                        # need the name + its copy
    e1 <- ends[runs[1L]]                               # last byte of the display name
    s2 <- starts[runs[2L]]                             # first byte of the copy
    if (s2 > e1 + 6L) next                             # the copy follows closely
    # the separator between the two names starts 0x01 and ends in the 0x32 copy
    # tag; 0x32 is itself printable ('2'), so it merges onto the copy's run --
    # the separator therefore runs from just past name1 up to and INCLUDING s2.
    sep <- seg[(e1 + 1L):s2]
    if (sep[1L] != 0x01L || sep[length(sep)] != 0x32L) next
    return(list(row = r, name = trimws(intToUtf8(seg[starts[runs[1L]]:e1]))))
  }
  NULL
}

ivt_f2_dir_marker_entry <- function(raw, nm, dir) {
  named <- integer(0); named_at <- character(0)
  for (r in seq_len(nrow(dir))) {
    len <- dir[r, "len"]; off <- dir[r, "off"]
    if (len < 12L || len > 4000L) next
    if (off + 4L > length(raw) ||
        as.integer(raw[off + 1L]) != 0x81L || as.integer(raw[off + 2L]) != 0x02L ||
        as.integer(raw[off + 3L]) != 0x02L || as.integer(raw[off + 4L]) != 0x00L) next
    m <- ivt_f2_codebook_dim_markers(raw[(off + 1L):min(length(raw), off + len)], 0L)
    if (!nrow(m)) next
    got <- m$name[!is.na(m$name) & nchar(m$name) >= 3L]
    if (!length(got)) next
    named <- c(named, r); named_at <- c(named_at, got[1L])
  }
  if (length(named) == 1L) return(named[1L])          # the corpus case: unique
  if (!length(named)) {                               # no 81 02 02 00 marker:
    m01 <- ivt_f2_dir_name_marker01(raw, dir)         # try the 01-subcode variant
    return(if (is.null(m01)) 0L else m01$row)
  }
  for (i in seq_along(named))                         # disambiguate by name
    if (ivt_f2_name_match(named_at[i], nm) ||
        (!is.na(nm) && nchar(nm) >= 8L && grepl(nm, named_at[i], fixed = TRUE)))
      return(named[i])
  0L
}

# The display name from dimension k's slot-directory name marker (standard
# `81 02 02 00`, else the `81 02 01 00` variant), read positionally -- no
# descriptor required, so it is safe to call from within the descriptor parse.
# Returns the name or NA.
ivt_f2_dim_marker_name <- function(raw, k) {
  dir <- ivt_f2_dim_dir(raw, k)
  if (is.null(dir)) return(NA_character_)
  mk <- ivt_f2_dir_marker_entry(raw, NA_character_, dir)
  if (mk <= 0L || mk > nrow(dir)) return(NA_character_)
  off <- dir[mk, "off"]; len <- dir[mk, "len"]
  m <- ivt_f2_codebook_dim_markers(raw[(off + 1L):min(length(raw), off + len)], 0L)
  got <- m$name[!is.na(m$name) & nchar(m$name) >= 3L]
  if (length(got)) {
    nm <- got[1L]
    # the survey-generation `81 02 02 00 56 00` name marker doubles the name with
    # a '2' separator per language ("Year2YearAnnées2Années"); the doubled-name
    # splitter does not fire on it, so clean it to the leading name here (the same
    # `ivt_f2_02_name_clean()` the `02`-gen name reader applies). Gated on the
    # `56 00` sub-marker so ordinary names carrying a '2' are untouched.
    if (off + 5L <= length(raw) && as.integer(raw[off + 5L]) == 0x56L)
      nm <- ivt_f2_02_name_clean(nm)
    return(nm)
  }
  m01 <- ivt_f2_dir_name_marker01(raw, dir[mk, , drop = FALSE])
  if (!is.null(m01)) m01$name else NA_character_
}

# The French record of dimension k's doubled-name block (`81 02 02 00 56 00`,
# records.R), read from the marker entry of its own slot directory -- the name
# as the writer stored it, CUT where the writer cuts. NA when the block does not
# resolve. Used to tie the "Liste de variables" entries to their dimensions.
ivt_f2_dim_namerec_fr <- function(raw, k, nm = NA_character_) {
  dir <- ivt_f2_dim_dir(raw, k)
  if (is.null(dir)) return(NA_character_)
  mk <- ivt_f2_dir_marker_entry(raw, nm, dir)
  if (is.na(mk) || mk < 1L || mk > nrow(dir)) return(NA_character_)
  nr <- ivt_f2_namerec(raw, dir[mk, "off"])
  if (is.null(nr) || nrow(nr) != 2L || !nzchar(nr$name[2L])) return(NA_character_)
  nr$name[2L]
}

# Settle each dimension's member count and slot positions (called from every
# descriptor path). The descriptor record states a count; the dimension's own
# `Code` column -- or its time table -- DECLARES the members and the slots they
# sit at (`ivt_f2_dim_slot_declared()`), and that declaration is adopted,
# quietly: it is a read, not a recovery.
#
# That is all. The count witnesses that used to follow -- the deleted-slot
# margin, the chunk-run arithmetic and its container veto, the under-declared
# allocation, the double-01 / zero-count rule and the page directory's own
# count -- were removed 2026-12-04: with the `Code` column read, none of them
# supplied a value on any of the 193 corpus files (833 of 834 dimensions are
# declared; the one that is not keeps its record's count). A dimension with no
# parsable declaration is reported with the count its record states; if that
# count cannot read the pages the detection gate refuses the file. Do not
# re-grow a recovery here -- find the declaration.
ivt_f2_dim_count_reconcile <- function(raw, dims) {
  if (!length(dims) || length(dims) > 32L) return(dims)
  ivt_f2_dim_slot_declared(raw, dims)
}

# DECLARED slot positions, from the dimension's own member-code block
# (`ivt_f2_slot_block()`: the 22-bit-per-slot mid-section of
# `[81 02][u16 alloc][16 00]`). This is the file STATING which of its allocated
# slots hold members and which of those are LIVE -- the third and strongest count
# witness, and the only one that gives slot POSITIONS:
#
#  - a USED-but-not-LIVE slot is a DELETED member. It keeps its codebook entry
#    (label + code) but addresses no cells, so the member count is the LIVE count
#    while the codebook arrays still store one record per USED slot (the accs
#    lineage's second "Company"). The declared table names the deleted slot exactly
#    (accs "Sex": slot 4 of 6 -- confirmed empty in the decode), so the geometry
#    stays extent-6 via `$slots` while the dimension reports its true 5 members.
#  - USED slots need not start at 1 or be contiguous: LFHR `Table-210`'s
#    10-member "Education level" occupies slots 10..19 of its 32, and
#    `table_5_c`'s 215 "Offences" skip slot 98. The presence bitmap addresses
#    members BY SLOT, so laying those out as `1..n` mis-assigns every member above
#    the hole. `$slots` is the fix, consumed by `ivt_layout()` exactly as the
#    time-series slot flags already are.
#
# Gated on the code array parsing BYTE-EXACTLY (`codes_ok`) and on the dimension
# owning exactly ONE such block -- a chunked codebook stores several block-local
# ones, none of which describes the whole dimension, and those return NULL. Not a
# fallback and therefore NOT loud: nothing is inferred, the values are read from a
# declaration in the file. `$slot_used` travels with them so the codebook readers
# can subset their per-USED-slot arrays back to the live members.
ivt_f2_dim_slot_declared <- function(raw, dims) {
  for (k in seq_along(dims)) {
    st <- ivt_f2_dim_code_slots(raw, k)
    if (is.null(st)) next
    live <- st$live; used <- st$used
    if (!length(live)) next
    dims[[k]]$count <- length(live)
    dims[[k]]$declared <- TRUE
    dims[[k]]$slots <- dims[[k]]$slot_used <- NULL
    if (!identical(live, seq_along(live)) || length(used) > length(live))
      dims[[k]]$slots <- live
    # used-but-not-live slots: entries the file keeps (code and label) that
    # are not members -- no cell addresses them
    if (length(used) > length(live)) dims[[k]]$slot_used <- used
  }
  dims
}

# The same declaration for a dimension whose members are declared in the
# TIME-SERIES member table `[81 02][u16 alloc][08 00]` instead of the `16 00`
# member-code block. A reference-period dimension carries one or the other, never
# both: the time table stores `alloc` pair-swapped slot flags plus one u24 date
# per populated slot, so it names the same two things the `16 00` mid-section
# does -- how many members there are, and at which SLOTS they sit.
#
# It is a declaration, not an inference, and the dates are what validate it: a
# block is only accepted when every populated slot resolves to a plausible date
# and `ivt_f2_time_members()` therefore returns generated labels. A run of bytes
# that merely looks like a flag array cannot pass that.
#
# Why it is needed: the descriptor's count for such a dimension can be pure
# garbage. `SP3_RHUXA9_801` (SLID low-income, 1980-2002) declares its four data
# dimensions honestly in `16 00` blocks (1/5/2/7) but reads "Date" as **3386** --
# a 237,020-cell cartesian in a 16.7 KB file. Its time table declares 23 annual
# members, which is the count the pages actually fit. There are no deleted slots
# here (used == live), so this returns the same shape the `16 00` reader does,
# with `deleted` empty.
ivt_f2_dim_time_declared <- function(raw, dir) {
  tm <- tryCatch(ivt_f2_time_members(raw, dir), error = function(e) NULL)
  if (is.null(tm) || is.null(tm$labels) || anyNA(tm$labels)) return(NULL)
  if (length(tm$slots) != tm$count) return(NULL)
  list(used = tm$slots, live = tm$slots, deleted = integer(0))
}

# Which descriptor dimension is the GEOGRAPHY dimension, or 0 when the file
# declares none.
#
# A dimension is geography because its own directory says so, never because of
# where it sits or what it is called. In order, per dimension:
#   * its field dictionary names a geography-only column -- an identifier, a
#     level, a geocode, a quality flag or a non-response rate
#     (`ivt_f2_dim_geo_declared()`);
#   * its labels are the combined "<name> (<code>) <flag>" records AND the code
#     in each is the member's own declared `Code` (same function): the label
#     grammar is not declared, the code it must reproduce is;
#   * the older content probes: the same combined records read from a directory
#     whose dictionary is not reachable (`ivt_f2_dir_is_geo()`), or a codebook
#     of bare numeric GEOUIDs (the Business Patterns lineage,
#     `ivt_f2_dir_has_bare_codes()`).
# Dimension 1 is tried first, then the rest in order (the profile lineage's
# geography-last layout, a Business Patterns data-dimension-first order).
#
# A table where no dimension carries that evidence has NO geography dimension:
# 0. Its regional dimension -- "Geography", "PROV/CAN", "REGION" -- has an
# ordinary data dictionary (`Code`, labels, `_Sort`), no identifier of any kind,
# and is reported as the data dimension it is, under its own name, with every
# declared column. That is 31 of the 34 `02 00 20 00` survey tables and 28
# tables of the `04` generation (survey, justice, Business-Register and Census
# of Agriculture extracts). There is no fallback: neither "dimension 1" nor a
# dimension whose header name looks geographic is promoted to geography (both
# were, until 2026-12-04; the name rule was the last branch on a dimension
# name).
#
# No decoder logic depends on the answer beyond which dimension gets the
# geography role (slug / labels / codebook); the cell decode is
# dimension-agnostic.
ivt_f2_geo_dim_index <- function(raw, d = NULL)
  ivt_memo(raw, "geo_dim_index", function() ivt_f2_geo_dim_index_impl(raw, d))

ivt_f2_geo_dim_index_impl <- function(raw, d = NULL) {
  if (is.null(d)) d <- ivt_f2_descriptor(raw)
  if (is.null(d) || !length(d$dims)) return(1L)
  is_geo_dim <- function(k) {
    if (ivt_f2_dim_geo_declared(raw, k)) return(TRUE)
    if (length(d$dims) > 32L) return(FALSE)
    dir <- ivt_f2_dim_dir(raw, k)
    !is.null(dir) && (ivt_f2_dir_is_geo(raw, dir) ||
                        ivt_f2_dir_has_bare_codes(raw, dir))
  }
  for (k in seq_along(d$dims)) if (is_geo_dim(k)) return(k)
  0L
}

# The geography roles a dictionary column can declare that only a geography has
# (`ivt_f2_geo_dict_role()`). A name column, the "unofficial language" label
# (declared on every dimension of the files that have it) and a bare "Type"
# column are not evidence.
IVT_GEO_ONLY_ROLES <- c("geo_uid", "geo_level", "geo_code", "geo_type",
                        "prov_abbr", "alt_geo_code", "pr_code", "dqf_code",
                        "dqf_note", "tnr_short_form", "tnr_long_form")

# Does dimension `k`'s field dictionary declare a geography? TRUE when it names
# a geography-only column, or when its first label column holds combined
# "<name> (<code>) <flag>" records whose code is, member for member, the code
# the `Code` column declares for that slot (the first 64 members are checked;
# every one must agree). FALSE for a dimension with no dictionary.
ivt_f2_dim_geo_declared <- function(raw, k) {
  f <- ivt_f2_dim_fields(raw, k)
  if (is.null(f)) return(FALSE)
  if (any(ivt_f2_geo_dict_role(f$name) %in% IVT_GEO_ONLY_ROLES)) return(TRUE)
  cs <- ivt_f2_dim_code_slots(raw, k)
  lf <- ivt_f2_label_fields(f)
  if (is.null(cs) || isTRUE(cs$time) || !length(lf) || !length(cs$live))
    return(FALSE)
  v <- tryCatch(ivt_f2_field_text(raw, f, lf[1L]), error = function(e) NULL)
  if (is.null(v) || length(v) < max(cs$live)) return(FALSE)
  i <- utils::head(seq_along(cs$live), 64L)
  lab <- trimws(v[cs$live[i]])
  if (anyNA(lab)) return(FALSE)
  m <- regmatches(lab, regexec(IVT_F2_INLINE_PAT, lab, perl = TRUE))
  code <- vapply(m, function(x) if (length(x) >= 3L) x[3L] else NA_character_, "")
  !anyNA(code) && all(code == cs$codes[i])
}

# Does this dimension's slot directory hold a bare-numeric-code geography
# codebook? The Business Patterns lineage stores its Dissemination-Area GEOUIDs
# as dense `[len][ascii-digits]` records (`ivt_f2_scan_digit_records()`) with no
# GEO_NAME schema and no inline pattern, so `ivt_f2_dir_is_geo()` misses them.
# TRUE once the directory's blocks yield `min_codes` such codes (a data
# dimension's member codes carry "<code> - <label>" text, never bare digits, so
# the threshold separates them cleanly). Cheap: stops at the first block that
# pushes the running count over the threshold, and scans at most `max_blocks`.
ivt_f2_dir_has_bare_codes <- function(raw, dir, min_codes = 100L, max_blocks = 8L) {
  n <- length(raw); tot <- 0L
  for (r in seq_len(min(nrow(dir), max_blocks))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 8L || off + len > n) next
    tot <- tot + length(ivt_f2_scan_digit_records(raw, off, len))
    if (tot >= min_codes) return(TRUE)
  }
  FALSE
}

# Does this dimension slot directory hold a GEOGRAPHY codebook? Identified from the
# dimension's own FIELD DICTIONARY first (metadata-driven, section 8.4) -- a `81 02` block
# is geography when it names (a) the modern DGUID attribute `GEO_NAME`, (b) the
# origin-destination flow schema (`POR/POW` / `LDR/LDT`, Place Of Residence/Work), or
# (c) a `UID/IDU` uid column TOGETHER with a `Level/Niveau` or `Geo Code` column --
# all geography-specific field names a data-dimension dictionary (which names Code /
# English Desc / Desc Francais / _Description / _ItemNotes) never carries. Only when
# no dictionary declares geography does it fall back to (d) the CONTENT probe: a
# member array whose records parse as the inline combined format ("<name> (<code>)
# [<type>] <flag>", IVT_F2_INLINE_PAT) -- for the schema-thin vintages whose dict is
# not slot-reachable. Only the first few member arrays are strict-parsed; name/code
# sibling arrays that do not match the pattern are skipped, not disqualifying.
ivt_f2_dir_is_geo <- function(raw, dir, max_member_entries = 6L) {
  n <- length(raw); tried <- 0L
  for (r in seq_len(nrow(dir))) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 8L || off < 0 || off + len > n) next
    b0 <- as.integer(raw[off + 1L]); b1 <- as.integer(raw[off + 2L])
    if (b0 == 0x81L && b1 == 0x02L && len <= 4000L) {
      txt <- raw_to_latin1(raw[(off + 1L):(off + len)])
      if (grepl("GEO_NAME", txt, fixed = TRUE)) return(TRUE)
      # metadata-driven: the field dictionary declares geography-specific columns.
      uid_field <- grepl("UID", txt, fixed = TRUE) || grepl("IDU", txt, fixed = TRUE)
      lvl_field <- grepl("Niveau", txt, fixed = TRUE) ||
        grepl("Level", txt, fixed = TRUE) || grepl("Geo Code", txt, fixed = TRUE)
      if (grepl("POR/POW", txt, fixed = TRUE) || grepl("LDR/LDT", txt, fixed = TRUE) ||
          (uid_field && lvl_field)) return(TRUE)
    } else if (b0 == 0x01L && b1 == 0x01L && len >= 24L &&
               tried < max_member_entries) {
      tried <- tried + 1L
      mem <- tryCatch(ivt_f2_dir_entry_members(raw, off, len),
                      error = function(e) NULL)
      v <- mem$values
      v <- if (is.null(v)) character(0) else trimws(v[!is.na(v)])
      v <- v[nzchar(v)]
      if (length(v) >= 3L) {
        probe <- utils::head(v, 32L)
        if (sum(grepl(IVT_F2_INLINE_PAT, probe, perl = TRUE)) >=
            max(3L, 0.6 * length(probe)))
          return(TRUE)
      }
    }
  }
  FALSE
}

# Assemble a >256-member data dimension's two label runs from its slot
# directory: chunks of 256 members (last partial) in growing groups of G chunks
# (`ivt_f2_geo_group_sizes()`, the same 1, 1, 2, 4, ... sequence the chunked
# geography codebook uses), each group storing its G language-A chunk blocks
# then its G language-B blocks, in directory order after the doubled-name
# marker entry. Blocks are strict-parsed (`ivt_f2_dir_entry_members()`; the
# trailing partial chunk is a dense `81 01` block, which the parser also
# handles); a candidate entry is consumed only when its record count equals
# the next expected chunk size, so interleaved framing blocks are skipped
# structurally. Returns list(a, b) (the two runs in storage order; language
# assignment is the caller's job) or NULL when the chunk walk does not close.
# Validated on 98-400-X2016203's "Selected characteristics (825)": 3 groups
# (1, 1, 2 chunks), EN/FR runs of 256 + 256 + 256 + 57, every label exact
# against the B2020 viewer's row list.
ivt_f2_dim_dir_label_chunks <- function(raw, cnt, dir, mk) {
  lay <- ivt_f2_chunk_layout(cnt)
  vals <- list()
  for (r in (mk + 1L):nrow(dir)) {
    off <- dir[r, "off"]; len <- dir[r, "len"]
    if (len < 12L || off + len > length(raw)) next
    b0 <- as.integer(raw[off + 1L]); b1 <- as.integer(raw[off + 2L])
    if (!(b1 == 0x01L && (b0 == 0x01L || b0 == 0x81L))) next
    mem <- tryCatch(ivt_f2_dir_entry_members(raw, off, len),
                    error = function(e) NULL)
    if (is.null(mem$values) || !length(mem$values)) next
    vals[[length(vals) + 1L]] <- mem$values
  }
  a <- character(0); b <- character(0)
  ei <- 1L
  last_at <- function(ix) if (length(ix)) ix[length(ix)] else 0L
  # where the block's records really END, under either padding convention: the
  # padding slots read back as NA (unwritten) on one vintage and as empty text on
  # another, so take the last record that is present under each and let either
  # match the wanted chunk size.
  ends <- function(x) c(last_at(which(!is.na(x))),
                        last_at(which(!is.na(x) & nzchar(trimws(x)))))
  take_run <- function(need) {
    # consume the next blocks whose record counts match `need` (in order),
    # skipping non-matching framing entries between runs. A partial final chunk
    # may be stored either at its true length OR padded to a full 256-slot block
    # with trailing empty records (Canadian Business Patterns: NAICS(929)'s last
    # chunk is 161 real members in a 256-slot block); accept such a block when
    # its records END at the wanted size and slice it to that size. The measure
    # is a record POSITION, not the non-empty COUNT: what is being detected is
    # trailing slot padding, and a member inside the chunk may legitimately carry
    # an empty label -- the Business-Register `PRVNAIC3_LOC-1`'s last SUB-SECTORS
    # chunk holds 86 members whose 86th label is blank, so the count read 85 and
    # the whole chunk walk (hence every label on a 1366-member classification)
    # was lost.
    fits <- function(v, want)
      length(v) == want ||
      (want < 256L && length(v) == 256L && want %in% ends(v))
    run <- character(0)
    for (want in need) {
      while (ei <= length(vals) && !fits(vals[[ei]], want)) ei <<- ei + 1L
      if (ei > length(vals)) return(NULL)
      run <- c(run, vals[[ei]][seq_len(want)]); ei <<- ei + 1L
    }
    run
  }
  for (grp in lay$groups) {
    need <- grp$chunk
    ra <- take_run(need); if (is.null(ra)) return(NULL)
    rb <- take_run(need); if (is.null(rb)) return(NULL)
    a <- c(a, ra); b <- c(b, rb)
  }
  if (length(a) != cnt || length(b) != cnt) return(NULL)
  list(a, b)
}

# The member-ordinal block for one data dimension, read positionally from its
# slot directory. Each dimension's directory lists (before the doubled-name
# marker and the EN/FR label blocks) a member-ordinal block: a Pascal member
# array whose records are the members' 1-based ordinals as text. It is the block
# `ivt_f2_dim_dir_label1()` explicitly skips; here it is the payload. A candidate
# must be a permutation of 1..count (this rejects label blocks that happen to be
# numeric, e.g. a reference-period dimension's "2020"/"2015" years); the LAST
# such entry wins (the member-id table can precede the ordinals with the same
# shape -- on every validated table both are the identity, so the choice is
# moot). Returns the integer ordinal of members 1..count, or NULL when the
# directory stores no ordinal block (e.g. the 2-member reference periods).
ivt_f2_dim_dir_ordinal1 <- function(raw, dim, dir) {
  cnt <- as.integer(dim$count)
  if (is.na(cnt) || cnt < 1L) return(NULL)
  # the block stores one ordinal per USED slot; deleted slots are dropped and the
  # survivors re-ranked, so the result stays a permutation of 1..count
  sk <- ivt_f2_dim_slot_keep(dim, cnt); scnt <- sk$n
  cand <- ivt_f2_dir_member_arrays(
    raw, dir, scnt, rows = seq_len(nrow(dir)),
    accept = function(t) {
      iv <- suppressWarnings(as.integer(t))
      if (anyNA(iv) || !identical(sort(iv), seq_len(scnt))) return(NULL)
      iv
    })
  if (!length(cand)) return(NULL)
  iv <- cand[[length(cand)]]                         # the LAST permutation wins
  if (!is.null(sk$keep)) iv <- as.integer(rank(iv[sk$keep], ties.method = "first"))
  iv
}

# Member ordinals for every dimension, read from the header slot table. Returns
# a list parallel to the descriptor dimensions (element k = dimension k's
# integer ordinal vector; geography and dimensions without an ordinal block are
# NULL), or NULL when the slot table itself is absent. A NULL element means the
# member order IS the stored order (ordinal = member id) -- the consumer
# defaults to `seq_along(members)`.
ivt_f2_dim_dir_ordinals <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  if (is.null(d) || length(d$dims) < 2L || length(d$dims) > 32L) return(NULL)
  gd <- ivt_f2_geo_dim_index(raw, d)
  out <- vector("list", length(d$dims))
  for (k in setdiff(seq_along(d$dims), gd)) {
    dir <- ivt_f2_dim_dir(raw, k)
    if (is.null(dir)) next
    out[[k]] <- ivt_f2_dim_dir_ordinal1(raw, d$dims[[k]], dir)
  }
  out
}

# English + French member labels for every dimension, read from the header slot
# table. Returns a list parallel to the descriptor dimensions (element k =
# dimension k's `list(en, fr, name_fr)`; geography and unresolved dimensions are
# NULL), or NULL when the slot table itself is absent. Unresolved dimensions fall
# back to the marker/count scans in `ivt_f2_dimensions()` (English only).
ivt_f2_dim_dir_labels <- function(raw) {
  d <- ivt_f2_descriptor(raw)
  if (is.null(d) || length(d$dims) < 2L || length(d$dims) > 32L) return(NULL)
  gd <- ivt_f2_geo_dim_index(raw, d)
  out <- vector("list", length(d$dims))
  for (k in setdiff(seq_along(d$dims), gd)) {
    dir <- ivt_f2_dim_dir(raw, k)
    if (is.null(dir)) next
    # the dimension's own field dictionary names its label columns (`fields.R`);
    # the positional member-array read below is for a dimension without one
    lab <- ivt_f2_dim_field_labels(raw, k, d$dims[[k]], dir)
    if (is.null(lab)) lab <- ivt_f2_dim_dir_label1(raw, d$dims[[k]], dir)
    # A dimension whose member ARRAYS do not resolve can still declare its French
    # NAME in the doubled-name marker entry of that same directory (the Business
    # Patterns / sub-A code-named dimensions, 801's profile dimensions). Keep that
    # name -- the consumers gate members on `$en`, which stays NULL here, so this
    # only ever adds the name.
    if (is.null(lab)) {
      fr <- ivt_f2_dim_name_fr_dir(raw, d$dims[[k]]$name, dir)
      if (!is.na(fr)) lab <- list(name_fr = fr)
    }
    out[[k]] <- lab
  }
  out
}

# --- Master directory + DQF legend --------------------------------------------
#
# Two more slots of the header slot table (`slots.R`) are read here:
#
# slot 0 -> the MASTER directory. Its ~10 entries
# cover whole-file sections in a stable order: [1] the EN title block, [2] the
# descriptor's dimension RECORDS block (`81 02 <ndim> 52 00`, 82-byte records),
# [3] the 32-byte TABLE record (`81 01 20 00`, one zero-suppressed record --
# `ivt_f2_table_record()`; the old "descriptor head"),
# [4] the EN identity text (modern: the inline "Product ID: ... Title:
# ..." block; legacy/2016: the title + notes blob), [5] the product-id string, [6-8] small framing
# blocks, [9] the FR title block, [10/11] the FR identity/notes blob. Decoded
# on 98-10-0241/0023 (10 entries), 1003011 and 98-400-X2016387 (11). Every
# `81 01` / `81 02` block among them is a zero-suppressed fixed-width record
# (records.R).
#
# slot 12 -> the DATA-QUALITY-FLAG LEGEND directory (2021 tables: 15 entries; the
# pre-DGUID tables carry a 1-entry 6-byte stub). Entry 1 is a u32 index list; each
# following entry is one legend record framed
#
#     [82 01][u16][flag bytes][02][code char][00][u16 text_len][text]
#
# (the FR records carry one extra flag dword; `text_len` counts a trailing NUL the
# entry length may drop). Records come in EN/FR pairs per code letter (A..E
# quality classes, R revised, P preliminary, ...), language per pair by
# `ivt_f2_frscore()`.

# The master directory's (off, len) entries -- slot 0 of the header slot table --
# or NULL.
ivt_f2_master_dir <- function(raw) {
  d <- ivt_slot_blocks(raw, IVT_SLOT_MASTER)
  if (is.null(d) || nrow(d) < 3L) return(NULL)
  d
}

# The data-quality-flag legend: tibble(code, text_en, text_fr), or NULL when the
# table carries none (the pre-DGUID stub) or the slot does not decode.
ivt_f2_dqf_legend <- function(raw) {
  d <- ivt_slot_blocks(raw, IVT_SLOT_DQF)
  if (is.null(d) || nrow(d) < 3L) return(NULL)         # the 1-entry stub
  parse1 <- function(off, len) {
    if (off + len > length(raw) || as.integer(raw[off + 1L]) != 0x82L) return(NULL)
    v <- as.integer(raw[(off + 1L):(off + len)])
    for (i in 5:min(14L, len - 5L)) {                  # find [02][code][00][u16 len]
      if (v[i] != 0x02L) next
      code <- v[i + 1L]
      if (code < 32L || code > 126L || v[i + 2L] != 0x00L) next
      tl <- v[i + 3L] + 256L * v[i + 4L]
      if (tl < 1L || i + 4L + tl > len + 1L) next      # +1: a dropped trailing NUL
      txt <- raw[(off + i + 5L):(off + min(i + 4L + tl, len))]
      txt <- txt[txt != as.raw(0)]
      return(list(code = intToUtf8(code), text = raw_to_latin1(txt)))
    }
    NULL
  }
  recs <- list()
  for (r in seq_len(nrow(d))) {
    p <- parse1(d[r, "off"], d[r, "len"])
    if (!is.null(p)) recs[[length(recs) + 1L]] <- p
  }
  if (length(recs) < 2L) return(NULL)
  code <- vapply(recs, `[[`, "", "code")
  text <- vapply(recs, `[[`, "", "text")
  out_code <- character(0); out_en <- character(0); out_fr <- character(0)
  i <- 1L
  while (i <= length(code)) {
    if (i < length(code) && code[i + 1L] == code[i]) {
      a <- text[i]; b <- text[i + 1L]
      en_first <- ivt_f2_pick_en(a, b)$en_first
      out_code <- c(out_code, code[i])
      out_en <- c(out_en, if (en_first) a else b)
      out_fr <- c(out_fr, if (en_first) b else a)
      i <- i + 2L
    } else {
      out_code <- c(out_code, code[i]); out_en <- c(out_en, text[i])
      out_fr <- c(out_fr, NA_character_)
      i <- i + 1L
    }
  }
  tibble::tibble(code = out_code, text_en = out_en, text_fr = out_fr)
}

# Decode a footnote member bitmap (the `84 01`-framed dense record that precedes a
# dimension's MEMBER footnotes) into the 1-based member positions it flags. Format
# is the standard dense value block: `[84 01][u16 nbits][ceil(nbits/16)*2-byte
# bitstream][int32 values]`. The bitstream is read with the presence convention --
# byte-pair-swapped, then MSB-first -- so a set bit at 0-based position p means
# member p+1 carries a footnote (the trailing int32s are block-index framing, not
# used). Returns integer(0) for a non-bitmap window.
ivt_f2_footnote_bitmap <- function(win) {
  if (length(win) < 6L ||
      win[1] != as.raw(0x84L) || win[2] != as.raw(0x01L)) return(integer(0))
  nbits <- as.integer(win[3]) + 256L * as.integer(win[4])
  nby <- ceiling(nbits / 16) * 2L                    # bitstream padded to u16
  if (nbits < 1L || 4L + nby > length(win)) return(integer(0))
  bm <- as.integer(win[5:(4L + nby)])
  which(ivt_bits_pairswap_msb(bm, seq_len(nbits) - 1L))
}

# Footnotes read from the per-dimension slot directories, each attributed to its
# owning dimension AND, within the dimension, to a scope: a MEMBER note (annotates
# one member) or a DIMENSION note (annotates the whole dimension -- geography
# included). The linkage is structural: each dimension's footnote region opens with
# a `84 01` member bitmap (an EN copy and an identical FR copy) listing which
# members carry a member note, in member order; the footnote text entries then
# follow in that same order -- the first `popcount(bitmap)` per language are the
# member notes (assigned to the bitmapped members in order), the rest are dimension
# notes. Validated against StatCan's own WDS footnote links (dimensionPositionId /
# memberId) on 98-10-0241/0023/0129/0077 -- every (dimension, member) target exact.
# Each record carries `scope` ("member"/"dimension"), `dimension` (the full display
# name when `dim_names` is given, else the descriptor name) and `member_id` (the
# 1-based member id for member notes, NA otherwise). `number` keeps the established
# semantics (position within its language, in slot/directory order). Returns NULL
# when the slot table is absent (caller falls back to the tail scan); an empty list
# when the directories resolve but carry no footnotes.
ivt_f2_dir_footnotes <- function(raw, dim_names = NULL) {
  d <- ivt_f2_descriptor(raw)
  m <- if (is.null(d)) 0L else length(d$dims)
  if (m < 1L || m > 32L) return(NULL)
  if (is.null(dim_names)) dim_names <- vapply(d$dims, function(x) x$name, "")
  counts <- c(en = 0L, fr = 0L)
  out <- list()
  resolved <- FALSE
  for (k in seq_len(m)) {
    dir <- ivt_f2_dim_dir(raw, k)
    if (is.null(dir)) next
    resolved <- TRUE
    members <- integer(0); seen_bitmap <- FALSE
    seq_lang <- c(en = 0L, fr = 0L)                  # member-notes seen, per language
    dim_name <- if (k <= length(dim_names)) dim_names[[k]] else NA_character_
    for (r in seq_len(nrow(dir))) {
      len <- dir[r, "len"]
      off <- dir[r, "off"]
      win <- raw[(off + 1L):min(length(raw), off + len)]
      # the member bitmap opens the footnote region (EN then an identical FR copy);
      # take the member set from the first one encountered.
      if (length(win) >= 6L && win[1] == as.raw(0x84L) && win[2] == as.raw(0x01L)) {
        if (!seen_bitmap) { members <- ivt_f2_footnote_bitmap(win); seen_bitmap <- TRUE }
        next
      }
      if (len < 24L) next                            # too short to frame a footnote
      # cheap byte prefilter: the text-run isolation is too slow to run over every
      # entry of a 6,000-block geography directory. Both footnote framings: the
      # modern "Footnote N"/"Renvoi N" and the 1981 profile "FOOTNOTE:"/"RENVOI :".
      if (!length(grepRaw("Footnote", win, fixed = TRUE)) &&
          !length(grepRaw("Renvoi", win, fixed = TRUE)) &&
          !length(grepRaw("FOOTNOTE", win, fixed = TRUE)) &&
          !length(grepRaw("RENVOI", win, fixed = TRUE))) next
      fns <- ivt_footnote_texts(raw, off, off + len)
      for (f in fns) {
        counts[f$language] <- counts[f$language] + 1L
        seq_lang[f$language] <- seq_lang[f$language] + 1L
        i <- seq_lang[[f$language]]
        is_member <- i <= length(members)
        out[[length(out) + 1L]] <- list(
          language = f$language, number = counts[[f$language]], text = f$text,
          scope = if (is_member) "member" else "dimension",
          dimension = dim_name,
          member_id = if (is_member) members[[i]] else NA_integer_)
      }
    }
  }
  if (!resolved) return(NULL)
  out
}

# Table-level (cube) footnotes: the notes that annotate the whole table rather than
# any one dimension. They are stored in the master-directory identity blob (the
# same EN/FR sections that carry the product id + title), framed with the modern
# "Footnote N"/"Renvoi N" markers -- NOT in any dimension slot directory. The
# marker sits mid-blob (after the "Product ID / Title / Footnotes :" preamble), so
# it is located by a numbered-marker regex (which ignores the bare "Footnotes :"
# section header that empty-note tables still carry). scope = "table", with no
# dimension / member. Returns list() when the table carries none.
ivt_f2_table_footnotes <- function(raw) {
  md <- ivt_f2_master_dir(raw)
  if (is.null(md)) return(list())
  marker <- "(Footnote|Renvoi)[[:space:]]*([0-9]+)[[:space:]]*[\r\n]"
  out <- list()
  for (r in seq_len(nrow(md))) {
    off <- md[r, "off"]; len <- md[r, "len"]
    if (len < 24L || off + len > length(raw)) next
    txt <- raw_to_latin1(raw[(off + 1L):(off + len)])
    m <- gregexpr(marker, txt, perl = TRUE)[[1]]
    if (m[1] == -1L) next
    starts <- as.integer(m); ml <- attr(m, "match.length")
    for (i in seq_along(starts)) {
      lang <- if (substr(txt, starts[i], starts[i] + 7L) == "Footnote") "en" else "fr"
      body_start <- starts[i] + ml[i]
      body_end <- if (i < length(starts)) starts[i + 1L] - 1L else nchar(txt)
      body <- trimws(gsub("[[:space:]]+", " ",
                          gsub("\u00a0", " ", substr(txt, body_start, body_end))))
      if (nzchar(body))
        out[[length(out) + 1L]] <- list(language = lang, text = body,
          scope = "table", dimension = NA_character_, member_id = NA_integer_)
    }
  }
  out
}
