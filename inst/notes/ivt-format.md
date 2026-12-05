# StatCan Beyond 20/20 `.ivt` file format

Reverse-engineered specification for the Statistics Canada *Beyond 20/20*
`.ivt` data tables that `canivt` decodes. This document is self-contained; it is
the reference for anyone (human or agent) maintaining the parser.

Reference table: **98-10-0241** (`98100241.ivt`, 57 MB) — "Housing indicators by
tenure … by household type and period of construction". 7 dimensions:
Geography(166) × Age of HH maintainer(9) × Household type(16) × Period of
construction(13) × Statistics(3) × Housing indicators(6) × Tenure(7) =
235,872 cells per geography.

Downloads:
- IVT: `https://www150.statcan.gc.ca/n1/en/tbl/b2020/98100241.zip`
- Data + metadata CSV (ground truth): `https://www150.statcan.gc.ca/n1/tbl/csv/98100241-eng.zip`
  → `98100241.csv` (1.5 GB, all geos; each row has a `Coordinate` member-id tuple
  and a `DGUID`) + `98100241_MetaData.csv` (full dimension/member tables).

## File-level layout

```
[0]            header: table identity (Product ID, EN/FR title, universe,
               Variable List) + doubled dimension names ("GeographyGeography").
               Starts with signature 04 00 20 00. Contains embedded NULs.
[37167]        GEOGRAPHY INDEX: per-geography page directories (see below).
~1.08M..~55.4M PAGE DATA: one ~contiguous block of pages per geography.
~56.93M        FOOTNOTE legend (EN "Footnote N", FR "Renvoi N"; irregular framing).
~56.94M..EOF   CODEBOOK: member-ordered label arrays per dimension (Pascal strings).
```

`canivt` uses the header (identity), the index (page directories), the pages
(cell values) and the codebook (labels, DGUIDs, footnotes). After the 0x1000
stride fix below, ~98% of the file is page data and only ~0.8% is unused.

### Detailed byte-region map (family 2, table 98-10-0023, 142,016,485 bytes)

Empirically measured regions (every byte accounted for; "→" = decoded by canivt):

```
byte range                 size     contents
0          .. 2,499        2.5 KB → header, English identity (signature 04 00 20 00;
                                     Product ID, EN title, universe, Variable List,
                                     doubled dimension names), embedded NULs.
2,500      .. 3,181        ~680 B → header, French identity (titre, période, enquête,
                                     Sujets/Corrections/Renvois labels).
3,182      .. 35,949       ~32 KB ✗ ZERO PADDING (reserved space before the directory).
35,950     .. 162,750      127 KB → page directory: 15,851 × 8-byte records
                                     [u32 page_offset][u16 size][u16 size].
167,038    .. 124,562,k    119 MB → value pages (one per directory record; physically
                                     UNSORTED — directory[1]=Canada is at 554,596 while
                                     the lowest page sits at 167,038). Each page:
                                     marker, 64-byte presence records, 0xFF trailer,
                                     dense value run. Inter-page gap min 812 B.
124,290,k  .. 141,896,k    17.6 MB → geography codebook: 11 attributes × member chunks
                                     of 256, attribute-major in growing groups.
141,896,k  .. 142,016,485  120 KB → Age (128) and Gender (3) dimension blocks
                                     (FR labels, EN labels, "1..n" ordinal), then EOF.
```

The footnotes (EN "Footnote N" / FR "Renvoi N") are entries of the dimension
directories they annotate, and of the text entries the language table names
for table-scope notes; nothing scans the codebook region for them (the
200 KB tail scan supplied nothing on any corpus table and was removed
2026-12-04).

### Header layout map

The header is 992 bytes and declares two tables (measured over all 192 corpus
files, 2026-12-03):

```
@0    u16   generation: 04 (158 corpus files) or 02 (34)
@2    u16   0x20 = 32: where the header's first table starts
@4    u32   → table 1 (32), then u16 @8 = 64 entries, u16 @10 = 8 bytes each
@12   u32   → table 2 (544), then u16 @16 = 32 records, u16 @18 = 14 bytes each
@20   u32   4096: directory chunk size, in entries
@24   8 zero bytes
@32   table 1 — the FREE LIST: 64 × [u32 off][u16 len][u16 0]
@544  table 2 — the SLOT TABLE: 32 × [u32 ptr][u32 alloc][u32 n][u16 chunked]
@992  first content byte (the master directory, on 191 of 192 files)
```

Bytes 0–31 are identical on every corpus file but for the generation byte.

**Table 1 is a free list, not a set of pointers.** Each populated entry names a
block the writer released: no directory refers to it (0 of the 380 entries over
192 files), and the header, the directories, the blocks they list and the free
blocks tile each file exactly, without overlap. The one remainder is a zeroed
32,768-byte region (the size of a 4096-entry directory, the largest that is
not chunked) immediately in front of 47 of the corpus's 57 chunked
directories, and a single stray byte on one file. The region is a released
block: on 5 files the free list's entry 0 is its offset with a length of 0, so
the list could not record its size and it is never reused. Neither is
interpreted; the package does not read the list.

Entries 0, 1 and 2 were read for years as "the descriptor pointer `@32`" and
"the title pointers `@40` / `@48`". A freshly written file releases an early
copy of its table record first (and the older exports an early copy of their
two title strings next), so those entries usually name blocks that look like
the real thing: on 144 files the free list holds a copy of the 32-byte table
record that differs from the live one in exactly one byte (`@24`, 0 where the
live record has 1). On a file edited after its first write they name whatever
was released instead — an old field dictionary, a notes blob, a code list —
and the reader took a product id from it (`"Need Criteria (6)"`, a French
title, binary). Nothing is read through table 1 any more: the descriptor, the
table record and the identity blobs are master-directory entries.

**Table 2 has no unnamed fields.** The "unnamed scalars in the 544–720 band"
of earlier notes (`@548`, `@560`–`@570`, `@576`/`@580`, `@702`/`@706`,
`@716`/`@720`) are the `alloc`, `n` and `chunked` fields of slot records 0, 1,
2, 11 and 12, which `slots.R` reads. Every populated slot passes
`alloc == max(2, nextpow2(n))` and `chunked == (n > 4096)`; slots 3–10, 13–19
and 30–31 are zero on every file.

The named slots of table 2:

```
u32 @552  → geography field/attribute count (11 modern / 12 legacy)
u32 @558  → page directory start — slot 1 of the header slot table at @544,
            whose `n` field (@566) is the directory's entry count. See "The
            declared container". (Historically read as a u16 and unwrapped
            `+ k·65536`.)
u32 @572  → codebook region start (~124.31M / 22.75M)
```

The page directory then lists every value page
(`[u32 offset][u16 size][u16 size]`), so all data blocks are located from the
header without marker scanning.

A **section-pointer region** follows (≈ `@544..1080`), now decoded and wired —
every pointer resolves to a block directory of the same 8-byte entry shape
(`[u32 off][u16 len][u16 len]`) as the page directory:

```
u32 @544  → the MASTER directory (at offset 992; a FIXED table of 16 entry
            slots, null slots (0,0), entries [u32 off][u16 used][u16 allocated]
            -- see "The master directory" below -- covering the whole file: the EN/FR title blocks, the descriptor as TWO entries — [2] its
            dimension-records block `81 02 <ndim> 00 <u16 len>` and [3] its
            14–16 byte head `81 01 20 00 f0 ..`, normally adjacent (head
            first) but separately addressed — the EN/FR identity/notes blobs
            (the legacy out-of-line title+footnotes blocks are entries here)
            and the product id)
u32 @712  → the DATA-QUALITY-FLAG legend (15 entries on 2021 tables: EN/FR
            records per code A..E/R/P, framed [82 01][u16][flags][02][code][00]
            [u16 len][text]; a 1-entry stub on pre-DGUID tables)
@824+14·(k−1) → dimension k's codebook block directory (14-byte slot records
            [u32 dir_ptr][u32 alloc][u32 n_entries][u16 flag]; see dimdir.R) — the
            member-label blocks, ordinals, doubled-name marker and per-dimension
            footnotes are all read positionally from these
```

**The 14-byte slot record, field by field** (all four fields resolved except one
flag; the decoder reads `dir_ptr` + `n_entries`, and cross-checks with `alloc`):

- `[u32 dir_ptr]` (@+0) — pointer to the block directory, directly or (the big
  chunked-geography directories) via a one-`u32` indirection struct.
- `[u32 alloc]` (@+4) — the block directory's **power-of-two allocated slot
  capacity**: measured `== nextpow2(n_entries)` on **243/243 corpus slots**, zero
  mismatches (the same power-of-two allocation the format uses for the presence
  bitmap and directory strides). Formerly the `?` field. `ivt_f2_dim_dir()` now uses
  it to **validate `n_entries`**: a slot whose `alloc != nextpow2(n_entries)` is a
  misread and is rejected before the directory is read (guarded on a non-zero alloc
  so a future zero-alloc vintage abstains rather than veto a good slot).
- `[u32 n_entries]` (@+8) — the **used** block-directory entry count (the decoded
  table may run a few short when null slots are skipped; validates the read).
- `[u16 flag]` (@+12) — **partially understood**: `0` on 240/243 corpus slots,
  `1` on exactly the three double-indirection chunked-DGUID **geography**
  directories (98-10-0023 / -0129 / -0174, all 6,244–6,758 entries). It tracks the
  extra-indirection / chunked-directory layout. `ivt_f2_dim_dir()` now uses it to
  **direct** which indirection depth to try first (flag ≠ 0 → the `slot → struct →
  directory` indirection first; else the direct read first) — a metadata-driven
  choice replacing the old direct-first trial-and-error, so the big chunked
  geography's directory is located by the file's own flag. The precise semantic is
  still inferred from three same-valued cases, not proven, so the OTHER depth
  remains a fallback and every candidate is gated by the `n_entries` check — a
  mis-flag reorders attempts but cannot mis-read. This is the one residual fragment.

So the codebook, the notes and the legends are located **from the header**. No
tail scan stands behind them: a directory that does not resolve yields no
notes, not a scan of the file's last bytes.

**What the slot table gives, precisely — and what it does NOT.** The slot's
`dir_ptr` + `n_entries` locate a **block directory** of `n_entries` records
`[u32 off][u16 len][u16 len]`, and each record gives the **exact byte place
(`off`) and extent (`len`) of one codebook BLOCK**. That addressing is exact and
exhaustive: a dimension's codebook *is* exactly this enumerated set of blocks, and
`ivt_f2_dim_dir()` self-validates the read against `n_entries`. Two things it is
**not**:

- **`n_entries` is a BLOCK count, not a member count.** A dimension's members are
  packed *inside* one or two of its blocks (the English label array, the French
  label array — each a single directory entry holding all members), alongside many
  member-count-independent blocks: the field dictionary (`81 02 <nfields> 00`), the
  doubled-name marker (`81 02 02 00`), the ordinal array (`02 01 …`), `81 01 …` note
  blocks, the `84 01` note-column chunks (a slot bitmap + the entry numbers of
  the flagged members' texts — `ivt_f2_dim_notes()`), `01 01` note-text blobs, and `04 01 …`
  id/reference separators. So there is **no relation** between `n_entries` and the
  member count: ucr2.2_3-2006 has Offence = **24 entries / 30 members**, Geography =
  **12 entries / 1 member**, Year = **4 entries / 1 member**. The member count comes
  from the **descriptor** (correct for ordinary dimensions), reconciled against the
  actual member *array* when the descriptor framing is ambiguous
  (historically; since 2026-12-03 the `Code` column declares the members) —
  **never** from `n_entries`. Feeding `n_entries` in as the count mis-nests the
  layout (the first UCR attempt decoded 24 garbage cells against a 30-bit presence
  record).
- **A dimension's blocks are individually addressed, NOT a contiguous per-dimension
  region.** On a small table (UCR) each dimension's blocks happen to be contiguous
  and the dimensions' `[min off, max off+len)` envelopes are disjoint — but that is
  incidental. In general the blocks are non-adjacent and **interleaved across
  dimensions**: on 98-10-0241 the seven dimensions' envelopes overlap heavily, and
  on the chunked-DGUID tables (98-10-0023) the geography directory is split into
  non-adjacent regions (a reversed root chunk + the bulk) whose envelope *brackets*
  the small data dimensions' blocks. So "dimension k's codebook" is the exact **set**
  of its `n_entries` blocks — do not treat `[min off, max off+len)` as a byte range
  that belongs to one dimension, and do not assume blocks tile without gaps.

### Undecoded / unused pockets

What is **not** consumed or not fully understood (small; the bulk of the file is
fully decoded):

- **Header zero-padding** (bytes ~3,182..35,949, ~32 KB of `00`). Reserved/fixed
  alignment before the page directory; carries no observed information.
- **The doubled directory size field.** Each 8-byte directory record stores the page
  byte-length **twice** (`[u32 off][u16 size][u16 size]`, the two `size`s identical).
  The size is the page's **allocated** length and upper-bounds its content: on every
  page of every supported table `4 + presence + trailer + head + n_values*width <=
  size`, with **equality** on the trailer-less `b2 == 0x00` pages whose `b3 <= 0x09`
  (the `b3 >= 0x0a` suppression-tail pages append mask records after the run — see
  "The b3 head block and suppression tails" below). The decoder enforces the bound
  per page (`canivt_page_overrun`), so a misread marker aborts rather than
  decoding garbage values. In the **codebook block directories** the second field
  is likewise the block's allocation and is usually equal to the content length,
  but some exports store it **larger**: the 1991 profiles round it up to a 4-byte
  boundary (`len2 = 4·ceil(len/4)`), and the 2006 custom-order crosstabs
  (`cro0172986_ct.7/8`) store an outright larger capacity (content 3024 →
  allocation 3078, 367 → 903). No sentinel is needed to end such a directory: its slot record
  declares the entry count (`ivt_slot_dir()`), and `ivt_f2_dim_dir()` reads
  exactly that many entries, admitting any `len2 >= len`. The content length
  is always the first field.
- **Per-page header bytes.** The page marker is `[b0] 01 [b2] [b3]` with the value-
  width in `b0`'s low nibble and `b3 ∈ {08..0e}` (a ZERO high nibble in `b0`
  is the dense variant — bytes 3–4 are then a u16 value count, see "Dense pages"
  below); **`b2` encodes the trailer**:
  `b2 == 0x00` means "no trailer", otherwise
  `trailer = 2·(b2 >> 4) + 2·(low nibble(b2) > 0)` bytes; **`b3` encodes an
  auxiliary head block** of `32·(b3 − 8)` bytes between the trailer and the value
  run (see below). The b2 formula is derived from 98-10-0013, whose 22
  pages carry 18 distinct `b2` values (`0x2a`..`0x63`, trailers 6–14, each
  anchored byte-exact against the StatCan CSV); on the tables where `b2` never
  varies it reproduces the historical per-marker constants. What the trailing
  2-byte field (low-nibble flag) holds is unknown (`00 e0` on 0013's first
  page).
