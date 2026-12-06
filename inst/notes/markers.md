# markers.md — the IVT byte-marker catalog

The single reference for every **byte marker / fixed signature** the decoder keys
on. It is the human-readable half of a self-checking pair: the machine half is
`tests/testthat/test-markers.R` + `helper-markers.R`, which (a) unit-test each
recognizer against the byte patterns documented here, (b) assert the documented
byte **sets** equal the code constants (so this file cannot silently drift from
`R/`), and (c) sweep the corpus recording which markers each `.ivt` exercises and
**fail loudly if a file uses a marker not catalogued here** — the tripwire for a
newly-imported vintage.

When you decode a new marker (or widen a known set), update THREE places in the
same commit: the recognizer in `R/`, the relevant `IVT_MARKER_SET` entry /
recognizer example in `helper-markers.R`, and this file. The byte-format prose and
derivations live in [`ivt-format.md`](ivt-format.md); this file is the terse index.

All offsets are **0-based** (binary layout). Byte strings are big-endian written
(`04 00 20 00` = the bytes at offsets 0,1,2,3). `..` = a byte that varies.

---

## A. File container signature (`u32 @0`)

| bytes | meaning | recognizer |
|-------|---------|-----------|
| `04 00 20 00` | THE modern IVT file signature — census/custom lineages (modern, legacy, profile, custom, Business Patterns) | `read.R` / `ivt_store_download()` |
| `02 00 20 00` | the older **survey** generation (Health Statistics 1999, Census of Agriculture 1996, Small Area Business 1996) — same header/page/value model, no `FACET04` title; integer facet values are complete (in the indicator's own units, stated in the member `_Description`), NOT fixed-point | `ivt_family()` accepts byte 0 ∈ {2,4} |

Byte 0 is a container-generation tag (`04` modern, `02` older survey); the three
trailing bytes `00 20 00` are shared. The signature alone does not imply
decodability: same-signature containers that fail the page pre-flight
(`ivt_page_preflight()`) are still rejected.

## B. Header pointer slots (fixed offsets, not byte markers)

The header is a fixed table of pointers into the file. These are **positions**, not
signatures — the decoder reads a structure at each rather than scanning for it.

| offset | width | → | constant |
|--------|-------|---|----------|
| `@4`   | u32 + 2×u16 | header table 1: offset 32, 64 entries, 8 bytes each — the **free list** (§B.1) | — (not read by the package) |
| `@12`  | u32 + 2×u16 | header table 2: offset 544, 32 records, 14 bytes each — the **slot table** (§B.0) | `IVT_HDR_SLOT_TABLE` |
| `@20`  | u32 | directory chunk size, 4096 entries | `IVT_HDR_DIR_CHUNK` |
| `@32`, `@40`, `@48` | — | entries 0–2 of the free list. **Not pointers to live blocks** (once read as descriptor / FR title / EN title) | — (constants removed 2026-12-03) |
| `@544` | u32 | **master directory** (whole-file sections) — slot 0 of the slot table | `IVT_SLOT_MASTER` |
| `@552` | u32 | geography field/attribute count (11 / 12) | — (constant removed; the dictionary declares the fields) |
| `@558` | u16 | **page directory** start — **LOW 16 BITS only** (`ivt_idx0()` unwraps `+ k·65536`) | — (constant removed; low half of slot 1's pointer, §B.0) |
| `@572` | u32 | codebook region start | — (constant removed; slot 2 of the slot table, §B.0) |
| `@698` | u32 | **cell-status legend** entry array (the `0xa` reason codes; 0 where the vintage declares none) | `IVT_HDR_STATUS_LEGEND` |
| `@712` | u32 | **DQF legend** directory — slot 12 of the slot table | `IVT_SLOT_DQF` |
| `@824 + 14·(k−1)` | 14 B | per-dimension **block-directory slot** record `[u32 dir_ptr][u32 alloc][u32 n_entries][u16 flag]`, dimension `k` (1 = geography). `alloc` = `nextpow2(n_entries)` (allocated capacity, 243/243). `n_entries` = number of codebook **BLOCKS**, NOT members (members are packed inside the label-array blocks); a dimension's blocks are individually addressed and may interleave across dimensions. the last u16 is `chunked`, `n > 4096` on every populated slot (the directory is then a list of 4096-entry chunks) — see ivt-format.md, "The header slot table" | `IVT_HDR_DIM_SLOT0` / `IVT_HDR_DIM_STRIDE` |

Nothing is read through `@32`..`@543`. The descriptor, the table record, the
title blocks and the identity blobs are master-directory entries (§D.0).

### B.0 The header slot table — `@544`, `@558`, `@698`, `@712` and `@824` are ONE table

`u32 @12` is the offset of a table (544 on every corpus file), `u16 @16` its
record count (32), `u16 @18` its record size (14), and `u32 @20` the chunk size
of a chunked directory (4096 entries). Each record describes one **block
directory** (`R/slots.R`):

```
[u32 ptr][u32 alloc][u32 n][u16 chunked]        alloc == max(2, nextpow2(n))
```

`ptr` is the directory itself — `n` 8-byte entries (§I) — or, when `chunked` is
1 (exactly when `n` exceeds the chunk size), a table of u32 chunk offsets, each
chunk holding 4096 entries. The slots are positional:

| slot | at | directory |
|------|----|-----------|
| 0 | `@544` | master (whole-file sections) |
| 1 | `@558` | **the page directory** — `n` is its declared entry count |
| 2 | `@572` | the saved VIEW: two zero-suppressed blocks — an 18-byte header record and one 14-byte record per dimension (row / column / other placement). No data; not read (§D.0a). Absent on 33 of the 34 `02`-generation files |
| 11 | `@698` | cell-status legend |
| 12 | `@712` | DQF legend |
| 20 + (k − 1) | `@824 + 14·(k−1)` | dimension `k` |

So the "`u16 @558`, low 16 bits only" of the table above is the low half of slot
1's u32 pointer, and nothing needs unwrapping: `ivt_page_dir()` reads the base
and the entry count, and `ivt_idx0()` / `ivt_dir_n()` return them. A slot whose
record fails the `alloc` or `chunked` identity is refused, never guessed at.
Measured: the identities hold on every written slot of all 192 corpus files.

### B.1 `@32` is the FREE LIST

Header bytes 4–11 declare a table at offset 32: 64 entries of 8 bytes,
`[u32 off][u16 len][u16 0]`. Each populated entry names a block the writer has
released. Measured over the 192 corpus files (2026-12-03):

- **no entry is referenced by any declared directory** (0 of 380);
- the header, the directories (at their allocation), the blocks they list and
  the free blocks **tile every file without overlap** — exactly on 147 files;
  the remainder is one zeroed 32,768-byte region (two on 3 files) immediately
  in front of chunk 0 of a chunked directory — 47 of the 57 chunked
  directories (54 at slot 1, 3 at slot 20) — and one stray byte on one file.
  The region is a released block: on 5 files entry 0 of this list is
  `[region offset][length 0]`, a length the list could not record, so the
  block is never reused;
- **144 files hold a freed copy of the table record** (§D.0, `81 01 20 00`)
  that differs from the live one in the same single byte: record byte 24 is 0
  where the live record has 1.

122 files have one entry, the fullest 31. The other freed blocks are old field
dictionaries, status-legend entries, notes text, 8-byte `04 01 01 00` blocks
and title strings — each opening with a catalogued head, because each was a
live block once. Entries may have gaps.

`@32`/`@40`/`@48` are its entries 0/1/2. They were read as a descriptor pointer
and two title pointers because a file written once releases its first table
record, and on the older exports its two early title strings, before anything
else (`1003011`: 77 bytes of `01 01 49 00 " 1003011  E9101 - Population selon
…"` and the 83-byte English twin — superseded copies of the master-directory
blobs). On a file edited later the same entries name something unrelated.
No recognizer in `R/`: the package never reads the list. `ivt_free_blocks()` in
`tests/testthat/helper-free-list.R` reads it for the self-check that no live
directory block is listed in it.

## C. Page markers (cell decode) — `[b0] 01 [b2] [b3]`

The 4-byte header opening every data page. **Byte 1 is always `0x01`.**

- **`b0` — value width + page variant** (`ivt_f2_marker_b0`, `IVT_MARKER_WIDTHS`):
  low nibble = value width (`2`→int16, `4`→int32, `8`→float64); high nibble =
  variant (`0x8` plain, `0xa` 0xFF-run, `0x0` **dense**).
  - plain/mask set: **`{0x82, 0x84, 0x88, 0xa2, 0xa4, 0xa8}`**
  - dense set (high nibble 0): **`{0x02, 0x04, 0x08}`**
  - The high nibble **also selects the page's trailing cell-status block**
    (§C.1): `0x8` → bare 1-bit absent mask (a *subset* of the absent cells —
    masked ⇒ genuine zero, unmasked ⇒ missing), `0xa` → self-describing status
    array. Correlation is exact over the sampled corpus.
- **`b3` — auxiliary head block** (`ivt_f2_marker_b3`): head length = `32·(b3−8)`,
  `b3 ∈ {0x08 … 0x0f}`. On `0x8` pages the head is not auxiliary at all — it is
  part of the tail's **index bitmap** (§C.2), so `b3` is in effect an index-size
  code: a page needs a bigger index exactly when it has more tail words to
  address. The head is a *contiguous run of
  32-byte blocks*, so the set is the observed span, not a sparse enumeration:
  `0x0f` (224 bytes) is the JODI oil tables' int16 pages (2026-12-06);
  `0x0b`/`0x0d`/`0x0e` were added for the SP3/RHUXA9 income lineage, where the
  head grows with the geography dimension's slot allocation. Those pages carry
  allocation slack, so the size equation only bounds them (`≤`); the head length
  was confirmed by data reconciliation instead — see `decode-history.md`.
- **`b2` — trailer** (`ivt_value_trailer`): `0` when `b2 == 0x00`, else
  `2·(b2 >> 4) + 2·(low nibble(b2) > 0)`. Realised as a 0xFF pad run.
- **Dense variant** (`b0` high nibble `0x0`): bytes 3–4 are a **u16 value count**,
  not `b2`/`b3` — `[b0][01][u16 count]` then `count` positional values (1991
  profiles). `ivt_decode_page_dense()`.

Value-run start = `4 + presence_len + trailer + head`. An unrecognised width, high
nibble or `b3` **aborts** (`canivt_unknown_marker`).

Literal container markers observed as the recurring page/sub-record heads:
`82 01 80 08`, `84 01 40 08` (sub-record), `88 01 20 08`.

### C.1 Cell-status block descriptor (page tail) — `[form] 02 [W] …`

Opens the trailing block that follows the value run on `b0` high-nibble `0xa`
pages. **Read off the REBUILT block** (§C.2), never off the raw tail bytes.
`W` = **bits per cell code** ∈ `{01, 02, 04, 08}`. Header is 3 bytes, followed
by a 2-byte **`[01][W]` array intro** — the intro repeats the width, which is
what makes it a gate; reading it as a literal `01 02` rejects every `W ≠ 2`
page.

- **`01 02 W` `01 W`** — plain form; code array at block byte **5**.
  Observed `01 02 02 01 02` (31 tables all-`W=2`), `01 02 04 01 04`,
  `01 02 08 01 08`.
- **`02 02 W <u16 count>` `01 W`** — count-prefixed form; code array at block
  byte **7**. `98100002`, `98100013`, `98100010` (`W = 1, 2`);
  `SP3_A2FD0W_02560006`, `SP3_RHUXA9_*` (`W = 1, 4, 8`).

Codes are `W` bits, MSB-first and **not** pair-swapped (the mask convention),
addressed at the same padded presence-grid bit as the presence record.

Code vocabulary — **decoded at every `W`** (`ivt_status_array()`); the width is
a storage choice, not a dialect. `0` is always a value or a genuine zero, and
`1` is "nothing here" — **filler** at a padded grid position (byte `0x55` at
`W = 2`, `0x11` at `W = 4`) and the file's own first symbol at a real cell.
**Every other code is named by the file's own legend at `@698` (§H.1)**, not by
this catalog: the numbering is per file, seven distinct vocabularies over the
115 corpus tables that declare one. Validated cell-exact against StatCan's
published tables on 10 of them, in both directions; a code the legend does not
name is counted, never translated (0 corpus-wide).

The block's start is **implied**, never stored: `value_run_start + popcount·width`.
Its end is the directory entry's u16 size.

Recognizers: `ivt_f2_is_marker()`, `ivt_value_trailer()`; sets `ivt_f2_marker_b0`,
`ivt_f2_marker_b0_dense`, `ivt_f2_marker_b3`, `IVT_MARKER_WIDTHS` (container-f2.R).

### C.2 The `0x8` absent mask — an index bitmap, not a marker

There is **no byte marker** on the `0x8` form: the tail is a *sparse array of
value-width words* whose index is **structural**, and the recognizer is a length
identity rather than a signature. Catalogued here because it is the one place a
region long read as opaque head/pad bytes turns out to be addressing.

```
page = [4B marker][rec_bytes presence][ INDEX = the whole pre-value region ][value run][tail words]
                                        (trailer + head = ivt_value_trailer())
```

- The index is read in the container's usual convention — **byte-pair-swapped,
  MSB-first** — one bit per `width`-byte word of the reconstructed block. All-zero
  words are not written; trailing index bytes are zero when fewer words are needed.
- **Gate:** `popcount(index) · width == tail length`, tail length taken from the
  directory entry's u16 size. Measured 20,322 / 20,322 tail-bearing pages, and
  re-measured through the decoder at 1,810,626 / 1,810,626 mask pages with **0
  unreadable**. A page failing it contributes nothing (`kind = "unreadable"`).
- Scattering the written words back to their indexed positions rebuilds the block;
  its first `rec_bytes` are the **1-bit absent mask**. Unlike every other bitmap in
  the container the mask bytes are **not pair-swapped** — MSB-first only — and are
  addressed at the same padded presence-grid bit as the presence record
  (`lay$grid$bit`).
- Index bits **past** `rec_bytes / width` address a **stale 16-bit copy of the
  mask**: the word at index `j` is an int16-valued number in the page's value
  type (sign-extended int32, or a double) whose bits are a subset of the mask's
  bytes `2j, 2j + 1` — 25,853 of 25,853 words, 11 tables, `b3 = 0c` pages of
  width 4/8 only. Gate `ivt_status_stale()`; counted as `stale_words`, a word
  failing it as `extra_words` (loud, 0 corpus-wide). See `ivt-format.md`,
  "Words past the mask: a stale 16-bit copy".

Recognizer: `ivt_page_status()` (status.R), reader `ivt_mask_bits()`; reached only
via `read_ivt(missing = TRUE)`.

## D.0 Zero-suppressed records — the storage of every `81 01` / `81 02` block

```
81 01 <u16 nbytes>                 <mask> <stored bytes>     one record
81 02 <u16 nrec> <u16 recbytes>    <mask> <stored bytes>     nrec records
```

`<mask>` holds one bit per record byte (`nrec · recbytes` of them), padded to a
16-bit word, its bytes **pair-swapped** and read **MSB-first** — the presence
bitmap's convention (§J). A set bit means the byte is stored, in order, in the
run that follows; a clear bit means it is zero. Recognizer `ivt_zs_block()`
(`R/records.R`), gated three ways: padding bits clear, no stored byte zero, and
the block ending exactly where its directory entry does. All **790** such blocks
the corpus's master directories name fit (313 `81 02`, 477 `81 01`).

| block | record | read by |
|-------|--------|---------|
| `81 02 <ndim> 52 00` | **82-byte dimension record**: `[u32 count][u16 bits][u16 class][u16 label field][u16 ?][char short name 16][char description 50][u32 text entry]` (the dimension's own text; a copy of the English name record's bytes 22–23, 834 / 834, not read) — master-directory row [2] | `ivt_f2_dimrec_block()` / `ivt_f2_dimrec_dims()` |
| `81 01 04 03` (772 bytes) | **title block**: `[char sig 7 = "FACET0<digit>"][char title 255][char source 255][char series 255]` — one per language; the language table says which | `ivt_f2_title_blocks()` |
| `81 01 c3 00` (195 bytes) | the `02`-generation title block: `[sig 7][title 60][source 64][series 64]` | `ivt_f2_title_blocks()` |
| `81 01 20 00` | **the 32-byte table record**, master-directory entry 2 on 192 / 192: `[u16 0][u16 ∈ {0,1,3}: bit 1 = the table's pages carry cell-status tails (0 of 28 tables without it have one), bit 0 unknown][u16 decimal places ∈ {0,1,2}; 1 / 2 read as `metadata$decimals` by `ivt_f2_table_decimals()` where no `_Decimals` column gives one][u16 periods/yr][u32 first date][u32 last date][u32 20][u32 periods/yr][u32 ∈ {0,1}][4 zero]` — dates in days since 0000-03-01, `0x7fffffff` = none; set on 19 time-series tables. Field meanings observed, not declared. The old "descriptor signature" `f0 .. .. 80 03` is its mask and first stored byte | `ivt_f2_table_record()`; `metadata$table_record` reports the words verbatim by offset; `ivt_f2_reference_period()` reads the span as `metadata$reference_period` (dates == the time table's first / last on 19 / 19) |
| `81 02 02 00 56 00` | **86-byte name record**, one per language (EN, then FR where the table has it), in the directory entry master-directory entry 8 names (§D.0a): `[char short name 18][u16 label column][u16 note column][u16 dimension-text entry][8 × 00][u16 50][char description 50][2 × 00]` — the three u16 are per-language pointers: the 0-based dictionary field number of the label column and of the note column (`_Description` EN / `_ItemNotes2` FR), and the directory entry of the dimension's own `01 01` text; a label word of 0 is the `Code` / `Time` column itself, 0 in the other two is none. Read since 2026-12-04: gate — label word field 0 or a type-8 column, note word a type-12 column, text word a written `01 01` entry (1,610 / 1,610 records) | `ivt_f2_namerec()`, `ivt_f2_name_pointers()` |
| `81 02 <n> 00 20 00` | **the language table**, master-directory entry 7 on 193 / 193: one 32-byte record per language, `[u32 language 1 / 2][u32 master entry of the title block][u32 master entry of the notes / identity text][u32 master entry of a second text (0 = none)][16 zero]`. Two records on 185 files, one (English only) on 8. A title block no record names has no declared language (§D.0a) | `ivt_f2_languages()`; `ivt_f2_language_texts()`, `ivt_f2_declared_title()` |

The text walk of §D reads the same dimension records *without* the mask, which
is where its special cases came from: a u8-or-u16 count (one u32 whose zero high
bytes are not stored), a missing `01` separator (the label-field number is 0), a
truncated first name copy (a 16-byte field), the double-01 record (count 1,
type 0, flag 1), and the 2001 "prose bleed" (stale bytes after the name field's
NUL). `ivt_f2_descriptor()` reads the records first and quietly; §D's walk is
the loud fallback for a file with no records block.

### D.0a The language table and the saved view (measured 2026-12-04)

**The language table** (master-directory entries 6–8). Entry 6 is
`04 01 02 00` + two u32, always `7, 8`: an index naming the next two entries.
Entry 7 is `81 02 <n> 00 20 00`, one 32-byte record per language (all 193
unpack on an exact fit; at most two records — a third is declined):

```
 0– 3  u32  language id: 1 (English), 2 (French), 6 (Spanish — the JODI
            oil tables, the one non-StatCan source measured)
 4– 7  u32  master-directory entry of that language's title block
 8–11  u32  master-directory entry of its notes / identity text (`01 01`)
12–15  u32  master-directory entry of a second text, or 0
16–31       zero on every record
```

Record 1 is `1, 0, 3, 4` on all 193 files. Record 2 is `2, 9, 10, 0` (100),
`2, 9, 11, 10` (42), `2, 9, 10, 11` (36), `2, 9, 0, 0` (5), `2, 9, 0, 10` (1),
`2, 11, 12, 13` (1, 00060221, whose entries 9 / 10 are a superseded copy).
Field 2 addresses a title block 378 / 378 times; fields 3 and 4 a `01 01` text
entry or an unwritten one, never anything else. Eight custom extracts hold one
record only; four of them (CMHC2016_movers_T1 / T2, CRO0166131_CT1_1,
EO2654_2011_Van) still list a title block and a text at entries 9 / 10 that
no language record names.

`ivt_f2_languages()` reads the table (gate: `81 02`, 32-byte records, exact
fit to the entry, language ids 1 / 2 each at most once, entry numbers inside
the directory, the title entry written). It is the only source of which block
or text is which language's: `ivt_f2_declared_title()` takes `en` / `fr` from
the named title blocks and returns every other title block as `undeclared`
(`metadata$title_undeclared`); `ivt_f2_language_texts()` lists the named
`01 01` texts, which the identity and table-footnote readers walk. No
position rule ("first block English") and no content score stands behind it,
and a file whose table does not parse reports no declared title or identity.
The second text is the
product id on the 1991 exports and a keyword list on the LFHR tables — its
role is observed, not declared.

Entry 8 is `04 01 <ndim> 00` + one u32 per dimension: **the entry number, in
that dimension's own directory, of its name-record block** (`81 02 <n> 00 56
00`, §D.0). Measured 2026-12-04: the entry it names is such a block on 834 of
834 dimensions, and the block holds one 86-byte record per language of the
language table (two on 776, one on the 58 dimensions of the eight
single-language extracts). The value is 3 on 822 dimensions (dictionary, `Code`
index, first `Code` chunk, name records) and elsewhere wherever the writer put
the block: 5 / 6 / 7 on SP3_ZQENRG_EMPLOY1 (label columns written first), 27
on PRVNAIC1dec1998's SECTORS (rewritten after its labels), 8 / 10 / 14 on
SP3_GPVU3L_00060221 — the one file whose directories hold a second, superseded
name block (at entry 3), which the content-located read could not choose
between and so reported no French names. `ivt_f2_name_entries()` reads the
list (gate: `04 01`, exact fit, every entry a `56 00` record block) and
`ivt_f2_dir_marker_entry()` takes the name block from it; locating the block
by its content remains behind it for a file without the list (none in the
corpus). So entries 6–8 are one structure: an index (6) of the two
per-language tables, the table's (7) and the dimensions' (8).

**The saved view** (slot 2, `@572`): a directory of two zero-suppressed
blocks, on 160 files (all 159 of the `04` generation, 1 of 34 of the `02`).

```
block 1  `81 01 12 00`, one 18-byte record
   0     u8   1 (2 on two LFHR tables)
   4– 5  u16  100 on 158 files (122, 140 on one each)
  10     u8   periods per year — equal to the table record's on 160 / 160
  16     u8   1
block 2  `81 02 <ndim> 00 0e 00`, one 14-byte record per dimension,
         in descriptor order (record count == dimension count 160 / 160)
   4– 5  u16  a width (115 on most)
   6     u8   0 / 1
   7     u8   a second width (90 on 681 of 686)
   9     u8   1 (0 on six)
  10     u8   placement: 0 = row, 1 = column, 2 = other
  12–13  u16  order within the placement, from 0
```

Exactly one row and one column dimension on 158 files, the rest "other" with
orders a permutation of `0..k-1` (158 / 158); the two `optab` tables nest two
dimensions on the rows (orders 0, 1) and have no "other". Where a geography is
declared it is the row on 11 files, the column on 38 and an "other" dimension
on 82. This is the layout the Beyond 20/20 browser opens the table in — which
dimension runs down, which across, which are held fixed. The names "row" and
"column" and the width fields are inferred from the values; nothing in the
file names them. The order is NOT the Variable List's order (15 of 51).
`ivt_f2_view()` reads placement and order as `metadata$view` (one row per
dimension; 160 / 160 on an exact fit, record count == dimension count); the
header record and the widths are not surfaced.

## D. Dimension-descriptor signature (9 bytes) — RETIRED 2026-12-03

`81 01 20 00 f0 .. .. 80 [b9]` was matched as the opening of "the descriptor
block". It is the block header, mask and first stored byte of the **table
record** (§D.0), and it holds on only 61 of the 192 live records (the rest
store other bytes, so their mask differs; it held on the *freed* copies
`@32` named). `ivt_f2_is_descriptor()`, `ivt_f2_descriptor_offset()` and
`ivt_f2_detached_records()` are deleted: the dimension records block is
master-directory entry 1 on every file and is looked for nowhere else.

The paragraph below describes the retired byte walk and is kept for the
history of the framing only.

Within the descriptor each dimension is a record `[count][type][sep][name][name]`
(doubled name; the first copy may be truncated ~14 chars). The type byte is a
storage/width tag, **not** a fixed dimension identity. The name **separator** is
normally `01`, but the `04`-gen criminal-court survey lineage frames its
reference-period / year record with a **bare `02`** separator instead —
`[count][type] 02 <name><name>` (accs's "Fiscal year": `10 04 02`, count 0x10 =
16, type 0x04). The `01`-only anchor dropped that record, collapsing the strict
walk to 6 of 7 dimensions and forcing the slot-table rebuild (which then
miscounts the deleted-slot "Sex" — see §F). The bare-`02` anchor reads count/type
the standard way and is guarded by the doubled-name self-check. Distinct from the
double-marker **reference-period / facet** variant `[type][count] 01 [01|02]
<doubled name>` — there the byte after the `01` is a name-copy marker, `01` (the
"Year (2)" record `0e 02 01 01`) **or `02`** (the "Date (2)" facet of the
Census-of-Agriculture 2016 crosstabs 00040200/00040207, `13 02 01 02 DateDate`);
the `01 02` form also occurs mid-prose where a doubled name butts against a
previous name's tail, so the `v[k]==0x02` double-marker anchor is gated on a
plausible small facet count (`count < 0x20`).
Recognizer `ivt_f2_descriptor()` (`anchorA` / `bare02`).

### D.0a The record's type word is `[u16 bits][u16 class]`

The `u32 type` of an 82-byte dimension record is two u16s. The low one is the
dimension's **coordinate width in bits**: `2^bits` is its slot capacity, and it
is the padding of that dimension at every nesting level — presence bits and
directory strides alike (`ivt_f2_dim_bits()`, read by `ivt_layout()`). It
reproduces the layout of all 192 corpus files, and equals `n_chunks × alloc` of
the dimension's `Code` field (§E.0) on 822 / 822 dimensions that have one. The
old allocation read (`ivt_f2_dim_slot_alloc()`: the `16 00` block's u16, else
`nextpow2(extent)`) stays as the fallback for a file without a records block.

The high u16 is the dimension's **kind**: 2 on a time dimension — exactly the
19 corpus dimensions whose member column is a time table (§E.1), and no other —
1 on 14 regional dimensions of survey extracts (12 that declare no geography, 2
that do), 0 on the other 801, 132 geographies among them. Not read: the
dictionary's `Time` column already declares a time dimension, and 1 is too
rare to identify a geography.

### D.1 The record framing as a count ORACLE (RETIRED 2026-12-03)

> History. The by-name count oracle `ivt_f2_desc_declared_count()` and the
> rebuild it corrected were deleted with the byte walk: the records block
> (§D.0a) is the count source and no corpus file reached this path.

The walk above needs **both** name copies to anchor a record. Where the second
copy is unusable the record is skipped and, if enough records are lost, the whole
descriptor is rebuilt from the header slot table (§B) — which sizes each
dimension from its **codebook member array**, and that array is CHUNKED at 256
members per block. A large dimension then silently reads back as exactly **256**.

But the record is still *there* and its count field is still correct. Given a
dimension NAME (which the rebuild does recover, from the codebook), scan the
descriptor block for the byte pattern

```
[u16 count LE] [type] 01 <name bytes>
```

with `type` in the u16-count storage set `{10, 0d, 0a, 0c, 09, 0f, 0b}` (§D:
these are exactly the tags whose count field is u16, so only they can declare
more than 255), and require the count to resolve **uniquely** — a name occurring
at two different counts yields nothing. 2001 census `95f0437xcb01001` gives
`f0 d0 10 01 "Geography"` = **53488**; `pid59227` gives `eb d0 10 01` = **53483**.

Independently confirmed *by the container*: with the recovered count, the page
directory's outer entry cartesian equals the page count **exactly**
(418 == 418 and 6686 == 6686 respectively), which no other count produces.
LOUD (`canivt_declared_count`) — the record was found by its name rather than by
the doubled-name framing, so it is a fallback even though the bytes are a
declaration.

## E. Codebook name markers (`81 02 [sub] 00`)

The `81 02` prefix is a **generic block header** shared by several codebook record
types (member-id tables, ordinal delimiters, …); the third byte selects the record
kind and is **not a closed set**. The three sub-codes below are the ones that mark
a **name** block — the only ones the decoder keys on here.

| bytes | meaning | recognizer |
|-------|---------|-----------|
| `81 02 02 00` | **doubled-name** marker — a dimension's name stored twice; the geography anchor and every data-dim label anchor | `ivt_f2_codebook_dim_markers()`, `ivt_f2_dim_dir_label1()` |
| `81 02 01 00` | **single-name** marker (custom/inline geography laid out like a data dim: CRO extracts, EO2654); also wraps a **single-member VALUE** block on the older survey tables — a `81 02 01 00 …[u8 strlen][latin1 string]` whose string reaches the block END exactly (vs the field-NAME block, which has trailing schema bytes), e.g. ucr2.2_3-2006's "Year" member "2006" | `ivt_f2_dir_name_marker01()`, `ivt_f2_dim_value_block_labels()` |
| `81 02 03 00` | before-descriptor **retry anchor** for the INVERTED descriptor layout | `ivt_f2_descriptor()` |
| `81 02 <alloc> 00` | **per-member FLAG block** (`alloc` = a power of two ≥ 8 = `nextpow2(member count)`): one flag byte per member (near-uniform, e.g. `e0`), the rest of `alloc` zero-padded. The reference-period / "Timeseries" dimension of the no-descriptor survey lineage stores its members this way (no label array); member count = the non-zero flag bytes. Distinct from the field dictionary `81 02 <nfields> 00` (small `nfields`, `[02][len][name]` payload) | `ivt_f2_slot_member_count()` |

### E.0 The field dictionary — a dimension directory is a COLUMN STORE

Entry 0 of every dimension directory is a zero-suppressed block (§D.0)
`81 02 <n> 22 00`: `n` records of **34 bytes**, one per FIELD (column) of the
dimension (`R/fields.R`, `ivt_f2_dim_fields()`):

| bytes | field |
|-------|-------|
| 0 | name length |
| 1–17 | name (`Code`, `English Desc`, `Desc Francais`, `_Description`, `GEO_UID` …) |
| 18–19 | u16 flags |
| 20–21 | u16 **type** — 10 = the member `Code` column, 8 = text |
| 22–23 | u16 **language** — 1 English, 2 French, 0 untagged |
| 26–29 | u32 directory entry number of the field's **chunk index** |
| 30–31 | u16 width |

The chunk index is `04 01 <u16 n>` followed by `n` u32 directory **entry
numbers**, one per chunk of the column; 0 is a chunk that was never written
(`ivt_f2_field_chunks()`). All 4,697 fields of the corpus resolve this way.

- **`Code` (type 10)**: each chunk is a `81 02 <alloc> 16 00` slot table
  (§E.1a, at most 1,024 slots) — or the column is one `08 00` time table (§E.1).
  Concatenated, the chunks' live slots ARE the member list: their number is the
  member count and their positions the slot map (`ivt_f2_dim_code_slots()`,
  adopted quietly by `ivt_f2_dim_slot_declared()`). A chunk with no member in it
  is a mask and nothing else (`len == 6 + mask`).
- **text (type 8)**: each chunk covers 256 slots (§F). The value of a member is
  the column's value **at the member's slot**, so labels need no alignment step
  (`ivt_f2_field_text()`, `ivt_f2_dim_field_labels()`). The label columns are
  the ones the dimension's name records name, one per language (§D.0,
  `ivt_f2_name_pointers()`, `ivt_f2_label_pick()`); the language tag is the
  fallback for a dimension with no name records, and an untagged dictionary
  is then not read (the dictionary-order rule was removed 2026-12-04).
- **numeric (type 13; type 12 where it holds plain numbers)**: one unsigned
  word per slot — `02 01 <u16 n>` + `n` u16, or `04 01 <u16 n>` + `n` u32
  (the chunk index's own framing). `82 01` / `84 01` are the same array
  zero-suppressed by the WORD: `[u16 n]`, a mask of `2·ceil(n/16)` bytes (one
  bit per slot, pair-swapped, MSB-first), then the non-zero words only. Gate:
  padding bits zero and the entry ends where the words do
  (`ivt_f2_num_chunk()`). 232 of 232 numeric columns parse: `_Decimals`
  (display decimals), `_Sort` / `Order` (display rank) —
  `ivt_f2_dim_field_nums()`.

### E.1 The `02 00 20 00` survey generation's sub-kind byte

On the **older `02 00 20 00` survey lineage** (file **byte 0 == `0x02`** — Health
Statistics at a Glance 1999, Census of Agriculture / Small Area Business 1996,
provincial employment/training extracts) each `81 02 <alloc> 00` codebook block
carries a **sub-kind byte at offset +5** (`b5`) that selects the record type. A
single dimension's block directory carries several of these, told apart by `b5`:

| bytes | `b5` | meaning | recognizer |
|-------|------|---------|-----------|
| `81 02 <n> 00 22 00 <field names>` | `0x22` | **field-schema dictionary** — the dimension's column vocabulary (`Code`, `Label`/`Etiquette`, …); the reference/time dimension names its sole field after itself ("Timeseries") | read as a field dictionary (`fields.R`); the naming fallback `ivt_f2_02_schema_name()` was deleted 2026-12-04 |
| `81 02 02 00 56 00 <EN><sep><desc><FR><sep><desc>` | `0x56` | **bilingual dimension-name marker** — the primary dimension-name source (a directory also holds a `.. 02 00 16 00` code array, so the generic doubled-name reader grabs a code; the `56` sub-byte uniquely tags the name) | `ivt_f2_02_name_marker()` |
| `81 02 <alloc-u16> 16 00 …<tail Pascal codes>` | `0x16` | **member CODE array / member-slot table** — present in EVERY generation (each dimension of every corpus table carries this block or the `08 00` time table). The leading **u16 `alloc` is the dimension's DECLARED member-slot allocation**, the basis of the paging geometry (`ivt_f2_dim_slot_alloc()` → `ivt_layout()`): presence-bit nesting and page-directory strides pad each level to it. Almost always `nextpow2(count)`, but it can exceed it — LFHR Table-023's Hours allocates **32 slots for 10 members**, producing the "doubled-window" directory the retired `ivt_survey_double()` probe used to infer from page sizes. On chunked >alloc-member dimensions the u16 is a block-local allocation (observed 1024) below the member count — then it is NOT the slot capacity (fall back to nextpow2(extent)). The mid-section between the marker and the codes is a **22-bit record per slot**, `alloc` of them, byte-pair-swapped and MSB-first, the run padded up to an EVEN byte count (`nb = ceil(alloc·22/8)`, rounded up to even) — see §E.1a. Pascal member codes follow at the block tail; a member/label source for a reference dimension with no label array (years "1979-80", SEX "0"/"1"/"2"). Trailing pad slots (empty/whitespace) dropped | `ivt_f2_slot_block()`, `ivt_f2_code_array_members()`, `ivt_f2_dim_slot_alloc()` |
| `81 02 <alloc-u16> 08 00 <mask> <non-zero bytes>` | `0x08` | **time-series member table** — a zero-suppressed block (§D.0) of 8-byte records, one per allocated slot (`alloc` a full **u16**: LFHR `NAZQV2/Table-023`'s 276 months allocate 512): `[u32 date][u32 0]`, the date in **days since 0000-03-01** (proleptic Gregorian; Jan 1 of the year for an annual series, the month start for a monthly one). An all-zero record is an EMPTY slot (tb611996's periods sit at slots {1,2,4}); count = non-zero records; labels are GENERATED from the dates. Gate: the block unpacks to its entry's end. Read as bytes it looks like "one flag byte per slot (`e0`), then u24 dates" — the flags are the records' masks; that reading declined a ONE-slot table (mask padded to a u16, stored `00 e0`: 00040231) and needed a "clipped leading date" rule for a date with a zero byte. 19 / 19 corpus tables, the 18 read before unchanged. The presence bitmap and page directory address these members **by slot**, so the layout carries `dims[[k]]$slots`. This block is the `16 00` mid-section's counterpart: a reference-period dimension carries one or the other, never both, and both DECLARE the same two things — the member count and the member slot positions. `ivt_f2_dim_time_declared()` feeds it to the same `ivt_f2_dim_slot_declared()` count reconcile, gated on every populated slot resolving to a plausible date (`SP3_RHUXA9_801`'s "Date" reads **3386** in the descriptor and **23** annual members, 1980–2002, here) | `ivt_f2_time_members()` |

### E.1a. The `16 00` mid-section — the per-slot record

Between `[81 02][u16 alloc][16 00]` and the member-code array sits one
**22-bit record per allocated slot**, `alloc` of them, packed with no padding
between records, then **byte-pair-swapped** and read **MSB-first** like every
other bitmap in the container. The run is padded up to an **even byte count**
(the swap unit): `nb = ceil(alloc · 22 / 8)`, rounded up to even.

| bit | meaning |
|-----|---------|
| 0 | **LIVE** — the slot holds a real member. A record that is non-zero but has bit 0 clear is a **RETAINED** entry: it keeps its codebook entry (label, code) but is not a member — no cell addresses it, and `_Sort` ranks it 0 |
| 1..17 | **unary code length** — the count of consecutive 1s starting at bit 1 is the byte length of this slot's member code (observed 1..13; `"10CMA00100001"` on the 93-337-X / 93-338-X geography) |
| 18, 19 | the **zero-suppression mask of a u16** stored after the slot's code: bit 18 = the low byte is stored, bit 19 = the high byte is stored (a value of `0x0100` stores one byte, the high one). The u16 is the directory entry of the member's **group block** (§E.1b) |
| 20, 21 | never set |

An all-zero record is a slot that was never allocated.

The member-code array is then walked per **USED** slot in slot order, and its
byte-exact consumption is what **validates** the whole reading:

```
live slot     [u8 len][code]        len == the declared unary length
retained slot <len code bytes>      NO length prefix
              + 1 byte              if bit 18 (pointer low byte)
              + 1 byte              if bit 19 (pointer high byte)
```

**All 2,248 `16 00` chunks of the corpus consume their code array exactly**
(2026-12-03). Before the two corrections above — a code-length run capped at 12
bits, and bits 18/19 read as "one extra byte, two when the first is ≥ `0x80`" —
the chunks holding a 13-character code or a pointer ≥ 256 failed the fit, which
is what made eight dimensions look undeclared.

What this DECLARES, consumed by `ivt_f2_dim_slot_declared()`:

- the **member count** = the live count (a third, and the strongest, count
  witness — it exposes SP3_RHUXA9_801's garbage descriptor counts 3338/3386/
  3378/3338 as 1/5/2/7; that file's fifth dimension declares its 23 members in the
  `08 00` time table instead, §E.1);
- the **deleted slots** exactly, replacing the old margin heuristic
  (`ivt_f2_dim_slot_expand()`, deleted 2026-12-04): accs "Sex" is 5 members over 6 slots with slot **4** deleted
  (confirmed empty in the decode), so the geometry keeps extent 6 via `$slots`
  while the dimension no longer emits a phantom second "Company". CBP's
  "NAT. INDUSTRIES" is 929 members over 949 used slots, 20 deleted — the old
  count-only read cropped at 929 and **lost the 20 live members at slots
  930..949**;
- the **slot POSITIONS**, which need not start at 1 or be contiguous: LFHR
  `Table-210`'s 10-member "Education level" occupies slots **10..19** of its 32,
  and `table_5_c`'s 215 "Offences" skip slot **98**. The presence bitmap
  addresses members by slot, so `1..n` mis-assigns every member above a hole.

Not a fallback and therefore **not loud** — nothing is inferred; the values are
read from a declaration in the file.

There is no fallback behind it. `ivt_f2_dim_slot_expand()`
(`canivt_deleted_slot`) was deleted 2026-12-04, having supplied nothing on 193
corpus files: a dimension with no readable declared table keeps its record's
count at slots `1..n` (no corpus dimension since 2026-12-05).

The whole descriptor for this generation is rebuilt from the slot table
(`ivt_f2_descriptor_02()`) — the designed, quiet read for `byte 0 == 0x02`
(the descriptor BLOCK is framed irregularly and is not consulted); a
dimension it cannot size is a refusal (the value-layout count probe,
`canivt_descriptor_02_probe`, was deleted 2026-12-04, unreached). 31 of the 34 tables have **no geography
dimension**: their regional dimensions (REGION/GEOGRAPHY/Provinces) carry no
geographic identifiers and stay ordinary data dimensions
(`ivt_f2_geo_dim_index()` returns 0); three declare a geocode / level column
and have one. See decode-history.md.

### E.1b. Group blocks — the declared member hierarchy

The u16 a slot record points with (§E.1a, bits 18–19) is an entry of the
dimension's own block directory. That entry is one zero-suppressed `81 01`
record (§D.0 storage):

```
[u16 kind][u32 own slot, 0-based][u32 n][n × u32 member slot, 0-based]
```

`recbytes = 10 + 4·n`. The record names the members this member is made of —
the hierarchy as the file states it. It is **not a tree**: a member may be
listed by several groups (accs "Offences": "Total Offences", "Total Criminal
Code" and "Crimes against the person" each list Homicide).

| measured over the corpus | |
|---|---|
| dimensions with groups | 99 (22 geographies, 77 data) in 42 tables |
| groups / links | 2,160 / 22,434 |
| links to a member another group also lists | 431, in 9 dimensions |
| self references, blocks failing a gate | 0, 0 |
| `kind` | 1 on 33 dimensions (15 tables, the Business Register lineage), 9 on 66 (27 tables); one value per file — see below |

Gates (`ivt_f2_dim_groups()`): the entry lies inside the directory, the block is
`81 01` and ends where its entry ends, `(recbytes − 10) %% 4 == 0`, the own-slot
field equals the pointing slot, `n` matches, every listed slot is live and
listed once. A failure declines the whole dimension, loudly
(`canivt_groups_declined`; 0 corpus-wide).

**What `kind` says** (measured 2026-12-03 over every group of the corpus,
store-only read, an absent member cell counted as 0):

| | `kind = 1` | `kind = 9` |
|---|---|---|
| dimensions / tables | 33 / 15 | 66 / 27 |
| group cells compared | 8,192,106 | 24,727,840 |
| group cell == Σ member cells | **8,192,106 (100 %)** | 13,101,008 (53 %) |
| dimensions exact on every cell | 33 of 33 | 8 of 66 |
| dimensions with a group cell BELOW its members' sum | 0 | 55 |
| dimensions with member cells but no group cell | 0 | 18 |

Under `kind = 1` the group is an **aggregate** of its members — exact, and a
member never has a value where its group has none. Under `kind = 9` the group
member holds **values of its own**: the tables are rates and averages (LFS,
income), rounded or suppressed counts (UCR, Census of Agriculture), or lists of
overlapping categories (accs "Decision": 8 % exact, the group below the sum
everywhere else), and the eight dimensions that are exact are plain counts
where the publisher's totals happen to add. PROVINDjune1997 is the one Business
Register table tagged 9, and it is exact. The reading that fits: bit 0 is
"group", bit 3 is "the group is not the sum of its members". It is consistent
on all 99 dimensions, but nothing in the file states it, so the group is
surfaced as membership with its `kind` verbatim and never used as arithmetic.

**Declared groups against label indentation** (measured 2026-12-03, every
group of the corpus). The two are complementary, and neither replaces the
other:

| | dimensions | groups |
|---|---|---|
| no indentation at all — the group is the only hierarchy | 71 | 802 |
| indented; group == the indentation children | | 1,095 |
| indented; group == only the LEADING RUN of them | 3 | 235 |
| indented; group names members indentation cannot nest | | 28 |

- *Leading run* — the three Census of Agriculture geographies (00040200,
  00040207, 00040231); 00040200's industry axis does the same with a total
  at its components' level (counted in the last row). A group there lists the
  members that follow its parent **consecutively** at the child level and
  stops at the first deeper label: Canada → Newfoundland and Labrador only;
  a province → its first agricultural region only; a census division → all
  its consolidated subdivisions (they are consecutive). No second block
  exists (every group-shaped block of the directory is pointed at by exactly
  one slot record). The cells side with indentation: the indentation children
  sum to their parent on 92 % / 72 % / 81 % of cells (the same rate as the
  groups that agree), the declared run on 6 % / 4 % / 3 %. So on these files
  the declared group is **incomplete**, and `parent_id` is the fuller reading.
- *Cannot nest* — a total written at the SAME indentation as its components
  (LFS "Total employed" over ten flat occupation groups; UCR "Total" as the
  last member), or the Business Register size classes, whose leading blanks
  are layout ("Total (A)" is the deepest label and the group parent). Here
  the group is the only statement. Two UCR groups are a strict subset of the
  indentation children (a total that leaves a component out).

## F. Directory value-entry framings (block-directory entries)

A codebook block directory entry `[u32 off][u16 len][u16 len]` (§I) points at a
value block in one of three framings, all opening with `01 01` or `81 01`:

| bytes | meaning | recognizer |
|-------|---------|-----------|
| `[01 01][u16 len-4][u16 n_slots] <records [len][text][00]>` | **plain** member array; NUL-terminated records, an absent member = empty record `00 00` → NA | `ivt_f2_dir_entry_members()` |
| `[81 01][u16 nbits][bitstream u16-padded][single-bit byte] <records [len][text]>` | **bit-headed DENSE** array; absent members skipped, re-aligned against sibling NA pattern. The pre-records marker is always a **single-bit byte** (exactly one bit set; semantics unknown — the recognizer accepts the class, not an enumeration, after every new lineage surfaced another power of two): `0x80`/`0x01` on the modern chunked tables, `0x10` on the earlier `02 00 20 00` survey generation (PRSIC1dec1999's 11-member "Employment size ranges"), `0x20` on the `04`-gen long-time-series survey lineage (LFHR Table-023's 10-member "Hours worked"), `0x08` on the `04`-gen criminal-court survey lineage's member-label arrays (accs's **6-slot** "Sex" — `Total/Males/Females/Company/Unknown` plus a **DELETED slot** that retains its label; the record count 6 is the physical slot EXTENT, one more than the descriptor's logical count 5), `0x04` on Table-023's Sex (whose English "Both sexes"/Men/Women block the enumerated set silently dropped, labelling the dimension French) | `ivt_f2_dir_entry_members()` |
| `[01 01][u16 len-4][01]? <latin1 text>` | **footnote / note / documentation TEXT blob** — a lone free text (e.g. `Renvoi 1 / Ne comprend pas ...`, or the UCR "Mandatory reading" HTML), one per member that cites a note in the geo directory TAIL, or one per DIMENSION directory; **not** a member array | `ivt_f2_dir_is_text_block()` |

**The second row is the first row zero-suppressed.** `81 01` is the §D.0
storage of the same payload — `[u16 n_slots]` then one `[len][text][00]` record
per slot, `00 00` for an empty one — so `ivt_f2_text_chunk()` rebuilds the
payload through `ivt_zs_block()` and reads both rows with one walk. The
"single-bit marker byte" is the high byte of `n_slots` (the first non-zero byte
of the payload: `0x01` for 256 slots), and "absent members skipped" is the empty
records' zero bytes being suppressed; there is nothing to re-align. The records
may stop short of the payload (a chunk rewritten with fewer labels keeps its
length — PRVNAIC1dec1998); the bytes past the last slot's record are addressed
by nothing. 3,078 / 3,078 corpus text fields read this way.
`ivt_f2_dir_entry_members()` remains for the readers not yet moved onto the
dictionary (geography).

The text-blob framing reuses the plain `01 01` header, so it is told apart
**structurally**, by the two things a member array's framing guarantees:

1. the payload opens with a u16 **record count**, so `2·n + 2 <= len − 4` must
   hold (each record is at least `[u8 0][00]`). A blob opens with the text
   itself, whose first two latin1 bytes read as a u16 of at least `0x2000` —
   impossibly large for the payload.
2. every member record but the last leaves an **interior `0x00`**; a blob has
   none before its own terminator.

Two variants occur and neither the `[01]` byte nor a blanket no-NUL scan
separates them: the geo-tail note blob carries the `01` and is unterminated,
while the survey lineage's **per-dimension documentation blob** starts its text
immediately after the length and IS NUL-terminated (`Table_6_c-2009`,
`table_6_c-ivt-2007`, `table_5_c-ivt-2008`: the same UCR "Mandatory reading" HTML
repeated in every dimension's directory). The recognizer therefore tests (1) and
(2) only.

This is the fix that closed the FSA/FED/ADA (98100019/98100010/98100013)
full-attribute read — those tail blocks used to be miscounted as attribute value
blocks and defeat the regular-layout gate — and, with the widening above, the
three UCR tables' single geography, which used to be labelled with a fragment of the
HTML blob (`action=loc; form.submit();}">Mandatory reading`) instead of
`Selected Police Services`.

## G. Footnote markers

| bytes / text | meaning | recognizer |
|--------------|---------|-----------|
| `84 01 [u16 n slots][bitstream u16-padded][u32 entry]…` | **sparse chunk of a note column** (`_Description` = English, `_ItemNotes2` = French; type 12): set bit p → slot p+1 has a text, and the u32s after the bitmap are those texts' ENTRY NUMBERS, one per set bit. Pair-swapped, MSB-first. Chunks follow in slot order (4,096 slots each on the two chunked geographies). Gate: entry length is exactly `4 + bitmap + 4·popcount` | `ivt_f2_note_chunk()` (`ivt_f2_footnote_bitmap()` reads the bits) |
| `04 01 [u16 n slots][u32 entry]…` (as a note column's chunk) | **dense chunk of a note column**: one entry number per slot, 0 = none | `ivt_f2_note_chunk()` |
| `Footnote N` (EN) / `Renvoi N` (FR) prefix; `FOOTNOTE:` / `RENVOI:` framing | footnote text lead-in (the `N` is always `1` and is not a member ref) | `ivt_footnote_texts()` |

## H. DQF legend record (`@712` directory)

`[82 01][u16][flag bytes][02][code char][00][u16 text_len][text]` — one per
data-quality-flag code A–E / R / P and language. Recognizer `ivt_f2_dqf_legend()`.

**Which record is which code's, in which language, is declared by the
directory's entry 0** — the legend index, `04 02 <u16 n codes> <u16 n
languages>` then `n codes × n languages` u32 entry numbers, code-major,
column 1 English, column 2 French, 0 = no record (`ivt_legend_index()`, the
same block that opens the cell-status legend, §H.1). Gate: the block is
exactly `6 + 4·codes·languages` bytes, every named entry is a written record
that parses, and the two records of a row carry the same code; anything else
declines the legend loudly (`canivt_dqf_legend_declined`, 0 corpus-wide).
58 of 193 files carry a legend (7, 8 or 9 codes × 2 languages; entry 1 is
blank on all of them, so entry numbers must index the POSITIONAL directory);
96 carry a 2-entry stub and 39 no directory. No language is ever scored from
the text.

## H.1. Cell-status legend (`@698` entry array)

The file's own statement of what its `0xa` reason codes mean — **the codes are
numbered per file, not per format**, so this is the only thing that names them.

`@698` → an 8-byte entry array (§I shape). **Entry 0 is the code index array**:

```
04 02 [u16 n_codes] [u16 per_code]  then n_codes · per_code × [u32 entry_index]
```

`per_code` is 1 (EN only) or 2 (EN then FR); code `k` is the record named by
index `per_code·(k−1) + 1`. Entry 1 is blank, and records the index array does
not name (a stray French *Valeur manquante par défaut*) are not codes.

Each record shares §H's shape, with a **variable** flag run (1, 5 or 7 bytes):

```
[82 01 | 02 01] [u16] [flag bytes] [u8 sym_len incl NUL] [symbol] 00 [u16 text_len] [text]
```

Symbols are latin-1 and often multi-byte: `2e 2e` = `..`, `2e 2e 2e` = `...`,
`78` = `x`, `58` = `X`, `2d` = `-`, `2d 2d` = `--`, `30 20 73` = `0 s`,
`46` = `F`, `7a` = `z`, `20` / `20 20` = one or two spaces, `c2 ae` = `®`,
`e2 80 a2` = `•` (the UCR / `SP3_RHUXA9` deposits write the dot symbols as UTF-8
bullets where the rest of the lineage writes ASCII periods — same codes, same
wording, different bytes). A record may append a second string (the survey
lineage's default-missing-value wording), so the text is bounded by the record
rather than filling it. Recognizer `ivt_f2_status_legend()`.

## I. Directory entry shape (8 bytes)

`[u32 off][u16 used][u16 allocated]` — the shared entry of the **page
directory**, the per-dimension **block directories** and the **master
directory**: `used ≤ allocated`, both positive, the offset in range; an
unwritten entry is all zero. The two sizes are equal wherever the writer
allocated what it used, which is most pages — hence the old reading
"`[size][size]`, agreeing". They differ on a block rewritten shorter than its
allocation: the `02` generation, the UCR survey crosstabs (16–32 bytes) and
the Business Register establishment counts (up to 6,736 bytes of slack).
Recognizer `ivt_dir_entry()` (page dir; its `size` is the USED size, the
extent a page is checked against) / `ivt_slot_dir()` (block dirs). A WRITTEN
page-directory entry that does not validate (`ivt_dir_entry_written()`) is
counted by the decode walk and reported, `canivt_dir_entry_rejected` — until
2026-12-06 a bound of 256 bytes on the slack made such an entry read as an
unwritten one, and its page's cells went missing without a word.

The **master directory** (`@544`) is a fixed
table of **16 slots**, null slots `(0, 0)`. It is read
through its slot record like every other block directory (`ivt_f2_master_dir()`
= `ivt_slot_blocks(raw, IVT_SLOT_MASTER)`, the record's `n` being 16); a
sentinel read stopped early on 77 of 192 tables (#9).

## J. In-page presence bitmap (structural, not a fixed byte)

The "present" marker over the innermost dimension of bit-width `n` is `2^n − 2`
(e.g. Tenure(7)→`0xFE`, Sex(3)→`0xE`): a positional power-of-two-nested bitmap,
read **byte-pair-swapped** then **MSB-first**. Recognizer
`ivt_f2_record_present()`. Not catalogued as a byte set — it is derived from the
layout.

---

## Change log

- **2026-12-06** — **Three limits lifted, found on the first non-StatCan
  files** (JODI oil tables, and Statistics Canada extracts republished by
  Alberta). §I: a page-directory entry is `[used][allocated]` with any slack,
  and a written entry that fails is loud (`canivt_dir_entry_rejected`). §C:
  `b3 = 0x0f` joins the head codes. §D.0a: the language id is not only 1 / 2
  — 6 is Spanish; a table's two languages are whichever its records declare.
- **2026-12-04** — **Per-member notes and descriptions are read from their
  columns** (§G): the `84 01` "member bitmap" is one chunk of a dictionary
  column and carries the entry numbers of its texts after the bits; a dense
  `04 01` form exists beside it. `ivt_f2_dim_notes()` reads both;
  `ivt_f2_dir_footnotes()` takes each note's member and language from it, and
  `ivt_f2_dim_descriptions()` replaces the content-scored, positional
  `ivt_f2_dim_prose_texts()` (deleted).
- **2026-12-04** — **The DQF legend is paired by its index** (§H): entry 0 of
  the `@712` directory (`04 02`, the block the cell-status legend already
  opens with) names each code's English and French record, so
  `ivt_f2_dqf_legend()` no longer walks the records and scores their text for
  French; `ivt_f2_pick_en()` is deleted. Output identical on 193 files. The
  footnote tail scan (`ivt_footnotes()`: `Footnote N` / `Renvoi N` runs in the
  last 200 KB) is deleted — reached on 87 files, supplied nothing on any. The
  `Variable List:` lines are read from the language table's declared texts.
- **2026-12-04** — **No recognizer change; the recoveries behind the
  declarations are deleted.** Measured over 193 files, the chunk-run counts
  (`ivt_f2_slot_chunked_count()`, `ivt_f2_slot_chunk_multiset()`), the
  page-directory count witness and veto, `ivt_f2_dim_slot_expand()`, and the
  label scans keyed on the ordinal delimiter and the doubled-name marker
  (`ivt_f2_is_ordinal()`, `ivt_f2_marker_labels()`) supplied no value on any
  file. Entries below that name them are history. The header slot constants
  are `IVT_SLOT_MASTER` / `IVT_SLOT_DQF` / `IVT_SLOT_DIM0`, read by
  `ivt_slot_dir()` alone.
- **2026-12-03** — **`@32` is the free list** (§B, §B.1), not a block
  directory and not three pointers; the "descriptor signature" (§D) is the
  table record's mask and is retired as a locator; the table record's fields
  are catalogued (§D.0). `IVT_HDR_DESCRIPTOR_PTR`, `IVT_HDR_TITLE_FR_PTR`,
  `IVT_HDR_TITLE_EN_PTR` removed.
- **2026-12-03** — **The slot record corrected; group blocks read** (§E.1a,
  §E.1b). The unary code length runs over bits 1..17, and bits 18–19 are the
  zero-suppression mask of a u16 directory-entry pointer, not an "extra byte"
  plus a flag. 2,248 / 2,248 `16 00` chunks now fit; 829 of 830 dimensions
  have a parsed `Code` column. The pointer leads to the member's group block:
  `ivt_f2_dim_groups()`, surfaced as `metadata$dimensions[[k]]$groups`.

- **2026-12-03** — **Numeric dictionary columns** (§E.0): the `02 01` / `04 01`
  word arrays and their word-masked `82 01` / `84 01` forms, read by
  `ivt_f2_num_chunk()`; `_Decimals` and `_Sort` surfaced as member metadata.

- **2026-12-03** — **Geography on the dictionary; the byte walk deleted.** No
  new marker. Geography attributes are the geography dimension's dictionary
  columns (§E.0), read by `ivt_f2_geo_dict()` (`geography.R`) — the
  marker-and-schema anchored geography readers are gone. The descriptor is the
  records block (§D.0a) or the `02` generation's codebook; the doubled-name
  byte walk of §D and the count oracle of §D.1 are history, kept here as the
  description of bytes the records read now explains.
- **2026-12-03** — **The declared container.** Four reads moved from inference
  to the file's own declarations: the header slot table (§B.0; the page
  directory is slot 1, with its entry count — the `@558` unwrap, the blank-led
  base walk and the marker-scan directory finder are gone), the dimension
  record's coordinate width (§D.0a; drives all nesting padding), the field
  dictionary's `Code` column as the member declaration over every chunk (§E.0),
  and its text columns as slot-addressed labels (§E.0, §F). Two recognizer
  changes in §E.1a: an EMPTY slot-table chunk is valid, and the bit-18 "extra
  byte" is a compact integer — two bytes when the first is ≥ `0x80`
  (`ba 01`, CACMA3-2). The type-00 sub-A module (`R/suba.R`: stride tiling,
  reconciliation gate, provisional labels) is deleted — those files' industry
  axis is declared by its `Code` column like any other
  (PROVSIC3june1997 slots 96..1672, PRVNAIC1dec1998 {1..20, 1363, 1364}), and
  its labels are read by slot.

- **2026-12-02** — **The Variable List names the dimensions in full.** Not a
  byte marker: the identity text's `Variable List: ` / `Liste de variables : `
  lines (CP1252), read by `ivt_f2_vl_names()`. An entry is tied to the §D.0
  82-byte record whose count equals its suffix and whose name is the writer's
  cut of it (first 15 characters, right-trimmed; or, with one inserted `.`
  removed, the first 14 — the writer's uniquifier). See ivt-format.md, "The
  Variable List".

- **2026-12-02** — **The master directory is 16 fixed slots** (§I), read
  relaxed; the sentinel read truncated it on 77 of 192 tables (#9). **The
  `81 02 02 00 56 00` doubled-name block is two 86-byte records, EN then FR**
  (§D.0), read by `ivt_f2_namerec()`; bytes 18–19 are the label column's field number, not a language code.
- **2026-11-10** — **The `81 01` / `81 02` blocks are zero-suppressed
  fixed-width records** (§D.0). A mask of one bit per record byte, then the
  non-zero bytes. The dimension descriptor is an 82-byte record per dimension
  and the title a field of the title block; both are now read as records
  (`R/records.R`), and the §D byte walk and the `FACET04` literal are fallbacks.
- **2026-11-10** — **The descriptor head and its records are two blocks** (§D).
  The master directory lists the `81 02 <ndim> 00` records block and the
  signature head as separate rows; `ivt_f2_detached_records()` follows the
  directory to the records when the head row stands alone. Onboards
  `ea_profile_1981_2A` (2,257,784 cells).
- **2026-07-28** — **`@32` is a block directory** (§B.1), not three unrelated
  pointer slots: `@32`/`@40`/`@48` are entries 0/1/2 of one array of the standard
  8-byte `[u32 off][u16 len][u16 len]` record, and the "modern inline format"
  simply writes fewer entries. 122 corpus tables populate one entry, 15 all
  three, 17 more (up to 31) — all of the extras opening with already-catalogued
  head markers. Censused the header's remaining unnamed scalars at the same time
  (`@548`, `@576`/`@580`, `@702`/`@706`, `@716`/`@720`, `@560`–`@570`); they are
  the only unnamed scalars below `@824` and nothing reads them (coverage.md `[?]`).
- **2026-07-27** — **The cell-status legend is decoded** (§H.1, header slot
  `@698`). The `0xa` array's reason codes are numbered **by the file**, so the
  codes `≥ 4` that had no published ground truth to crack them against are named
  by the files themselves. Same legend reproduces every previously validated
  published count, and 47/47 corpus tables that write a `0xa` array declare one
  (115 tables declare a legend in all, in seven distinct vocabularies). `@698`
  and `@712` (the DQF legend, §H) are the only two header slots corpus-wide that
  address a `04 02` index array.
- **2026-07-27** — **The `0x8` page tail is decoded** (§C.2). The bytes between the
  presence record and the value run — the `b2` trailer plus the `32·(b3−8)` head,
  long catalogued as pad and "auxiliary" — are an **index bitmap** selecting which
  `width`-byte words of the trailing block were written. Gate: `popcount(index) ·
  width == tail length`, holding on 1,810,626 / 1,810,626 mask pages of the corpus.
  The rebuilt block's first `rec_bytes` are the 1-bit absent mask: masked absent ⇒
  genuine zero, **unmasked absent ⇒ missing**. Reached only via
  `read_ivt(missing = TRUE)`; recognizer `ivt_page_status()`, reader
  `ivt_mask_bits()` (MSB-first, **not** pair-swapped).

- **2026-07-27** — **The `0xa` status array is decoded too** (§C.1), by the same
  rebuild: its "lineage-specific addressing" was the block read without it, the
  dropped all-zero words shifting everything after them. The array intro is
  `[01][W]`, not a literal `01 02` — that misreading is what hid every `W ≠ 2`
  page. Gate passes on 1,273,173 / 1,273,173 corpus `0xa` pages; present ⇒ code
  0 everywhere, padding ⇒ code 1 on 166,965,381 cells. **Shipped at every `W`**
  (same day): the vocabulary is width-independent, `1` also meaning `..` where
  it lands on a real cell. Still open then and counted rather than guessed: reason
  codes `≥ 4`, and the words that index bits past the mask address (both since
  closed: the `@698` legend, and the stale 16-bit mask copy above).

- **2026-07-26** — **A page whose presence record is all zero is an ABSENCE.** Not
  a new marker: the page is a perfectly ordinary `[b0][01][00][08]` page with a
  256-byte presence record of zero bits and no value run (size exactly
  `4 + 256 = 260`). What is new is the reading — such a page carries no cells, so
  it is evidence of nothing, the same absence as an unwritten directory entry one
  level up (§H, the sparse-directory rule). `ivt_f2_page_blank()` counts these out
  of the sub-A stride measurement, where three stub pages had made
  `PRVNAIC1dec1998`'s residue sets ragged. Alongside it, the **sparse-slot**
  industry placement: members need not be contiguous, and where the codebook's
  bilingual member arrays (§E, EN/FR pairs agreeing record-for-record) and the
  occupied slot count agree, the members are the occupied slots in ascending
  order. Onboards `PRVNAIC1dec1998` (2,814) — the corpus's last refusal.

- **2026-07-26** — **The sub-A outer directory stride is a TILING.** Not a marker
  change but a geometry one, recorded here because it governs how the page
  directory is read: in the type-00 sub-A cluster no dimension carries a
  `81 02 <alloc> 16 00` slot table at all (measured — `ivt_f2_dim_slot_table()`
  returns NULL throughout), so the outer stride is undeclared and must be
  measured. `ivt_f2_suba_dir_stride()` measures **periodicity, not progression**:
  every geography occupies `S` consecutive entry slots writing the same window
  residues, and the accepted `S` is the smallest with `geo_count` identical-residue
  groups and nothing populated beyond `geo_count * S`. A progression assumes the
  run starts at window 0; `PROVSIC4dec1997` runs at slots **3..13** of 16. The
  returned residues also bound the axis extent, so a file that strides as the model
  does but reaches further is not truncated. Onboards `PROVSIC4dec1997` (63,305),
  `PROVSIC4-2` (63,872), `CACMA3-2` (152,628), `PROVSIC2june1998` (8,809).

- **2026-07-26** — **A chunk RUN may open with a partial** (§E.1a). The chunked
  member arrays are laid down once per attribute*language copy, and the
  trailing-partial shortcut in `ivt_f2_slot_chunked_count()` assumed the only
  short chunk is the last. `SP_VB0LLW_PROVSIC4dec1997`'s SIC-4 industry codebook
  writes `[94][256][256][256][256][137]` per copy = **1,255** members — a
  **leading** partial too. `ivt_f2_slot_chunk_multiset()` takes the general form:
  the multiset of array lengths must partition into `R` identical runs (`R` = gcd
  of the multiplicities, required >= 2), per-copy count = the size-weighted sum.
  Reached only when the shortcut declines, so no existing count moves.
- **2026-07-26** — **A page-directory BASE may open with unwritten entries.** Not
  a marker change but a recognizer one: `@558` was blamed for five files and was
  correct on all of them. The directory pads every level to its declared
  allocation, so entry 0 of the base can be an all-zero record (96 blanks on LFHR
  `Table-080`, 1 on `Table-210`, 3 on `PROVSIC4dec1997`).
  `ivt_f2_dir_first_entry()` steps over a bounded run of them
  (`IVT_DIR_LEAD_BLANK_MAX = 1024`); the strict entry-0 pass still runs across
  every 64 KiB wrap FIRST. Onboards `Table-080` (260,724 cells) and `Table-210`
  (6,187,914).
- **2026-07-25** — **The descriptor record is a count ORACLE** (new §D.1). When
  the doubled-name walk loses records (2001 prose-bleed) and the descriptor is
  rebuilt from the header slot table, every dimension sizes to its codebook member
  array — chunked at 256, so a large dimension reads back as exactly **256**.
  `ivt_f2_desc_declared_count()` re-finds the record by NAME
  (`[u16 count][type][01]<name>`, u16-count tags only, unique resolution) and
  raises the count. Onboards `95f0437xcb01001` (53,488 geo) and `pid59227`
  (53,483). Same commit: `ivt_f2_is_ordinal(t, n)` gains the member-count bound —
  an ordinal run indexes members, so consecutive numeric CODES (2001 DAs) can no
  longer masquerade as one and knock two blocks out of the chunk-group walk.
- **2026-07-25** — **§F text-blob recognizer widened** — the `[01]` single-record
  byte is optional and a blob may be NUL-terminated, so the discriminator is now
  "the u16 record count does not fit the payload" + "no INTERIOR NUL". Closes the
  UCR tables' geography label (`Table_6_c-2009`, `table_6_c-ivt-2007`). Same
  commit: **slot-addressed member arrays** — a codebook array may carry one
  record per allocated SLOT (`Table_6_c-2009`'s 225 offences at slots 1..107 and
  109..226 of 256), which the trailing-NA trim cannot recover; the declared slot
  positions now select `v[slots]`, accepted only when the array's non-NA
  positions are exactly those slots.
- **2026-07-25** — **The `08 00` time table is a count declaration too** (§E.1):
  `ivt_f2_dim_time_declared()` routes it into the same
  `ivt_f2_dim_slot_declared()` reconcile the `16 00` mid-section feeds, gated on
  the dates resolving. Onboards `SP3_RHUXA9_801` (SLID low-income cut-offs), whose
  "Date" descriptor count reads 3386 against 23 declared annual members.
- **2026-07-25** — **The `16 00` mid-section is decoded** (new §E.1a): 22 bits
  per slot, byte-pair-swapped, MSB-first, even-byte-padded — bit 0 LIVE, bits
  1..12 the unary member-code length, bit 18 a trailing extra code byte, bit 19
  an undetermined flag. Validated by walking the member-code array to a
  byte-exact fit (459/459 single-block dimensions). `ivt_f2_dim_slot_table()` +
  `ivt_f2_dim_slot_declared()`; the file now DECLARES its member count, its
  deleted slots and its slot positions, so `ivt_f2_dim_slot_expand()` is demoted
  to a fallback. Fixes: CBP2008DA/CBP2010DA recovered 20 lost industries each
  (validated — the industry Total now equals the sum of the 928 six-digit NAICS
  leaves in all 312,417 geography × emp-size groups), accs "Sex" no longer emits
  a phantom deleted member.
- **2026-07-23** — **The doubled-window directory is DECLARED metadata** (§E.1
  `16 00` row): the member-code block's leading u16 is the dimension's slot
  ALLOCATION and drives all paging geometry (`ivt_f2_dim_slot_alloc()`;
  `ivt_survey_double()` retired — Table-023's Hours declares 32 slots for 10
  members, byte-identical decode, no probe). §F dense pre-records marker widened
  to the single-bit-byte class (`0x04`, Table-023's English Sex block — fixes the
  Sex dimension labelling French). §E.1 vocabulary note: `ivt_f2_dim_dict_en_first()`
  now also reads the declared `Description`/`Description_FRA` and
  `English`/`French|Français` field pairs (bleed-tolerant leading-boundary
  match), retiring the content-score language fallback on the `04`-gen tables.
- **2026-07-22** — Onboarded the `accs` adult-criminal-court survey. §D: the
  descriptor's bare-`02` name separator (`[count][type] 02 <name><name>`, accs's
  "Fiscal year"). §F: the dense member-label array's `0x08` pre-records marker,
  and the **deleted-slot** insight — a codebook member-label array can carry MORE
  records than the descriptor's logical count (accs "Sex": 6 slots, 5 members);
  the physical slot EXTENT drives the page geometry, and the deleted slot decodes
  empty. This is what made accs LOOK like the LFHR "doubled-window" survey
  directory; it is a distinct root cause (`ivt_f2_dim_slot_expand()`,
  `canivt_deleted_slot`). See decode-history.md.
- **2026-07-18** — Catalog created. Added §F footnote **text-blob** framing
  (`[01 01][u16 len-4][01]<text, no NUL>`, `ivt_f2_dir_is_text_block()`), the fix
  that made 98100019 (FSA) / 98100010 (FED) / 98100013 (ADA) read completely.
