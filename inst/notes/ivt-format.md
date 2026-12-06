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
[0]      header (992 bytes): two tables. @32 the writer's free list, @544 the
         SLOT TABLE -- 32 records, each one block directory the file declares
[992]    the master directory (slot 0): title blocks, dimension records, table
         record, language table, name index, identity / notes texts
...      the page directory (slot 1): one 8-byte entry per value page
...      value pages: marker, 256-byte presence record, index, values, status tail
...      dimension directories (slots 20+): each a column store -- field
         dictionary, `Code` slot tables, label / attribute / note columns
...      legends (slots 11, 12) and the saved view (slot 2)
```

Nothing is located by position or by scanning: every block is an entry of a
directory, and every directory is a slot of the header's table. Blocks are not
grouped by kind on disk (a dimension's blocks interleave with other
dimensions' and with pages), so the offsets above are an order of
*addressing*, not of bytes. On the reference table the page directory is at
37,167 and holds 131,072 entry slots; ~98% of the file is page data.

### Byte-region map of one file (98-10-0023, 142,016,485 bytes)

Empirically measured regions (every byte accounted for; "→" = decoded by canivt):

```
byte range                 size     contents
0          .. 2,499        2.5 KB → header (992 B), master directory and its blocks:
                                     title blocks, dimension records, English
                                     identity text (Product ID, title, universe,
                                     Variable List).
2,500      .. 3,181        ~680 B → French identity text (titre, période, enquête,
                                     Sujets/Corrections/Renvois labels).
3,182      .. 35,949       ~32 KB ✗ zeroed released block (see the free list, below).
35,950     .. 162,750      127 KB → page directory: 15,851 × 8-byte records
                                     [u32 page_offset][u16 used][u16 allocated].
167,038    .. 124,562,k    119 MB → value pages (one per directory record; physically
                                     UNSORTED — directory[1]=Canada is at 554,596 while
                                     the lowest page sits at 167,038). Each page:
                                     marker, 64-byte presence records, 0xFF trailer,
                                     dense value run. Inter-page gap min 812 B.
124,290,k  .. 141,896,k    17.6 MB → geography dimension directory: 11 text columns
                                     in 256-slot chunks, plus its numeric columns.
141,896,k  .. 142,016,485  120 KB → Age (128) and Gender (3) dimension directories,
                                     then EOF.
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

**What a directory entry gives, and what it does not.** Every directory is a
run of 8-byte entries `[u32 off][u16 len][u16 allocated]`; an unwritten entry
is zero. `off` and `len` are the exact place and extent of one block.

- **The entry count is a block count, never a member count.** A dimension's
  members are declared by its `Code` column (below); its directory also holds
  the dictionary, column indexes, name records, note texts and group blocks.
  ucr2.2_3-2006: Offence = 24 entries / 30 members, Geography = 12 entries /
  1 member.
- **A directory's blocks are a set, not a region.** They are individually
  addressed and interleave across dimensions; `[min off, max off + len)` is
  not a byte range that belongs to one dimension, and blocks do not tile
  without gaps (released blocks sit between them).
- **The second u16 is the allocation.** In the page directory it equals the
  page's length. In the other directories it can exceed the content: the 1991
  profiles round it up to 4 bytes, and the 2006 custom-order crosstabs store
  an outright larger capacity (content 3,024 → allocation 3,078). The content
  length is always the first field; no sentinel ends a directory, its slot
  record's `n` does.

**Text is Windows-1252.** Labels use the `0x80–0x9F` punctuation block (`0x92`
the apostrophe of `Tla’amin Lands`); `is_label_byte()` accepts everything
`≥ 0x20` except `0x7F`.

What the file holds that the package does not read, or reads without
interpreting, is tracked in one place: `coverage.md`, "What is left (the
standing answer)".

## The declared container: slot table, coordinate widths, field dictionaries