- **Label encoding is Windows-1252.** Labels use the cp1252 `0x80-0x9F` punctuation
  block (e.g. `0x92` = the curly apostrophe in `Tla’amin Lands` / `Sambaa K’e`,
  `0x93/0x94` quotes, `0x96/0x97` dashes). `is_label_byte()` must accept these
  (everything `≥ 0x20` except `0x7F`) — rejecting them makes `rd_pascal` fail on
  such a label and split the member array mid-stream, scrambling that chunk. This
  was the cause of the former `GEO_TYPE_DESC`/`GEO_NAME` residuals; with it fixed,
  every geography attribute except `DQF_NOTE` decodes exact. `DQF_NOTE` (a long
  concatenation of suppression statements) still spans multiple blocks and is
  recovered via its 1:1 relationship with `DQF_CODE`.
- **Doubled dimension names** in the header (`"GeographyGeography"`) — cosmetic, the
  duplication is stripped, reason unknown.
- Family-1 vs family-2 use different geography-id storage (separate DGUID array vs the
  attribute-major codebook); the per-table value-**type** byte beyond the marker low
  nibble is inferred, not located as a standalone field.

## The cell-status block (page tail)

**A page may carry a trailing block AFTER the value run that states, per cell,
why the cell is absent.** This is where StatCan's `x` (suppressed for
confidentiality) and `...` (not available) live.

The block's *start* is not stored anywhere: it is implied, at
`4 + presence_len + trailer(b2) + 32·(b3 − 8) + popcount·width`, and it runs to
the directory entry's u16 size. Its *kind* is declared by the page marker's `b0`
**high nibble**, and — in the wide form — by a self-describing header at the
block's own start. Nothing about it appears in the file header.

**Both forms are decoded** (`R/status.R`, `read_ivt(missing = TRUE)`): the `0x8`
1-bit mask, and the `0xa` reason-code array at every declared code width. Both
are stored the same way — a sparse array of value-width words addressed by an
index bitmap occupying the whole pre-value region — and reading the `0xa` array
without that rebuild is what made its addressing look lineage-specific for so
long. The reason codes are numbered **per file**, by a legend the file declares
in its header (`@698`), which is what finally named the codes `≥ 4`.

**What the block licenses.** It is the only thing that makes the *published*
table recoverable from the store, and `read_ivt()` returns that table by
default. The rule:

> An absent cell is the **published zero** unless its page's cell-status block
> says otherwise.

A page that writes no tail is a page with nothing to flag — the confirming half
is the 36 corpus tables that write no tail at all, whose absences are all zeros,
and 98-10-0019, whose 4,941 published cells include exactly one zero the store
does not hold. A page that writes a tail this reader cannot account for has its
absences published as zeros too, but they are counted and reported
(`canivt_absent_unclassified`). Validated cell-for-cell against StatCan's own
CSV downloads on five tables spanning every page class; see
`inst/notes/coverage.md`.

### `b0` high nibble `0x8` — the bare absent mask (1 bit per cell)

No descriptor.

**Storage: a SPARSE array of `width`-byte words, addressed by an index bitmap
that occupies the WHOLE pre-value region.** That region is the `b2` trailer plus
the `32·(b3 − 8)` head — so `b3` is in effect an index-size code, since a page
needs a bigger index exactly when it has more words to address. The index is
read in the container's usual convention (byte-pair-swapped, MSB-first), one bit
per word of the reconstructed block, ascending; all-zero words are simply not
written, and the index's trailing bytes are zero when fewer words are needed.
Writing the selected words back to their indexed positions rebuilds the block —
of which the first `rec_bytes` are the mask.

    index = page bytes [4 + rec_bytes, 4 + rec_bytes + trailer + head)
    word k of the block is written  <=>  index bit k is set
    INVARIANT:  popcount(index) * width == tail length

That invariant is the gate, and it holds on **20,322 of 20,322 tail-bearing
pages** as first measured standalone — and, re-measured through the decoder over
every directory entry, on **1,810,626 of 1,810,626 mask pages of the 170-table
corpus, with 0 unreadable**. Sizing the index as the
`rec_bytes / (8·width)` words a full mask needs — the obvious reading — truncates
it on every page that also carries words past the mask (below) and drops 6 tables.

The mask bytes are **not** pair-swapped (the one bitmap in the container that
is not), are read MSB-first, and are addressed at the **padded presence-grid
bit** — the same `lay$grid$bit` the presence record uses, decisively over the
alternative of packing by real-cell ordinal. The `b3 ≥ 0x0a` 2006-vintage
"run-length" tail described further below is not a separate encoding: it is this
same sparse word array, which is why only its popcount was comparable before the
index was understood.

**It is a strict SUBSET of the absent cells, and the subset is the point.**

    masked absent    ⇒ genuine zero          (published `0`)
    UNMASKED absent  ⇒ missing / not available (published `N`)

Where a table has no missing values the two sets coincide and the mask reads as
the complement of the presence bitmap — which is why it long looked redundant.
Measured on all 87,630 pages of the three CMHC 2016 custom crosstabs: mask ==
complement, **0 unflagged absent cells**, and `4 + rec_bytes + trailer +
popcount·width + tail == size` byte-exact on every page. The B20/20-browser CSVs
of those same tables publish numeric zeros and no missing values — the
"masked ⇒ zero" half, confirmed against an authoritative rendering.

The other half is proven on **97F0020XCB2001070** (2001, economic families by
income) against the Beyond 20/20 web viewer, on a table whose layout is
`counts 14,2,8,282,2`, `ipc 2,282,2`, `straddle 3`, `wc 4`, 1128 cells/page:

- the viewer's absent cells split into 474 published `0` and **26 published `N`**;
  all 7,396 present cells are value-exact;
- in the file, `absent − popcount(tail)` is **exactly 4 on all 104 pages of
  geographies 1–13 and exactly 0 on all 8 pages of geography 14**, never negative;
- 4 = 2 `N` per earning member × the 2 earning members a page carries — confirmed
  by scraping each member separately (2 non-numeric each, at member rows 36 and 46);
- geography 14 (Nunavut) publishes `0` at those *same* coordinates and its pages
  have gap 0. The signal is **data-dependent**, so it can only come from the file;
- geographies 1, 6, 7, 10, 11 carry marker `84 01 00 08` — no head, no tail at
  all — and their only absent cells in the slice are exactly the 2 `N` cells,
  with zero published zeros. **No tail ⇒ nothing is a zero.**

Decoded incidence over the whole 170-table corpus (`fixtures/status-ledger.csv`,
one row per table: 105 carry mask pages, 47 carry `0xa` status pages, 36 write
no tail at all). **54 tables report missing cells, 624,500,113 in all**; the
*beyond* column — cells the page's word index has no bit for, the only real gap
(below) — is **0 everywhere**. The ten largest:

| table | missing | form | of which *beyond* |
|---|---:|---|---:|
| `98100393` | 231,789,142 | array | 0 |
| `98100529` | 174,477,266 | array | 0 |
| `98100526` | 57,168,574 | array | 0 |
| `98100456` | 36,700,820 | array | 0 |
| `98100357` | 36,459,978 | array | 0 |
| `98100274` | 25,003,760 | array | 0 |
| `98100241` | 21,110,192 | array | 0 |
| `98100174` | 11,816,700 | array | 0 |
| `98-400-X2016261` | 10,256,400 | array | 0 |
| `98100231` | 6,827,404 | array | 0 |

The scale is the point: these are sparse NDM crosstabs whose grid is mostly
`...` not applicable, and every one of those cells used to read as a published
zero. The eight mask-only tables are far smaller — `97F0015X` 2,080,404,
`SP3_AVQOPM_97F0007XCB2001042` 1,586,079, `SP3_H7WG5V_EDDTAB16` 5,276,
`97-563-XCB2006072` 1,485, `SP3_GPVU3L_00060210` 517, `97F0020XCB2001070` 344,
`SP3_NIQKF5_95f0487xcb01003` 220, `SP3_GPVU3L_00060208` 8.

The remaining 125 tables — CMHC T1/T2/T3, 98-312-XCB2011033, 98100045/179/662,
and the rest — report exactly **0** missing cells: mask == presence complement,
which is the "no missings published" case.

97F0020's 344 with **0 beyond** is the viewer-validated table, and it reproduces
the earlier popcount measurement exactly: 4 per page on each of the 86 pages of
geographies 1–13 that carry a tail, 0 on all 8 Nunavut pages, and the 18 no-tail
pages of geographies 1/6/7/10/11 contribute nothing.

**A mask that stops short of the grid is making a statement.** The sparse index
drops all-zero words, so the written mask routinely covers fewer words than the
page's cells span. That is not truncation: the index is sized by the marker, and
on **1,810,626 / 1,810,626** corpus mask pages `trailer + head` holds at least as
many bits as the grid spans words. The writer therefore had a bit for every mask
word and left the unwritten ones clear — an explicit "no genuine zeros here", so
every absent cell those words cover is missing.

    index words = 8·(trailer + head)      >=  ceil((max grid bit + 1) / (8·width))
    unwritten word INSIDE that span  =>  the word is all-zero  =>  those absent cells are MISSING
    word with no index bit at all    =>  unclassifiable        =>  reported `beyond`, warned

`covered_bits` is the second boundary, `min(index words, mask words)`, and the
corpus has nothing past it. `97F0015X` was the case that looked like an artefact:
93 % of its missings sat past the last *written* word, and its per-page unmasked
count is a pure function of how many words were written (`unm = 18·(42 −
mask_words)`, whole multiples of 108 = its two innermost dimensions 12 × 9). That
relation is a tautology of "the writer stops at the last flagged cell", not
evidence of a length bug — see "The mask says it, and the arithmetic agrees"
in [`decode-history.md`](decode-history.md) for the arithmetic that settles it.

Two limits remain, each reported by the decoder rather than hidden:

- **The overwritten bit of a NaN-shaped mask word.** On 8-byte (`width = 8`)
  pages a mask word whose exponent bits are all ones is a NaN when read as a
  double, and in some files its top mantissa bit (LSB bit 51 — mask bit 52 of
  the word) is 1 whatever the cell there holds: one status bit per such word
  overwritten **in the source file**. Raw example, 97-555 entry 66 word 16:
  mask `ff ff 3f fb f3 ff ff ff` against `NOT(presence)` = `ff ff 3f fb f3 ff
  f7 ff` — identical but for byte 6. The file shows whether it is affected: where the cell at that bit
  holds a **value** the bit must be 0, so a 1 there is the overwrite caught in
  the act (`nan_forced`) and a 0 is the bit seen working (`nan_verified`).
  Measured over the corpus (2026-12-03, 18 tables with such words, 510,161
  words) it is **all or nothing per file**: 9 tables have the bit wrong every
  time (30,352 valued cells), 4 have it right every time (82: the two 1991
  profiles 98F0174X / 95F0170X and the two `cro0172986` extracts), none is
  mixed, and 5 store no value at such a bit and so cannot say. Nothing else
  in the file separates the groups — both title-block revisions `FACET03` and
  `FACET04` are affected, and the file records no writer version. **4-byte
  pages are never affected**: all 3,562 valued cells at the float32 quiet bit
  read correctly (an earlier note read those as "5.9% of signalling NaNs
  surviving"; they are simply cells with values). An absent cell at the bit
  that reads "zero" cannot be verified (`nan_open`: 405,603 in the 9 affected
  tables, 49 in the 5 that cannot say). Where the bit can be trusted — the 4
  clean tables and every 4-byte page — such a cell is missing **0 times in
  105,345**, and in 97F0007XCB2001042 a position-matched control (the same
  neighbour pattern at the other 15 positions of the word) finds 1 missing in
  2,058,380; so the unverifiable cells are almost always the zeros they read
  as. That the cause is an x87 load/store quieting a signalling NaN is an
  inference from the bit's position; the file does not state it.
  The decoder reports per table (`canivt_status_nan_quieted`, a source-side
  loss, so strict mode leaves it a warning): an affected table, or one that
  cannot say, with its count of unverifiable cells; a table whose bit verifies
  is quiet. `ivt_options(quieted_bit = "missing")` reports the unverifiable
  cells missing (reason unstated) instead of zero, for a user who wants to
  compare the two readings.
- **A masked word may be one bit short of the truth, and only there.** At every
  other mask position the mask never contradicts the presence record; a page
  where it does is `contradictory` and contributes nothing.

The **`SP3_AVQOPM_97F0007XCB2001042`** discrepancy recorded here earlier — the
popcount running 8–10 per geography under the viewer's `N` count on 11 of 12
sampled geographies — was the *popcount* era's measurement, taken before the
index was understood and therefore blind to the dropped all-zero words. The
decoded mask now answers with 1,586,079 missings and the table's own arithmetic
backs it: over 3,053,547 sex-Total coordinates whose absent cells are all masked,
`Total − (Male + Female)` has median 0 and mean −0.2, while the 44,799
coordinates with cells reported missing fall short by a median of 25 (30 where
both sexes are missing, `frac > 0` = 1.000).

Across the corpus the mask never contradicts the presence record outside that
one bit of those words: **0 contradictory pages** in 1,863,282.

This form is **universal across every vintage** in the corpus (1981 and 1991
profiles, 1996/2001/2006 census, 2011/2016, Borealis surveys, 2021).

### Words past the mask: a stale 16-bit copy

On **11 corpus tables** some pages' word index sets bits *past* the mask's
`rec_bytes / width` words: `97-555-XCB2006058` (11,463 words),
`SP3_AVQOPM_97F0007XCB2001042` (6,877), `97F0015X` (3,113),
`97-563-XCB2006072` (1,567), `94-581-XCB2006004` (904), `pid59227` (805),
`95F0495XCB2001004` (591), `95F0171X` (473), `SP3_APKNWC_100801` (47),
`SP3_BJFWAP_95F0377XCB01005` (10), `95f0491xcb01004` (3) — 25,853 words on
2,322 pages, all `b3 = 0x0c` (the 128-byte index), all value width 4 or 8.

Such a word, at index `j`, is **the mask's own bytes `2j, 2j + 1` again**:

- It is a 16-bit integer written as a *number* in the page's value type: a
  sign-extended int32 (`d8 80 ff ff` for `0x80d8`) or a double (`-1.0` for
  `0xffff`). 25,853 of 25,853.
- Its 16 bits are a **subset of the mask's u16 at byte `2j`** — 25,853 of
  25,853; equal on about 94 % of the words first measured (22,476 of 23,885).
  The index bits run from `rec_bytes / width` up, so the words cover the
  mask from bit `16 · rec_bytes / width` on (its upper half at width 4, upper
  three quarters at width 8), and never reach its end.
- Where a word falls short of the mask, the missing bits are at the END of the
  run: on 2,135 of the 2,322 pages the words together are an exact
  **bit-prefix** of the mask (`.` = neither, `1` = both, `x` = mask only;
  97-555 entry 173, bits 1024–1183):

  ```
  ......11..11..11..111.11..11......11..11..11..11..11..11..11..11
  ..11..11..11..11..11..11..11..11..11..11..11..11..11......11..11
  ..11..11..11..11..11..11..xx..xx
  ```

  The other 187 pages (139 of them on the two Census of Agriculture tables)
  are a subset that is not a prefix.

So the words are an **earlier state of the same mask, in 16-bit words**. The
reading that fits all of it: the page was first written with int16 values —
where a tail word is 2 bytes and index bit `j` addresses mask bytes `2j, 2j + 1`
— and was widened when a value outgrew int16; the tail words were converted
with the values (hence sign-extended numbers), the mask was rewritten in the new
width over index bits `0 … rec_bytes/width − 1`, and the old index bits above
that were never cleared. That cause is an inference — nothing in the file
declares it — but the content is not: the words say nothing the mask does not.

This is also why the earlier per-cell-code sweep (16 encodings of `W ∈ {2,4}`
bits per code) found nothing, and why the block's size correlated with no
per-cell quantity: it is a 1-bit plane, addressed by the index and not from the
block's start, and its length is wherever the copy stopped. The "flag word
vocabulary" (`0x3333`, `0x1111`, `0x33FF`, nibbles from {0,1,3,7,b,f}) is the
mask of a table whose innermost dimension has four members.

The decoder checks every such word (`ivt_status_stale()`: an int16-valued
number whose bits lie inside the mask's bytes `2j, 2j + 1`) and counts the ones
that pass as `stale_words`, quietly. A word that fails is counted as
`extra_words` and warned about (`canivt_status_extra_block`) — 0 corpus-wide.
Neither ever moves a status bit: the mask is the rebuilt first `rec_bytes`.

### `b0` high nibble `0xa` — the self-describing status array

**Rebuild the sparse block first** (the index above) — everything below is read
off the reconstructed block, never off the raw tail bytes.

The block opens with a 3-byte header and a 2-byte array intro:

    [form:u8] [0x02] [W:u8] ...        W = BITS PER CELL, one of 01 / 02 / 04 / 08

    form 0x01 (plain):            01 02 W        01 W    code array at byte 5
    form 0x02 (count-prefixed):   02 02 W <u16>  01 W    code array at byte 7

The intro is `[01][W]` — it repeats the width, which is what makes it a usable
gate. (Reading it as a literal `01 02` is what long hid the `W = 4/8/1` pages:
they open `01 02 04 01 04`, and a page whose intro says `02` while its header
says `04` is not a page at all.)

Codes are `W` bits wide, **MSB-first and NOT pair-swapped** (the mask
convention, not the presence one), addressed at the **same padded
presence-grid bit** as the presence record — `lay$grid$bit`.

**`W` is a storage choice, not a dialect.** A page uses the narrowest declared
width that holds its largest code; the width changes how many bits a code
occupies, never what it means.

**What a code MEANS is declared by the file, in its own legend at header slot
`@698`** (`ivt_f2_status_legend()`, markers.md §H.1): symbol plus bilingual
wording, one record per code, in code order. There is no universal vocabulary —
the same symbol sits at different codes in different lineages:

| lineage | n | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|--:|---|---|---|---|---|---|---|---|---|
| NDM census (`98100xxx`, `98-10-xxxx`) | 51 | `..` | `X` | `...` | `F` | `0 s` | | | | |
| profiles 1981–2011, 2016 `98-400-X`, 2021 custom | 31 | `-` | `..` | `x` | `...` | `F` | | | | |
| 2011 NHS (`98-312-X`, `99-012-X`) | 2 | `-` | `..` | `x` | `...` | | | | | |
| Business Register / Business Patterns | 13 | `-` | | | | | | | | |
| Borealis survey (UCR, `00040xxx`, `SP3_RHUXA9_*`) | 13 | `•` | `••` | `0 s` | `x` | `®` | `•••` | `  ` | `F` | `z` |
| Borealis justice (`table_5_c` / `table_6_c`) | 3 | `-` | `#2` | `#3` | `#4` | `#5` | `#6` | `#7` | `#8` | |
| Borealis `optab` | 2 | ` ` | `..` | `--` | `x` | `...` | `F` | `xx` | | |

(115 of the 170 ledger tables declare a legend; `n` counts them. Two details
the bytes insist on: the census lineage writes **uppercase `X`** where the
published legend prints `x`, and the survey lineage's dot symbols are written
either as ASCII periods (`2e`, `2e 2e`, `2e 2e 2e`) or as UTF-8 bullets
(`e2 80 a2` …) depending on the deposit — same codes, same wording, different
bytes. The justice tables name codes 2–8 `#2`…`#8`, all worded "Missing value":
a file may decline to distinguish its own reasons, and that is still the file
speaking rather than a parser guessing.)

Two things are constant across every legend. Code `0` is a cell that carries a
value, or a genuine zero (filler byte `0x00`). And code `1` is the file's own
*nothing here* — `-` "default missing value", `..`, `•` "no data" — with the
**grid** deciding which nothing: at a padded position, one the layout says is
not a cell at all, it is filler (`0x55` at `W = 2`, `0x11` at `W = 4`); at a
real cell it is that published symbol. The decoder never has to choose, because
`coords_of()` already drops padded positions on geometric grounds; what survives
that filter is the symbol by construction.

This is why the codes `≥ 4` stayed open so long while looking like a
ground-truth problem: they were never one. 98-400-X2016203's 1,275,435 code-4
cells are `...` **not applicable** — its legend simply starts one symbol
earlier than the census one — and the `SP*` survey deposits, which ship the
`.ivt` alone with nothing published to check against, name all eight or nine of
their codes themselves. All 47 corpus tables that write a `0xa` array declare a
legend, and `canivt_status_code_unknown` no longer fires anywhere in the corpus.

### Validation

Counting codes over the whole block and comparing against the `Symbols` columns
of `getFullTableDownloadCSV`, in **both** directions (every published symbol
accounted for, and no code without one):

| table | `..` / code 1 at real cells | `x` / code 2 | `...` / code 3 |
|---|---|---|---|
| 98-10-0002 | 612 / 612 | – | 735 / 735 |
| 98-10-0013 | 330 / 330 | – | 212 / 212 |
| 98-10-0010 | 0 / 0 | – | – |
| 98-10-0040 | – | 10 / 10 | 49 / 49 |
| 98-10-0655 | – | – | 2,600 / 2,600 |
| 98-10-0658 | – | – | 1,348 / 1,348 |
| 98-10-0128 | – | 389,888 / 389,888 | 1,466,488 / 1,466,488 |
| 98-10-0023 | – | 913,992 / 913,992 | 32 / 32 |
| 98-10-0129 | – | 1,485,120 / 1,485,120 | – |
| 98-10-0478 | – | 6,853 / 6,853 | – |

Exact on every code on all ten, including 2.8M flagged cells, and the
present + absent totals reproduce each published grid exactly (71,084 / 38,129 /
2,464 / 12,528 / 11,154 …). The `..` rows are the decisive ones for code 1:
98-10-0002's 612 arrive as 12 on its `W = 1` pages plus 600 on its `W = 2`
pages, so the *same* code carries the *same* meaning across a width change
inside one file. (`E` "use with caution" and `r` "revised" attach to cells that
carry values, so they are not in this array at all — which is why the present
cells are uniformly code 0.)

**Positionally**, indexing the array at the presence-bitmap cell index on
98-10-0655 reproduces the published symbols over all 11,154 cells with zero
errors; 98-10-0040 joins 59/59 with nothing unmatched in either direction.

Three structural checks, all corpus-wide over the 1,273,173 `0xa` pages of the
170-table ledger, and none of which uses any external ground truth:

- the length gate `popcount(index)·width == tail length` passes on
  **1,273,173 / 1,273,173** pages;
- a cell that **carries a value** has code `0` on every page, at every `W`;
- **every** grid position the decoder drops as padding carries code `1` —
  166,965,381 of them, at every width, with the padding set computed from
  descriptor and slot geometry alone and the codes from tail bytes alone. The
  converse does *not* hold, and that is the point: code 1 also lands on 68,850
  **real** cells, and those are exactly the published `..`.

Two files (`ord-08035_ct1_2021`, `SP_U649IE_optab13`) mix `W = 2` and `W = 4`
pages, which on its own rules out the width carrying meaning.

### This overturns "an absent cell is a zero"

It is not. On 98-10-0655, cross-tabulating the presence bit against the status
code against what StatCan publishes:

| presence bit | status code | published |
|---|---|---|
| present | 0 | a real non-zero value (4,904) |
| **absent** | **0** | **`0.0` — a genuine zero (3,650)** |
| **absent** | **3** | **`...` — not available (2,600)** |

Absence is the union of two different things, and **the status block is the only
thing that tells them apart**. This is true in *both* forms and in every vintage:
a `0x8` page's mask says the same thing more crudely (masked ⇒ zero, unmasked ⇒
missing) and a `0xa` page's array adds the reason code. There is no vintage for
which "absent ⇒ zero" is safe a priori — only tables that happen to publish no
missings, where the mask coincides with the presence complement.

Whole-geography suppression (`metadata$geographies$has_data`) remains correct; it
is a coarsening of the per-cell signal, and stays the right answer for a
geography with no stored cells at all.

### The three "incompatible packings" were one bug

The addressing was long thought to be per-lineage, and three packings were on
record: 98-10-0655/0658 at the padded presence-grid cell index, 98-10-0040
"packing tighter" (a 24-byte geography stride = 96 codes against a padded 128),
98-10-0128 in per-member sub-blocks shaped
`[8 codes][48 filler][variable data][48 filler]` with a page-varying data
length. All three were the **same rule read without the sparse rebuild**: the
dropped all-zero words shift everything after them, and each table's typical
zero-run length produced its own apparent packing. Rebuild the block and one
rule covers the corpus. 92,790 of the corpus's `0xa` pages do drop an interior
word.

### The codes ≥ 4, and how they closed

Codes `4`, `5`, `7` and `8` occur on **2,106,327 absent cells over 13 of the 170
ledger tables**. They were open for exactly one day, recorded as blocked on
ground truth — 98-400-X2016203's Beyond 20/20 viewer is **retired** (every
`Rp-eng.cfm` / `CompDataDownload.cfm` request now 302s to `srvmsg404.html`) and
the `SP*` tables are Borealis deposits that ship the `.ivt` alone. The
`@698` legend closed them without any of it:

| code | cells | tables | what the files' own legends say |
|---|---|---|---|
| `4` | 1,282,224 | 98-400-X2016203 (1,275,435), `ord-08035_ct1_2021`, `SP3_WLOGGX_00040207`, `SP_U649IE_optab13` | `...` not applicable (census-crosstab/profile lineage); `x` suppressed (survey, `optab`) |
| `5` | 25 | `SP_BXW0XU_optab12` | `...` not appropriate or not applicable |
| `7` | 174,310 | `SP3_RHUXA9_404`/`_103`, `SP3_WLOGGX_00040200`/`_00040207`, `SP3_A2FD0W_02560006` | data not available for this reference period |
| `8` | 649,768 | the `SP3_RHUXA9_*` survey lineage | `F` too unreliable to be published |

The guess recorded here before the legend was found — that 98-400-X2016203's
code 4 might be `F`, because it lands on *Average age* / *Median age* × the age
group *0 to 14 years* at Canada/Total/Total, a cross-classification conflict —
was wrong in the symbol and right in the reading: the file calls it `...` **not
applicable**, which is exactly what a cross-classification conflict is.

One residual structural oddity: on every `W = 1/2/4` page the width is the
narrowest that holds the page's largest code, but `W = 8` pages top out at code
8, which four bits would hold. The width is over-wide there, not meaningful.

Form incidence, from the earlier 171-**file** marker scan (a different sample
from the 170-table ledger): 33 carry `W = 2` status arrays — the 2021
NDM `9810xxxx` census tables, 2016 `98-400-X` crosstabs, and a couple of 2021
custom extracts. **No 1981/1991/1996/2001/2006 file has one.** Business Patterns
(`CBP*`) and the type-00 sub-A cluster carry no tail at all.

## The b3 head block and run-length absent tails (2006 vintage; b3 ≥ 0x0a)

The marker's fourth byte `b3` encodes an **auxiliary head block** of
`32·(b3 − 8)` bytes between the (b2-encoded) trailer and the dense value run:

    value run start = 4 + presence_len + trailer(b2) + 32·(b3 − 8)

`b3 = 0x08` (no head) and `0x09` (32 bytes) are the modern values — every `0xa2`
page in the corpus is `a2 01 03 09`, which is where the formerly hard-coded
"+32 on 0xa2 pages" constant came from; the head, not the marker family, owns
those 32 bytes. The **2006 census vintage** (97-563-XCB2006072, the first
decoded table of its kind) uses `b3 = 0x0a` (64-byte head) and `0x0c` (128-byte
head) on plain `0x82`/`0x84` `b2 == 0x00` pages. Verified against the page-size
equation on all 14,381 of its pages (byte-exact tail reconstruction on 14,111;
the rest carry writer slack/truncation, below). The head's *content* is
per-geography records (wholly-suppressed geographies carry `EE EE / E0 00`
sentinel words; published ones a small value + `E0 00`), semantics unproven —
the decoder skips it.

Pages with `b3 ≥ 0x0a` also append a **suppression tail** AFTER the value run.
This was originally read as a bespoke run-length coding — one mask field per
(geography, outer-data-dimension member) with ≥ 1 missing cell, in ascending
(geo, member) order, each field the missing-cell mask over the inner dimensions
in presence-nesting order (97-563: 9 `Presence of income` nibbles, each the sex
mask with Total/Male/Female at bits 3/2/1, so a wholly-missing slice is nine
`0xE` nibbles, `ee ee ee ee e0`), split into value-width units with all-zero
units dropped. **That reading is superseded**: it is the same sparse
index-addressed word array as every other `0x8` tail (§"the bare absent mask"),
and what looked like "fields with dropped units" is simply the index skipping
all-zero words. The `b3` head IS the index. The two descriptions agree on the
bytes; the general one also says *where* each word goes, which the run-length
reading could not. On 14,111 of 14,381 pages the reconstruction is byte-exact
from the presence bitmap alone — on **this** table nearly every cell absent from
the presence bitmap is flagged (the decoder now reports 1,485 unflagged, 405 of
them beyond the written mask), so here the tail is close to a complete
absent-cell inventory, and the published-value semantics hold for it: the store
keeps only non-zero cells and an absent cell renders `0` in the b2020 viewer
(validated on 97-563: 3,487/3,487 stored cells viewer-exact and all 833
absent sampled cells render 0, over 32 geographies — Canada through deep-tail
member 57,523, 20 of them random, including wholly-empty ones — the 2006
tabulations zero-fill area-suppressed small areas, so a suppression zero and
a true zero are indistinguishable in the published table; the per-geography
`has_data` signal remains the recoverable suppression marker). What used to look
like "benign writer artifacts" on the remaining pages — stale bytes beyond the
true tail, truncated tails, dropped all-`0xE` record groups — is accounted for
by the index: the length invariant `popcount(index)·width == tail length` holds
on **all 14,381** of the table's pages. The *value* decode still keys **only** on
the presence bitmap and the head size (values = the `popcount` ints/floats at the
head-adjusted start; `b2 == 0` exact-fit is asserted only for `b3 ≤ 0x09`); the
tail is read separately and only on `read_ivt(missing = TRUE)`, so it can never
affect a value.

98-400-X2016203's `a2 01 03 0a` pages are this same layout; its formerly
"non-exact `b2 == 0` pages" were an artifact of the u8-misread Selected
characteristics count (825 read as 57) mis-nesting the presence geometry —
with the u16 width tag the table is SUPPORTED and viewer-validated cell-exact
(2026-07-04).

## Dense pages (1991 profile exports; marker high nibble 0x0)

The 1991 profile tables (98F0172X "Profile of Census Tracts - Part B",
95F0170X "Census Divisions and Subdivisions - Part B") mix the sparse pages
above with a **dense variant** whose marker high nibble is `0x0` (`0x02`/`0x04`/
`0x08`, low nibble still the value width):

    [b0][01][u16 count]  then  count × width bytes of values