Three structures state what the decoder used to work out. Each was measured on
the whole corpus (193 files, 834 dimensions) before anything was moved onto it.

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
  nothing. Which text column holds a language's labels is named by that
  language's **name record** (below, "The name records"); the dictionary's
  `lang` tag (1 English, 2 French) agrees wherever it is set and is only the
  fallback for a dimension with no name records (none in the corpus). The
  old rule for an untagged dictionary — dictionary order, English first, if
  at most two columns hold values — was removed 2026-12-04.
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

## The page directory and the value pages

### One nesting, two address spaces

Slot 1 of the slot table is the page directory: `n` 8-byte entries
`[u32 offset][u16 used][u16 allocated]` (`used ≤ allocated`; equal on most
files, apart by up to 6,736 bytes where a page was rewritten shorter), an
unwritten entry zero. A written entry that does not validate is reported
(`canivt_dir_entry_rejected`), never read as an absence. There is **one layout** (`ivt_layout()`, decode.R): every dimension is
padded to `2^bits` — the coordinate width in its 82-byte record — and nested
positionally, geography outermost, the data dimensions inside it in descriptor
order, the last fastest. A page's presence record holds a fixed **2048 bits**,
so the nesting is cut where the inner dimensions' product reaches it. Exactly
one dimension straddles the cut:

```
inner_block  = product of 2^bits over the dimensions inside the straddler
ipc          = floor(2048 / inner_block)     members of the straddler per page
window_count = ceil(count / ipc)             pages ("windows") it needs
```

Dimensions inside the straddler are bits of the presence record; the
straddler's windows and every dimension outside it are directory entries, each
level padded to a power of two. The same arithmetic describes both.

**98-10-0241** (bits 8 / 4 / 4 / 4 / 2 / 3 / 3 for Geography, Age, Household
type, Period, Statistics, Housing indicators, Tenure): the three innermost
dimensions take 2 + 3 + 3 = 8 bits, 256 cells per Period, so `ipc = 8` and the
13 Periods need 2 windows. Entry strides are 1 (window), 2 (household type),
32 (age), 512 (geography):

```
entry = (geo - 1)*512 + (age - 1)*32 + (hh - 1)*2 + window
bit   = period_in_window*256 + stat*64 + housing*8 + tenure
```

Each geography owns 512 entry slots and writes 288 of them (9 × 16 × 2); the
directory declares 256 × 512 = 131,072. **98-10-0023** (bits 16 / 7 / 2): a
geography's Age × Gender block is 512 bits, so geography itself straddles —
4 geographies per page, 15,851 windows, no outer level. The historical
"family 1 / family 2" is only this: *which* dimension straddles
(`ivt_layout()$geo_in_page`).

Rules that follow, each of which was once a bug:

- Geography members per page is **computed**, never assumed; directory entries
  are in member (slot) order.
- An unwritten entry is an **absence** — a suppressed geography, a window past
  the last member, a padded slot — not a sparse directory. A directory base
  can itself open with unwritten entries (96 on Table-080).
- A written page whose presence record is all zero is the same absence, one
  level down.
- The bitmap addresses members by **slot**; where the `Code` column declares
  holes, `ivt_f2_cell_grid(pos=)` maps bits to slots and a value at a deleted
  slot warns (`canivt_slot_hole`).

### The page

```
[b0] 01 [b2] [b3]      marker
<256 bytes>            presence record (2048 bits)
<trailer(b2) bytes>    index of the status tail, part 1
<32·(b3 − 8) bytes>    index of the status tail, part 2 (the "head block")
<values>               one per set presence bit, in bit order
<status tail>          sparse words the index addresses (next section)
```

- **`b0` low nibble** is the value width: `0x8` float64, `0x4` int32, `0x2`
  int16. **`b0` high nibble** selects the status tail: `0x8` a bare absent
  mask, `0xa` a reason-code array. A zero high nibble is the dense variant
  (below).
- **`b2`** encodes the trailer: `0x00` none, otherwise
  `2·(b2 >> 4) + 2·(low nibble(b2) > 0)` bytes (`ivt_value_trailer()`).
  Derived on 98-10-0013, whose 22 pages carry 18 distinct `b2` values, each
  anchored byte-exact against the published CSV.
- **`b3`** ∈ `08..0f` encodes the head block, `32·(b3 − 8)` bytes.
- So `value run start = 4 + 256 + trailer(b2) + 32·(b3 − 8)`. Trailer and
  head are not padding: together they are one bitmap, the index of the status
  tail, read only under `missing = TRUE`.
- **Presence bytes are pair-swapped** (read byte `bitwXor(i, 1)`) and each
  byte is **MSB-first**. The value stream is not swapped: values are dense
  little-endian numbers, unaligned, one per set bit in bit order.
- Every page is checked against its directory entry: the computed extent must
  fit `size` (`canivt_page_overrun`), with **equality** when `b2 == 0` and
  `b3 == 08`. An unknown width code, high nibble or `b3` aborts
  (`canivt_unknown_marker`); the decoder never guesses a layout.
- **The store keeps only non-zero cells.** An absent cell is a published zero
  *or* a missing value; only the status tail tells them apart.

The head block was first read, on the 2006 census tables (`b3 = 0x0a` / `0x0c`),
as a bespoke run-length coding of suppressed slices. It is the ordinary index:
the length invariant `popcount(index)·width == tail length` holds on all
14,381 pages of 97-563-XCB2006072. The derivation is in `decode-history.md`.

### Dense pages (1991 profile exports; marker high nibble 0x0)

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

Otherwise these tables are the ordinary layout: `Values(1) × Profile(529) ×
Geography`, geography last and straddling (98F0172X: 2 windows of 2048 over
4,063 geographies, 529 × 2 = 1,058 entries). Sparse and dense pages mix in one
file.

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
"run-length" tail of the 2006 tables (`decode-history.md`) is not a separate encoding: it is this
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

## The master directory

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

### Identity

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
| a geography record with no `01` separator | the label-field number is 0 (the codes are the labels), so no byte is stored for it |
| a `[type][count] 01 01` record whose count sits elsewhere | the same three u32s with different bytes zero |
| French prose "bleeding" between the two name copies (2001) | stale bytes left in the name field after its NUL terminator; the string ends at the NUL |
| title, source and series text run together | three fixed text fields whose NUL padding is suppressed |

Three record shapes are identified:

**The dimension records** — `81 02 <ndim> 52 00`, 82 bytes per dimension, in
descriptor order (master-directory row [2]):