No presence record, no trailer, no head: one value per **in-page grid position
in grid order**, with absent/zero cells stored as **literal zeros**. `count`
covers at least the full window (2048 positions on these tables) and may run
past it as zero padding (observed 2048/2080/2112/2176; every extra value is 0,
as are the last window's positions past the geography count). Every dense page
fits its directory entry EXACTLY (`4 + count·width == size`), which is the
pre-flight rule for the variant (`ivt_page_preflight()`); the whole-marker test
(`ivt_f2_is_marker()`) accepts `[02|04|08] 01` with a positive count, since
bytes 3–4 are the count, not `b2`/`b3`.

These tables are otherwise the ordinary unified layout — `Values(1) ×
Profile(529) × Geography` with geography LAST (the profile lineage,
cf. 97-570-X1981004) and straddling the presence record: 98F0172X = 2 windows
of 2048 over 4,063 geographies → exactly 529 × 2 = 1,058 directory entries;
95F0170X = 3 windows over 5,602 → 529 × 3 with the directory walk identical.
The historical "non-rectangular Σcount" puzzle was an artifact of a truncated
directory read (the `0x0_` markers were rejected, so `ivt_idx0()` fell back to
the wrong base) plus the pre-fix inline-geography member order. The sparse
pages of these files are the standard container (`82 01 80 08`, `84 01 40 08`,
`88 01 00|20 08`; the `b2 == 0` ones exact-fit). Viewer-validated cell-exact
on both files (22 and 20 geographies × all 529 characteristics, incl. every
window boundary, Canada/deep-tail members, and the Ottawa-Hull block the
viewer's dropdown re-sorts — join viewer ground truth by NAME).

## Geography index

- Per-geography page directories start at `IVT_IDX0 = 37167`, stride
  `0x1000` (4096 bytes; a property of this table — strides are computed
  per file from the descriptor, see `ivt_layout()`). Directory `n` (0-based) is metadata
  **Member ID `n + 1`** — i.e. geographies are in metadata member order.
- ⚠️ **Critical gotcha:** the directories are grouped 8 per `0x8000` region (the
  first 288 of each 0x1000 slot are used, the rest is zero padding). An early
  version strided by `0x8000` and so read only every 8th geography (21 of 166).
  The correct stride is `0x1000` → **166 geographies**.
- Each directory holds up to `IVT_PAGES_PER_GEO = 288` entries
  `[u32 offset][u16 size][u16 size]` (the two size fields are equal). An entry is
  valid when the sizes agree and `1e6 < offset < filesize`.

## Pages (positional coordinate)

Directory entry `k` (0-based) maps positionally to the outer dimensions:

```
age    = k %/% 32
hh     = (k %/% 2) %% 16        # household type
window = k %% 2                 # 0 -> Period members 0..7, 1 -> 8..12
```

A page is `[4-byte header][presence bitmap (256 B)][dense value array]`.

Header byte 0 encodes the value layout:
- low nibble `0x4` → int32 cells, `0x2` → int16 cells;
- high nibble `0x8` → values follow the presence bitmap directly, `0xa` → a
  `0xFF` separator run + a 2-byte prefix precede the values.
- Seen: `84` int32/plain, `a4` int32/sep, `a2` int16/sep, `82` int16/plain.

## Presence bitmap + value codec

The 256-byte presence bitmap is a positional, dimension-**padded** map:

- 32-byte rows = one Period (row `r` → period `window*8 + r`).
- Within a row: Statistics at byte `stat*8` (stat 3 slot is padding); within that
  8-byte block Housing indicators 0..5 (6,7 are padding), **but the two bytes of
  each adjacent housing pair are stored swapped** — read the presence byte at
  `stat*8 + bitwXor(housing, 1)`.
- Each presence byte's bits 7..1 flag Tenure members 0..6 (bit 0 is pad);
  `0xFE` = all 7 tenure present. popcount = number of stored values for the group.

Values are **dense over present cells**, unaligned little-endian int16/int32 per
the header. The value stream is in plain `(period, stat, housing, tenure)` order;
only the presence *bytes* are pair-swapped, not the values. Iterate groups
period-outer → stat → housing-inner, and within a group tenure `t = 0..6` using
bit `7 - t`.

General principle (also seen in the 1991 format): presence granularity = the
innermost dimension; the "present" marker is `2^n − 2` over that bit-width
(Tenure n=7 → byte `0xFE`); the bitmap is padded to fixed per-dimension strides.

**The stride padding is DECLARED, not derived (2026-07-23).** Every dimension's
slot directory carries a member-code block `81 02 <alloc-u16> 16 00` (or, for
the survey generations' reference-period dimensions, the time-series member
table `81 02 <alloc-u16> 08 00`) whose leading u16 is the dimension's allocated
member-slot capacity. The presence-bit nesting and the page-directory entry
strides both pad each level to this **declared allocation**
(`ivt_f2_dim_slot_alloc()` → `ivt_layout()`); it equals `nextpow2(count)` on
almost every table — which is why the derived-`nextpow2` model decoded the
corpus — but can exceed it (LFHR Table-023's Hours: 32 slots for 10 members,
whose windows-of-4 occupy 8 directory slots — the once-mysterious
"doubled-window directory"). On chunked >1024-member dimensions the u16 is a
block-local allocation (1024) smaller than the member count; the layout then
falls back to `nextpow2(extent)`, exact for those layouts. The block's
mid-section (between the u16 and the tail Pascal member codes) is still
undecoded and likely carries per-slot flags (cf. markers.md §E.1).

## Codebook (labels, geo ids, footnotes)

At the end of the file, each dimension stores several parallel, member-ordered
arrays of length-prefixed ("Pascal": 1 length byte, then that many text bytes,
0x00-separated) **latin-1** strings. For each dimension: member ordinals, the
member name (EN then FR). For Geography additionally: level name, abbreviations,
classification code, and the full **DGUID** (`2021A000011124` = Canada,
`2021A000210` = Newfoundland and Labrador, …) — these are the canonical
geographic identifiers and align with the geography index order.

- Member names carry **leading-space hierarchy indentation** (`  Owner`,
  `    With mortgage`); `canivt` exposes the raw label and a derived `depth`.
- English member-name blocks start with `Total - <dimension>` (except Statistics,
  whose first member is `Number of private households`); `canivt` selects the
  English block by that keyword + the expected member count.

### Value-entry block framings (strict positional parse)

Each codebook value block (one attribute × one 256-member chunk × one language,
addressed exactly by its dimension's block directory entry — see the header
section-pointer table) carries one of two byte framings, decoded by
`ivt_f2_dir_entry_members()`:

- **Plain member array** — `[01 01][u16 payload_len][u16 n_slots]` then exactly
  `n_slots` records `[len][text][00]`. `payload_len` = entry length − 4;
  `n_slots` is the chunk size **padded to a power of two** (a 91-member chunk
  stores 128 slots, a full chunk 256), the pad being **empty records** `00 00`.
  An **absent member** (one carrying no value, e.g. 98-10-0662's derived
  aggregate "Canada outside Quebec and New Brunswick") is likewise an explicit
  empty record, keeping every member at its positional slot. A record's `len` is
  a single byte, so values are **capped at 252 bytes** (`0xFC`; longer texts —
  some `DQF_NOTE` suppression notes — are stored truncated in the file itself).
- **Bit-headed dense array** — `[81 01][u16 nbits][bitstream][80|01]` then
  **unterminated** records `[len][text]`. The bitstream occupies
  `2*ceil(nbits/16)` bytes (u16-padded) and is **not** a per-member presence map
  (unlike the `[84 01]` footnote bitmap): measured on 98-10-0662's dense arrays,
  `nbits` far exceeds the member count and the popcount equals the records-region
  byte length + 1 — it is a per-**byte** map of the packed records region. So it
  cannot supply member positions. Absent members are **skipped** in the record
  run, so the values are re-aligned using the empty-slot pattern of a plain
  sibling block from the same chunk.

The generic run-scanner (`ivt_find_member_blocks()`) mis-handles both: it splits
a plain array at every empty record (an absent member or the pow-2 pad) and
fragments long records, and it cannot know a dense array skips members. The
strict parse is therefore the primary read wherever a block directory addresses
the entry; the scanner remains the classifier and the fallback.

### Footnotes

Footnotes live just before the member arrays. Each is framed as
`00? 01 01 <u16 length LE> [01] <text>` — the text is the footnote prose, the
`<length>` is its byte length (±1), and the language is given by the leading
`Footnote N` (EN) / `Renvoi N` (FR) marker (the `N` is always `1` and is **not**
the StatCan Note ID; the IVT does not record the Note ID per footnote).

NULs do **not** reliably separate footnotes — consecutive ones can be back to
back with only `\r\n` + framing between them. Instead, the robust delimiter is
that **footnote prose contains only "text bytes"** (printable ASCII, `\t\r\n`,
or latin-1 `0xA0..0xFF`), while every record's framing contains a NUL or a
sub-`0x09` control byte. So `canivt` extracts footnotes as **maximal runs of
text bytes** (`is_text_byte()` + `rle()`), keeping the runs that begin — after
optional leading whitespace — with a `Footnote`/`Renvoi` marker. The leading
whitespace tolerance matters because the length prefix's high byte is itself a
text byte when it is `\t`/`\n`/`\r` (e.g. a 2571-byte footnote has high byte
`0x0a`), which prepends a stray newline to the run.

This recovers all 10 EN + 10 FR footnotes for the reference table, each matching
the StatCan metadata `Note` text exactly. Footnotes are returned in file order
within each language (`number` = that position), since the IVT order differs from
the metadata Note IDs (footnotes are stored next to their dimensions).

**A second framing coexists across vintages**: `FOOTNOTE:<text>` /
`RENVOI :<text>` — all-caps, colon-terminated, **no number**. It is the 1981
profile's only footnote form, and it turns out to also carry real notes on the
1996/2006/2011/2016 tables that the numbered scan had silently missed (e.g.
98-400-X2016328's four commuting notes, the 2006 DA table's total-income
definition, twelve immigrant-status notes on 95F0223XDB96001).
`ivt_footnote_texts()` accepts both markers (case-sensitively, so the two
shapes cannot cross-match); numbering remains the caller's job.

#### Which member a note belongs to: the note columns

A dimension's field dictionary can declare two type-12 (u32) columns,
`_Description` and `_ItemNotes2`. They are the same kind of column in two
languages — the first holds the ENGLISH per-member text, the second the
FRENCH one — and each value is the ENTRY NUMBER of a text in the dimension's
own directory. Neither carries a language tag; the pairing is by field name
(4,111 / 4,029 texts over 146 tables bear it out). A column's chunks are
stored one of two ways:

```
84 01 <u16 n slots> <bitmap, pair-swapped, MSB-first, u16-padded> <u32 entry>…
      sparse: one bit per slot, then one entry number per SET bit
04 01 <u16 n slots> <u32 entry>…
      dense: one entry number per slot, 0 = none
```

Chunks follow in slot order (4,096 slots each on the two geographies large
enough to need a second). The entry named is one `01 01` text: the member's
NOTE where it is framed `Footnote N` / `Renvoi N`, the member's DESCRIPTION
otherwise (`metadata$dimensions[[k]]$description` / `description_fr`).
`ivt_f2_dim_notes()` reads the columns; `ivt_f2_dir_footnotes()` takes each
note's member and language from them, and a footnote entry no column names is
a dimension-scope note. Until 2026-12-04 the `84 01` block was read as a bare
"member bitmap opening the footnote region", with notes counted off against
it positionally — wrong wherever the bitmap also flagged a description, a
second chunk existed, or the column was dense (`coverage.md`).

### Chunked member-label blocks (data dimensions > 256 members)

A data dimension with more than 256 members stores its label blocks **chunked
exactly like the chunked geography codebook**: 256-member chunks in growing
groups of `G` chunks (`ivt_f2_geo_group_sizes()`: 1, 1, 2, 4, …), each group
laid down as its `G` English chunk blocks then its `G` French blocks, in slot-
directory order after the dimension's doubled-name marker; a trailing partial
chunk can be a **dense** `81 01` block (the strict parser handles both).
`ivt_f2_dim_dir_label_chunks()` (dimdir.R) assembles the runs, consuming a
candidate entry only when its record count equals the next expected chunk size
(interleaved framing blocks are skipped structurally). First instance:
98-400-X2016203's "Selected characteristics (825)" — groups 1/1/2, runs of
256 + 256 + 256 + 57 per language, all 825 EN labels exact against the B2020
viewer's row list.

### The master directory

`@544` points at a **fixed table of 16 eight-byte entry slots** (128 bytes):
`[u32 off][u16 used][u16 allocated]`, a null slot written `(0, 0)`. Measured over
the corpus (#9): no block starts within 128 bytes of the pointer (174 tables put
the first block exactly at +128), every non-null entry among the 16 is
well-formed, and what follows the 16th is not an entry (on 1003011 a "17th"
would point at offset 721153, length 1). `ivt_f2_master_dir()` therefore reads
exactly the 16 entries its slot record (slot 0) declares: a null slot is
skipped and a `used < allocated` entry is kept like any other, where the page
directory's sentinel rule would stop at it.

The older reader stopped at the first entry whose two u16s differed, the page
directory's end-of-table sentinel. In the master directory that is an ordinary
block written short of its allocation (`[14 used][120 allocated]` on the 1986
EA profiles), and stopping there truncated the directory on **77 of 192**
tables, which lost their title blocks, descriptor records and FR blobs. The
per-caller "re-read relaxed" workaround is gone.

### Identity via the master directory

The identity is text: the modern tables write `Product ID: … Title: …
Universe: …`, the pre-DGUID exports a bare `"<product_id>\r\n<title>"`, both
as `01 01 <u16 len>`-framed blobs that are **master-directory entries**, one
set per language. Which entries is declared by the language table (below,
"Zero-suppressed records"): `ivt_f2_master_identity()` (read-f2.R) reads the
English record's texts for the id, title and universe and the French record's
for `title_fr`, in every generation. It used to be a regex over the file's
first 8,000 bytes with a content-scored scan of the master directory behind
it; that read a superseded copy of the title out of a released block on one
extract and missed a text lying past byte 8,000 on two. (The header "title
pointers" `@40`/`@48` once used for this are free-list entries, see "Header
layout map".) The bare form's first line is taken as a product id only when
it is ONE token of at most 40 characters: with the full directory,
SP3_ZQENRG_EMPLOY1 exposes a `01 01` documentation blob opening
`"TABLE SUMMARY\r\nQuality of data:"`, a heading, not an identity. Its title
then comes from the title block.

## Zero-suppressed records (the `81 01` / `81 02` blocks)

Every block the master directory lists under an `81 01` or `81 02` tag is a
**fixed-width record with its zero bytes removed** (`records.R`):

```
81 01 <u16 nbytes>               <mask> <stored bytes>     one record
81 02 <u16 nrec> <u16 recbytes>  <mask> <stored bytes>     nrec records
```

The mask has one bit per record byte, addressed exactly like a value page's
presence bitmap — bytes **pair-swapped**, bits **MSB-first**, padded to whole
16-bit words. A set bit means "this byte is stored"; a clear bit means "this
byte is zero" and nothing was written for it. The stored bytes follow in record
order. The block length is therefore a function of the content, and the read is
gated three ways: padding bits past the last record byte are zero, no stored
byte is zero, and the block ends where its directory entry ends. Corpus-wide
**790 of 790** such blocks fit (313 `81 02`, 477 `81 01`).

Seen without the mask these blocks look like free text with irregular framing,
which is how they were first read. Each oddity of that reading is the
suppression:

| what the byte walk saw | what the record holds |
|---|---|
| a dimension name "stored twice", first copy cut at ~14 characters | two fields: a 16-byte short name (NUL-terminated, so ≤ 15 characters) and a 50-byte description |
| a count that is u8 or u16 "depending on the type byte" | one u32; its zero high bytes are not stored |
| a geography record with no `01` separator | the flag field is 0, so no byte is stored for it |
| a `[type][count] 01 01` record whose count sits elsewhere | the same three u32s with different bytes zero |
| French prose "bleeding" between the two name copies (2001) | stale bytes left in the name field after its NUL terminator; the string ends at the NUL |
| title, source and series text run together | three fixed text fields whose NUL padding is suppressed |

Three record shapes are identified:

**The dimension records** — `81 02 <ndim> 52 00`, 82 bytes per dimension, in
descriptor order (master-directory row [2]):

```
 0- 3  u32   member count
 4- 5  u16   type tag (storage / classification, never identity)
 6- 7  u16   class word: 0 almost everywhere; where set, 1 on a geography
             and 2 on a time dimension (28 corpus dimensions) — carried as
             `class`, not read: most geographies leave it 0
 8-11  u32   flag (1; 0 on some geography records)
12-27  char  short name, NUL-terminated
28-77  char  description, NUL-terminated
78-81  u32   unidentified
```

`ivt_f2_descriptor()` reads this block first and returns each dimension's
`count`, `type`, `short_name`, `description` and a `name` chosen from the two
text fields by their relation alone: the description when the short name is a
leading copy of it (the census record — "Household Size " / "Household Size
(3)"), the short name otherwise (a custom extract's display name beside an
unrelated description — "CondoStat/Type" / "Condominium status and structural
type" — or a survey variable beside its label — "REGION" / "Canada, Provinces
and Territories"). The block is master-directory entry 1 on all 192 corpus files, and the master
directory is the only place it is looked for.

On the `02 00 20 00` survey generation the record's count can exceed the member
count (the sub-A Business-Register files declare PROV/CAN 15 for 13 members,
CA/CMA 255 for 141), so there the codebook stays the count source and the
records supply names and types only (`ivt_f2_descriptor_02_named()`).

**The title block** — one `81 01` record, listed twice (English, then French;
rows [1] and [8]/[9]):

```
772 bytes (`04` generation)   sig[7]  title[255]  source[255]  series[255]
195 bytes (`02` generation)   sig[7]  title[60]   source[64]   series[64]
```

`sig` is the text `FACET0<digit>`; the digit is a format revision (`FACET04` on
most files, `01`–`03` on older ones), not a constant to match on.
`ivt_f2_title_blocks()` reads it; `metadata$title_en` / `title_fr` fall back to
the block the language table names for that language where the identity text
supplies none.

**The table record** — `81 01 20 00`, master-directory entry 2 on all 192
files: one 32-byte record about the table as a whole (`ivt_f2_table_record()`).
It was long called the "descriptor head", and its block header, mask and first
stored byte (`81 01 20 00 f0 .. .. 80 03`) a "descriptor signature". The file
does not name its fields; the corpus shows:

```
 2– 3  u16  3 on 164 files, 0 on 25, 1 on 3
 4– 5  u16  0 / 1 / 2
 6– 7  u16  periods per year: 0, or 1 / 12 on the time-series tables
 8–11  u32  first reference date, days since 0000-03-01 (0x7fffffff = none)
12–15  u32  last reference date
16–19  u32  20 on every file — the slot of dimension 1
20–23  u32  periods per year again
24–27  u32  0 / 1 (1 on 178 files); the byte the freed copy lacks
```

Nineteen survey tables declare a span (LFHR Table-051 1976-01 to 2010-01,
annual; Table-023 1987-01 to 2009-12, monthly), in the epoch of the
time-series member table. Observed, not declared by name, so
`metadata$table_record` (`ivt_f2_table_record_fields()`) reports the record
verbatim — one row per word, keyed by byte offset, no value converted. Nothing
in the decoder depends on the record.

A fourth shape, `81 02 <n> 00 20 00` (master-directory entry 7), is **the
language table**: one 32-byte record per language, `[u32 language][u32 title
entry][u32 notes-text entry][u32 second-text entry][16 zero]`, the entry
numbers indexing the master directory itself (0-based, unwritten entries
counted). `ivt_f2_languages()` reads it, and it is how the package knows
which title block is the French one and which text blobs hold which
language's identity and notes — nothing is paired by position or scored for
its language. A title block no record names is reported as
`metadata$title_undeclared`. Fields and corpus counts in `markers.md` §D.0a.
The slot-2 blocks are records of the same storage: the view the table opens
in (one 14-byte record per dimension: row, column or other, and its order),
also §D.0a, not read.

**The doubled-name records** — `81 02 02 00 56 00`: in each dimension's slot
directory, the dimension's NAME as **two 86-byte records, English then
French** (all 803 such blocks in the corpus hold exactly two):

```
bytes  0-17   char  short name, NUL-terminated
bytes 18-19   u16   unidentified -- NOT a language code (1/2 on 748 blocks,
                    but 0/0, 2/1, 1/3, 2/2, 2/3, 8/8 on the rest; read as one,
                    the accs "Fiscal year / L'année" pair swaps languages)
bytes 20-23   2×u16 unidentified
bytes 32-33   u16   50, the description field's width
bytes 34-83   char  description, NUL-terminated
```

`ivt_f2_namerec()` reads it; the name is picked from the two text fields by the
same rule as the 82-byte dimension record (`ivt_zs_name_pick()`). Bytes after a
field's NUL are stale buffer contents ("SEX\0ods"); read as text without the
mask they ran together into the French names "SEXods" and "erPériodes"
(SP3_GPVU3L_00060129). `ivt_f2_dim_name_fr_marker()` takes the French name from
these records. **Caveat:** the 2021 writer cuts both fields at 15 characters
("Statistics (3C)" / "Statistiques (3"), and a cut name cannot be told from a
complete 15-character one ("Unité de mesure") by its length. The
old text strip survives only for a marker whose block does
not decode, loudly (`canivt_name_fr_text`, which no corpus table raises).

### The Variable List: the full dimension names

Where the writer cuts the record names, the identity text states them whole,
on two lines — `Variable List: ` in the English record's declared texts,
`Liste de variables : ` in the French record's (`ivt_f2_vl_lines()` reads
each from its own language's texts, not from a window of the file head) (Windows-1252; the
apostrophe is `0x92`; a line can end in spaces). 51 of the 192 corpus tables
carry them, all 2016/2021-era census tables. Each entry is a name followed by
the member-count suffix StatCan's CSV column names carry (`Statistics (3C)`,
`Gender (3a)`, `(11A)`); the suffix NUMBER is the dimension's member count. A
one-member dimension may have no suffix (`Percent` / `Pourcentage`).

Nothing in the list addresses a dimension. It is in display order, not
descriptor order (98-10-0241), it never names Geography, and it can omit a data
dimension (98-10-0006's 718-member CMA dimension). So `ivt_f2_vl_names()` ties
each entry to the dimension whose own 82-byte record says it is that entry:

- **Splitting.** A name may contain `", "` ("Highest certificate, diploma or
  degree (6A)"), so a comma closes an entry only after a suffix, or after text
  equal to the record name of a one-member dimension ("Percent, Census year (2)"
  is two entries). A longer record name never closes an entry: it may be a cut,
  and a cut can end at a comma ("Âge (en années)").
- **Pairing.** Record count == suffix number, and the record name IS the
  writer's cut of the entry: `record == rtrim(substr(entry, 1, 15))` ("Population
  and" — 14 bytes — for "Population and dwelling counts (7)"). When two names
  would cut alike on 14 characters, the writer **inserts one `.`** into one of
  them before cutting; such a record, the `.` removed, equals the entry's first
  14 characters (98-10-0077 "Economic. famil" / "Economic family", 98-10-0357
  "Ethni.c or cult", 98-10-0079 "Census. family"). A suffix-less entry must equal
  a record name. Real periods ("EMP. SIZE RANGE") occur only in tables without a
  list.
- **One-to-one or nothing.** The list is adopted only when every entry pairs
  with exactly one dimension; otherwise the record names stay and
  `canivt_vl_names` (a `canivt_fallback`) fires. No corpus table raises it.
- **French** entries pair by POSITION with the English ones, gated on identical
  suffix sequences (which entries carry one included). The French text is the
  file's own and need not agree with the record: 98-10-0660 / -0662 read
  "Première lange officielle parlée (5)" over a "Première langue" record.

Names are kept with their suffix and win over the record name and the French
`Total - <name>` member, whose wording can differ (98-10-0644: "Âge" vs "Âge et
la première langue officielle parlée (10)"). Dimensions the list does not name
keep their record name, cut or not. Checked against WDS `getCubeMetadata`: 51/51
tables pair; English 194/195 and French 188/195 names agree, and every residual
is the file's own text (the typo above, curly apostrophes, a doubled space)
except 98-10-0006's omitted dimension.

## The declared container: slot table, coordinate widths, field dictionaries

Three structures state what the decoder used to work out. Each was measured on
the whole corpus (192 files, 830 dimensions) before anything was moved onto it.

### The header slot table

`u32 @12` → a table of `u16 @16` (32) records of `u16 @18` (14) bytes; on every
file it sits at 544. A record describes one block directory:

```
[u32 ptr][u32 alloc][u32 n][u16 chunked]         alloc == max(2, nextpow2(n))
```

`n` 8-byte entries at `ptr` — or, when `chunked` is 1, `ptr` is a table of u32
chunk offsets and each chunk holds `u32 @20` (4096) entries; the flag is set
exactly when `n` exceeds the chunk size. Slot 0 is the master directory, slot 1
**the page directory**, slot 2 the saved view, slot 11 the cell-status
legend, slot 12 the DQF legend, slots 20–31 the dimensions. The header offsets
known individually — `@544`, `@558`, `@572`, `@698`, `@712`, `@824 + 14·(k−1)` —
are records 0, 1, 2, 11, 12 and 20 + (k − 1) of this one table.

So the page directory is declared, base and length. `@558` is the low half of
slot 1's u32 pointer (the "low 16 bits" reading was a u16 read of it), and the
entry count next to it bounds every directory walk. Nothing validates the base
against a page marker, steps over leading blank entries, or scans for the
directory; a slot that fails the `alloc` / `chunked` identities is a refusal
(`R/slots.R`).

### The coordinate width

The dimension record's type word (the second u32 of the 82-byte record) is two
u16s: `[bits][class]`. `bits` is the width of the dimension's coordinate, and
`2^bits` its slot capacity — the padding of that dimension at every nesting
level, in the presence record and in the directory strides. `ivt_layout()` pads
by it; the result is identical to the previous layout on all 192 files, and the
straddling dimension's "doubled window", the survey lineage's oversized
allocation and the sub-A cluster's stride of 16 are all the same statement. The
sum of the widths, less the 11 bits a page holds, is the log2 of the page
directory's allocation on 187 of the 192.

### A dimension directory is a column store

Entry 0 of a dimension's directory is its **field dictionary**: a
zero-suppressed block of 34-byte records (`81 02 <n> 22 00`), one per column.

```
[u8 len][name 17][u16 flags][u16 type][u16 lang][u16][u32 index entry][u16 width][u16]
```

The index entry is a directory entry number; that entry is `04 01 <u16 n>` and
`n` u32 entry numbers, the column's **chunks**, 0 for a chunk never written.

- The **`Code`** column (type 10) is chunked by 1,024 slots, each chunk a
  `81 02 <alloc> 16 00` slot table (or the whole column is one `08 00` time
  table). Its live slots, over all chunks, are the dimension's members: how
  many there are, and at which slots. `n_chunks × alloc == 2^bits` on all 822
  dimensions that have the column. This replaces the member-array length, the
  chunk-run arithmetic and, for the type-00 sub-A cluster, the whole
  stride-tiling and reconciliation module: PROVSIC3june1997's industry axis is
  declared at slots 96..1672, PRVNAIC1dec1998's at {1..20, 1363, 1364}.
- A **text** column (type 8) is chunked by 256 slots. A chunk is `[u16 n_slots]`
  and one `[len][text][00]` record per slot (`00 00` for none), stored plain
  (`01 01`) or zero-suppressed (`81 01`). The value for a member is the value at
  its slot, so a deleted slot or a member list spread over chunks shifts
  nothing. The label columns are the text columns not prefixed `_`; `lang` says
  which is English (1) and which French (2). Where a file tags neither,
  dictionary order decides — but only when at most two label columns hold a
  value for any member; more is an attribute table, and the read declines.
- A **numeric** column (type 13, or 12 where it holds plain numbers) is one
  unsigned word per slot: `02 01 <u16 n>` + `n` u16, `04 01 <u16 n>` + `n` u32,
  or the same zero-suppressed BY THE WORD (`82 01` / `84 01`): a mask of one
  bit per slot, in u16 units, pair-swapped and MSB-first, then only the
  non-zero words. Three exist:
  - **`_Decimals`** — the number of decimals a member is displayed with. On a
    data dimension it differs by member and marks the rates among the counts
    (`"Percentage with an amount (%)"` 1, `"Average amount ($)"` 0). On the
    geography dimension of the 2021 tables it is one value for the whole axis,
    and that value is **the precision of the table's cells**: on 51 of 51
    tables measured, every stored value is exact at that many decimals and
    not at one fewer. Surfaced as the member table's `decimals` and as
    `metadata$decimals`.
  - **`_Sort`** (and `Order` on one table) — a display rank. The identity on
    133 of 162 columns; elsewhere a permutation that presents the members in
    an order other than the stored one (`"Less than 30%"` ranked last). A
    rank of **0** marks a slot that is not a member — the 1,262 retained
    entries of the Business-Register NAICS axes, the 13 slot holes of the
    CDCSDNAIC3dec2006 geography — and, on four survey time axes, the
    last-appended period. Equal to the member `ordinal` wherever both exist except on
    three dimensions, so it is surfaced beside it, verbatim, as `sort`
    (`geo_sort` for geography); `Order` separately as `order`.

One distinction the `Code` column draws that the old read could not: a slot can
be **used but not live**. The Business-Register NAICS axes mark 104 of 1,366
used slots live; the other 1,262 keep their code and label — the rest of the
NAICS codebook — but are not members: no cell addresses them and `_Sort` ranks
them 0. The live slots are the dimension.

### Member groups: the declared hierarchy

A slot record of the `Code` column can carry a pointer (bits 18–19: the
zero-suppression mask of a u16 stored after the slot's code). It is the
directory entry of the member's **group block**, one zero-suppressed record

```
[u16 kind][u32 own slot, 0-based][u32 n][n × u32 member slot, 0-based]
```

listing the members this member is made of. 99 dimensions in 42 corpus tables
carry them (2,160 groups, 22,434 links), geographies included. It is the
hierarchy as the file states it, and it says things label indentation cannot:
a member can belong to several groups (a total, a subtotal and a cross-cutting
aggregate all list it), and a dimension with flat labels can be fully
structured (CDCSDNAIC3dec2006: 5,880 census subdivisions under their census
divisions; the NAICS axis: Total over 103 sub-sectors). `kind` is 1 or 9, one
value per file. Under 1 the group is an aggregate: on all 33 such dimensions
the group's cell equals the sum of its members' cells on every one of 8.2 M
cells. Under 9 the group member holds values of its own — rates, rounded or
suppressed counts, overlapping categories — and 57 of 66 such dimensions
disagree with the sum. So the extra bit reads as "not the sum of its members";
that is an observation over the corpus, not something the file spells out.
Surfaced verbatim as `metadata$dimensions[[k]]$groups` (`member_id`,
`child_id`, `kind`); `parent_id` / `depth` remain the indentation reading.

The two hierarchies are complementary. 71 of the 99 group dimensions carry
no indentation, so the group is all there is. Where both exist they agree on
1,095 groups; 28 groups name what indentation cannot nest (a total written
at the same level as its components); and on the three Census of Agriculture
geographies 235 groups list only the run of members that directly follows
the parent (Canada → its first province), where the cells show the
indentation children to be the full set. A declared group is therefore not
guaranteed complete, and canivt derives neither reading from the other.

### Geography is a dimension: its attributes are dictionary columns

Nothing about a geography is stored specially. Its directory is the same column
store, and what a member carries is whatever columns the dictionary names:

- the **modern schema** (2016+ census tables) names one column per attribute,
  each in an `_EN` and `_FR` copy: `GEO_NAME`, `GEO_TYPE_DESC`, `GEO_TYPE_ABBR`,
  `GEO_LEVEL`, `PROV_ABBR`, `DGUID`, `ALT_GEO_CODE`, `PR_CODE`, `DQF_CODE`,
  `DQF_NOTE`, `TNR_SHORT_FORM` (names may be cut at 13 characters), after the
  display-label pair. Every output column is one of these, read at the member's
  slot;
- the **older and custom exports** name their own (`English Desc`,
  `Desc française`, `Geo Code`, `UID/IDU`, `Level/Niveau`, `DQ QD`, `GNR (%)`),
  mapped by the field name;
- the **older census vintages** hold a single display-label pair whose text
  combines several attributes — `"Vancouver (5915022) CY 00000"` (1991–2016),
  `"Abbotsford [932]"`, `"1001101 - Division No. 1, Subd. V"`. The column is
  declared; the split into name, code, type and flag is the one content-driven
  step, applied in the form most of the dictionary's labels take. A member that
  does not take it keeps its whole label as its name;
- an **origin-destination flow** geography holds a column of
  `<residence>/<work>` identifiers beside the combined label, and decodes as two
  geographies;
- a dictionary with **no text column** (Business Patterns DA tables, 1981 EA
  profiles) leaves the `Code` column's member codes as the geography.

A declared column always wins over a token parsed out of a label: a custom
extract whose label ends in the quality flag and whose dictionary also has a
`UID/IDU` column takes its identifier from the column. And no declared text
column is dropped: a field name only decides what a column is called. The
French copy of an attribute is surfaced as `<column>_fr`, a column outside the
known names under a slug of its own field name (`"POR GNR2AL (%)"` becomes
`geo_por_gnr2al`), and the third label column older tables carry
(`Unof. / Non-of.`, language tag 0 — the bare name, the name and type, or a
code, depending on the product) as `geo_label_unof`. Only a column that repeats
another value for value is left out. `canivt` has one reader
for all of this (`ivt_f2_geo_dict()`, `R/geography.R`); when a dictionary does
not parse there is no second, content-driven reader — the geography is left
empty with a warning.

## The older `02 00 20 00` survey-generation container

Every table discussed so far starts with the 4-byte signature `04 00 20 00`. A
second, older Beyond 20/20 container generation shares the last three bytes but
starts with `02 00 20 00` — byte 0 is a **container-generation tag** (`04`
modern census/custom, `02` an older split-definition survey product line), not
part of a fixed 4-byte constant. `ivt_family()` accepts byte 0 ∈ `{2, 4}`.
Corpus examples: Health Statistics at a Glance 1999 (the `00060xxx` series), the
1996 Census of Agriculture (`EDDTAB39`), and the 1996 Small Area Business survey
(`EMPLOY1`).

Everything **downstream of the signature is the same model** — page directory at
`@558` (low 16 bits, unwrapped the same way), pages framed as
`marker(4) + 256-byte presence + sparse values` with the same width nibble
(`2/4/8` = int16/int32/float64), and the same codebook region at the tail. Three
things differ, all confined to how the **descriptor** and **codebook** are read:

1. **No `FACET04` title block**, so the modern descriptor walk (which bounds
   itself on that title) cannot locate the end of the dimension records, and the
   generation's own quirks — a `04`-byte-separated "ANNUAL" time dimension, and
   `<display><description>` name pairs that are doubled and space-padded rather
   than exactly repeated — defeat the doubled-name walk outright. `byte 0 ==
   0x02` files therefore skip the descriptor block entirely: `ivt_f2_descriptor_02()`
   **rebuilds the descriptor from the per-dimension codebook** located by the
   header's own slot table (`@824 + 14·(k−1)`, the same slot table every
   generation uses). Each dimension's count comes from its member CODE array
   (`81 02 <alloc> 00 16 00`, `alloc = nextpow2(count)`) or label array; its name
   from the `81 02 02 00 56 00` bilingual name marker, falling back to a named
   schema field (`81 02 <n> 00 22 00`) then the descriptor's doubled reference
   name. A reference/time dimension with **no member array at all** (see below)
   was once sized by probing which small candidate count makes the value-page
   layout validate; with the declared reads in place no corpus file reaches
   that probe (`canivt_descriptor_02_probe`), and it was deleted 2026-12-04 —
   an unsizable dimension is a refusal.
2. **Usually no geography dimension.** On 31 of the 34 files this generation's
   `REGION`/`GEOGRAPHY` dimension carries no geographic identifiers (no
   identifier, level or geocode column, no `"name (code)"` label) — it is
   province/territory-level prose. `ivt_f2_geo_dim_index()` returns `0` for
   them, so the dimension stays an ordinary, fully-labelled data dimension:
   `metadata$geographies` is empty and `cells` carries no `geo` column. The
   rule is the same as for every other generation — the dictionary decides —
   so the three files that do declare such a column have a geography.
3. **The time-series member table** (`markers.md` §E.1) is how a reference
   dimension can exist with **neither a code array nor a label array**: a block
   framed `81 02 <alloc> 00 08 00` holding `alloc` one-byte member-**slot** flags
   (byte-pair-swapped, like every presence bitmap in this format — non-zero =
   populated slot) followed by one 3-byte little-endian **date** per populated
   slot, right-aligned at the block end. The epoch is **days since 0000-03-01**
   (the classic proleptic-Gregorian computational epoch); every observed date
   lands on 1 January of its year for an annual series, so member labels are
   *generated* from the dates rather than read as text. Deleted members leave
   **holes** in the slot numbering (one corpus table's three surviving periods
   sit at slots 1, 2 and 4) — the presence bitmap and page directory address
   members **by slot**, not by a dense 1..count range, so the layout carries a
   `dims[[k]]$slots` vector and `ivt_layout()`/`ivt_f2_cell_grid()`/`ivt_decode()`
   map slot positions back to member ids wherever it is present (a value landing
   on a hole warns `canivt_slot_hole` — it would indicate a mis-derived slot
   map, not a data-quality issue).

One more property of this generation is worth stating because it looks at first
like a missing decimal scale: **the stored values are complete integers, not a
fixed-point encoding**. The `b2` marker byte that looked like a candidate
"decimals" tag is (as everywhere else) only the value-width/trailer code, and a
byte-diff of same-shaped facet codebooks turns up nothing but member-count
bytes — there is no decimals byte anywhere in the container. Each facet member's
own `_Description` text states the unit the integer is already in (e.g. a total
fertility rate is stored as "children per 1,000 women", so `3840` means 3.84 per
woman) — `ivt_members()` surfaces that text as `description`/`description_fr`
when it can be mapped to a member unambiguously. No scale warning is emitted;
`read_ivt()` returns the raw integers unchanged.

## Validation

`tests/testthat/test-decode.R` checks (against the StatCan CSV/known values):
166 geographies, all DGUIDs present, dimension member counts `166,9,16,13,3,6,7`,
7,489,464 decoded cells, and Canada's published tenure totals
`14687350, 9787420, 5870875, 3916550, 4899925, 576625, 4323300`. The pure-R
decode of the whole file takes ~4–5 s.

## The 1991 census variant (E9101 / `1003011.IVT`)

The **1991 census** Beyond 20/20 format is the same container *family* as 2021.
Reference table here is **E9101** (`1003011.IVT`, 26 MB) — "Population by Single
Years of Age (110), Showing Sex (3)". 3 dimensions: Geography(41,859, incl.
enumeration areas) × Age(110) × Sex(3) = 330 cells per geography.

**Fully decoded** — `read_ivt()` reads it through the same shared path as every
other vintage, and it is one of the six cell-exact reference tables. This section
is kept as the byte-level record of *how* the variant differs; the section
headings below are historical, and the one marked "not yet cracked" was solved in
place (see the note in it). The findings were established by direct analysis
against scraped per-geography ground truth (Canada + provinces, GIDs
1,2,3,9,10,11,13,14 — see the sibling `censusmapper-import` repo).

### What is solved & verified
- **Container / page directory.** Pages begin with marker `82 01 80 08` (a
  sub-record marker `84 01 40 08` also occurs). The page directory lives at byte
  **2023**: 8-byte records `[u16 size][u16 dup][u32 offset]` (sizes equal),
  ~10,169 pages. Each page packs **~4 geographies** (not one geo per page as in
  2021); their value runs are concatenated.
- **Codebook.** Same end-of-file Pascal-string member arrays as 2021. Table
  identity, the 3 dimension declarations, and all geography members decode;
  geography **codes are inline** in the label as `"(code)"` + a trailing flag
  (2021 stores DGUIDs in a separate array).
- **Footnotes are a single text blob** (`ivt_f2_legacy_footnotes()`), not the modern
  framed `Footnote N` / `Renvoi N` records. The notes block (header `01 01 <u16 len>`,
  running to EOF, referenced from the header section table) holds sections
  Note / Footnotes / Abbreviations / Special Notes; the footnotes are `(N) <text>`
  lines under the **"Footnotes"** header, ending at the next section header.
  Validated: 40 footnotes (1..40) for 1003011. `ivt_f2_metadata()` uses this for the
  legacy format and the framed parser for the modern one.
- **Geography codebook PORTED to canivt (then `ivt_f2_geo_inline()`; since 2026-12-03 the dictionary read, `ivt_f2_geo_dict()`), validated exact
  for all 41,859 geographies.** Each entry packs `"<name> (<GEOUID>)   <dqf_code>"`:
  a **bilingual** name (`"English | French"`, e.g. `Newfoundland | Terre-Neuve`),
  the bare **GEOUID** (a shortened DGUID — the 2016+ DGUID prepends a year and a
  statistical-area-type/schema prefix that pre-2016 tables lack; e.g. 1991 `10` ↔
  2021 `2021A000210`), and the 5-digit **data-quality flag**. First-appearance
  de-duplication on the unique GEOUID yields member order (the same idea as the
  2021 DGUID stitch). For enumeration areas the name equals the code.

#### Inline combined-block format variants

The label's grammar is declared nowhere, but its code token is: on every
parenthesised and code-first table of the corpus the code inside the label
equals the member's identifier column, or its `Code` column where there is
none. The reader checks each split against that and warns
(`canivt_geo_label_code`) when a code is backed by no column (no corpus
table: the `"<name> [<code>]"` labels of the Census of Agriculture tables
belong to a dimension that declares no geography, and are kept whole). A custom
extract's `"<name> <flag> (<rate>%)"` is cut where its declared quality flag
begins.

The inline geography "combined block" packs the member's name, code and (usually)
a data-quality flag into one string, but the field ORDER differs by vintage. Two
patterns cover the corpus, tried in order by `ivt_f2_parse_inline()`:

- **Flag-trailing** (`IVT_F2_INLINE_PAT`), the common form — `"<name> (<code>)
  [<type_abbr>] <flag>"` (1991/2006/2011) and its comma variant `"<name>
  (<code>), <type_abbr> <flag>"` (a few unorganised CSDs, plus the 2016 tables'
  trailing ` (<pct>%)` non-response rate). The code sits in the FIRST parentheses,
  the numeric flag last.
- **Code-trailing** (`IVT_F2_INLINE_PAT2`) — `"<name>[, <type_abbr>] (<code>)"`
  with **no flag**, the code in the LAST parentheses (the 2006 custom-order
  crosstabs `cro0172986_ct.7/8`: `"East Kootenay, RD (5901)"`, `"Elkford, DM
  (5901003)"`; the name keeps its `, <type>` suffix as StatCan displays it).
  Tried only after the flag-trailing form, so the older vintages are unaffected.

The block is read **positionally** from the geography dimension's slot directory
(historically `ivt_f2_geo_inline_dir()`; the same blocks are now the dictionary's label-column chunks), which lays down, per 256-member chunk, several runs:
two combined runs (English then French — often near-identical, only province-level
names translate) plus separate code / type / ordinal arrays. Both combined runs
are parsed, giving `geo_name` (English, chosen by `ivt_f2_frscore()`) and
`geo_name_fr`; the bare-code run supplies the `geouid`. Low-level geographies with
no name (a code-only member) simply carry the code as the name — expected.

#### The geography layout is NOT declared in the header

Earlier notes read header `@40`/`@48` as out-of-line title pointers whose
presence signalled the "legacy" format, and a u16 at `@32 + 52` as the
geography count. Both were readings of the free list (see "Header layout
map"): they held on the reference tables because a file written once frees
those blocks first. The geography count is the geography dimension's record
(`ivt_f2_geo_count()`); the geography itself is read from its field dictionary
whatever the vintage; identity comes from the texts the language table names
(master-directory entry 7), never from text found at a fixed position.

#### The dimension descriptor (`ivt_f2_descriptor()`) — all dimensions

The descriptor (the master directory's records block) declares **every** dimension, in both formats,
so it is the file's own statement of the dimension structure (the legacy format
has no inline "Variable List" to parse).

**Superseded as the primary read (2026-11-10):** the records are a
zero-suppressed table of fixed 82-byte records — see "Zero-suppressed records"
above — and `ivt_f2_descriptor()` unpacks that. What follows describes the same
bytes as the mask-less byte walk sees them; it is the loud fallback and the
historical record of how the counts were first found. Layout as walked:

```
desc+16  u16   number of dimensions (3 / 3)
desc+52        one record per dimension, back to back:
               [count][marker = <type> 0x01][name][name]
               • <type>: 0x10 = geography, 0x07 = the age-type dimension,
                 0x02 = the gender/sex-type dimension
               • count: u16 for geography (> 255), u8 otherwise
               • the dimension name is stored TWICE and TRUNCATED to a fixed
                 display width (~14 chars), so "Age (in single years)…" appears as
                 "Age (in singleAge (in single"; 0x01 never occurs inside a name,
                 so the markers delimit records unambiguously
later    "FACET04" + the English title (legacy file appends e.g. "1991 Census …")
```

Decoded exact for both tables: counts `63404/128/3` (98-10-0023) and
`41859/110/3` (1003011), the type markers, and the title (which gives the legacy
file its **census year**). Names are the truncated display form; full names come
from the Variable List (2021) or the codebook. `ivt_f2_descriptor()` returns
`n_dim`, per-dimension `name`/`count`/`type`, and `title`.

Two refinements (2026-07, the profile-lineage / 2016203 unlock):

- **Count width is tagged by the type byte**: `0x10`, `0x0d`, `0x0a` and `0x0c`
  carry a **u16** count, everything else a u8. The last two were found on the
  profile lineage (98F0172X's Profile(529) `11 02 0a 01`, Geography(4063)
  `df 0f 0c 01`) — and reading `0x0a` as u8 was exactly what had broken
  98-400-X2016203: its "Selected characteristics" dimension is **825** members
  (`0x0339`); the u8 read took the low byte (57), mis-nested the whole layout,
  and made its `b2 == 0` pages look non-exact-fit. With the true count the
  file is an ordinary supported container (viewer-validated cell-exact).
- **Double-01 records are ambiguous and get reconciled against the codebook**
  (`ivt_f2_dim_count_reconcile()`, dimdir.R). The reference-period record is
  `[type][count][01][01]<name>` ("Year (2)": `0e 02 01 01`), but the profile
  lineage's 1-member "Values" placeholder shares the byte shape
  (`00 20 01 01 ValuesValues`) while its count is NOT at that position — the
  naive read produced 32. For every double-01-framed record, the dimension's
  own slot-directory member block decides: the descriptor count can never
  exceed the block's stored slot count (slots only pad upward to the next
  power of two), so a larger count is replaced by the block's real (last
  non-empty) member count. Counts the codebook cannot contradict are left
  untouched — every previously validated table is byte-identical through this.

#### The geography dimension is not always dimension 1 (`ivt_f2_geo_dim_index()`)

Geography is usually the first descriptor dimension; the profile-table lineage
(97-570-X1981004, 98F0172X, 95F0170X) stores a 1-member "Values" placeholder
first and **geography LAST**: `Values(1) × Profile(79) × Geography(5989)` on
the 1981 profile; Business Patterns files put it second or third. The
identification is by declaration (`ivt_f2_geo_dim_index()`, dimdir.R), tried
per dimension in descriptor order:

1. the dimension's field dictionary names a **geography-only column** — an
   identifier, a level, a geocode, a quality flag, a non-response rate
   (`ivt_f2_dim_geo_declared()`);
2. its labels are combined records (`"<name> (<code>) <flag>"`,
   `IVT_F2_INLINE_PAT`) **and** the code in each equals the member's declared
   `Code` (first 64 members, all must agree);
3. the older content probes, for a dictionary that cannot be reached: the same
   combined records in `01 01` member arrays, or a codebook of bare numeric
   GEOUIDs (Business Patterns).

**A table where no dimension carries that evidence has no geography
dimension** (index 0): 59 of 193 corpus tables. Its regional dimension is
reported as the data dimension it is. There is no default — neither
"dimension 1" nor a dimension whose name looks geographic is promoted (both
were until 2026-12-04). The matching dimension takes the geography role
(slug/labels/codebook anchoring). Nothing else changes: the cell decode is
dimension-agnostic, and "geography-last" needs **no new nesting** — with the
reconciled counts the ordinary unified layout describes the 1981 profile
exactly (geography straddles the presence record, 3 windows of 2048 bits;
Profile directory-paged at stride 4; Values(1) the trivial outermost entry
dimension; the directory's period-4 valid/invalid entry pattern is the
pow-2-padded window count). Viewer-validated: all 5,989 geography members in
order, 1,264/1,264 sampled cells exact (incl. the 2048/2049 and 4096/4097
window boundaries and member 5,989), absent cells render 0.

#### The geography read is checked against the declared count

The dimension record declares the geography **count** (`ivt_f2_geo_count()`),
and there is one geography reader for every vintage: `ivt_f2_geo_read()`
returns the dimension's field-dictionary columns (`ivt_f2_geo_dict()`, see
"Geography is a dimension" above) only when their row count equals it, and
`ivt_f2_check_geo_count()` reports a mismatch — so a dropped or duplicated
codebook chunk is caught against the file's own count rather than trusted.
`ivt_tidy()` and the metadata both key geography on `geo_uid`. (Until
2026-12-03 a DGUID attribute parser and an inline parser were dispatched here
behind `ivt_f2_geographies()`; both are gone.)

#### How much of the 2021 code carries over (geography)

| component | carries over? |
|---|---|
| `ivt_family()` / `ivt_f2_find_directory()` (container detection; the latter removed 2026-12-04 — the directory is declared, `ivt_page_dir()`) | **yes** — 1991 is detected as family 2, directory found (10,465 pages, marker `82 01 80 08`) |
| `ivt_find_member_blocks()` (Pascal block scanner) | **yes** — reused unchanged |
| first-appearance de-dup → member order | **yes** — concept reused (GEOUID instead of DGUID) |
| the DGUID pattern scan (removed 2026-12-03) | **no** — pre-DGUID, returns empty |
| the slotted DGUID-anchored group parser (removed 2026-12-03) | **no** — 1991 packs name+code+flag into one block, so a much simpler inline parser is used |
| bilingual handling | **new** — 1991 names are one `"EN | FR"` string; 2021 stores EN and FR as separate blocks |
| `ivt_f2_descriptor()` (header dimension metadata) | **yes** — same descriptor in both; gives 1991 its dimension counts/names/title without a Variable List |
| `ivt_f2_dim_member_labels()` (Age/Sex labels; removed 2026-12-04 — labels are read by slot from the field dictionary) | **yes, unchanged** — 1991 Age(110)/Sex(3) labels decode exact (EN block precedes the `1..n` ordinal, same as 2021) |
- **Value codec — same as 2021, PORTED to canivt and validated.** Dense little-
  endian integers, age-major / sex-inner (`[Total, Male, Female]` per age). Cell
  width is per-page via the marker low nibble: `0x84` → int32 (vstart 268), `0x82`
  → int16 (vstart 276) — added to `IVT_F2_PAGE_PARAMS`. The generic `ivt_f2_decode`
  (byte-pair-swap presence, 128-nibble record + presence filter) handles the
  110-age record and the `{0..53,55}` pad with **no changes**. Validated **330/330
  exact for all 8 scraped ground-truth geographies** (dense int32 + sparse int16);
  the whole 1003011 file decodes to 8.67M non-zero cells in ~3 s.
- **Dense geographies decode exactly.** Geos with all 330 cells present (Canada
  and the largest provinces) are simply 330 consecutive ints and reproduce the
  ground truth byte-for-byte (e.g. Canada int32 @316623 → 27,296,860 / …).
  Consecutive dense geos are packed back-to-back with no inter-geo header.
- **Dense presence bitmap.** For all-present geos the presence map is a positional
  **64-byte block**, nibble-per-age, marker `0xE` (= 2^4−2; Sex padded to a
  nibble, bit0 pad — the same "2^n−2 over the innermost dim" principle as 2021's
  `0xFE` tenure byte). Data nibbles occupy byte positions **{0..53, 55}** within
  the block; bytes **{54, 56..63}** are zero padding (an interspersed pad byte at
  54, then 8 trailing). All-present blocks are all-`0xee`.

### Sparse-geo cell presence (solved: pair-swapped positional)
Sparse geographies (every province that has *any* zero cell — i.e. most of them,
GIDs 9/10/11/13/14 — and all enumeration areas) store **only their nonzero cells**
(verified: GID9 = 279/330, GID11 = 222/330, GID10 = 55/330, each found as an exact
contiguous int16 run), so reconstructing the 330-cell grid needs to know *which*
cells are present.

Presence is **positional after all** — the records are **byte-pair-swapped**, the
same rule as 98100023 below. Each geo gets a 64-byte record (consecutive in the
page's presence section, ages at byte positions {0..53,55}, marker `0xE`). Swap
adjacent bytes (`B0↔B1, B2↔B3, …`), then read positional nibble-per-age with Sex
bits `Total/Male/Female = 3/2/1`, `0` = absent. Verified against the 8 scraped
GIDs: GID13/14 exact; GID9/10/11 (records at 314297/314361/314425, 64 bytes apart)
exact except the very last age (idx 109) — an off-by-one because 1991's odd
byte-55 data byte lands in byte 54 *after* the swap (do the `{0..53,55}`
byte-position mapping AFTER swapping). With that, every geo decodes.

*The dead end, kept as the record:* this was first framed as "the encoding is
**not** a verbatim positional bitmap", because an exhaustive search matched no
sparse geo's known present-pattern under contiguous nibble-per-age (any bit
assignment, hi/lo nibble order, age-pair swap), the 64-byte interspersed-pad
layout learned from the dense blocks, tight 3-bit-per-age packing, or
nibble-padded packing. Every one of those searches read the bytes **unswapped**;
the model was right and the byte order was wrong.

## 1991 vs 2021 — similarities & differences

| aspect | 2021 (`98100241`) | 1991 (`1003011` / E9101) |
|---|---|---|
| file signature | `04 00 20 00` | `04 00 20 00` (**same**) |
| dimensions | 7 (Geo×Age×HHtype×Period×Stat×HI×Tenure) | 3 (Geo×Age(110)×Sex(3)) |
| geographies | 166 | 41,859 (incl. EAs) |
| cells / geo | 235,872 | 330 |
| codebook | Pascal strings, member-ordered, doubled dim names | **same** structure |
| geo identifiers | DGUIDs in a separate array | inline `"(code)"` in the label + flag |
| footnote length prefix | 2 bytes | 1 byte |
| geo index | fixed table @37167, stride `0x1000`, one page-dir per geo | page directory @**2023**, `[u16 size][u16 dup][u32 off]`, ~10,169 pages |
| page → geo | one page per (geo, age, hh, window) slice | one page packs ~4 geos, values concatenated |
| page marker | header byte nibbles `84/a4/a2/82` | literal `82 01 80 08` (+ sub-marker `84 01 40 08`) |
| value codec | unaligned LE int, base-5, dense over present | **same** |
| cell width | per-page int16/int32 | per-geo int16/int32 |
| innermost dim / presence unit | Tenure(7) → 1 byte, marker `0xFE` | Sex(3) → 1 nibble, marker `0xE` (**same 2^n−2 principle**) |
| presence map (dense) | positional padded 256-byte bitmap | positional padded **64-byte** block, nibbles at bytes {0..53,55} |
| presence (sparse) | n/a — every geo positional | positional **after byte-pair-swap** (only nonzero cells stored as values) |

The 1991 sparse-presence "blocker" is resolved: the records are positional once you
**swap adjacent bytes** — the same trick family-1 uses on its presence bytes
(`bitwXor(housing,1)`) and the same rule that decodes 98100023 (next section). Both
the 1991 file and the 2021 family-2 table now decode end-to-end.

`read_ivt()` rejects unrecognised files via `ivt_is_supported()`; adding a format
detector + dense-only 1991 decoder is straightforward, but a *complete* 1991
decoder is blocked on the sparse-presence encoding above.

## Two B2020 container families (important)

There are (at least) **two distinct container families** under the shared
`04 00 20 00` signature:

1. **Per-geo-directory family** — table **98-10-0241** (the one canivt decodes).
   Per-geography page directories at `IVT_IDX0 + n*0x1000`; page header byte 0 is
   the layout code (`84/a4/a2/82`); presence is a **positional padded bitmap** for
   *every* geo, so all geos decode.
2. **Single-directory / `XX 01 YY 08` family** — the 1991 table `1003011` **and**
   the 2021 table **98-10-0023** ("Age (single years) (128) × Gender (3)"). One
   contiguous page directory of `[u32 off][u16 size][u16 size]` records (98100023:
   bytes 35950..162750, 15,851 pages, in geography member-id order); pages start
   with markers `82/84/88/a2/a4/a8 01 .. 08|09` and pack **4 geos each**. Presence
   is **positional after a byte-pair-swap** — fully cracked and ported (see below).

`98100023` was pulled specifically to crack the family-2 presence with good ground
truth (its companion CSV has an exact `Coordinate` = `geo.age` tuple per row and
inline gender values — blanks/zeros give exact cell presence; 23k+ geos available).
Findings (substantially revised — two earlier claims here were **wrong** and are
corrected below):

- **Values are ALL IEEE float64 LE** (the earlier "mix of int + float64" claim was
  wrong). Verified exact by byte-search: Canada's 126 integer members form a
  contiguous float64 run at file offset 554860, and 200 sparse geos were each
  located by their float64 value stream. Values are **dense over present cells**, in
  member-id order, gender-inner (`Total, Men, Women`). The Age dimension's member
  ids are **1 = "Total - Age"**, **2..126 = single years 0..124**, **127 = Average
  age**, **128 = Median age** — i.e. ids 127/128 are float *statistics* sharing the
  same float64 storage as the counts.
- **Page layout**: marker `88 01 20 08` (3rd byte `20` constant), then the presence
  section, then an `ff ff[ ff ff]` separator, then the contiguous float64 value
  runs. **Geos-per-page varies**: most pages hold 4 geos (256-byte presence section
  = 4 × 64-byte records), but some pack ~150 geos (~9.6 KB presence). Presence-record
  order == value-run order, so the *first* 64-byte record after a marker pairs with
  the *first* value run after the separator.
- **Presence records are ≈64 bytes** and use the **same gender-nibble scheme as the
  decoded present/missing** (Gender(3) padded into a nibble; `Total,Men,Women` at
  bits 3,2,1; `0xe` = 1110 = all three; the `2^n−2` principle). They store the
  gender nibble of each **present** member **in member order**, with absent members
  compressed out. Confirmed by: per-record present-member **count matches ground
  truth exactly** (record 0 ↔ geo 229 = 104; geo 9 = 62), and the present-nibble
  **sequence matches gt in order** (random rounding flips a handful of gender nibbles
  → noise).
- **Sparse presence is positional after a BYTE-PAIR-SWAP** (CRACKED). Each geo gets a
  fixed **64-byte presence record**; the records sit back-to-back in a page's presence
  section, one per geo, in value-run order. To decode a record: **swap adjacent bytes**
  (`B0↔B1, B2↔B3, …`), then read it as a positional nibble-per-member bitmap — member
  `m` (1..128) is nibble `m`, gender `Total/Men/Women` at bits `3/2/1`, nibble `0` =
  member absent. This is the same pair-swap principle as family-1 (`bitwXor(housing,1)`),
  just at byte granularity (each 4-member / 2-byte group has its two bytes swapped, i.e.
  stored as `[m3,m4,m1,m2],[m7,m8,m5,m6],…`). Recovered via an empirical position→member
  correlation over 48 geos (perfectly regular, 48/48). Earlier "non-positional / RLE"
  notes were **wrong** — purely an artifact of reading the bytes unswapped.

**Family-2 now decodes end-to-end** (validated on 98100023): page directory →
per-geo 64-byte presence record (byte-swap → positional gender nibbles) → dense
float64 value run assigned to the present `(member, gender)` cells in member-major /
gender-inner order. Exact vs ground truth: 48/48 geos' presence (0 diffs), and a full
cell decode of geo 9 = 133 cells, all 133 float64 values exact.

### Family-2 fully decoded and ported to `canivt` (98100023, validated cell-exact)

`canivt` decodes family 2 end-to-end (`R/container-f2.R`, `R/decode-f2.R`,
`R/read-f2.R`; auto-detected by `ivt_family()`). Validated **cell-for-cell against
the StatCan CSV for all 63,404 geographies** of 98-10-0023 (presence membership and
every value, float64 and int16). The complete spec:

- **Page directory.** One contiguous run of 8-byte records
  `[u32 page_offset][u16 size][u16 size]` (98100023: bytes 35950..162750, 15,851
  records; `size` = the whole page's byte length, incl. trailing padding). The
  directory is in **geography member-id order**, and each entry is a page holding a
  fixed **4 geographies** → 15,851 × 4 = 63,404 geos. Locate the directory by
  finding any page marker and the record that points at it, then growing the
  maximal contiguous run of valid records (how it was first located; the
  directory is a declared header slot — `ivt_page_dir()`, see "The header slot table").
- **Page markers and the value-type code.** Markers are `[b0] 01 [b2] [b3]` with
  `b0` ∈ `{0x82,0x84,0x88,0xa2,0xa4,0xa8}` and `b3` ∈ `{0x08,0x09,0x0a,0x0c}`. The
  marker's **low nibble is the value-width code** (exactly the per-table type marker
  that had to exist): `0x8` → 8-byte **float64**, `0x4` → int32, `0x2` → **int16**
  (the int pages are base-5 random-rounded counts). 98100023 uses `88` (float64),
  `a8` (float64) and `a2` (int16).
- **Page layout.** `[4-byte marker][256-byte presence section][0xFF trailer][head
  block][dense value run]`. The presence section is 4 × 64-byte records (one per
  geo, in value order). The trailer is **encoded in the marker's `b2` byte** and
  the auxiliary head block **in its `b3` byte**
  (`ivt_value_trailer()`, decode.R): trailer = `b2 == 0x00` → none; otherwise
  `2·(b2 >> 4) + 2·(low nibble(b2) > 0)` bytes; head = `32·(b3 − 8)` bytes (see
  "The b3 head block and suppression tails" above). This reproduces the six
  historically constant pairs (`88/20/08`→4, `a8/41/08`→10, `84/40/08`→8,
  `82/80/08`→16, `a4/82/08`→18, `a2/03/09`→2+32=34 —
  which had made the trailer look like a per-width constant) and the 18 varying
  `b2` values of 98-10-0013 (each anchored byte-exact vs the StatCan CSV); an
  unrecognised width code, high nibble or b3 aborts (`canivt_unknown_marker`)
  instead of decoding with a guessed layout. Values are dense in the page's
  width, one per present cell, in the presence order; the page is then
  zero-padded up to `size`, and the computed value run must fit `size` (checked
  per page, `canivt_page_overrun`).
- **Presence record (the byte-pair-swap).** Each 64-byte record is **byte-pair
  swapped** (`B0↔B1, B2↔B3, …` — the same principle as family 1's `bitwXor(housing,
  1)`, at byte granularity), after which it is a positional nibble-per-member bitmap:
  member `m` (1..128) is nibble `m`, genders `Total/Men/Women` at bits `3/2/1`, `0` =
  absent, `0xE` = all three. Cells are emitted member-major, gender-inner.
- **Only non-zero cells are stored** (the StatCan CSV publishes the zeros), so an
  absent cell means a value of 0.

**Family-2 codebook (last ~18 MB).** Geography attributes are stored in
**member-ordered chunks of 256**, grouped attribute-major by member range, with a
full **English copy followed by an identical-keyed French copy**. The two data
dimensions (Age, Gender) sit at the very end as clean single blocks — an EN block,
its FR twin, then a `1..n` member-ordinal block. `R/codebook-f2.R` decodes:

- **Geography DGUIDs** — a fast vectorised scan for the Pascal-prefixed `2021…`
  strings, deduplicated by first appearance (DGUIDs are globally unique and laid
  down in member order, so this yields the geographies in 1-based member-id order).
  Validated **exact for all 63,404** geographies vs the metadata (`DGUID`, attr 16).
- **Age (128) / Gender (3) member labels** — the EN block is the one immediately
  preceding each dimension's `1..n` ordinal block (a cheap tail scan). Validated
  exact vs the metadata.

So `ivt_tidy()` now returns `dguid, age, gender, value` for family 2 (geography
labelled by its DGUID — the canonical StatCan key).

### The geography attribute schema (fully mapped)

Each geography member carries **11 attributes**, identified by value-matching every
codebook block against the StatCan metadata. In IVT declaration order the metadata
lists them as `17;3;4;5;9;10;14;15;12;13;16`; the binary lays them out per group in
this fixed order (text attributes as an **EN block then an FR block**, numeric/coded
attributes as **two identical blocks**):

| # | key | attribute | example (Canada) | notes |
|---|-----|-----------|------------------|-------|
| 1 | 12 | `GEO_NAME` | `Canada` | text for named places; **equals the geocode for DAs** |
| 2 | 15 | `GEO_TYPE_DESC` | `Country` | EN+FR; small controlled vocab |
| 3 | 5  | `GEO_TYPE_ABBR` | `Country`→`PR`/`DA` | EN+FR |
| 4 | 4  | `GEO_LEVEL_DESC` | `Country` | EN+FR |
| 5 | 9  | `PROV_ABBR` | `...`/`N.L.` | EN+FR |
| 6 | 16 | `DGUID` | `2021A000011124` | unique; **decoded, 100 %** |
| 7 | 3  | `ALT_GEO_CODE` | `01`/`1001105` | the classification geocode |
| 8 | 10 | `PR_CODE` | `01`/`10` | province/territory geocode |
| 9 | 13 | `DQF_CODE` | `20000` | **data-quality flag** (5-digit; `00000` = best) |
| 10| 14 | `DQF_NOTE` | `Excludes census data…` | EN+FR data-quality note |
| 11| 17 | `TNR_SHORT_FORM` | `3.1` | **total non-response rate %** (decimal `.` EN / `,` FR) |

So the codebook encodes the geography **names, two geocodes, the geographic
level/type (EN+FR), per-member data-quality flags and non-response rates** — all
present and value-matched.

### Group structure — fully decoded (historical reader; the groups are the dictionary columns' chunk lists)

The codebook is split into **groups** of growing size (`1, 1, 2, 4, 8, 16, 32, 64,
120` 256-member chunks for 98-10-0023 — coarse geographies first, dissemination
areas last). Within a group the layout is **attribute-major**: for each of the 11
attributes in the slot order above, **G English blocks** (chunk `0..G-1`) **then G
French blocks** (numeric/coded attributes store the French side as an identical
duplicate). So a group is `22·G` blocks, with `DGUID` at slot 5.

The parser anchors on the (100 %-validated) DGUID blocks:

1. **Segment groups.** In file order the DGUID blocks for a group are G member-ids
   ascending (English) then the same G (French); a maximal strictly-increasing run
   is the English set (size G), the next G are its French copy → one group with
   `d0` = the first DGUID-English block index and `starts` = the G chunk member-ids.
2. **Locate slot 0.** `group_lo` (the NAME English chunk-0 block) `= d0 − 10·G`
   (five attribute slots × 2 languages × G blocks precede DGUID).
3. **Read each attribute.** Attribute slot `a`, English, chunk `c` is block
   `group_lo + a·2G + c`.

Two robustness fixes were needed: (a) the **first group** carries an extra leading
NAME pair (a header table-of-contents), so its counted NAME-English block is at
`group_lo + G`; (b) **`DQF_NOTE`** (slot 9) is long text that the block scanner
splits into a variable number of blocks, so **`TNR_SHORT_FORM`** (slot 10) is found
by content instead (blocks of decimal-point numbers). The block scan is also
filtered to clean member arrays first (drop tiny garbage byte-runs and the
consecutive-integer member-ordinal delimiter blocks).

**Validated exact vs the metadata for all 63,404 geographies**: `GEO_NAME`,
`GEO_TYPE_DESC`, `GEO_LEVEL_DESC`, `GEO_TYPE_ABBR`, `PROV_ABBR`, `DGUID`,
`ALT_GEO_CODE`, `PR_CODE`, `DQF_CODE` and `TNR_SHORT_FORM` all 100 % (after the
Windows-1252 `is_label_byte()` fix above). `DQF_NOTE` is also 100 %, recovered via
its 1:1 relationship with `DQF_CODE` (its long concatenated text spans multiple
blocks). `read_ivt()` returns the table and `ivt_tidy()` then
labels by `geo_name` + `geo_level`; the default keeps the DGUID key.

**1991 `1003011`** is the same family-2 container with int16/int32 values and an
inline-code codebook; its sparse presence uses the **same byte-pair-swap** (verified
against the scraped GIDs). Wiring it into `read_ivt()` is the remaining family-2 task.