```
 0- 3  u32   member count
 4- 5  u16   type tag (storage / classification, never identity)
 6- 7  u16   class word, the dimension's kind: 2 = a time dimension (exactly
             the 19 corpus dimensions whose member column is a time table),
             1 on 14 regional dimensions of survey extracts, 0 otherwise —
             carried as `class`, not read: the `Time` column already says
             2, and most geographies leave it 0
 8- 9  u16   dictionary field number of the label column (0 = the `Code` /
             `Time` column) — equal to the English name record's bytes
             18–19 on all 834 corpus dimensions; not read, the name records
             give it per language. Long read as a "flag" that is 1
10-11  u16   0; 1 on six dimensions of two LFHR tables — not understood
12-27  char  short name, NUL-terminated
28-77  char  description, NUL-terminated
78-81  u32   directory entry of the dimension's own text (0 = none) — equal
             to the English name record's bytes 22–23 on all 834 corpus
             dimensions (493 set, 341 zero); not read, the name records
             give the entry per language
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

**The title block** — one `81 01` record per language; which master-directory
entry is which language's is declared by the language table (below):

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
 2– 3  u16  3 on 165 files, 0 on 25, 1 on 3 — see below
 4– 5  u16  0 / 1 / 2: the table's decimal places — see below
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

The span is also read out, as `metadata$reference_period`
(`ivt_f2_reference_period()`: `first`, `last`, `periods_per_year`). The names
are the reader's, but the values are checked against the file: on all 19
tables the two dates equal the first and last date of the time dimension's
own member table. `periods_per_year` is the unit of the periods, not their
spacing — two tables hold the years 2011 and 2016 at 1 per year. The read is
refused (NULL) unless both dates lie in the time table's range, in order, and
the two frequency words agree.

**The two tags, measured 2026-12-05.** The first is read where it is set
(`ivt_f2_table_decimals()` → `metadata$decimals`, when no geography
`_Decimals` column gives a table-wide value); the second is not.

- *Bytes 4–5 are the table's decimal places.* Where the word is `k > 0`
  (48 tables) the stored values carry exactly `k` decimals on 47 — the other
  holds whole numbers only. Where it is 0 the values are whole numbers (106
  tables) or carry decimals the word does not announce (39): 34 of those
  declare them per member in a `_Decimals` column, 5 declare them
  nowhere. No table with a non-zero word has a table-wide
  `metadata$decimals` from a `_Decimals` column, so the two never disagree.
- *Bit 1 of bytes 2–3 goes with the cell-status tail.* The word is 3 on 165
  tables, 1 on three (the UCR `table_5_c` / `table_6_c` extracts) and 0 on 25
  (the Business Register and Business Patterns counts, the 1986 EA profiles,
  five health tables, one courts table). Not one page of the 28 tables
  without bit 1 carries a status tail — 283,139 pages on the largest — while
  155 of the 165 with it do, and the other 10 are tables of one or two pages.
  So the bit reads as "this table records cell statuses", and on the 28 an
  absent cell has nothing to be but a zero. That is a corpus regularity, not
  a rule the decoder uses: the page's own marker still decides.
  *Bit 0 is not understood.* It is clear on the same 25 tables; none of them
  has a footnote or a data-quality legend, but 58 tables with the bit set
  have no footnote either.
- *Bytes 24–27* (0 on 14 tables: eight custom extracts, five LFHR tables and
  one training survey) remain "the byte the writer set last"; no correlate.

A fourth shape, `81 02 <n> 00 20 00` (master-directory entry 7), is **the
language table**: one 32-byte record per language, `[u32 language][u32 title
entry][u32 notes-text entry][u32 second-text entry][16 zero]`, the entry
numbers indexing the master directory itself (0-based, unwritten entries
counted). `ivt_f2_languages()` reads it, and it is how the package knows
which title block is the French one and which text blobs hold which
language's identity and notes — nothing is paired by position or scored for
its language. A title block no record names is reported as
`metadata$title_undeclared`. Fields and corpus counts in `markers.md` §D.0a.
The language id is the file's: 1 is English and 2 French on every Statistics
Canada table, and the JODI oil tables declare 1 and 6, English and Spanish.
The reader files a table's text under two slots — its first and second
declared language — and names what it returns by the declared code
(`lang.R`): `title_es`, `members_es`, `language = "es"`, with the languages
themselves in `metadata$languages` (code, the file's own name for the
language, id). An id the package has no code for is `l<id>`; a table
declaring more than two languages is declined.
The slot-2 blocks are records of the same storage: the view the table opens
in (one 14-byte record per dimension: row, column or other, and its order),
also §D.0a, not read.

**The name records** — `81 02 <n> 00 56 00`, in each dimension's own
directory: the dimension's NAME as **one 86-byte record per language** of the
language table, English first (two records on 776 of the corpus's 834
dimensions, one on the 58 dimensions of the eight single-language extracts):

```
bytes  0-17   char  short name, NUL-terminated
bytes 18-19   u16   LABEL column of this language: its field number in the
                    dimension's dictionary, 0-based (0 is the `Code` /
                    `Time` column: the codes are the labels)
bytes 20-21   u16   NOTE column of this language, the same way; 0 = none
bytes 22-23   u16   entry number, in the dimension's directory, of the
                    dimension's own TEXT in this language; 0 = none
bytes 24-31         zero
bytes 32-33   u16   50, the description field's width
bytes 34-83   char  description, NUL-terminated
bytes 84-85         zero
```

**The three words are pointers, one set per language**, and the package
reads all three (`ivt_f2_name_pointers()`, records.R; measured 2026-12-04
over all 1,610 records). Each is gated on what it must be to mean that: the
label word names field 0 or a text column, the note word a u32 column, the
text word a written `01 01` entry; a block that fails declines as a whole.

- **Label column.** Field 0 of every dictionary is `Code` (or `Time` /
  `Timeseries`), so 0 says "the code is the label" (70 records, both
  languages of 35 dimensions: the time dimensions and the code-only ones,
  reported with their dates or codes as labels). Every other value names a
  text column (1,540 of 1,540), and where the dictionary tags its columns'
  language the tag is the record's language (745 English, 687 French, no
  exception). The old reading of this word as "1 = English, 2 = French" was
  the usual dictionary `Code | English | French` seen without the
  dictionary. Data dimensions and geography both take their label column
  from it (`ivt_f2_label_pick()`, `ivt_f2_geo_dict()`); two records naming
  the same column declare ONE label, so there is no French copy of it.
  Against the rules it replaced (language tag, else dictionary order; for
  geography, else the column whose name reads as a name) every data
  dimension's labels are unchanged and so are 131 of 134 geographies. The
  three that moved had untagged dictionaries: the two 1986 EA profiles name
  `Geography code` in both languages, so `geo_label` is the EA code (the
  `Geography desc.` column stays `geo_name`: where both records name a
  column the dictionary calls a code, the name is the column it calls a
  name), and EDDTAB16's regional dimension names `CompleteName`
  (`"Nfld. - T.-N./Agr. Reg. 1 - Rég. Agr. 1"`) among eight untagged text
  columns, where the name-vocabulary pick had taken `ProvName` — 11
  distinct values over 2,315 members.
- **Note column.** `_Description` on the English record (293) and
  `_ItemNotes2` on the French one (260), never the other way round.
  `ivt_f2_dim_notes()` takes each language's column from its record. A
  note column no record names is read all the same (it is a system column,
  identified by field name like `Code` or `_Sort`); what is missing is its
  LANGUAGE. Where the file declares exactly one language whose record names
  no note column and has exactly one unnamed column, the column is that
  language's (00060221 dimension 1: the French record leaves the word 0
  although `_ItemNotes2` names a French member description). Otherwise the
  language is not declared and the notes are reported with `language = NA`:
  three English-only extracts, which have no French record at all, carry
  the `Renvoi` texts of their bilingual source in `_ItemNotes2`
  (CMHC2016_movers_T1 / _T2, EO2654_2011_Van — 7 dimensions). Both reads
  are quiet. Only a file with no name records takes the language from the
  field name, loudly (`canivt_note_column_unnamed`; no corpus file).
- **Dimension text.** The entry is always a `01 01` text block (931 of 931;
  493 English, 438 French), framed `[01 01][u16 len - 4]` + text + NUL (a
  member's text entry has one more `01` before its text). It is the
  dimension's own text in that language:
  - framed `Footnote N` / `Renvoi N` (276 entries) it is the
    **dimension-scope footnote**, in the record's language. This replaces
    "a footnote entry no note column names is a dimension note": the same
    276 entries, now by declaration. A footnote entry that neither a note
    column nor a record names is reported with `scope = NA`
    (`canivt_note_unnamed`; none in the corpus).
  - unframed (655 entries: 355 English, 300 French, on 122 tables) it is
    the dimension's **definition** ("Sex (3) -- DEFINITION: ..."), surfaced
    verbatim as `metadata$dimensions[[k]]$text` / `$text_fr`
    (`ivt_f2_dim_text()`), which no reader reported before.
  The word never names an entry a note column names. English and French
  entries are not always adjacent (17 dimensions), and four dimensions have
  a text in one language only.

**Which directory entry holds them is declared.** Master-directory entry 8 is
`04 01 <ndim>` followed by one u32 per dimension: the entry number, in that
dimension's directory, of its name-record block (834 of 834). Entry 6
(`04 01 02 00`, the u32s `7, 8`) indexes the pair, so entries 6–8 are one
structure — the two per-language tables, the table's own (7) and the
dimensions' (8). The value is 3 on 822 dimensions, because the usual directory
opens dictionary, `Code` index, first `Code` chunk, name records; it is
elsewhere wherever the writer put the block, and on SP3_GPVU3L_00060221 it
steps over a superseded copy the directory still lists at entry 3.
`ivt_f2_name_entries()` reads the list and `ivt_f2_dir_marker_entry()` takes
the block from it; recognising the block by its content stays behind it for a
file without the list (none in the corpus).

`ivt_f2_namerec()` reads the records; the name is picked from the two text
fields by the same rule as the 82-byte dimension record (`ivt_zs_name_pick()`).
Bytes after a field's NUL are stale buffer contents ("SEX\0ods"); read as text
without the mask they ran together into the French names "SEXods" and
"erPériodes" (SP3_GPVU3L_00060129). **Caveat:** the 2021 writer cuts both
fields at 15 characters ("Statistics (3C)" / "Statistiques (3"), and a cut
name cannot be told from a complete 15-character one ("Unité de mesure") by
its length. The old text strip survives only for a block that does not
decode, loudly (`canivt_name_fr_text`, which no corpus table raises).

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

## Text chunks, labels and notes

A dimension's labels, attributes and notes are columns of its directory (see
"A dimension directory is a column store"). What is left to say is how the
text itself is framed.

- **A text chunk** is `[01 01][u16 payload_len][u16 n_slots]` and exactly
  `n_slots` records `[len][text][00]`, one per slot (`00 00` for a slot with
  no value), or the same bytes zero-suppressed (`81 01`). `n_slots` is the
  chunk's allocation (a 91-member chunk stores 128 slots, a full one 256). `ivt_f2_dir_entry_members()`
  parses it strictly. The zero-suppressed form was long read as a "bit-headed
  dense array" with unterminated records and skipped members; that was the
  storage seen without its mask.
- **A record's length is one byte, so a value is capped at 252 bytes** (`0xFC`).
  Longer texts — some `DQF_NOTE` suppression notes — are truncated *in the
  file*; `canivt_source_truncation` reports it.
- **Labels carry leading-space indentation** (`  Owner`, `    With mortgage`).
  The raw label is kept and `depth` / `parent_id` are derived from it; declared
  member groups are surfaced beside them, not instead (see "Member groups").
- **A free text** (a note, a description, an identity blob) is one directory
  entry `[01 01][u16 len]` + text.

### Notes

Three scopes, each declared:

- **Table notes** are the texts the language table names for each language
  (master-directory entry 7). On the older exports the text is one blob with
  sections (Note / Footnotes / Abbreviations / Special Notes) whose footnotes
  are `(N) <text>` lines, referenced from labels by `(N)` markers
  (`ivt_f2_legacy_footnotes()`, `ivt_f2_note_refs()`).
- **Dimension and member notes** are `01 01` entries of the dimension's own
  directory, framed `Footnote N` / `Renvoi N` (the `N` is always 1 and is not
  the StatCan Note ID, which the IVT does not record) or, on the older
  vintages, `FOOTNOTE:` / `RENVOI :`.
- Nothing scans the file for note text. A directory that does not resolve
  yields no notes.

### Which member a note belongs to: the note columns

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

## The older `02 00 20 00` survey-generation container

Every table discussed so far starts with the 4-byte signature `04 00 20 00`. A
second, older Beyond 20/20 container generation shares the last three bytes but
starts with `02 00 20 00` — byte 0 is a **container-generation tag** (`04`
modern census/custom, `02` an older split-definition survey product line), not
part of a fixed 4-byte constant. `ivt_family()` accepts byte 0 ∈ `{2, 4}`.
Corpus examples: Health Statistics at a Glance 1999 (the `00060xxx` series), the
1996 Census of Agriculture (`EDDTAB39`), and the 1996 Small Area Business survey
(`EMPLOY1`).

Everything **downstream of the signature is the same model** — the same header
tables, a declared page directory, pages framed as
`marker(4) + 256-byte presence + sparse values` with the same width nibble
(`2/4/8` = int16/int32/float64), and the same codebook region at the tail. Three
things differ, all confined to how the **descriptor** and **codebook** are read:

1. **The descriptor comes from the codebook.** The dimension records block
   exists, but its record count can exceed the real member count, so
   `ivt_f2_descriptor_02()` takes each dimension's count from its own
   directory (reached through the same slot table) — the `Code` column's live
   slots where it parses, the time table for a reference dimension — and the
   records supply the names. The title block is the 195-byte form (signature
   `FACET0<digit>`). A dimension that cannot be sized is a refusal; the
   layout-probing recovery was deleted 2026-12-04.
2. **Usually no geography dimension.** On 31 of the 34 files this generation's
   `REGION`/`GEOGRAPHY` dimension carries no geographic identifiers (no
   identifier, level or geocode column, no `"name (code)"` label) — it is
   province/territory-level prose. `ivt_f2_geo_dim_index()` returns `0` for
   them, so the dimension stays an ordinary, fully-labelled data dimension:
   `metadata$geographies` is empty and `cells` carries no `geo` column. The
   rule is the same as for every other generation — the dictionary decides —
   so the three files that do declare such a column have a geography.
3. **The time-series member table** (`markers.md` §E.1) is how a reference
   dimension can exist with **neither a code array nor a label array**: its
   `Time` column is one block `81 02 <alloc> 08 00`, a zero-suppressed block of
   8-byte records, one per allocated slot — `[u32 date][u32 0]`. A record that
   is all zero is an empty slot. The epoch is **days since 0000-03-01**
   (the classic proleptic-Gregorian computational epoch); every observed date
   lands on 1 January of its year for an annual series, so member labels are
   *generated* from the dates rather than read as text. (Until 2026-12-05 the
   block was read as "one flag byte per slot, then 3-byte dates": the flag
   `e0` is the record's mask. That reading fails on a one-slot table, whose
   mask byte is padded to a u16 — the one dimension that used to decline.)
   Deleted members leave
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

## Vintage notes

One container, one decoder; the vintages differ in what their dictionaries
declare and how their labels are written.

- **1991 census** (reference `1003011.IVT`, E9101: Geography(41,859, to
  enumeration areas) × Age(110) × Sex(3)). Geography straddles, 4 geographies
  per page; page markers `82 01 80 08` / `84 01 40 08`. No DGUIDs: the label
  is `"<name> (<GEOUID>)   <flag>"` with a bilingual `"English | French"`
  name, and for an enumeration area the name is the code. Table notes are the
  single sectioned blob.
- **1991 profiles** add the dense page variant; the **profile lineage**
  (1981–1991) stores a 1-member "Values" placeholder first and geography last.
- **2006** tables carry the larger head blocks (`b3 = 0x0a` / `0x0c`) and, on
  custom orders, the code-trailing label form.
- **2016 / 2021** declare geography in columns (DGUID, level, type, geocodes,
  quality flag and note, non-response rate) and carry the Variable List.
- **Survey tables** mostly declare no geography (59 of 193 corpus tables have
  none); they and the Business-Register tables are where slot holes, retained
  codebook entries and time tables occur.

### The geography dimension is not always dimension 1 (`ivt_f2_geo_dim_index()`)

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

### The geography read is checked against the declared count

The dimension record declares the geography **count** (`ivt_f2_geo_count()`),
and there is one geography reader for every vintage: `ivt_f2_geo_read()`
returns the dimension's field-dictionary columns (`ivt_f2_geo_dict()`, see
"Geography is a dimension" above) only when their row count equals it, and
`ivt_f2_check_geo_count()` reports a mismatch — so a dropped or duplicated
codebook chunk is caught against the file's own count rather than trusted.
`ivt_tidy()` and the metadata both key geography on `geo_uid`.

### Combined geography labels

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

## Validation

`tests/testthat/test-decode.R` checks (against the StatCan CSV/known values):
166 geographies, all DGUIDs present, dimension member counts `166,9,16,13,3,6,7`,
7,489,464 decoded cells, and Canada's published tenure totals
`14687350, 9787420, 5870875, 3916550, 4899925, 576625, 4323300`. The pure-R
decode of the whole file takes ~4–5 s.
