# IVT format coverage — what we decode and what's left

A living assessment of how completely `canivt` understands the Beyond 20/20 `.ivt`
format. **Update this when a gap is closed or a new one is found.** Status keys:
`[x]` decoded & exposed · `[~]` read but not surfaced (recoverable) · `[?]` read
but semantics unproven · `[ ]` not parsed / unknown.

This file is the **status tracker**. The story of how each table/vintage was
cracked lives in [`decode-history.md`](decode-history.md); the byte-marker catalog
in [`markers.md`](markers.md); the format spec in [`ivt-format.md`](ivt-format.md);
what
each file in `R/` does in [`code-map.md`](code-map.md); the sweeps that keep this
file honest in [`testing.md`](testing.md).

## What is left (the standing answer)

No region of an `.ivt` is unidentified: every byte belongs to a block the
header's slot table or free list accounts for. What remains is content that
is understood but not used, or carried without interpretation because nothing
in the file names it. This is the whole list; the detail of each is under its
own `[~]` / `[?]` / `[ ]` bullet below. **Keep this table in step with them.**

| item | where | state | would it be useful? |
|---|---|---|---|
| **Table record** | master-directory entry 2, 32 bytes (`ivt_f2_table_record()`) | Surfaced verbatim as `metadata$table_record`; the span is read as `metadata$reference_period` (2026-12-05; dates equal the time table's first / last on 19 / 19). Tags measured 2026-12-05: bytes 4–5 the table's decimal places, read as `metadata$decimals` where set and no `_Decimals` column gives one (48 tables); not read: bit 1 of bytes 2–3 set on every table whose pages carry status tails and on none of the 28 without | Bit 0 of bytes 2–3 (clear on 25 tables) and bytes 24–27 (0 on 14) are not understood; nothing depends on them |
| **Saved view** | slot 2 (`@572`), 160 files | Read since 2026-12-05 as `metadata$view` (`ivt_f2_view()`): per dimension, placement (row / column / other) and order. The header record and the two widths are not surfaced | Presentation only; the row / column naming is the reader's |
| **Group `kind`** | member-group blocks (99 dimensions / 42 tables) | Surfaced verbatim. Observed: 1 = exact sum of members (33 dimensions, 8.2 M cells), 9 = group holds its own values. Never used as arithmetic | **Some** — a validation identity. Observed, not declared |
| **Dimension record `class` word** | 82-byte dimension record | Identified 2026-12-05, not read: the dimension's kind — 2 on exactly the 19 time dimensions, 1 on 14 regional dimensions of survey extracts, 0 otherwise | No — the `Time` column already declares a time dimension; 1 is set on 2 of 134 geographies |
| **Dimension record label field** | 82-byte dimension record, bytes 8–9 (the old "flag") | Identified 2026-12-05, not read: the dictionary field number of the label column, a copy of the English name record's bytes 18–19 (834 / 834) | No — the name records give it per language |
| **Dimension record bytes 10–11** | 82-byte dimension record | Not read. 0; 1 on six dimensions of LFHR Table-024 and Table-051 (not file-wide, no correlate found among fields, groups, holes, notes) | Unknown; nothing depends on it |
| **Dimension record's last u32** | 82-byte dimension record, bytes 78–81 | Identified 2026-12-05, not read: the directory entry of the dimension's own text — a copy of the English name record's bytes 22–23 (834 / 834 dimensions; 493 set) | No — the name records give the same entry, per language |
| **Combined-label tokens** | geography labels `"name (code) type flag"` | Code verified against the declared identifier (63 tables); type / flag tokens declared by no column on 57 of 61 census tables — split by content | A limit of the files, not an unread field |
| **`ivt_f2_split_bilingual()`** | `"EN \| FR"` inside one label | Content rule; no column declares the grammar | Same |
| **27 `_Description` texts that score French** | the English note column | Reported as the file gives them | Source-side; not relabelled |
| **Free list; zeroed 32,768-byte released block; one stray trailing byte** | header `@32`; before 47 of 57 chunked directories; `00060221.ivt` | Never read | No information |

## Byte coverage (every region is identified)

Measured on the family-2 reference table **98-10-0023** (142,016,485 bytes);
cross-checked against family-1 (98-10-0241) and the legacy 1991 table (1003011).

| region | bytes | share | status |
|---|--:|--:|---|
| header (identity + descriptor) | ~3.2 KB | 0.002 % | partial — see `[?]` below |
| header zero-padding | ~33 KB | 0.023 % | reserved, no information |
| page directory | 127 KB | 0.089 % | fully used |
| dir → pages gap | ~4 KB | 0.003 % | padding |
| value pages (data) | 124 MB | 87.6 % | decoded cell-exact |
| codebook + footnotes + dimension blocks | 17.4 MB | 12.3 % | see below |

No unexplained "mystery blocks": 100 % of the file is accounted for by region.
Within the value pages, **96.7 %** is marker + presence + values (all decoded
exactly) and **3.3 %** is the pre-value region + page tail. That 3.3 % is **not**
information-free, as this table's own numbers long suggested: the pre-value
region is the tail's index bitmap and the tail is the cell-status block — the
absent mask on `0x8` pages, the reason-code array on `0xa` ones. Both are now
decoded (see below).

## [x] Fully decoded and exposed

- [x] **All cell values.** Validated cell-for-cell vs the StatCan CSV / B20/20
  viewer (family 1: 7,489,464 cells; family 2: 14.5 M; 1991: every scraped
  ground-truth geography). One decoder for every family (`decode.R`).
- [x] **The page cell-status tail — which absent cells are ZEROS and which are
  MISSING, and why** (gap opened *and closed* 2026-07-27; `status.R`, opt-in via
  `read_ivt(missing = TRUE)` → `x$missing`). The bytes between the presence record
  and the value run are an **index bitmap** over the trailing block's
  `width`-byte words, gated on `popcount(index) · width == tail length` —
  **1,810,626 / 1,810,626 mask pages and 1,273,173 / 1,273,173 status-array pages
  of the corpus, 0 unreadable, 0 contradictory**. Both forms rebuild from that
  one rule:
  - `0x8` → the rebuilt block's first `rec_bytes` are a **1-bit absent mask**
    (MSB-first, *not* pair-swapped, addressed at `lay$grid$bit`): masked absent ⇒
    genuine zero, UNMASKED absent ⇒ missing. Reproduces the viewer-validated
    `97F0020XCB2001070` measurement exactly (344 missings over the 86
    tail-bearing pages of geographies 1–13; **0** for Nunavut).
  - `0xa` → a **self-describing reason-code array**, `[form][02][W]` (+ `[u16]`
    when form 02) then a `[01][W]` intro, codes `W` bits wide at the *same*
    `lay$grid$bit`. Decoded at **every** width — `W` is a storage choice, not a
    dialect: `0` value/genuine zero, `1` nothing here (filler at a padded grid
    position, `..` not available at a real cell), `2` = `x` suppressed, `3` =
    `...` not applicable. All 1,273,173 of the corpus's `0xa` pages. Its
    addressing was "lineage-specific" only because it was read without the
    sparse rebuild.
  54 corpus tables report missing cells, **624,500,113** in all; the remaining
  125 report none, which is the confirming half — those tables publish no
  missings. `x$missing` carries a `status` column naming the reason where the
  file states one.
- [x] **The published table** (2026-07-28; `complete.R`, `read_ivt()`'s default).
  The status tail is what licenses the completion rule — *an absent cell is the
  published zero unless its page's cell-status block says otherwise* — so
  `x$cells` now spans the whole grid, published zeros written out, flagged cells
  carrying `value = NA` + `symbol`/`status` from the file's own `@698` legend.
  Validated cell-for-cell against StatCan's published CSVs on five tables
  covering every page class:

  | table | grid | values | flagged | zeros | rows only in CSV / only in grid | max\|diff\| |
  |---|---:|---:|---:|---:|---:|---:|
  | 98-10-0040 | 12,528 | 12,469 | 59 | 877 | 0 / 0 | 0 |
  | 98-10-0019 | 4,941 | 4,941 | 0 | 1 | 0 / 0 | 0 |
  | 98-10-0021 | 890,112 | 835,578 | 54,534 | 130,534 | 0 / 0 | 0 |
  | 98-10-0478 | 484,869 | 478,016 | 6,853 | 305,900 | 0 / 0 | 0 |
  | 98-10-0655 | 11,154 | 8,554 | 2,600 | 3,650 | 0 / 0 | 0 |

  Every published symbol is matched (`x`/`...` cross-tabs are diagonal;
  canivt reports the legend's own casing, so `X` where the CSV prints `x`), and
  the CSV's `0`-with-symbol convention becomes `NA`-with-symbol here — missing
  values are NA, deliberately. Corroborated independently by the WDS
  `nbDatapointsCube` count = stored + flagged (98-10-0040 11,651 = 11,592 + 59;
  98-10-0241 28,599,656 = 7,489,464 + 21,110,192; 98-10-0393 259,297,429 =
  27,508,287 + 231,789,142). A page whose tail cannot be read publishes its
  absences as zeros **and counts them** (`canivt_absent_unclassified`).
  `complete = FALSE` returns the store; the corpus grid totals 4,297,528,389
  rows against 365,994,134 stored cells (~11.7×), hence the
  `getOption("canivt.max_cells", 1e8)` guard.

  The fold has its own corpus ledger (2026-07-28,
  `fixtures/complete-ledger.csv`, measured by `dev/csweep.R`) — the corpus and
  status ledgers are both contracts about the *store*, so nothing watched it
  before. It pins `prod(lay$counts)` for all 178 tables and, for the 134 whose
  grid fits the 5M-cell sweep budget, the identity
  `stored + zeros + flagged == rows == grid` plus the value sum: 0 grid
  mismatches, 0 store mismatches against the corpus ledger, over 57,004,403
  completed rows (25,924,121 stored · 29,476,599 zeros · 1,603,683 flagged, of
  which 1,597,318 carry a symbol the file's own legend names). It is what an
  optimisation that quietly mislays a page's zeros has to get past.

  **The grid never has to be held whole to be written out** (2026-07-28,
  `R/stream.R`). The fold is positional, so the entry cartesian's last column —
  the outermost paged dimension — varies slowest and a slice of it is a
  contiguous run of output rows: `ivt_decode(outer = )` decodes one, and
  `ivt_write_parquet()` / `ivt_write_csv()` handed a *path* instead of an `ivt`
  decode, write and drop a chunk at a time (`getOption("canivt.chunk_cells",
  5e6)` grid rows), aborting if the streamed row count is not the grid.
  Cell-for-cell identical to the whole-table decode on every sliceable corpus
  table, at the finest slice and at a multi-member plan (`test-stream.R`).
  98-10-0241's 39,154,752 published rows convert to Parquet at a peak of 1.1 GB
  instead of 6.3 GB, byte-identical output; to gzipped CSV in 82 s at 1.5 GB
  peak, 185 MB written, 39,154,753 lines read back = grid + header. CSV is
  gzipped by default — the published grid repeats every label on every row, so
  it compresses ~20× (98-10-0066: 30.9 MB plain → 1.4 MB) — and a chunked write
  is one gzip stream, not concatenated members.
- [x] **Geography — all 11 attributes**: name, DGUID/GEOUID, level, type +
  abbreviation, province abbreviation, two geocodes, data-quality flag + note,
  non-response rate (StatCan geo attribute keys 3,4,5,9,10,12–17), **on the
  DEFAULT metadata path** — `metadata$geographies` packs every decoded per-member
  column and drops all-NA ones, so each vintage exposes exactly what it stores.
  The stored combined display string is kept verbatim as `geo_label` (the viewer
  join key) and split into `geo_name`/`geo_name_fr` (`ivt_f2_split_bilingual()`:
  `" | "` always splits; `" / "` only with positive French evidence, so
  `Kootenay Boundary E / West Boundary` and `Greater Sudbury / Grand Sudbury`
  stay combined). Pre-DGUID vintages additionally yield `geo_type_abbr` (the
  CSD-status token `T` / `MÉ` / `IRI`, the 1981/1996 `SUN`/`COM` styles, the
  cro/ord `", CSD"` suffix) and `tnr_short_form` (the 2016+ trailing `( 4.0%)`,
  normalised). (The `geo_attributes` argument that once fetched the
  full table is gone, 2026-12-04: the default path carries all of it.)
- [x] **Dimension member labels, counts, ordinals, hierarchy** — bilingual
  (see below), with `ordinal`, `depth` and `parent_id` per member.
- [x] **Footnotes with scope** (table / dimension / member) — modern framed
  `Footnote N`/`Renvoi N`, legacy `(N) text`, and the numberless all-caps
  `FOOTNOTE:`/`RENVOI :` framing (1981–2016). Identity falls back to the
  master-directory blobs (`ivt_f2_master_identity()`): the texts the language table
  names, in every generation.
- [x] **Header layout pointers** (`ivt_f2_header_layout()`), format/version
  indicator, DQF legend, master directory — see the section-pointer table below.
- [x] **French member labels + French dimension names.** Each dimension's slot
  directory carries a dictionary/schema block naming its fields
  `Code · English Desc · Desc Français` (`Desc fran` in 1991), and the member
  blocks are laid down in that **schema order** — EN vs FR is the column's `lang` tag in
  the field dictionary (`fields.R`); untagged columns are taken in dictionary
  order. Each dimension gains `members_fr`/`name_fr`; `dimension_names_fr` is
  on the metadata list. The French dimension name comes from the French
  `Total - <name>` first member; NA where the first member is not a
  `Total - …` label. Where the identity text carries the "Liste de variables"
  line (51 tables), its full names win (`ivt_f2_vl_names()`, below). Validated on 98-10-0241
  (6 dims), -0023/-0129 (incl. the Gender/Sex dims frscore cannot separate) and
  1003011.
- [x] **Member-ordinal arrays** (`ivt_f2_dim_dir_ordinals()`) — read positionally
  per dimension; a candidate must be a permutation of `1..count` (which rejects
  numeric label blocks like reference-period years). Exposed on
  `ivt_metadata()`, `ivt_members()`, the `_members.parquet` sidecar, and consumed
  by `collect_ivt()` for full-level factors. On every validated table the stored
  ordinals are the identity.
- [x] **Page-marker bytes `b2`/`b3` as size fields**: `b2` → the pad/`0xFF`
  trailer (`2·(b2>>4) + 2·(lo>0)`, 0 when `b2==0`), `b3` → an auxiliary head block
  of `32·(b3−8)` bytes (`b3 ∈ {08..0f}`); value run starts at
  `4 + presence_len + trailer + head` (`ivt_value_trailer()`).

## [x] The descriptor and the title are records, not text (2026-11-10)

Every `81 01` / `81 02` block the master directory lists is a **zero-suppressed
fixed-width record** block (markers.md §D.0, `R/records.R`) — 790 of 790 in the
corpus fit, gated on the padding bits, on no stored zero, and on the block ending
where its directory entry ends. Two of them are now read as records:

- **the dimension descriptor** — 82 bytes per dimension (count, type, class,
  flag, short name, description). `ivt_f2_descriptor()` reads it first and
  quietly; the doubled-name byte walk is the loud fallback. 38 corpus files lose
  descriptor fallbacks (`canivt_descriptor_lenient` / `_from_slots` /
  `canivt_declared_count`), 13 of them becoming fully strict-clean (ledger
  flipped), and 51 files get corrected dimension names — the custom extracts'
  concatenated `"Housing TenureHousing tenure (5)"` is `"Housing Tenure"`.
  Verdicts and stored cell counts are unchanged on all 178 ledger rows; one
  table gains a declared dimension (`00040231`'s 1-member "Date", same cells).
- **the table title** — a field of the title record, English and French, so
  `metadata$title_en` / `title_fr` are filled on the lineages whose identity
  text has none, and the `FACET04` literal is no longer a parsing anchor.

Left as they were: three files with no records block where the directory or the
descriptor head would put one (`CMHC2016_movers_T2`, `h2530002`,
`PROVSIC4dec1997` keep their loud descriptor fallbacks), and the `02`
generation's member COUNTS, where the record count can exceed the member count
and the codebook stays the source (the records supply names only).

## [x] Full dimension names from the Variable List (2026-12-02)

The 2021-era writer cuts every dimension record name at 15 characters
("Statistiques (3"). The identity text's `Variable List:` / `Liste de
variables :` lines state them whole, with the member-count suffix, on 51 of the
192 corpus tables; `ivt_f2_vl_names()` ties each entry to its dimension by
record count and the writer's own cut (ivt-format.md, "The Variable List").
51/51 tables pair one-to-one in both languages; `canivt_vl_names` fires on none.
Names now carry their suffix ("Statistics (3C)", "Gender (3)"), English names
were previously count-stripped, and 98-10-0644's "Percent, Census year" is two
dimensions, "Percent" and "Census year (2)". Metadata only — no member, count
or cell changes.

Still cut: a dimension the list omits (98-10-0006's 718-member CMA dimension,
"Census metropol") — the file states its full name nowhere.

## [~] Read but not surfaced (recoverable, just not exposed)

- [x] Block-framing `<u16>` length prefixes — closed (checked 2026-12-03):
  on the declared path nothing scans for a block's end. A block is bounded by
  its directory entry's length (`ivt_slot_dir()`), a zero-suppressed block
  must end where that entry ends, and a text chunk is walked by its own
  `[u16 n_slots]` + `[len][text][00]` records.
- [x] The doubled directory size field — closed (checked 2026-12-03): the two
  u16s of a directory entry are the block's USED length and its ALLOCATION,
  not copies (they differ wherever a block has slack), and `ivt_slot_dir()`
  returns both.
- [x] The geography chunks' running ordinal delimiters (1..256, 2049.., …) —
  closed as an open item (checked 2026-12-03): the geography reader no longer
  anchors on them (it reads the field dictionary by slot). They are still
  recognised, only to be set aside, by the fallback chunk-run count witness
  (`ivt_f2_is_ordinal()`); what they number is not surfaced under that name.
- [x] **The header's first table (`@32`, 64 × 8 bytes) is the writer's free
  list** — answered 2026-12-03. Not a block directory: none of its 380 entries
  over the corpus is referenced by any declared directory, and header +
  directories + listed blocks + free blocks tile every file with no overlap.
  The package does not read it at all (a test helper, `ivt_free_blocks()`,
  checks that no live directory block is listed in it). The
  old "descriptor pointer `@32`" and "title pointers `@40`/`@48`" were its
  entries 0–2, and reading them as live gave a wrong `product_id` on 13 tables
  and hid the footnotes of 4 (see `decode-history.md`).
- [~] (`_Sort` and `_Decimals` are surfaced since 2026-12-03, `_Description`
  and `_ItemNotes2` before that; `Order` as `order`, the extra text columns of data dimensions as
  `attributes`: nothing of this bullet remains unsurfaced.) `_Sort`, `_Description`, `_ItemNotes2`, `Order`, `Cansim_sort` — the
  dictionary's system (`_`) and ordering columns.

- [x] **The language table** (master-directory entry 7, `81 02 <n> 00 20 00`)
  — decoded and READ since 2026-12-04 (`ivt_f2_languages()`, records.R). One
  32-byte record per language: `[u32 language][u32 title entry][u32 notes-text
  entry][u32 second-text entry]`, entry numbers into the master directory
  (193 / 193 fit; field 2 hits a title block 378 / 378). It declares which
  title block and which text blobs belong to which language, and it is now the
  ONLY way the package finds them: `title_en` / `title_fr`, the identity text
  (`ivt_f2_master_identity()`) and the table-scope footnotes
  (`ivt_f2_table_footnotes()`, `ivt_f2_legacy_footnotes()`, language = the
  record's) read the entries it names and nothing else. Three rules went with
  it: "first title block English, second French", the French-content score
  over the identity blobs, and the regex over the file's first 8,000 bytes
  (`ivt_table_info()`, deleted). Measured against the previous read over 193
  files: footnotes and warnings identical on all; identity differs on 6 —
  `title_fr` is now `NA` on the three single-language extracts where it had
  been an unnamed second title block (CMHC2016_movers_T2, CRO0166131_CT1_1,
  EO2654_2011_Van; the block is reported verbatim in
  `metadata$title_undeclared` instead — French on EO2654, English on the other
  two); CRO0163850_CT6 / CT7 gain their `Title:` and `Universe:` (the text
  sits past byte 8,000); and ord-08035_ct1_2021's title is corrected from
  "(76)" to "(79)" — the old value was a superseded copy in a released block
  at byte 1,514, and the dimension has 79 members. A file with no parsable
  language table reports no declared title or identity (none in the corpus);
  there is no second reader.
  Master-directory entry 6 (`04 01`, always `7, 8`) indexes it; entry 8 (one
  u32 per dimension) names each dimension's name-record block — explained and
  read since 2026-12-04, below. markers.md §D.0a.
- **The name-record pointers are read (2026-12-04).** Each language's
  86-byte name record names three things, and the readers now take them from
  it (`ivt_f2_name_pointers()`): the dictionary column holding that
  language's member **labels** (data dimensions and geography — the
  untagged "dictionary order" rule and the geography name-vocabulary pick
  for the label are gone), its **note column**, and the entry of the
  **dimension's own text**. Measured against the tree before the change
  over all 193 tables: every data dimension's labels identical; every
  footnote identical (the 276 dimension-scope notes are now declared, not
  "the ones no column names"); 3 geographies changed (`ea_profile_1986_2A`
  / `_2B`: `geo_label` is the EA code the records name, `geo_name` /
  `geo_uid` unchanged; `SP3_H7WG5V_EDDTAB16`: label `CompleteName` instead
  of `ProvName`, which is now passed through as `geo_provname`); 655
  dimension definitions on 122 tables surfaced for the first time as
  `metadata$dimensions[[k]]$text` / `$text_fr`. One fallback is new and
  loud, `canivt_note_column_unnamed` — a language's note column taken by
  its field name because its record names none — on 4 tables
  (CMHC2016_movers_T1 / _T2, EO2654_2011_Van, SP3_GPVU3L_00060221), whose
  `corpus-ledger.csv` rows go `strict_clean` TRUE → FALSE.
  `canivt_note_unnamed` (a footnote nothing names) and
  `canivt_geo_label_unnamed` (a geography with no name records) are 0
  corpus-wide.
- **The dimension name records are a declared read (2026-12-04).**
  Master-directory entry 8 holds, per dimension, the entry number of its
  86-byte name records in its own directory (834 of 834; 3 on 822 of them).
  `ivt_f2_name_entries()` reads it and `ivt_f2_dir_marker_entry()` uses it
  before any content test. One table changes: SP3_GPVU3L_00060221, whose
  directories also keep a superseded name block, gains the French names of
  two dimensions (`YEUX`, `SEXE`) that the ambiguous content match left NA.
  The name block holds one record per language (one on the eight
  single-language extracts, which `ivt_f2_namerec()` now reads too).
- [x] **Three smaller reads moved onto declarations the same day**
  (2026-12-04), output identical on 193 / 193 files (full metadata, status
  legend and warning classes compared against the previous commit). The DQF
  legend pairs code, English and French through its index entry (above); the
  `Variable List:` / `Liste de variables :` lines are read from each
  language's declared texts instead of the file's first 65,536 bytes; and the
  footnote tail scan (`ivt_footnotes()`, the last 200 KB) is deleted — reached
  on 87 files, it supplied a footnote on none.
- [x] **Per-member notes and descriptions are read from the dictionary's
  note columns** (2026-12-04; `ivt_f2_dim_notes()`, fields.R). A dimension's
  dictionary can carry two type-12 columns, `_Description` and `_ItemNotes2`
  (293 / 268 dimensions, 146 tables). Each chunk is either sparse — `84 01
  <u16 n slots> <slot bitmap> <u32 entry number per set bit>` — or dense —
  `04 01 <n> <u32 entry number per slot>` — and the entry named is that
  slot's text: 4,111 through `_Description` (English; 27 score French, texts
  left untranslated), 4,029 through `_ItemNotes2` (French; none scores
  English). Neither column carries a language tag (`lang = 0`): the pairing
  rests on the field NAME, borne out by the texts. A text framed `Footnote N`
  / `Renvoi N` is the member's note, any other the member's description; a
  footnote entry no column names is the dimension's (302 entries, 142
  dimensions — positional still, by exclusion). Columns that do not parse
  decline the dimension loudly (`canivt_notes_declined`, 0 corpus-wide): its
  notes are reported with no scope, its descriptions not at all.
  **This changed output on 50 of 193 tables, each change checked against the
  member's own label or text:**
  - *601 notes move from dimension to member scope* (dimension 877 → 276,
    member 7,162 → 7,763; none lost). The old read took the member set from
    the first bitmap only and did not know the dense form: every note past
    slot 4,096 of the two chunked geographies (98-10-0002: 516, 98-10-0013:
    58) and every dense-form note (the 2021 `98-10-05xx/06xx` tables,
    97-563-XCB2006058, CMHC2016_movers_T2) was reported as a dimension note.
  - *Member notes on three custom extracts were on the wrong member*
    (cro0172986_ct7 / ct8_2006, ord-08035_ct1_2021): the old read counted
    notes off positionally against a bitmap that also flags the unframed
    descriptions. "Refers to the status of a person with regard to the place
    of residence …" was on `Women+`; it is on `Total - Mobility status 1 year
    ago`.
  - *454 member descriptions appear* on 45 tables — unframed per-member
    texts the old prose reader dropped whenever a dimension had neither one
    member nor one text per member (custom extracts' notes such as
    "Band-owned households excluded.", the survey tables' definitions).
  - *One dimension's descriptions were in the wrong order* (accs,
    `Jurisdiction`, 17 members): directory order is not member order. The
    member's name occurs in its own text on 8 of 17 with the declared read,
    1 of 17 before.
  - The other 104 existing descriptions are unchanged; no warning class
    changed on any table.
- [x] **The French-run gate is gone (2026-12-04).** `ivt_f2_inline_table()`
  took a French name from the dictionary's French label column only when a
  content score said the text read French. The column carries the language
  tag (`lang` 2), so the score is removed: a declared French label that
  differs from the English one is the French name. It met a differing column
  on 2 files (cro0172986_ct7 / ct8_2006) and had rejected it on both; 6 of
  581 members on each now report the French column's own text (`"British
  Columbia"` beside the English `"British Columbia, PR"`, `"Fountain  1,
  IRI"` with the writer's double space). No other table changes.
- [ ] **One content rule left standing.** `ivt_f2_split_bilingual()`
  (`"EN | FR"` inside one label) splits a label whose grammar no column
  declares; like the combined geography label, that stays content-only.
- [x] **The saved view** (slot 2, `@572`) — decoded 2026-12-04, read since
  2026-12-05 as `metadata$view` (placement and order per dimension). An
  18-byte header record (a 100 that looks like a zoom, the periods per year)
  and one 14-byte record per dimension, in descriptor order: placement
  (0 row / 1 column / 2 other), order within it, two widths. 160 files (not
  33 of the 34 `02`-generation ones); one row and one column dimension on 158.
  Presentation only — no cell, label or count depends on it — and the
  row / column naming is inferred. The header and the widths are not
  surfaced. markers.md §D.0a.

## [?] Read structurally but semantics unproven

- [x] Fixed header fields `@4,@8,@12,@16,@20` — **answered** (2026-12-03):
  `@4` → table 1 (offset 32; `@8` 64 entries, `@10` 8 bytes each — the free
  list), `@12` → table 2 (offset 544; `@16` 32 records, `@18` 14 bytes each —
  the slot table), `@20` the directory chunk size (4096 entries). Bytes 0–31
  are identical on all 192 files but for the generation byte.
- [x] **The unnamed header scalars in the 544–720 band** — **answered**
  (2026-12-03): there are none. `@548`, `@560`–`@570`, `@576`/`@580`,
  `@702`/`@706` and `@716`/`@720` are the `alloc` / `n` / `chunked` fields of
  slot records 0, 1, 2, 11 and 12, already read by `slots.R` and gated
  (`alloc == max(2, nextpow2(n))`, `chunked == (n > 4096)`: 0 failures). Slots
  3–10, 13–19 and 30–31 are zero on every file.
- [?] **The table record's fields** (master-directory entry 2, 32 bytes,
  `ivt_f2_table_record()`): a first/last reference date and periods-per-year on
  the 19 time-series tables, a constant 20 (the first dimension slot) and three
  small tags. Observed over the corpus, named by nothing in the file;
  surfaced verbatim as `metadata$table_record` (offset / width / value). The
  span is read as `metadata$reference_period` since 2026-12-05 — its dates
  equal the time table's first and last on 19 / 19. Of the tags, bytes 4–5
  are the table's decimal places (47 of 48 non-zero tables carry exactly
  that many; read as `metadata$decimals` where no column gives one) and bit 1 of bytes 2–3 marks a table whose pages carry
  cell-status tails (none of the 28 tables without it has one); bit 0 and
  bytes 24–27 stay unexplained. `ivt-format.md`, "The two tags".
- [?] **A zeroed 32,768-byte region** in front of a chunked directory, and one
  stray byte on one file — the only bytes neither a directory nor the free
  list accounts for. Measured 2026-12-03 over all 57 chunked directories
  (54 page directories, slot 1; 3 at slot 20): every one is laid out
  `[chunks, contiguous][chunk table]`, the page directory's followed at once
  by the first page, and **47 of the 57 are preceded by exactly one such
  region** (all zero, 32,768 B = 4096 entries x 8 B, the largest directory
  that is not chunked). No pointer to it exists except in the free list: on 5
  files entry 0 is `[region offset][length 0]`; on the others entry 0 holds a
  later release. So the region is a **released block whose length the free
  list could not record** — which is why it is never reused. That it is the
  directory as it stood before it was chunked is an inference; nothing in the
  file says so, and nothing separates the 10 chunked page directories without
  one (six 1991/1996 census and profile files, three 2016 `98-400-X`, and
  one of three sibling 2016 custom extracts) from the 44 with. No reader
  touches it.
  The stray byte is the LAST byte of `00060221.ivt` (`ff`, offset 30,523):
  the file's final block is master-directory entry 7, rewritten one byte
  longer than its freed 20-byte predecessor (free-list entry `1630 + 20`) and
  appended at the end; it is declared at 21 bytes, decodes on an exact fit,
  and the file runs one byte past it. Every other file ends
  exactly where its last block ends. Whether the writer or a transfer added
  the byte the file does not say.
- [x] Descriptor sub-header bytes (`f0 20 00 80`, `8f c8 0f f8`, per-dimension
  "display masks" `f3 ff f0 ff` / `c0 ff c0 ff`) — **answered** (2026-11-10):
  they are the **zero-suppression masks** of the `81 01` / `81 02` record blocks,
  one bit per record byte (markers.md §D.0). What stays `[?]` is inside the
  records: the 32-byte table record's fields (above), the dimension record's bytes
  10–11. (Its other words were identified 2026-12-05: the label field
  number, the dimension's text entry, and its kind — 2 = time.)
  The name record's three words are identified and read (2026-12-04,
  `ivt-format.md`, "The name records"): label column, note column, dimension
  text. (The 32-byte
  `81 02 <n> 00 20 00` block is the language table — next section.)
- [x] What the `b2` trailer / `b3` head bytes *contain* — **answered**
  (2026-07-27): the whole pre-value region is the **index bitmap** of the page's
  trailing cell-status block, one bit per value-width word. It was catalogued
  here as unexplained padding for as long as the tail was.
- [?] Dimension type markers are **storage/classification tags, not identities** —
  never branch on them (see the width-tag invariant in CLAUDE.md).

## [ ] Open gaps

- [ ] **A NAICS dimension can be read as the geography** (found 2026-12-06,
  not fixed). `AB_est_esr_canada_2016` (a Business Register extract: region
  × NAICS × employment size) has a one-member regional dimension with plain
  labels and a NAICS dimension labelled `"111110 - Soybean farming"` whose
  code token equals the member's declared `Code`. That is the
  combined-label evidence `ivt_f2_dim_geo_declared()` accepts, so the 925
  industries are reported as `metadata$geographies` and their column is
  `geo`. The cells are right; the name is wrong. The rule cannot tell a
  classification code from a geographic one — nothing in the dictionary
  does — so tightening it is a decision about the 63 tables where the same
  evidence is correct, not a bug fix. Frozen as it reads today in
  `geo-snapshot.csv`.
- [ ] **More than two languages.** The readers hold two language slots
  (`lang.R`); a language table with a third record is declined. No file
  seen declares one. The Parquet geography translation columns are likewise
  only exercised on English / French tables — neither Spanish table
  declares a geography.
- [x] **The `0xa` status array's reason codes `≥ 4`** — CLOSED 2026-07-27, the
  same day the gap was narrowed to it, and **not** by the published ground truth
  it was thought to be blocked on. **The codes are numbered by the FILE**: header
  slot `@698` holds the table's own status legend — symbol plus bilingual wording,
  one record per code, in code order (`ivt_f2_status_legend()`, markers.md §H.1).
  There is no universal vocabulary — **seven distinct legends** over the 115
  corpus tables that declare one: the census lineage numbers `..`/`X`/`...` as
  1/2/3, the profile / `98-400-X` / 2021-custom lineage puts `-` (default missing
  value) first and shifts all three up by one, and the Borealis justice tables
  decline to distinguish at all, naming codes 2–8 `#2`…`#8` "Missing value".
  So 98-400-X2016203's 1,275,435 code-4 cells are
  `...` **not applicable**, and the `SP*` survey deposits — which publish nothing
  to check against — name all eight or nine of their own codes (`0 s`, `®`, `z`,
  `F`, "data not available for this reference period"). 47/47 corpus tables that
  write a `0xa` array declare a legend; `n_unknown` is now **0** across the ledger
  and `x$missing` gains a `symbol` column, with the legend on
  `attr(x$missing, "legend")`. `IVT_STATUS_VOCAB` survives only as a loud
  fallback (`canivt_status_legend`) for an unseen file that declares none.
  - The legend is what validates, not what is validated: read per-file, it
    reproduces **every** previously confirmed published count below unchanged.
  - Codes 1/2/3 validated cell-exact against StatCan's published tables
    (`getFullTableDownloadCSV`), in **both** directions on ten tables:
    `..` 98-10-0002 `612`, 98-10-0013 `330`, 98-10-0010 `0`; `x` 98-10-0023
    `913,992`, 98-10-0040 `10`, 98-10-0128 `389,888`, 98-10-0129 `1,485,120`,
    98-10-0478 `6,853`; `...` 98-10-0655 `2,600`, 98-10-0658 `1,348`,
    98-10-0040 `49`, 98-10-0128 `1,466,488`, 98-10-0002 `735`, 98-10-0013
    `212`. 98-10-0655 also position-exact over all 11,154 cells; 98-10-0040
    joins 59/59.
  - Width-independence is what made this general: 98-10-0002's 612 `..` split
    12 / 600 across its `W = 1` and `W = 2` pages, and two files mix `W = 2`
    with `W = 4`. Structurally, present ⇒ code 0 and padding ⇒ code 1 hold at
    every width over all 1,273,173 pages (166,965,381 padded cells).
  - What the formerly open codes turned out to say: `4` 1,282,224 cells —
    `...` not applicable on 98-400-X2016203 / `ord-08035_ct1_2021`, `x`
    suppressed on `SP_U649IE_optab13`, `x` on `SP3_WLOGGX_00040207`; `5` 25 —
    `...` "not appropriate or not applicable" (`SP_BXW0XU_optab12`); `7` 174,310
    — "data not available for this reference period" (`SP3_RHUXA9_*`,
    `SP3_WLOGGX_*`, `SP3_A2FD0W_02560006`); `8` 649,768 — `F` too unreliable to
    be published (`SP3_RHUXA9_*`). The hunt for published ground truth was the
    wrong search: 98-400-X2016203's Beyond 20/20 viewer is retired and the `SP*`
    deposits ship the `.ivt` alone, but neither is needed — the file says it.
- [x] **The words past the mask are a stale 16-bit copy of it** (opened
  2026-07-27 as "the second tail block", closed 2026-12-03). On 11 corpus
  tables some `b3 = 0c` pages of width 4/8 set index bits past the mask's
  `rec_bytes / width` words — 25,853 words on 2,322 pages (`97-555` 11,463,
  `97F0007XCB2001042` 6,877, `97F0015X` 3,113, `97-563` 1,567, `94-581` 904,
  `pid59227` 805, `95F0495` 591, `95F0171X` 473, `100801` 47, `95F0377` 10,
  `95f0491` 3). Each word, at index `j`, is an int16-valued number in the
  page's value type whose bits are a subset of the mask's bytes `2j, 2j + 1`
  (25,853 / 25,853); on 2,135 pages the words are an exact bit-prefix of the
  mask from bit `16 · rec_bytes / width`. An earlier state of the mask from
  before the page's values were widened (the cause is inferred, the content
  measured): it carries no cell the mask does not. Verified per word
  (`ivt_status_stale()`), counted as `stale_words`, quiet; a word failing the
  check is `extra_words` and loud (`canivt_status_extra_block`, 0 corpus-wide).
  The rule was derived on 8 of the tables and held unchanged on the other 3.
  Write-up: [`ivt-format.md`](ivt-format.md), "Words past the mask".
- [x] **A dropped mask word is a STATEMENT, not a gap** (closed 2026-07-27, the
  same day it opened). All-zero words are not written, so a mask can stop short
  of the grid — but the **index** that addresses them is sized by the marker, and
  on **1,810,626 / 1,810,626** corpus mask pages it can address every word the
  grid spans. So an unwritten word inside that span is the file declaring the
  word all-zero: every absent cell it covers is missing. `covered_bits` now
  reports the index's reach (`min(index words, mask words)`) instead of the last
  word written, and the corpus `beyond` count went **2,290,657 → 0**. Confirmed
  semantically by `dev/mvalidate.R` (arithmetic, no external ground truth): where
  every absent cell of a coordinate is masked, the dimension's Total reproduces
  the sum of its detail to within random rounding (97F0015X age 34,616 coords
  100 % within ±21, median 0; 97-563 age 457,336 100 %; 97F0007 sex 3,053,547 at
  89.5 %, mean −0.2); where cells are reported missing, the shortfall grows
  monotonically with how many (97F0015X age medians 5/10/15/25/30/35 for 1..6
  missing, `frac > 0` reaching 1.000). That also settles the `97F0007`
  viewer discrepancy left open above.
- [ ] **Two known limits on the decoded `0x8` mask**, both reported rather than
  hidden (`read_ivt(missing = TRUE)` raises a classed warning per page class):
  - **No tail at all** (`canivt_status_unreadable`): the Business Patterns and
    type-00 sub-A lineages write no page tail, so nothing can be said about their
    absent cells. 64 of the 170 ledger tables have no mask pages, 36 of them no
    tail of any kind.
  - **The overwritten bit of a NaN-shaped mask word**
    (`canivt_status_nan_quieted`, kept a warning under strict — it is source
    damage, not a canivt fallback): in some files the top mantissa bit of every
    8-byte mask word that is NaN-shaped as a double is 1 whatever its cell
    holds. Re-measured 2026-12-03 against the stored values, per table: **9
    affected** (the bit says "zero" on 30,352 cells that hold a value, 405,603
    absent cells unverifiable), **4 verified clean** (82 valued cells, bit
    right every time: 98F0174X, 95F0170X, cro0172986_ct7/ct8_2006), **5 cannot
    say** (49 cells, no value at such a bit), none mixed; 4-byte pages are
    never affected (3,562 / 3,562). The earlier "0 signalling NaNs survive on
    `width = 8` vs 5.9 % on `width = 4`" reading is withdrawn: it counted bit
    patterns without asking what the cell held. The warning now fires on 14
    tables (was 47) and states the unverifiable count;
    `ivt_options(quieted_bit = "missing")` reports those cells missing
    instead. Ledger columns `nan_forced` / `nan_verified` / `nan_open`.
    Not tied to a format revision (`FACET03` and `FACET04` both affected; no
    writer version in the file). Expected real loss is near zero: where the
    bit is trustworthy such a cell is missing 0 times in 105,345.
    **Checked against three other sources on 97F0007XCB2001042 (2026-12-03),
    and none of them can settle the lost bit**: StatCan's current IVT, its SDMX
    file and the web viewer agree with each other cell for cell (1,684,335
    missing), and all three read the 149,992 affected cells outside one
    withdrawn block as zero — they are derived from the IVT, so they repeat
    it. The mask reading itself is confirmed: "mask says zero, value present"
    occurs 12,208 times at the quieted bit and 0 times at every other mask
    position. See `decode-history.md`, "Two vintages of 97F0007XCB2001042".
- [x] **EO2654_2011_Van geography column identity** — closed (checked
  2026-12-03): the geography is read from its field dictionary by slot like
  every other table's, quietly (3,433 members, seven columns, no NA, no
  fallback raised). The run → column heuristic went with the old readers.
- [~] **EDDTAB16's Geography label pair is not declared** (reworded
  2026-12-03; since 2026-12-04 the dimension IS the table's geography — its
  dictionary declares `Geocode2` and `GeoLevel` — so the text below about
  `attributes` describes the earlier data-dimension reading; the columns are
  now `metadata$geographies`). It is a `02`-generation table, so it has
  no geography in the package's sense, and all eight of its text columns
  (`Geocode2/ProvName/CARName/CDName/CCSName/GeoLevel/LowLvlName/
  CompleteName`) are now surfaced verbatim as the dimension's `attributes` —
  nothing is left unsurfaced. What stays open: the dictionary tags none of
  them with a language and more than two hold values, so the dictionary label
  read declines and the fallback picks the "English" / "French" label by
  content score, loudly (`canivt_fallback`) — it yields the code column and
  `ProvName`. Use the attributes, not the labels, for this dimension.
- [x] **A dimension is geography only where the file declares it** (closed
  2026-12-04). `ivt_f2_geo_dim_index()` had two undeclared rules: a dimension
  whose header NAME looked geographic (`canivt_geo_by_name`, three files —
  `ucr2.2_3-2006`, the `accs` cases-and-charges table, `PRVNAIC3_LOC-1`), and a
  silent "dimension 1" default (28 more). Both are gone. The evidence is now,
  per dimension: a geography-only dictionary column (identifier, level,
  geocode, quality flag, non-response rate), or combined `"name (code) flag"`
  labels whose code equals the member's declared `Code`, or the older content
  probes. Measured over all 683 dimensions of the 159 non-`02` tables: the two
  declared tests fire on no data dimension. They keep four geographies the old
  probe missed and the default had been carrying (`ea_profile_1986_2A/2B` — a
  declared `Geography code` column; `b34csd_1` — zero-suppressed labels;
  `97-563-XCB2006058` — one member), and find two on the `02` generation
  (EDDTAB16 `Geocode2`/`GeoLevel`, EMPLOY1 `Geocode`). **59 tables have no
  geography dimension** (31 of the 34 `02`-generation tables, 28 of the `04`
  generation): their regional dimension is an ordinary data dimension, under
  its own name and slug, with every declared column. That includes the three
  Census of Agriculture tables (00040200 / 00040207 / 00040231), whose
  `"Canada [000000000]"` labels carry a code no column declares — the label is
  reported verbatim and is no longer split.
- [x] **Type-00 sub-A industry labels** (closed 2026-12-03) — no longer
  provisional and no longer reconciled: the industry dimension's `Code` column
  declares its members and slots, and its label columns are read at those slots
  (`fields.R`). `R/suba.R` and `canivt_suba` / `canivt_suba_labels` are gone;
  all eight files are strict-clean.
- [x] The remaining **UNSUPPORTED** files — none: all 203 ledger rows are
  `supported = TRUE` (what the gate once refused is in
  [`decode-history.md`](decode-history.md)).

## Structural guarantees (page geometry is validated, gaps are LOUD)

Per-page invariants, enforced by the decoder and verified across every page of
every supported table:

- **b2 trailer formula** — `b2 == 0x00` → no trailer, else
  `2·(b2 >> 4) + 2·(low nibble > 0)`. Derived from 98-10-0013 (22 pages, 18
  distinct b2 values, trailers 6–14, each byte-exact vs the StatCan CSV); it
  reproduces the formerly hard-coded six-marker constants, which had only *looked*
  like per-width constants because b2 never varied within a marker family before
  0013. Unknown width codes / high nibbles abort (`canivt_unknown_marker`).
- **b3 head formula** — `32·(b3 − 8)` bytes before the value run,
  `b3 ∈ {08..0f}`. Generalises the former "+32 on `0xa2` pages" constant and
  is what unlocked the 2006 vintage (b3 = 0a/0c, 64/128-byte heads). The head is a
  contiguous run of 32-byte blocks, so the set is the observed *span*: `0b/0d/0e`
  were added for the SLID-era income lineage (2026-07-25), where the head grows
  with the geography dimension's slot allocation. Those pages carry allocation
  slack, so only the `≤` extent bound applies to them — the head length was
  confirmed by data reconciliation instead (14,520/14,520 age-additivity groups on
  `SP3_RHUXA9_404`). Unknown b3 aborts.
- **Extent check** — `4 + presence + trailer + head + nv·width ≤ size` always,
  with **equality only when `b2 == 0 && b3 == 08`** (pages with a head block may
  append an absent-cell mask / allocation slack after the dense run). Overrun
  aborts (`canivt_page_overrun`). Decoding stays presence-authoritative, so a tail
  never affects it.
- **No silent page skips** — a valid directory entry whose target is not a
  page we can decode warns (`canivt_skipped_pages`), deduped by offset. A
  geometry screen (`ivt_skip_is_lost_page()`) used to excuse entries of an
  over-walked sparse directory; that over-walk was a wrong member count, no
  corpus directory produces one any more, and the screen was deleted
  2026-12-04.
- **Pre-flight** (`ivt_page_preflight()`) applies the above to the first WRITTEN
  entries' pages (`ivt_dir_written()` — not the first 4,096 entry slots, which a
  subset table can leave wholly unwritten) plus
  a **capacity rule** (presence bits ≤ the page's real cell count) and a **span
  rule** (the highest valid directory entry must sit in the outer dimension's
  upper half), and is part of `ivt_f2_decodable()` — so same-signature containers
  inconsistent with the layout are rejected as unsupported instead of decoding
  unvalidated values.
- **Every content-heuristic fallback is loud** (`ivt_fallback()`, classed
  `canivt_fallback`; `options(canivt.strict = TRUE)` → error). Detection probes
  stay quiet (`ivt_quietly()`).

Hard-coded content guesses closed by the same sweep, each exposed by a new corpus
table (kept as regression warnings):

- `@558` stores only the **low 16 bits** of the directory offset (`ivt_idx0()`
  unwraps by `+ k·65536`): 98-10-0013's directory is at `44761 + 65536` — its cell
  decode had been silently EMPTY; now 37,587/37,587 exact. 95F0250XDB96001 needs
  `k = 2`.
- The page-directory entry floor `off ≥ 1e5` silently truncated
  98-400-X2016387's directory to 6 of 22 pages; the floor is now **1024**.
- The doubled-name anchor required an uppercase first letter: 95F0250XDB96001's
  "1995 Household Income (3)" dimension was silently dropped and the 2-dim layout
  decoded misindexed cells **that passed the pre-flight** — only viewer validation
  caught it (now 72/72). Digits are admitted; the header `n_dim` field is
  unreliable (95F0200XDB96003 reads 1026 with 4 clean dimensions) — every gate uses
  `length(d$dims)`.

**The `0xa` marker variant selects the page's cell-status form** (superseding this
file's earlier "storage variant, not suppression" — that was measured on the
*value* decode, which it does not affect). `0xa2`/`0xa4`/`0xa8` pages carry real
inline data that decodes cell-exact, and the high nibble changes the pad/`0xFF`
trailer length, but it **also** picks which status block the page appends: `0x8`
→ the 1-bit absent mask, `0xa` → the reason-code array. **All-zero geographies**
(empty presence record) occur on both, sometimes beside a data-rich geography.

**Whole-geography suppression is real but COARSE — there IS a per-cell signal**
(superseding "not a per-cell sentinel", 2026-07-27: the page tail carries one, in
every vintage). The whole-geography signal is recoverable and remains correct for
a geography with no stored cells at all: on 98-400-X2016120 (income) the 888 geographies with no stored
cells are exactly the 888 whose inline dqf flag ends in `9` (888/888, zero
crossovers over 4,868 geographies), and the viewer renders exactly those blank.
`read_ivt()` exposes both signals: `metadata$geographies$has_data`
(presence-derived, universal by construction) and `dqf_code` (inline pre-DGUID
tables). Cross-vintage: digit `9` marks suppression per subject (exact on both
2016 income tables, a consistent subset on the 2016 commuting table, multi-9
patterns on the 2021 CT table's 90 empty geographies); the 1996/2011 flags carry
0/1/2 quality rounds without 9s and their empty geographies are genuinely
empty/tiny rather than quality-suppressed; 1991 has no 9-convention.

## [x] Header section-pointer table — DECODED and WIRED (`dimdir.R`)

The "variable section-pointer table" (~header bytes 690–1080) is the **primary
anchor** for member labels, footnotes and the geography block directory
(`ivt_slot_dir()` / `ivt_f2_dim_dir()` / `ivt_f2_dim_dir_labels()` /
`ivt_f2_dir_footnotes()`; the footnote tail scan is gone, 2026-12-04). Wiring
validated byte-identical on all five reference tables, with footnotes now
dimension-attributed and small family-1 metadata ~5× faster.

- **`@824 + 14·(k−1)`** — a 14-byte record per descriptor dimension `k`:
  `[u32 dir_ptr][u32 ?][u32 n_entries][2B]`. `dir_ptr` points at that dimension's
  block directory (`[u32 off][u16 len][u16 len]` entries), directly or — for the
  big chunked geography directories (98-10-0023: 6,244 entries) — via a small
  struct whose first u32 is the directory (the chunked form `ivt_slot_dir()`
  reads). `n_entries` matches the decoded count (up
  to 2 null slots).
- Each **dimension directory lists that dimension's complete codebook in logical
  order**: dictionary/schema block, member-id table, ordinals, the `81 02 02 00`
  doubled-name marker, **row 6 = EN member block, row 8 = FR member block**
  (consistent across all 17 data dimensions of the three reference files), then
  that dimension's footnotes (EN/FR pairs preceded by the member bitmap) — i.e.
  the footnote → dimension attribution no scan of the text could provide.
- **The 1991 legacy file has the same table** (`@824` → 1,097-entry geography
  directory; `@838` Age; `@852` Sex). Its geography directory exposes, per group
  of `G` 256-member chunks (the same `1,1,2,4,…` group sizes as the modern chunked
  codebook), four attribute runs: the combined `"name (code) flag"` block (one run
  per language), a separate **clean name array** (accent-stripped search names —
  `Malpeque`, not the display `Malpèque`) and a **bare-GEOUID code array**,
  interleaved with framing, per-4-chunk index blocks and ordinal delimiters.
  `ivt_f2_geo_inline_dir()` reads these positionally (record-count-validated per
  chunk): the old byte-ascending scan + dedup had silently **misordered the last
  2,435 members** (tail chunks are stored out of byte order); the positional read
  matches the viewer's member list **41,859/41,859**. The same reader covers
  2006/2011/2016, each viewer-validated.
- **`@712` — the DQF legend directory** (`ivt_f2_dqf_legend()`): 15 entries on
  every 2021 table — the legend INDEX (entry 0, `04 02 <codes> <languages>` +
  u32 entry numbers) then the legend records it names, framed
  `[82 01][u16][flags][02][code char][00][u16 text_len][text]`, one per code
  A…E, R Revised, P Preliminary and language. The index says which record is
  which code's English and French text (since 2026-12-04; the read used to
  score the text for French — identical output on all 58 legend-bearing
  tables, 7–9 codes each). Exposed as `dqf_legend` (`code/text_en/text_fr`);
  96 tables carry a stub directory and 39 none → NULL. A legend whose index
  does not parse is declined loudly (`canivt_dqf_legend_declined`, 0). A nearby symbol legend directory is not yet slot-identified.
- **`@544` → the master directory at offset 992** (`ivt_f2_master_dir()`; also
  reachable via `@992`/`@1000` and `@12` with one indirection). A fixed table of
  16 slots (null slots `(0,0)`, entries `[used][allocated]`, read relaxed — #9), holding
  the title blocks, the dimension descriptor records, the 32-byte table
  record, the notes / identity texts and — entry 7 — the language table that
  says which title block and which text belongs to which language.
  `ivt_f2_legacy_footnotes()` parses the legacy `(N)` list from exactly the
  English record's texts (no tail-window fallback).

## [x] Footnote linkage — decoded and WDS-validated

Every footnote carries a `scope` (`table`/`dimension`/`member`), the owning
`dimension`, and `member_id`/`member_refs` — matching the three-tier scope in
StatCan's WDS footnote links (`dimensionPositionId` 0 = table, `memberId` 0 =
dimension). Geography is a dimension here too.

- **Member notes** — the texts the dimension's note columns name
  (`_Description` English, `_ItemNotes2` French; `ivt_f2_dim_notes()`): a
  sparse chunk is the `84 01` slot bitmap followed by one entry number per set
  bit, a dense chunk one entry number per slot. Member and language come from
  the column, never from counting entries off against the bitmap (since
  2026-12-04; see above for what that corrected).
- **Dimension notes** — the footnote entries no column names (`memberId 0`). Where StatCan splits
  a target's note into several Note IDs the IVT concatenates them into one entry,
  so scope/member attribution is exact but the per-Note-ID split is not always
  recoverable.
- **Table notes** — in the master-directory identity blob, framed `Footnote N` /
  `Renvoi N` (the bare `Footnotes :` section header is ignored).
- Validated exact vs WDS on 98-10-0241 (10 targets), 98-10-0077 (9 incl. a
  table-level note), 98-10-0023 and 98-10-0129.
- **Legacy `(N)` linkage** — pre-DGUID profiles store a table-wide numbered list
  and members *cite* notes by embedding `(N)` in their labels.
  `ivt_f2_note_refs()` parses only numeric parens resolving to a valid note number
  (so profile line numbers and text parentheticals are ignored) and
  `ivt_f2_attach_legacy_refs()` makes each cited note member-scope with
  `member_refs` (one-to-many; `member_id` only when a single member cites it).
  **Quiet, not a fallback** — the `(N)` marker is the file's own notation and the
  read self-validates. Validated on 98F0172X/95F0170X (39 notes, 131 refs) and
  1003011 (40 notes cited by nobody → all table scope).

## [x] Geography read — the dimension's field dictionary (2026-12-03)

A geography is a dimension like any other. Its directory is a column store
(`fields.R`): the dictionary names every attribute column, the chunk index says
where each one is, and the `Code` column says which record belongs to which
member. `ivt_f2_geo_dict()` (`geography.R`) is the **only** geography reader;
`ivt_f2_geo_read()` returns it or, when the dictionary does not parse, nothing
and a `canivt_geo_dict_declined` warning (0 corpus tables). The specializer
chain this replaced (flow → inline → schema → custom → bare → combined, with
the shared `ivt_f2_geo_entries()` locator) is deleted; sections below that name
its functions are history.

Measured over the corpus (192 tables, 159 with a geography, 1,120,112
geography members; 78 s for all of them, against 265 s light / 427 s full on
the chain):

| what the dictionary holds | tables | derivation |
|---|---|---|
| the modern attribute schema (`GEO_NAME`, `DGUID`, `GEO_LEVEL`, `DQF_CODE` …) | 51 | none — every output column is a dictionary column |
| a display-label column, with or without separate code / UID / level columns | 99 | a combined label is split by its dominant form (`"name (code) type flag [(pct%)]"`, `"name [code]"`, `"code - name"`) and the code checked against the member's declared identifier; a declared column wins over any token parsed out |
| a column of `<code>/<code>` identifiers | 4 | origin-destination flow → `geo_res_*` / `geo_work_*` |
| no text column | 5 | the `Code` column's member codes are the geography (CBP DA tables, 1981 EA profiles) |

**Location is declared; only the split of a combined label is content-driven**
— checked against the declared identifier, and loud where it guesses (the
name-subtraction fill; `canivt_geo_label_code` for a code no column declares).
See "The combined label, measured" below. Every geography dimension
has a parsed `Code` column since the slot-record correction of 2026-12-03
(markers.md §E.1a); `canivt_geo_undeclared` fires on 0 corpus tables.

#### The combined label, measured (2026-12-03)

The question was whether the file declares how a combined label is put
together. Nothing found says so: dictionaries with the same field names
(`English Desc`, `Geo Code Geo`, `DQ QD` …) hold three different label forms,
the viewer shows the label whole, and the header was not searched further
for a grammar. What the file *does*
declare, on most tables, is the label's **tokens**, in other columns — so the
split can be checked instead of trusted.

| label form | tables | members | the code token | other tokens |
|---|---|---|---|---|
| `"name (code) [type] flag [(pct%)]"` | 61 | 482,494 | equals the identifier column on 34 tables (268,251 members) and the `Code` column on the other 27 (214,243): **every member** | flag: a declared column on 4 tables (802 of 802 equal), label-only on 57; type: label-only; rate: a declared column on all 6 2016 census tables and one custom extract, label-only on the 2021 order |
| `"code - name"` | 2 | 6,228 | equals the `Code` column on all 6,202 members that carry one (the 26 provinces carry none) | — |
| `"name [code]"` | 3 | 7,316 | **in no column** — the bytes occur twice in the file, once per language label; the `Code` column holds `GEO1`, `GEO2` … | — |
| `"name flag (pct%)"` (custom extracts) | 5 | 25 | none in the label | flag: the declared `DQ` column, at the label's tail on 25 of 25 |
| a plain name | 28 | — | — | — |

Consequences, all in `ivt_f2_geo_dict()`:

- A code split out of a label is compared with the member's declared
  identifier (identifier column, else `Code`). Equal on all 488,696 members of
  the 63 parenthesised / code-first tables, so they stay quiet; a code no
  column declares raises `canivt_geo_label_code` — 0 corpus-wide since
  2026-12-04: the three Census of Agriculture tables it fired on (`00040200`,
  `00040207`, `00040231`) declare no geography, so their `"name [code]"`
  labels are reported verbatim as a data dimension's and never split.
- A custom extract's label is cut where its **declared** quality flag begins
  (`ivt_f2_label_tail_cut()`), so the name is everything before it and nothing
  is read out of the name. `canivt_geo_custom` no longer fires on a corpus
  table (it remains for a label with a rate and no declared flag). One name
  changes: `CRO0166131_CT1_1` is `"Vancouver CMA 933"`, not `"Vancouver CMA"`
  — the `933` is in no column, so stripping it was a guess.
- Ledger: the five custom extracts become strict-clean; `00040200` and
  `00040207` stop being strict-clean (`00040231` already was not).
- Still content-only, and reported as such rather than recovered: the census
  labels' type and flag tokens (no column declares them on 57 of 61 tables),
  and the two members of `ord-08035_ct1_2021` whose code sits mid-name (the
  name-subtraction fill, loud).

What changed in output against the chain (diffed member-for-member on all 192
tables, light and full; every other table is identical):

- **The default path carries the full attribute set** on the large DGUID
  tables — light and full now come from the same read (the `geo_attributes`
  argument, which only kept the tibble shape, was removed 2026-12-04), and `dqf_note_truncated` appears on the default path.
- **95F0200XDB96003**: five members had name and identifier swapped.
- **98100006** member 1 was all-`NA`; it is Canada.
- **CMHC2016_movers_T1/T2/T3, CRO0163850_CT6, CRO0166131_CT1_1**: `geo_uid`
  was the quality flag (`20000`) or a parsed token; it is the declared `UID`
  column, and `geo_code` / `geo_level` / `dqf_code` are new.
- **EO2654_2011_Van**: `geo_uid` `CU46514031` → `46514031` (the declared UID;
  the `CU…` code is `geo_code`).
- **CDCSDNAIC3dec2006**: `geo_label` verbatim (`"1001101 - Division…"`);
  `(Part)` / `(Labrador)` no longer read as a code on 35 members; a spurious
  `dqf_code` gone; `Type` surfaced as `geo_type_abbr`.
- **97-563-XCB2006058** member 1: `"Canada (01)   20000"` → name `Canada`,
  `dqf_code` `20000`.
- **1006454, 95F0200XDB96003, ord-08035, cro0172986_ct7/ct8** gain declared
  `geo_code` / `geo_level` / `dqf_code` columns.
- Warning classes gone: `canivt_geo_datadim`, `canivt_geo_bare_codes`,
  `canivt_geo_flow`, `canivt_geo_unparsed`, `canivt_geo_count`.

The read is snapshot-guarded (`tests/testthat/fixtures/geo-snapshot.csv`,
opt-in `test-geo-snapshot.R`), and geography identity feeds only the
slug/metadata, never the positional cell decode.

**The descriptor fallbacks went with it.** Measured reach over the corpus:
158 tables read the dimension records block, 34 (`02` generation) the codebook
descriptor; none reached the doubled-name byte walk, the inverted / prose-bleed
handling, `ivt_f2_descriptor_from_slots()` or `ivt_f2_desc_declared_count()`,
which are deleted (about 2,700 lines with the geography chain). The lineage
table below still names them for the tables they first onboarded — those
tables now resolve on the records block.

## [x] Lineage coverage

Every `.ivt` in the corpus decodes — the refusal ledger is empty. What unlocked
each lineage (narrative + validation records in
[`decode-history.md`](decode-history.md)):

*The count-witness and label-scan functions named in this table were deleted
2026-12-04 — every one of these tables now reads from its declarations.*

| lineage / example tables | what unlocked it |
|---|---|
| 2021 modern (98-10-0241/0077/0662/0023/0129/0013/0044/0174) | the base model; b2/b3 size fields, `@558` unwrap, `0x09` u16 width tag |
| 1991 legacy (1003011, 1004521) + 1991 profiles (98F0172X, 95F0170X, 95F0168X, 95F0171X, EA Part A/B 98F0173X / 98F0174X) | dense `0x0_` page variant (one value per grid position, zeros literal); positional inline geo directory |
| 1991 enumeration-area census (1006454 / PID 128) | chunk-run count probe on every dimension (geo `count 52` = chunk count → 13,372 EAs, 8,308,875 cells) |
| 1996 (94F0009XDB96078, 95F0250XDB96001, 95F0223XDB96001, 95F0200XDB96003, b28ea47, 95f0205xdb96003) | digit-initial descriptor names, `@558` `k = 2`, chunked counts |
| 1981/1986 profiles (97-570-X1981002–005, 97-570-X1986002–005) | geography-LAST lineage (`ivt_f2_geo_dim_index()`), double-01 count reconcile, INVERTED descriptor |
| 1981 EA profile 2A (ea_profile_1981_2A) | a descriptor HEAD detached from its RECORDS block (`ivt_f2_detached_records()`): `@32` is zero and the master directory's head row points at a copy far from the records, so the walk starts at the records block the directory names in the row before. 70 characteristics × 41,197 EAs, 2,257,784 stored; not strict-clean (bare-code geography, `canivt_geo_bare_codes`; the descriptor itself has been a quiet record read since 2026-11-10) |
| 1986 EA profiles 2A/2B (ea_profile_1986_2A, ea_profile_1986_2B) | a data-style geography whose dictionary declares a description + CODE (`Geography desc. \| Geography code \| _Sort`), read by that declaration (`ivt_f2_geo_datadim_declared()`): 44,042 EAs, `geo_uid` = the 8-digit EA id (set-equal to the 1986 GAF `EAUID`), `geo_name` = CSD name + type. 2,926,797 / 5,904,356 stored; 2A completes to 4,051,864 (1,125,067 published zeros); no page carries a cell-status tail. The descriptor HEAD's master-directory entry is `[14 used][120 allocated]`, which ended the old strict directory read early; the master directory is now read as its 16 fixed slots (#9), so `canivt_descriptor_reloc` no longer fires. Not strict-clean: `canivt_geo_datadim` |
| 1981 EA profile 2B (ea_profile_1981_2B) | decodes (422 characteristics × 41,197 EAs, 10,594,338 stored; 1,581,374 cells the mask marks missing — the EAs whose Part B is suppressed). **Source defect:** rows 418–422 (shelter costs) hold wrong values past EA 4,096 in the file itself — see `decode-history.md`; reported to StatCan (#6). Not strict-clean: `canivt_geo_bare_codes`, as for 2A |
| 1981 CT profiles Part A/B (97-570-X1981006, 97-570-X1981007) | the container's **veto** over a chunk-run count (`ivt_f2_dim_count_chunk_veto()`): the descriptor's 3,338 geographies was right, the run arithmetic's 6,666 put values in the last window's padding — 006 had decoded *wrong* (37 of 73 characteristics), 007 was refused |
| 1991–2006 CMA/CA, FED and CT profiles (93-337-X, 93-338-X, 95F0182XDB, 95F0495XCB2001004, 94-581-XCB2006004, 94-581-XCB2006007) | ordinary profile-lineage containers (`values/profile/geo`, geography last), onboarded 2026-12-02 with no decoder change (#7). Their master directories carry `[used][allocated]` entries the old strict read stopped on; since #9 the directory is read in full, so 93-338-X's notes come from the EN blob (no `canivt_fallback`) and every one has a title |
| 2001 F-series (97F0020XCB2001070, 97F0015XCB2001041, 95f0487/95f0491/95f0494/95f0338/95F0377/97F0007) | `0x09` u16 width tag; prose-bleed name recovery; chunked-count reconcile |
| 2001 census DA-level (95f0437xcb01001, pid59227) | the descriptor record as a count oracle — a rebuilt descriptor's "256" is the codebook chunk size (`ivt_f2_desc_declared_count()`); plus the member-count bound on ordinal runs, so consecutive DA codes stop faking a delimiter |
| 2006 (97-563-XCB2006072/58, 97-554-XCB2006027, 97-555-XCB2006058, cro0172986) | b3 head-block rule + suppression tails; `canivt_geo_datadim` for uid-less custom geography |
| 2016 `98-400-X` crosstabs (2016203/2016019/2016328/2016261/2016120/2016387) | `0x0a` u16 width tag; leading-block skip in the geo run walk; entry floor 1024 |
| 2016 custom extracts (CRO0163850, CRO0166131, EO3278, EO2654) | accept-all descriptor walk, `81 02 01 00` name marker, geography laid out like a data dim, field-dictionary roles |
| 2021 custom orders (ord-08035…) | count-0 reconcile + `81 02 01 00` value block |
| commuting flows (99-012-X2011032, 98-400-X2016325/391/327, 2021) | three encodings — `0x0f` packed, residence×work crosstab, single-dim `"origin / dest"` labels; flow = TWO geographies (POR/POW) |
| CMHC movers (2016 Table 1/2/3) | ordinary containers once the descriptor walk generalised |
| Canadian Business Patterns (Dec07DA … December 2015) | descriptor signature ending `80 ff`; geo record with no `01` separator, position varies by year; bare 8-digit DA GEOUIDs |
| JODI world oil database (`JODI_World_Primary` / `_Secondary`) — not a Statistics Canada product | `b3 = 0x0f` head code; language id 6 (Spanish) as the second declared language |
| Alberta open-data extracts of the Business Register and the LFS (`AB_*`, seven files) | page-directory entries with any `used ≤ allocated`; pre-flight over written entries |
| `02 00 20 00` survey generation (Health Statistics 1999, Agriculture/Small Area Business 1996, tb-series — 23 files, strict-clean) | `ivt_f2_descriptor_02()` rebuilds the descriptor from the codebook; the `08 00` time-series member table (slot flags + u24 dates, epoch 0000-03-01); slot-aware layout; NO geography dimension |
| no-descriptor-block surveys (LFHR Table-051, justice h2530002, UCR table_5_c/6_c) | `ivt_f2_descriptor_from_slots()` synthesises the descriptor from the `@824` slot table |
| LFHR long series (Table-023) | u16 `alloc` read + the declared slot allocation rule (see below); `0x20` post-bitmap dense-array marker → Hours = 10 |
| 1996 chunked gen02 (b34csd_1, EDDTAB16) | `ivt_f2_slot_chunked_count()` — the inverse of the codebook chunk layout |
| 2016 Census of Agriculture (00040200, 00040207) | the `[type][count] 01 02 <doubled name>` facet framing (gated on facet count `< 0x20`); inline `[code]` geography |
| type-00 sub-A provincial Business Patterns (PROVINDjune1997, PROVSIC3june1997, PROVSIC3-1) | ordinary declared path since 2026-12-03 (was `R/suba.R` — stride MEASURED from the directory, count from codebook chunks, **commits only if the decode reconciles**; labels provisional |
| 2021 postal/electoral (98100019 FSA, 98100010 FED, 98100013 ADA) | no code change for cells; full attribute read needed `ivt_f2_dir_is_text_block()` (per-member footnote text blocks in the directory tail) |
| historical Census of Agriculture (optab12, optab13) | no code change — ordinary `04`-gen containers, descriptor synthesised from the `@824` slot table |
| UCR police-reported crime (table_5_c-2008, table_6_c-2007/2009) | `ivt_f2_descriptor_from_slots()`; slot-addressed member arrays; the widened text-blob recognizer (the per-dimension documentation blob) |
| provincial Business Register NAICS (PRSIC1dec1999, PRNAIC6dec2000) | ordinary `02`-gen containers once the `16 00` slot table declared the industry counts |
| CD/CSD Business Register NAICS (CDNAIC3_LOC-1, PRVNAIC3_LOC-1, CDCSDNAIC3dec2006) | the page directory as the third count witness (`ivt_dir_outer_count()`, `canivt_container_count`); positional geography codebook arrays; the code-first `"<code> - <name>"` combined form |
| LFS historical review (Table-023, Table-024, Table-051) | the declared slot allocation; `ivt_f2_descriptor_from_slots()`; `canivt_geo_datadim` geography |
| transition-home / victim-services surveys (02560006) | under-declared count reconcile + `b3 ∈ {08..0e}` page-head codes |
| SLID-era income (SP3_RHUXA9 103/404/405/501/701/703) | under-declared count reconcile — the declared slot allocation is the second count witness (`> 4·nextpow2(count)` ⇒ take the codebook member array's length, `canivt_underdeclared_count`); page-head codes widened to `b3 ∈ {08..0e}` |

## [x] The `04`-gen "doubled-window" survey directory — RESOLVED (2026-07-23)

**The "doubling" was never a variant — the paging geometry is DECLARED
per-dimension metadata** that the layout had been re-deriving as `nextpow2(count)`.
Every dimension of every corpus table carries a member-slot block in its slot
directory — the member-code block `81 02 <alloc-u16> 16 00` or the time-series
table `81 02 <alloc-u16> 08 00` — whose leading u16 is the dimension's allocated
SLOT CAPACITY. `ivt_layout()` pads every nesting level (presence bits and
directory strides alike) to this declared allocation (`ivt_f2_dim_slot_alloc()`),
falling back to `nextpow2(extent)` only when the declaration cannot hold the
members (chunked >1024-member dims declare a block-local 1024).

Corpus census: `alloc == nextpow2(count)` on ~350 dimensions across ~100 tables
with exactly one exception — **Table-023's Hours, 32 slots for 10 members** — which
is precisely the table that had needed a "doubled window": windows-of-4 over 32
allocated slots = 8 directory slots where `nextpow2(ceil(10/4)) = 4`. So the
census/profile corpus is byte-identical under the rule, Table-023 decodes its
identical **5,771,932** cells with no probe and no fallback, and
`ivt_survey_double()` (the page-size signature probe) is **retired**. The former
red flags dissolve: a full 87,300-entry directory scan confirms the padding slots
hold only minimal 392-byte empty pages, and detection is now a declared metadata
field rather than an inferred signature. The `ivt_page_preflight()` extent guard is
retained and still honest-rejects a directory the layout does not model.

**Table-024 retro-confirmation**: its "ipc mismatch" (in-page Occupation `ipc = 2`,
17 windows, where the pow2 model computed 4/9) is exactly what the rule produces —
Hours alloc 32 × Timeseries alloc 32 = a 1024-bit inner block →
`ipc = 2048/1024 = 2`, `ceil(33/2) = 17`.

**Historical note**: the accs table showed the same doubled-directory *symptom*
from a different cause — an interior DELETED member slot in Sex, solved via
`ivt_f2_dim_slot_expand()` (`canivt_deleted_slot`). Both are now principled:
deleted slots widen the *extent*, the allocation widens the *padding*.

## [x] The `16 00` mid-section — DECODED (2026-07-25)

The block's mid-section is **22 bits per allocated slot** (byte-pair-swapped,
MSB-first, padded up to an even byte count): bit 0 LIVE, bits 1..12 the unary
member-code length, bit 18 an extra trailing code byte, bit 19 an undetermined
flag; all-zero = never allocated. Full field table and validation in
[`markers.md`](markers.md) §E.1a. Validated by walking the member-code array to a
**byte-exact** fit — 459/459 of the dimensions that own exactly one such block.

The file therefore DECLARES its member count, its deleted slots and its slot
positions (`ivt_f2_dim_slot_table()` → `ivt_f2_dim_slot_declared()`, quiet: it is
a declaration, not a heuristic). What it closed:

- `ivt_f2_dim_slot_expand()` is demoted to the fallback for dimensions with no
  readable declared table (chunked codebooks, code arrays that do not parse
  byte-exactly). The margin heuristic widened the count to the physical extent,
  which kept the geometry right but emitted the deleted slot as a phantom member;
  accs "Sex" is now 5 members with slot 4 declared deleted.
- **CBP2008DA / CBP2010DA were losing 20 industries each.** "NAT. INDUSTRIES" is
  929 members over 949 used slots (20 deleted, scattered from 458 to 836); the
  count-only read cropped at 929 and dropped the live members at slots 930..949.
  Validated: the industry Total now equals the sum of the 928 six-digit NAICS
  leaves in **all 312,417** geography × emp-size groups. Ledger cell counts
  updated (3,957,641 → 4,059,594 and 3,970,492 → 4,075,156).
- Slot POSITIONS need not start at 1: LFHR `Table-210`'s 10-member "Education
  level" sits at slots **10..19** of 32, and `table_5_c`'s 215 "Offences" skip
  slot **98**.
- SP3_RHUXA9_801's garbage descriptor counts (3338/3386/3378/3338) read as
  1/5/2/7, which isolated its remaining problem to the one dimension owning no
  `16 00` block and **onboarded** it the same day (below).

Chasing the accs "Offences" labels through the declared table also turned up an
unrelated, older bug and disproved a standing suspicion:

- Those labels came out in **French on the English path**, and the cause was not
  slot alignment (the declared table shows 40 used == 40 live slots, contiguous
  from 1 — the count-anchored read was always correct). A member label may carry a
  **trailing CR/LF**: one record of the English array reads
  `"Criminal Code (without traffic)\r\n"`, and the member-run screen rejected any
  array containing a control character, so a single terminated record discarded
  the whole English array and the labels fell through to the French one. The
  terminator is record framing and is now stripped before the screen; interior
  control characters still reject, since those are the footnote/definition prose
  blobs the screen exists to exclude. The same rejection had been pushing that
  file's GEOGRAPHY through the whole specializer chain down to the loud
  last-resort net (`canivt_geo_unparsed`, English names only); it now reads
  through the quiet schema path with both `geo_name` and `geo_name_fr`.

## [x] The `08 00` time table declares its count too (2026-07-25)

The `16 00` mid-section's counterpart. A reference-period dimension carries a
`[81 02][u16 alloc][08 00]` time-series member table *instead of* a `16 00`
member-code block — never both — and it declares the same two things: how many
members, and at which slots. `ivt_f2_time_members()` has read it since the
`02`-generation onboarding; `ivt_f2_dim_time_declared()` now presents it to
`ivt_f2_dim_slot_declared()` whenever the `16 00` table is absent or does not
validate. The gate is the **dates**: accepted only when every populated slot
resolves to a plausible date, which a run of bytes that merely looks like a flag
array cannot do. A declaration, so quiet.

This onboards **`SP3_RHUXA9_801`** (SLID low-income cut-offs, 1980–2002), the last
UNSUPPORTED file of the SLID-era income collection: its four data dimensions
declare 1/5/2/7 in `16 00` blocks, but "Date" reads **3386** in the descriptor
against **23** declared annual members — a 237,020-cell cartesian in a 16.7 KB
file, which is why the pre-flight rejected it. 1 × 5 × 2 × 7 × 23 = **1,610**
dense cells, ledgered `TRUE,FALSE,1610`. Validated on four internal invariants of
the value surface (LICO monotone in family size 230/230 groups, in year 70/70
series, in community size 322/322 groups; after-tax < before-tax 805/805 cells)
plus the published 1992-base cut-offs; detail in
[`decode-history.md`](decode-history.md). The community-size check is the sharpest
— those labels sort alphabetically into a different order than their ordinals, so
it confirms the ordinals drive the nesting.

## [x] Member arrays can be addressed by SLOT (2026-07-25)

The declared slot map turns out to describe the **codebook arrays** too, not only
the presence bitmap. A dimension's label array is normally one record per member,
padded with empty records to the next power of two — which the trailing-NA trim
recovers. But it may instead be written **one record per allocated slot**, empty
at the slots that were never allocated: `Table_6_c-2009`'s 225 offences occupy
slots 1..107 and 109..226 of 256, and its EN and FR arrays are 256 records long
with holes at 108 and 227..256. An INTERIOR hole defeats the trim, the array was
rejected on length, and the labels fell through to the ordinal run — the members
read `"1"`, `"2"`, `"3"`, … `ivt_f2_dir_member_arrays()` now takes the declared
slots and selects `v[slots]`, accepted only when the array's non-NA positions are
**exactly** those slots, so a coincidentally long array cannot pass.

Same commit, the other half of that table's read: the §F **text-blob recognizer**
was too narrow. It required a `[01]` byte after the length and no `0x00`
anywhere, which fits the geo-tail note blobs but not the survey lineage's
**per-dimension documentation blob** — the UCR "Mandatory reading" HTML, repeated
in every dimension's directory, whose text starts immediately after the length
and IS NUL-terminated. The discriminator is now the two things a member array's
framing guarantees: its leading u16 record count must fit the payload, and its
records leave an interior NUL. All three UCR tables' single geography now reads
`Selected Police Services` / `Services de police sélectionnées` instead of a
fragment of that HTML (`action=loc; form.submit();}">Mandatory reading`).

## [x] The nine deferred files, ledgered (2026-07-25)

The corpus carried nine folders with **no ledger row**, so nothing
regression-tested them; `test-corpus.R` now asserts every corpus folder holding
an `.ivt` has one. Four of them decode with no further work beyond the two fixes
above — the `16 00` slot table, the under-declared count reconcile and the time
table opened them — and all four are validated on the file's own internal
identities:

| table | shape | cells | validation |
|---|---|---|---|
| `02560006` | 15 geo × Number/Percent × Women/Children × 3 reasons × 1998/2000 | 184 | Percent sums to 100 (2/2 complete groups); Canada == Σ provinces exact on 6/9 groups (residuals 2/5/4 from suppressed components). Decisive: 1998 carries "Northwest Territories including Nunavut" with NWT/Nunavut absent, 2000 carries NWT and Nunavut separately with the aggregate absent — Nunavut was created 1999-04-01, so the geography × date nesting is provably right |
| `Table_6_c-2009` | 1 geo × 20 clearance × 225 offences × 2009 | 2,072 | Total == NotCleared + ByCharge + ClearedOtherwise **225/225 exact**; ClearedOtherwise == Σ its 16 reasons **225/225 exact**; the offence hierarchy (parent == Σ children by label indentation) **520/520 exact** — which is also what validates the slot-addressed label assignment, since the hierarchy is a function of the labels |
| `Table-024` | 11 geo × 3 sex × 3 class × 33 occupation × 10 hours × 24 years (LFS 1987–2010) | 506,131 | Average usual hours == Total hours / Total employed within 0.05 on **68,312/68,589** cells; Canada 1987 = 12,333.0 and 2010 = 17,041.0 thousand employed, matching the published LFS. The additive identities (sex, class of worker, Canada == Σ provinces, occupation hierarchy, hours bands) hold to the **rounding bound**: residuals are one-sided — negative only to −0.1/−0.2/−0.3/−0.4 for 2/≤6/7/10 summands, i.e. never past ±0.05 per rounded component — with the positive tail (max 6.7) being the suppressed components the store does not carry |
| `PRNAIC6dec2000` | 14 geo × 930 NAICS-6 × 11 employment sizes (Business Register) | 71,794 | **all four identities exact, zero residual**: Canada == Σ 13 provinces/territories 10,230/10,230; Total (A) == Indeterminate (B) + Subtotal 13,020/13,020; Subtotal == Σ the 8 size bands 13,020/13,020; NAICS Total == Σ the 929 industries 154/154 |

The other five were ledgered `FALSE` as gate guards at the time; all five have
since been onboarded (2026-07-26) and the refusal ledger is now empty.

## [x] The 256-geography cap — the descriptor record is a count oracle (2026-07-25)

> Superseded 2026-12-03 / 12-04: the functions named in this section are
> gone — the page directory, the member counts and the slots are declared reads
> ("The declared container", below). Kept as the record of the measurement.

The header-harvest sweep flagged two 2001 census tables reporting **exactly 256
geographies** — a suspicious number, and it was: 256 is the codebook's
**chunk size**, not a count.

The chain: 2001 census records bleed French prose *between* the two copies of a
dimension name (`"Geographyment.Geographydu tableau est modifi…"`), so the
doubled-name anchor loses records (2 of 3, 3 of 4). With too few records the
descriptor is rebuilt from the header slot table (§B), which sizes each dimension
from its codebook member array — and that array is chunked at 256 members per
block. Every large dimension therefore reads back as 256.

The fix is metadata, not a heuristic: the descriptor record *is still present and
its count field is still correct* — only its name framing was unusable. Given the
name (which the rebuild recovers from the codebook), `ivt_f2_desc_declared_count()`
locates `[u16 count][type][01]<name>` in the descriptor block, restricted to the
u16-count storage tags and required to resolve uniquely (markers.md §D.1). It is
wired into **both** rebuild paths (`ivt_f2_dims_from_slots()` and
`ivt_f2_descriptor_from_slots()`) and only ever raises a count, never lowers one.
LOUD: `canivt_declared_count`.

The container confirms the recovered counts independently — the page directory's
outer entry cartesian equals the page count exactly (418 == 418, 6686 == 6686),
which no other count produces — and both files now pass `ivt_page_preflight()`.

**A second, distinct defect surfaced underneath it.** With the right count the
geography *labels* were still shifted by 512 (two chunks) past a point: Ontario's
4,219,410 sat at member 17342 while member 17854 was labelled "Ontario".
`ivt_f2_is_ordinal()` classified two blocks of consecutive numeric **codes** as
ordinal delimiters — the 2001 DA codebook stores geographically consecutive DAs,
so a 256-member chunk can be perfectly consecutive (`35210433, 35210434, …`) and
indistinguishable from an ordinal run. Bounding the test by the member count
(`max(iv) <= n`: an ordinal run indexes members, so it cannot exceed the count)
separates them. The positional reader now returns all 53,488 members with **zero
duplicate uids**, replacing the loud dedup/regex scan that had been misordering
chunks.

| table | shape | cells | validation |
|---|---|---|---|
| `95f0437xcb01001` | 53,488 geo × 3 household sizes × Number/Average/Median/SE (2001 household income) | 539,931 | Canada == Σ 13 provinces on the additive member at every household size (residuals 0/−5/−5, one rounding step); 288 CDs — the true 2001 count — summing to +25 over 288 units; the household-size marginal 2,976,875 + 8,586,100 vs 11,562,980 Total, again one step. Every residual a multiple of 5, the random-rounding signature |
| `pid59227` | 53,483 geo × 4 tenure × 9 period of construction × 4 condition | 2,334,008 | Canada == Σ 13 provinces: **all 144** dimension combinations residual ≡ 0 mod 5, range ±20, mean −0.4; over the 288 CDs all 144 likewise ≡ 0 mod 5, range ±85. Each dimension's Total == Σ its members with max deviation 25/40/20 — random rounding across the whole 4-dimensional nesting, which an incorrect layout cannot produce |

## [x] Sparse directories, and the container as the THIRD count witness (2026-07-26)

> Superseded 2026-12-03 / 12-04: the functions named in this section are
> gone — the page directory, the member counts and the slots are declared reads
> ("The declared container", below). Kept as the record of the measurement.

The Business-Register cluster that had been ledgered "sparse / over-walked
directory" is not sparse in any new sense. The page directory allocates
`nextpow2(window_count)` entry slots per outer member — the same power-of-two
padding every other level gets — and **a window the writer never populated is
simply a zero entry**, exactly like a wholly-suppressed geography. What looked
like a fragmented directory was a correct directory read against a *wrong
count*.

> **Corrected 2026-12-03.** The paragraphs below read the 16-slot stride as the
> file declaring a 1,366-member axis. The stride is declared, but by the
> dimension record's coordinate width (`bits = 11` → 2,048 positions → 16
> windows of 128), which is independent of the member count. The `Code` column
> declares **104 members** (slots 1..104 live) and 1,262 **retained** entries
> — the rest of the NAICS codebook, kept with code and label, ranked 0 by
> `_Sort`, addressed by no cell. That is why only window 0 is ever populated.
> The axis is now sized at 104: cells byte-identical (162,127 / 12,022 /
> 740,237), no `canivt_chunked_count`. Likewise the CDCSDNAIC3dec2006 geography
> is **5,914** members over slots 1..5,927 with 13 holes; the container
> witness's "5,927" counted the holes as members.

Measured on the two CD-level tables, whose sub-sector dimension spans 11 windows
(2,048 declared positions, `ipc = 128`) padded to 16 entry slots per geography:

| table | entries in cartesian | non-zero | at window slot |
|---|---|---|---|
| `CDNAIC3_LOC-1` | 5,024 (11 × 314, stride 16) | 314 | 0 only |
| `CDCSDNAIC3dec2006` | 94,832 (11 × 5,927, stride 16) | 4,305 | 0 only |
| `PRNAIC6dec2000` | 112 (8 × 14, stride 8) | 112 | all 8 |

One page per geography, always the first window. The referenced pages are
**byte-contiguous** — every inter-page gap is exactly 0 across the whole data
region — so no unreferenced page hides between them: these products publish the
3-digit NAICS level only (the file names say `NAIC3`), while the codebook ships
the complete NAICS hierarchy (Total + 103 three-digit + 328 four + 2 five + 931
six + 1 blank = 1366). The 6-digit sibling `PRNAIC6dec2000` populates every
window of the same model, which is what makes the reading structural rather than
a special case. **The stride is the witness for the count**: a 16-slot stride is
the file declaring an 11-window dimension; had SUB-SECTORS really been the ~104
members that carry data, the writer would have allocated one slot.

**The page directory is the third count witness** (`ivt_dir_outer_count()`,
decode.R), after the descriptor record and the codebook. It runs last, inside
`ivt_f2_dim_count_reconcile()`, probing the geometry the earlier witnesses imply:
it walks the outermost paged dimension across its own allocated capacity and
extends the count to the last member whose entry **decodes and carries cells**.
The walk cannot stop at the first gap (an empty geography is a real member) and
cannot be fooled by codebook bytes (a non-page offset ends the scan). It only
ever raises a count, only where slots have no holes, and is LOUD
(`canivt_container_count`).

Three tables onboarded on this model, all validated on the file's own internal
identities and against each other — no external ground truth exists for the
Business Register at this vintage:

| table | shape | cells | validation |
|---|---|---|---|
| `CDNAIC3_LOC-1` | 314 geo (13 prov + provincial residues + CDs) × 104 NAICS × 11 employment sizes | 162,127 | **four identities exact, zero residual**: EMP Total == Indeterminate + Subtotal 26,438/26,438; Subtotal == Σ the 8 bands 24,899/24,899; NAICS Total == Σ the 103 three-digit industries 3,306/3,306; province == Σ its CDs + provincial residue 10,903/10,903. Plus a **cross-file** check: its 13 province rows equal `PRVNAIC3_LOC-1` cell-for-cell on 10,903 (geo, sub, emp) triples, max abs 0 — two files with *different dimension orders and different straddle geometry* agreeing exactly |
| `PRVNAIC3_LOC-1` | 11 employment × 14 geo × 104 NAICS | 12,022 | Canada == Σ 13 provinces/territories 1,119/1,119 exact; the same three EMP/NAICS identities exact |
| `CDCSDNAIC3dec2006` | 5,914 geo (prov + CD + CSD, at slots up to 5,927) × 104 NAICS × 11 employment | 740,237 | province == Σ its CDs **11,002/11,002 exact** (this covers the 13 members the container recovered); CD == Σ its CSDs exact on 98.83 % of rows, the 16 differing CDs carrying unlisted CSD detail (max 1,663), not misalignment; the 13 code-less members are exactly the provinces/territories, summing to 2,311,337 |

`CDCSDNAIC3dec2006` needed three further pieces beyond the count witness, each
metadata-driven:

- its geography codebook arrays are **positional** — interior blank records are
  members (blank-name slots), not padding, proven against the file's own `_Sort`
  code array (1,024 values, exact match at the positional offset, 0 % at the
  drop-blanks alignment);
- the geography's `Code` column declares **5,914 members at slots up to
  5,927** — 13 interior slot holes (2, 385, 500, 600, 877, 2355, 2943, 3243,
  4247, 4701, 5519, 5556, 5595). The descriptor count was right; the container
  walk that "recovered 13 members" was reaching the members displaced past
  slot 5,914 by the holes (corrected 2026-12-03);
- its geography labels are combined strings in a **code-first** shape,
  `"<code> - <name>"` (`IVT_F2_INLINE_PAT4`), and its field dictionary
  (`"English Label"`, `"Etiquette"`, `"Type"`, `"_Sort"` → `encoding == "custom"`)
  is what licenses the inline reader to run at all: a *DGUID* schema still means
  the positional attribute layout, a *custom* one names the file's own combined
  columns.

## [x] A directory base may open with UNWRITTEN entries (2026-07-26)

> Superseded 2026-12-03 / 12-04: the functions named in this section are
> gone — the page directory, the member counts and the slots are declared reads
> ("The declared container", below). Kept as the record of the measurement.

The `@558` header pointer was blamed for two LFHR tables that would not decode
(`SP3_C2YSID_Table-080`, `SP3_NAZQV2_Table-210`, ledgered guards since
2026-07-25). It was correct on both. **`ivt_f2_dir_anchor_header()`'s validator
was wrong**: it required entry 0 of the candidate base to be a page marker, but
the directory pads every level to its declared allocation, so the base's leading
slots can be legitimately unwritten — the same absence a suppressed geography
leaves (the sparse-directory model, above, one level up). Measured leading blanks:
**96** entries on Table-080, **1** on Table-210, **3** on `PROVSIC4dec1997`.
(`PROVSIC2june1998` and `PRVNAIC1dec1998` have **0** — the anchor was never their
blocker, which is why they remain guards.)

`ivt_dir_entry_blank()` recognises the all-zero 8-byte record;
`ivt_f2_dir_first_entry()` walks up to `IVT_DIR_LEAD_BLANK_MAX` (1024) of them
before declining, bounded so a run of header padding cannot be walked into an
unrelated page marker. `ivt_f2_dir_anchor_header()` runs the **strict pass across
every wrap first**, so a blank-led candidate can never be preferred to a populated
one and no previously-working file changes. `ivt_f2_find_directory_impl()` starts
its contiguous-run growth from the first populated record.

One further fix was needed downstream: `ivt_f2_descriptor_impl()`'s
`descriptor_from_slots` early return **bypassed `ivt_f2_dim_count_reconcile()`**,
so a dimension whose `16 00` block declares **live slots above 1** never received
its `$slots`. Table-080 declares "Sex" at slots 4..6 of 8 — exactly where the
directory's entries sit — and without the slot positions the walk read slots 1,2,3
and decoded 0 cells. The rebuild sizes each dimension from its codebook; the
reconcile is what reads the file's declaration of *where* those members sit.

Both tables now decode and reconcile on their own aggregate identities:

| table | shape | cells | validation |
|---|---|---|---|
| `SP3_C2YSID_Table-080` | Geography 11 × Sex 3 × Age 9 × Industry 19 × Job permanency 7 × Timeseries 14 (1997–2010) | 260,724 | 10 additive identities, **100 %** exact on complete slices (~189 k comparisons, max abs. residual 0.1–0.3, mean ≈ 0) |
| `SP3_NAZQV2_Table-210` | Geography 11 × Sex 3 × Age 9 × Characteristics 10 × Education 10 × Timeseries 240 (monthly 1990-01…2009-12) | 6,187,914 | 8 additive identities at **100.000 %**, plus three *cross-dimensional* rate identities (`U/LF`, `LF/Pop`, `E/Pop`) at 100 % over ~1.8 M comparisons |

Two methodological notes, both of which made the first runs look like failures:

- **Restrict aggregate identities to complete slices.** Suppressed small detail
  cells are simply absent from the store, so `total ≥ Σ parts` with a positive
  skew — not a decode error. Requiring every part present makes the test exact.
- **Rate members are not additive.** Table-210's Characteristics 8/9/10 are rates;
  summing them across any dimension is meaningless. Filtering to the count
  members (1..7) took the pass rate from 71 % to 100 %.

Both warn `canivt_descriptor_from_slots` + `canivt_geo_datadim` (LFHR files carry
no descriptor block and no geography dimension), so both are ledgered
`strict_clean = FALSE`.

**The reconcile fix also corrected a third, already-"passing" table.**
`SP3_Q2JJJO_table_5_c-ivt-2008` (UCR) rebuilds from the slot table too, and its
`Offences` dimension declares **215 live slots at positions 1..216 — a hole at
slot 98** (`codes_ok = TRUE`: the slot record's predicted code lengths walk the
member-code array byte-exactly). Reading it dense misassigned every member above
the hole by one and dropped slot 216 entirely; the ledger's old **35,237** was a
silent mis-decode and the correct figure is **35,504**. The 215 labels are
non-blank and the hierarchy indentation is coherent across the hole (97 "Unsafe
storage of firearms" → 98 "Total prostitution", a genuine level change), ending at
"Other federal statutes". Its own `Total`-vs-parts identities are unchanged by the
fix (identical residuals before and after) — this UCR product's totals include
not-stated categories and are not plain sums, so the slot table is the evidence,
not an aggregate check.

The third file the anchor fix un-gated, `SP_VB0LLW_PROVSIC4dec1997`, had its
industry count recovered correctly here (1,255, via
`ivt_f2_slot_chunk_multiset()`: a chunk run may carry a *leading* partial as well
as a trailing one) but stayed refused on an unconfirmable outer stride. That is
closed in the next section. Its geo-snapshot row gains a `canivt_chunked_count`
warning class from the recovered count; `n_geo` (0 — the file has no geography
dimension) and both content hashes are unchanged, so that fixture update was
warning-only.

## [x] The declared container (2026-12-03)

Four inferences replaced by declarations the file already carried; cell counts
unchanged on all 192 tables, eight more strict-clean.

| was | is | measured |
|-----|----|----------|
| `u16 @558` unwrapped `+ k·65536`, validated on the first page marker, blank-led base walk, marker-scan fallback | header slot table (`@544`, 32 × 14 B); page directory = slot 1 with its declared entry count (`slots.R`) | slot identities hold 192 / 192; gate verdict unchanged 192 / 192 |
| per-level padding from the `16 00` allocation u16, else `nextpow2(extent)` | `2^bits`, the low u16 of the dimension record's type word (`ivt_f2_dim_bits()`) | identical `ivt_layout()` on 192 / 192 |
| member count + slot map from one `16 00` block, chunk-run arithmetic for larger dimensions, sub-A stride tiling + reconciliation | the `Code` column over all its chunks (`ivt_f2_dim_code_slots()`) | declared on 822 / 830 dimensions; `n_chunks × alloc == 2^bits` on all 822 |
| labels from the first two clean member arrays after the name marker, aligned by NA pattern | the dictionary's label columns, read at the member's slot (`ivt_f2_dim_field_labels()`) | 3,078 / 3,078 text fields parse; diffed against the previous parser on the 173 tables under 60 MB (710 dimensions): labels change on 9 tables, listed below, and nowhere else |

What changed in output:

- **The sub-A industry labels did not change.** The provisional code-sorted
  assignment and the labels read by slot agree on every member of every file —
  the confirmation the reconciliation gate could not give. What those tables
  gain is the **French** column (PROVSIC3june1997, PROVSIC3-1, PROVSIC4-2,
  PROVSIC4dec1997, CACMA3-2).
- **CACMA3-2's industry axis has 322 members, not 331** — the nine dropped ones
  were slots 87–95, which the `Code` column does not declare and which hold no
  cells.
- **English and French were confused on two tables**, and the dictionary's
  language tag settles both. EMPLOY1 (`Desc` lang 1, `Descf` lang 2): `members`
  held the French labels and `members_fr` was empty. accs dimension 1 (`L'année`
  lang 2 listed BEFORE `Fiscal year` lang 1): English and French were swapped.
- **00060221 dimensions 2–4**: `members` was an upper-case variant (`TOTAL`)
  that no column of the dictionary addresses, and `members_fr` held the English
  labels. Now `Total` / `Moins d'un an`, from `Description_E` / `Description_F`.
- **EO2654_2011_Van dimension 1** (1,245 members) gains its labels.
- `canivt_chunked_count` no longer fires on a dimension whose `Code` column
  declares it (PROVSIC4dec1997: 1,255 members at slots 419..1673; b34csd_1's
  5,544 geographies, now strict-clean — the chunk-run arithmetic reached the
  same count, the file simply says it).
- Ledger movement: `corpus-ledger.csv` nine rows `strict_clean` FALSE → TRUE
  (137 of 192 strict-clean), no `n_cells` change; `complete-ledger.csv`
  CACMA3-2 grid 513,381 → 499,422, the 13,959 rows lost all published zeros of
  the nine phantom members (stored cells and value sum unchanged);
  `status-ledger.csv` unchanged; `geo-snapshot.csv` every hash unchanged, only
  the retired warning classes dropped.

(Superseded 2026-12-04: the label column is the one the name record names —
"The name-record pointers are read" below.) An untagged dictionary (every `lang` 0 — the `02` generation's `Description_E` /
`Description_F`) was read in dictionary order, English first, **only when at most
two label columns hold a value for any member**. EDDTAB16's second dimension has
eight (`Geocode2`, `ProvName`, `CARName` …): that is an attribute table, the
read declines, and the dimension keeps its old labels.

**The `Unof. / Non-of.` column (surfaced 2026-12-03 as `geo_label_unof`).** A
third label column, language tag 0, that the dictionary of 190 corpus
dimensions declares and only geography ever writes (57 tables, a value for
every one of 480,528 members; 0 of 133 data dimensions). It is the label of
the table's language-neutral "unofficial" language, and what it holds is the
author's choice, measured per member against the split of the display label
at its declared code:

| content | members | where |
|---|---|---|
| the label's text before `(code)` (accents folded in the 1991/1996 files, the bilingual `EN / FR` pair kept whole) | 377,040 | most vintages |
| that text plus the type abbreviation (`"Taloyoak HAM"`) | 41,667 | 1981/1986 and 2006/2016 CSD tables |
| the label minus only its `(code)` (`"Trepassey T 00001"`) | 5,541 | `b34csd_1` |
| the member's code, equal to `geo_uid` | 47,384 | 2001 tables, 1981 EA, 2011 |
| a DIFFERENT code or name: the 7-digit SGC CSD code beside a CMA-prefixed uid (`1001485` / `0011001485`), a province+CMA code (`10001` / `00110`), the census-tract name (`0001.00`) | 8,893 | `95f0490xcb01006`, `95f0491xcb01004`, `95F0495XCB2001004`, `97-570-X1986004/005` |
| the same text cut two characters shorter by the writer (three long riding names) | 3 | `94-581-XCB2006007` |

So it is not one attribute and feeds no other column: it is surfaced verbatim.
It does **witness the split**: over the 424,248 name-form members the name
parsed out of the display label is the declared text (or its English half)
with **0 disagreements**. It cannot retire the split — the type abbreviation
and quality flag exist only inside the combined label.

**Every declared text column is surfaced (2026-12-03).** The name vocabulary
(`ivt_f2_geo_dict_role()`) only decides what a column is CALLED; a column it
does not know, or a second column of a known role, is no longer dropped
(`extras()` in `ivt_f2_geo_dict_impl()`):

| output | rule | tables |
|---|---|---|
| `<column>_fr` (`geo_type_fr`, `geo_type_abbr_fr`, `geo_level_fr`, `prov_abbr_fr`, `dqf_note_fr`, `tnr_short_form_fr`) | the one French-tagged column of a role whose other-language column was surfaced | 46-53 |
| `tnr_long_form`, `tnr_long_form_fr` | `TNR_LONG_FORM_EN/_FR`, now in the vocabulary | 40 |
| `geo_<slug>` | any other column holding a value, named by its own field name (`"POR GNR2AL (%)"` -> `geo_por_gnr2al`) | 9: the four flow tables' per-side labels and rates, `accs`'s `Cansim_sort` / `French` / `Englais`, `CRO0163850_CT6`'s code under a `GNR (%)` heading |
| *(left out)* | a column equal value for value to a surfaced one (`DGUID_FR`, `PR_CODE_FR`, the flow side codes) | - |

**Data dimensions' text columns are surfaced too (2026-12-03):**
`ivt_f2_dim_field_attrs()` passes through every declared text column of a data
dimension that holds a value and is not a value-for-value copy of its labels:
`metadata$dimensions[[k]]$attributes`, `attr_<slug>` in `ivt_members()`. 12
tables: `NOC-S 2001` (Table-023/024), `NAICS 2002` (Table-080),
`Classification` (00040200), `UOM` / `UDM` / `Scalar` (SP3_RHUXA9_404, _501),
`Sort` as text (the three UCR tables), `Cansim ID` / `Cansim_sort` / `Order` /
`French` (accs), `Prov. of` / `Prov. des` (CACMA3-2), and EDDTAB16's whole
attribute table (`Geocode2`, `ProvName`, `CARName`, `CDName`, `CCSName`,
`GeoLevel`, `LowLvlName`, `CompleteName`). Nothing is interpreted.

**The numeric columns are surfaced too (2026-12-03):** `_Decimals` (65
dimensions) as `decimals` / `metadata$decimals`, `_Sort` (162) as `sort` / `geo_sort`, and the numeric `Order` (the accs
table's five dimensions, beside a `_Sort` it differs from on two) as `order` /
`geo_order` -- both kept where both exist -- `ivt_f2_dim_field_nums()`; 232 of 232 numeric columns
parse. Measured: the geography `_Decimals` is constant on all 51 tables that
have it and equals the least number of decimals at which every stored value is
exact on 51 of 51 tables (25 at 0, 21 at 1, 4 at 2, 1 at 3). No table
declares `_Decimals` on both its geography and a data dimension. `_Sort`
equals the member `ordinal` on 54 of 57 dimensions that have both; 21
dimensions have a non-identity `_Sort` and no ordinal.

**What the non-permutation `_Sort` columns say** (13 columns, measured
2026-12-03) -- **a rank of 0 on a `16 00` dimension is a slot that is not a member**:

| column | zeros | which members |
|--------|------:|---------------|
| the three Business-Register NAICS axes (CDNAIC3_LOC-1, PRVNAIC3_LOC-1, CDCSDNAIC3dec2006) | 1,262 of 1,366 | exactly the retained (used-but-not-live) slots; the 104 live slots are ranked 1..104 |
| CDCSDNAIC3dec2006 geography | 13 of 5,927 slots | the 13 slot holes; the 5,914 members are all ranked |
| Table-023 / -210 `Month`, Table-024 / -080 `Year` | 1 | the last (most recently appended) period |
| Table-051 `Year` | 34 of 35 | every period but the first |
| tb611996 `ANNUAL RATE` | 1 of 3 | ranks `2 0 1` |

Two others are not zeros: PROVSIC3june1997's industry axis ranks 97..418 --
the rank counts the 96 leading unwritten slots (members sit at slots 96..417),
with the last member ranked first -- and the accs geography `Order` repeats
its last rank (16, 16). `sort` stays verbatim; nothing is derived from it. It
is a second witness of the live declaration, not used as one. Corpus-wide
(822 declared dimensions): of 3,834 retained slots 3,833 are ranked 0, no unused slot has a rank,
and a LIVE member ranked 0 occurs only on the time axes above.

**Per-member `decimals` against the stored values** (13 data dimensions on
files under 60 MB; 2026-12-03): for 1,060 of 1,067 members the declared value
is exactly the least number of decimals at which every stored value of that
member is exact. The other 7 store ONE MORE decimal than declared (2006
custom-extract rates and averages, "Average number of persons per room") --
so `decimals` is a display precision, and rounding by it would lose data.

**Ledger movement of the geography step (same day):** `corpus-ledger.csv` 36
rows `strict_clean` FALSE → TRUE and two TRUE → FALSE (`93-337-X`, `93-338-X`:
geography read at slots `1..n` without a `Code` declaration — unchanged
values, now loud `canivt_geo_undeclared`) — **171 of 192 strict-clean**, no
`n_cells` change. The sweep tolerates `canivt_dqf_note_truncated` on a
strict-clean row (a statement about the source, raised on the default path
now that the default path reads `dqf_note`). `geo-snapshot.csv` regenerated:
72 light hashes change (the 18 reviewed content differences, the rest the
default path gaining the attribute columns); the `canivt_geo_datadim`,
`_bare_codes`, `_flow` and `_unparsed` warning classes are gone, leaving
`canivt_geo_undeclared` 6, `canivt_geo_custom` 5, `canivt_geo_by_name` 3
(the last removed 2026-12-04 with the name rule; the snapshot then moves on
30 rows: 28 tables to `n_geo` 0, EDDTAB16 and EMPLOY1 from 0 to 2,315 and 20;
six corpus-ledger rows become strict-clean, 187 of 193).

**Ledger movement of the live-declaration / slot-record step (same day):**
`corpus-ledger.csv` six rows `strict_clean` FALSE → TRUE (CDNAIC3_LOC-1,
CDCSDNAIC3dec2006, 00040200, 00040207, 93-337-X, 93-338-X) — **177 of 192
strict-clean**, no `n_cells` change. `complete-ledger.csv`: the three
Business-Register grids shrink to their declared members (CDNAIC3_LOC-1
4,718,164 → 359,216; PRVNAIC3_LOC-1 210,364 → 16,016; CDCSDNAIC3dec2006
89,059,102 → 6,765,616), stored cells and value sums unchanged — the 4.5 M
"published zeros" of the retained NAICS entries were never cells.
`status-ledger.csv` unchanged. `geo-snapshot.csv`: one content hash changes
(CDCSDNAIC3dec2006, 5,927 → 5,914 members); `canivt_geo_undeclared`,
`canivt_chunked_count` and `canivt_container_count` are gone from every row.

**Group `kind`, measured** (markers.md §E.1b): 1 = the group is the exact sum
of its members (33 dimensions, 8,192,106 cells, none failing); 9 = the group
member carries its own values (57 of 66 dimensions disagree with the sum).
Consistent on all 99 dimensions; not stated by the file, so not acted on.

**Declared groups against indentation, measured** (markers.md §E.1b): 71 of
the 99 group dimensions have no indentation (the group is the only hierarchy);
on the 28 that have both, 1,095 groups equal the indentation children, 235
list only the leading consecutive run of them (the three Census of
Agriculture geographies — the writer's list is incomplete there, and the
cells side with indentation), and 28 name members indentation cannot nest
(totals written at their components' level). Both stay surfaced; neither is
derived from the other.

**The one retained slot with a rank** (PRVNAIC1dec1998 SECTORS, slot 1368;
examined 2026-12-03) is a stale codebook record, not a member. The axis has
22 live slots — the 20 sectors at 1..20, `TOT` at 1363, `00` at 1364 — and
this one used-but-not-live slot: code `523998`, an English label ("523998 -
All Other Miscellaneous Financial"), **no French label**, `_Sort` 1083 where
the live ranks run 1..22. It is a six-digit industry on a two-digit axis, the
code appears in no other NAICS codebook of the corpus, and no stored cell
addresses the slot (the read raises no `canivt_slot_hole`). Every reading
agrees it was deleted from a larger industry list without its record being
cleared, so "retained ⇒ rank 0" is the writer's habit rather than a rule,
and the live bit stays the only member declaration. Nothing is open on it.

Still on the old paths, and why:

- **Business-Register NAICS axes** — closed 2026-12-03: `live` is the member
  list (104), the other 1,262 used slots are retained codebook entries with no
  cells. See the correction under "Sparse directories" above.
- **Dimensions without a parsable `Code` column** — closed 2026-12-03 for seven
  of eight: the slot record was misread (code length capped at 12, the group
  pointer read as one byte), not the files undeclared. The eighth,
  00040231 dim 3 `Date`, closed 2026-12-05: its 1-member time table is a
  zero-suppressed block whose one mask byte is padded to a u16; the reader took
  the block for flag bytes and saw no member (markers.md §E.1). **834 of 834
  dimensions now declare their members**, `canivt_labels_undeclared` fires on
  no corpus file, and the table is strict-clean.
- **Geography** moved to the dictionary the same day — see "Geography read"
  above.
- **Time dimensions** have no label column; their labels are generated from the
  time table's dates, as before.

## [x] The fallback count witnesses and label scans, removed (2026-12-04)

With member counts, slots and labels read from declarations, the recoveries
behind them were re-measured over the 193-file corpus (function reach and the
class of every warning raised, `read_ivt(missing = TRUE)` on each file):

- **833 of 834 dimensions declare their members** (`Code` column or time
  table). The one that did not, 00040231 dim 3 `Date`, was a misread time
  table (closed 2026-12-05): 834 of 834.
- **No count recovery supplied a value on any file**: `canivt_chunked_count`,
  `canivt_underdeclared_count`, `canivt_zero_count`, `canivt_container_count`
  and `canivt_deleted_slot` fired 0 times. Deleted: the declared-allocation
  witness, the chunk run (`ivt_f2_slot_chunked_count()` /
  `ivt_f2_slot_chunk_multiset()`), the chunk veto
  (`ivt_f2_dim_count_chunk_veto()` / `ivt_count_contradicted()`), the
  page-directory extension (`ivt_dir_outer_count()` /
  `ivt_f2_dim_count_container()`), the deleted-slot margin
  (`ivt_f2_dim_slot_expand()`), and the `02` generation's 256-chunk recovery.
  `ivt_f2_dim_count_reconcile()` is `ivt_f2_dim_slot_declared()` alone.
- **The whole-file label scans reached one dimension** — that same `Date` —
  and returned `"P"`, a scan hit no declaration backs. Deleted
  (`ivt_f2_dim_member_labels()`, `ivt_f2_marker_labels()`,
  `ivt_f2_varlist_members()`, `ivt_f2_is_ordinal()`); a dimension whose own
  directory yields no labels is reported without them, loudly
  (`canivt_labels_undeclared`). Its member ids and cells are unchanged.
- `ivt_f2_find_directory()` and its geographies-per-page helpers had no caller
  left in `R/`; the tests that used them read `ivt_page_dir()` directly.

Checked: every file's metadata is identical before and after except
00040231's (the dropped `"P"`); the three corpus ledgers pass unchanged. The
sections above that credit a lineage to one of these mechanisms record how the
table was first cracked — the mechanism is gone, the declaration it was
standing in for is what reads the table now.

The four helpers the same measurement showed unreached followed:
`ivt_f2_dim_dict_en_first()` / `ivt_f2_label_lang_fallback()` (two untagged
label runs on the positional path are reported in directory order, loud
`canivt_label_lang_undeclared`), `ivt_f2_02_schema_name()` and
`ivt_skip_is_lost_page()`. Metadata identical on all 193 files.

## [x] The sub-A outer stride is a directory TILING (2026-07-26)

> Superseded 2026-12-03: the stride is `2^bits` of the dimension record and the
> members are declared by the `Code` column; `R/suba.R` is deleted. Kept as the
> record of how the cluster was first read.


The type-00 sub-A cluster's outer directory stride is a non-declared physical
constant — **measured**, not derived. The old rule looked for a *progression* in
the populated entry indices, which silently assumes the run starts at window 0.
`SP_VB0LLW_PROVSIC4dec1997` lays 11 industry windows per province at entry slots
**3..13** of a 16-slot group, so the progression rule found nothing it could
confirm and the file was refused.

The backlog item asked whether a `16 00` slot table declares those live slots above
1. **It does not** — measured: no dimension in any file of this cluster has a `16
00` slot table at all (`ivt_f2_dim_slot_table()` returns NULL throughout). The
declaration does not exist, so the directory itself has to be the witness.

`ivt_f2_suba_dir_stride()` now measures the **tiling**: every geography occupies
`S` consecutive entry slots and writes the *same* window residues inside them. It
accepts the smallest `S` for which the populated entries fall into `geo_count`
groups with an identical residue set **and** nothing is populated beyond
`geo_count · S` — that last clause separating a real stride from a divisor of it.
A couple of wholly-empty groups are tolerated (suppression is whole-geography; a
geography with no cells writes no entries). It returns the window residues as well
as the stride, and those residues also gate the early return: a file may stride
exactly as the positional model does yet reach *further* than the model's window
enumeration, which is `PROVSIC4dec1997` — `ceil(1255/128) = 10` windows from slot 0
against the directory's 3..13. Reading only that prefix drops the top four windows
and the grand-total member.

The rule is strictly tighter than the one it replaces: it also corrects
`PROVSIC4-2` (reported 4, true 16) and `PRNAIC6dec2000` (reported 4, true 8).
Neither had produced a wrong verdict, because the reconciliation gate rejected the
garbage probes — but neither was being measured correctly.

A second shape was added alongside it, the **detached total**: the `Total` member
alone in window 0 with the detail run right-aligned to the top of the group, which
is how `PROVSIC2june1998` and two siblings lay out. All candidate placements remain
gated on exact reconciliation, so nothing is adopted on shape alone.

Four files onboarded, every previously-supported file in the cluster byte-identical
(whole cluster, 13 files, 12.6 s):

| table | shape | cells | validation |
|---|---|---|---|
| `SP_VB0LLW_PROVSIC4dec1997` | PROV/CAN 13 × SIC-4 1,255 × EMPCLASS 11 | 63,305 | 5 identities, **100 %** exact, maxdiff 0 (below) |
| `SP3_PAWNKX_PROVSIC4-2` | PROV/CAN 13 × SIC-4 1,255 × EMPCLASS 11 | 63,872 | 142/142 groups exact, maxdiff 0; **cross-file** vs `PROVSIC2june1998` |
| `SP3_PAWNKX_CACMA3-2` | CA/CMA × SIC-3 × EMPCLASS 11 | 152,628 | 1,539/1,539 groups exact, maxdiff 0 |
| `SP_1ODZAS_PROVSIC2june1998` | PROV/CAN 13 × SIC-2 77 × EMPCLASS 11 | 8,809 | 142/142 groups exact, maxdiff 0; **cross-file** (below) |

`PROVSIC4dec1997`'s five identities, all with zero residual:

| identity | comparisons | exact | maxdiff |
|---|---|---|---|
| industry `Total` == Σ detail (per geo × empclass) | 142 groups | 142 | 0 |
| `Canada` == Σ provinces (per industry × empclass) | 8,369 | 8,369 (100.000 %) | 0, zero one-sided cells |
| `Total` == `0` + `Total (excl. 0)` | 9,209 | 9,209 | 0 |
| `Total (excl. 0)` == Σ size classes | 9,075 | 9,075 | 0 |
| `Total` == `0` + Σ size classes | 9,209 | 9,209 | 0 |

The metadata corroborates the arithmetic independently: EMPCLASS reads `Total`,
`0`, `Total (excl. 0)`, …, `200-499`, `500 +` — exactly the structure the sums
imply — and PROV/CAN ends in `Canada`.

**The strongest check in the cluster is cross-file.** `PROVSIC4-2` and
`PROVSIC2june1998` come from different Borealis deposits, carry different
classifications (1,255 SIC-4 vs 77 SIC-2 members) and decode by different candidate
placements, yet report the identical grand total 7,945,034. Rolling the SIC-4 file
up by 2-digit SIC prefix reproduces the SIC-2 file **cell-for-cell: 8,667/8,667
exact, maxdiff 0, zero one-sided cells**. (`PROVSIC3-1` carries a different grand
total, 7,290,572, so it is a different reference period and is not expected to roll
up to either; it was already supported and its cell count is unchanged.)

**Industry labels stay PROVISIONAL** (`canivt_suba_labels`, loud). Reconciliation
validates sums, not the code → member assignment — a uniform relabel leaves every
sum unchanged. Manual evidence gathered here goes beyond what reconciliation can
do: in SIC only leaf codes carry establishments, and at shift 0 **855/855**
populated members are leaves, where shifts −2/−1/+1/+2 scatter 272–318 members onto
aggregate codes. (Two members first flagged as aggregate-coded turned out to be
genuine leaves whose codes end in 0 — `4010 Residential Building and Development`,
`010 - Other Agricultural Industries, N.E.C.`) This is validation evidence only;
the parser does not run it, so the loud provisional flag stays.

`ivt_f2_suba_dir_stride()` is unit-tested on synthetic directories
(`test-suba.R`) covering the blank-led run, the resumes-past-extent rejection,
empty-geography tolerance, ragged residues, the blank-page stubs and the
single-outer-member decline.

## [x] Blank pages and SPARSE industry slots — the last guard closed (2026-07-26)

> Superseded 2026-12-03 / 12-04: the functions named in this section are
> gone — the page directory, the member counts and the slots are declared reads
> ("The declared container", below). Kept as the record of the measurement.

`SP_FPBMMO_PRVNAIC1dec1998` (Business Register, provincial NAICS-1, December 1998)
was the corpus's last `supported = FALSE` row. **Onboarded at 2,814 cells**; the
refusal ledger is now empty, with no gate relaxed to get there. Two independent
facts had kept it out.

**1. A written page with no present bits is not a witness.** Three of the thirteen
provinces (5, 6 and 12) write an *extra* directory entry at window slot 8 whose
page is a stub: size 260 = the 4-byte marker + the 256-byte presence record + no
values, presence popcount **0**. Counted, it gives those three groups the residue
set `{0, 8, 10}` against the other ten's `{0, 10}` — ragged, so no stride confirms
and the file is refused. But a page with zero present bits carries no cells, so it
cannot say anything about where the members sit: it is the same absence as an
unwritten entry slot, one level down (the sparse-directory model). `ivt_f2_page_blank()`
counts such entries out of the measurement, and the tiling is then the plain
`{0, 10}` at stride 16 that every province shares. Blast radius across the cluster
is two other blank windows (`PROVSIC2june1998` and `CACMA3-2`, both at slot 13);
dropping them moves neither verdict nor one cell.

**2. The members do not form a contiguous run at all.** Every placement the
chunked case enumerates is an `(offset, length)` pair plus a total. This file's 20
NAICS sectors sit at slots 1..20 and then `Total` and `00 - Not Classified` sit
alone in window 10, at slots **1363 and 1364** — a 1,342-slot gap. Nor can its
members be *counted* by the code scan: three of the twenty sectors are coded as
NAICS **ranges** (`31-33`, `44-45`, `48-49`), which are not numeric tokens, so
`ivt_f2_suba_industry_codes()` reports 19 of 22 (and picks up a stray 6-digit leaf).

The file states the answer twice instead, and the new **sparse-slot** case takes it
only when both witnesses agree:

| witness | reading |
|---|---|
| codebook bilingual member arrays (`ivt_f2_suba_member_arrays()`) | `[20 EN][20 FR]` + `[3 EN][2 FR]` → pairs agree on **22** |
| occupied slots under the measured stride | `{1..20, 1363, 1364}` → **22** |

The English-only third record of the second chunk (an orphan 6-digit NAICS leaf the
writer left behind) is discarded by the pairing rule — a bilingual codebook is
trusted only as far as its two copies agree. With the counts equal the members
simply *are* the occupied slots in ascending order; there is no offset and no
alignment left to guess. Language assignment is structural
(`ivt_f2_dim_dict_en_first()` reads the dictionary's field order), so the file
yields EN **and** FR member labels.

The gate is correspondingly stricter than the chunked one: **exactly one** slot
must equal the sum of all the others over every geography × employment-size group,
and its codebook label must be the one the codebook calls the total. That second
clause is the only LABEL check anywhere in `suba.R` — a shifted assignment would
put a sector's name on the reconciling slot — so it is required, not preferred.
Here slot 1363 is the unique solution and its label is `Total`.

All four of the file's aggregate identities are exact over every cell:

| identity | comparisons | exact | maxdiff |
|---|---|---|---|
| sector `Total` == Σ other 21 (per prov × empclass) | 143 groups | 143 | 0 |
| `Canada` == Σ 12 provinces (per sector × empclass) | 235 groups | 235 | 0 |
| `Total (A)` == `Indeterminate (B)` + `Subtotal (A − B)` | 286 | 286 | 0 |
| `Subtotal (A − B)` == Σ 8 size classes | 286 | 286 | 0 |

**Cross-file corroboration** against `SP_XWJR2W_PRSIC1dec1999`, which shares the
universe but decodes by an entirely different path (it never engages `suba.R`):
one year apart, every province moves by a plausible growth rate and Canada goes
1,795,130 → 1,996,322 establishments. The 1999 file carries a fourteenth
geography, **Nunavut** — created April 1999, so absent from the 1998 file exactly
as it should be — and NWT splits accordingly (3,065 → 2,558 + 652).

| province | Dec 1998 (NAICS) | Dec 1999 (SIC) |
|---|--:|--:|
| Newfoundland | 23,280 | 24,976 |
| Prince Edward Island | 9,389 | 10,104 |
| Québec | 428,773 | 470,373 |
| Ontario | 607,573 | 684,913 |
| British Columbia | 261,488 | 288,478 |
| Yukon | 2,566 | 2,762 |
| **Canada** | **1,795,130** | **1,996,322** |

Labels stay PROVISIONAL for the same reason as the rest of the cluster
(`canivt_suba_labels`, loud): the total member's label is verified by the gate, the
other 21 are the standard storage-order assignment.

## Summary

For the reference tables (98-10-0241, 98-10-0023, 1003011) ~100 % of
information-bearing bytes are identified, and the data plus all
geography/dimension/footnote metadata decode exactly in **both languages**. What
is left is field MEANING, not unread regions (each listed under `[?]` / `[~]`
above): bit 0 of the table record's first tag, its bytes 24–27, and the dimension record's bytes 10–11. (The "dense value arrays' per-member bitstream coding" once
listed here was zero-suppressed text chunks, read by slot since 2026-12-03.)

The unified decoder handles arbitrary-dimension tables and spans **1981–2021
census vintages** plus the non-census survey/Business-Register generations listed
above. Footnote scope is complete across the corpus; geography names are complete
(every member of every supported table gets a non-NA `geo_name`, including the
17,163 flow members of 99-012-X2011032).

## CBP2009DA (2026-12-05)

Canadian Business Patterns, December 2009 (`Dec09DA.ivt`): Geography (45,272
dissemination areas) x employment size range (11) x 6-digit NAICS (929), int
counts, 4,031,474 stored cells, strict-clean, no fallback. Long listed as a
corrupt download; nothing in the parser was changed to read it. No published
CSV exists for this product, so the validation is the file's own identities
and its neighbours:

- size `Total (A)` == `Indeterminate (B)` + `Subtotal (A - B)`, and `Subtotal`
  == the sum of the eight size classes: 1,397,934 geography x industry groups,
  0 failing;
- industry `Total` == the sum of the 928 industries: 281,744 geography x size
  groups, 0 failing;
- Canada, all industries: 2,336,808 establishments, between December 2008
  (2,314,563) and December 2010 (2,385,996), every size class likewise;
- dissemination-area totals correlate 0.990 with December 2010 over the 44,893
  areas the two share (0.910 with 2008, which is on the previous census's
  areas); national industry totals 0.999 / 0.991.

Ledger rows: corpus, status (159,306 pages without a tail, like its
neighbours), complete (grid 462,634,568) and the geography snapshot.

## The three declared reads behind eight fallbacks (2026-12-05)

Nine tables were not strict-clean. Each fallback was traced to what the file
declares about the members involved; three of the four turned out to be reads
the file backs, and are quiet now. **193 of 194 strict-clean.**

- **Aggregate geography with no name column** (98100659 / 98100660 / 98100662,
  member 26, "Canada outside Quebec and New Brunswick"). The member has a
  `Code` and the two label columns the name records name; every attribute
  column is empty at its slot. `geo_name` is the declared label where the
  member has nothing else (`ivt_f2_geo_fill_label()`). A member that has
  attributes but no name stays loud (`canivt_geo_name_from_label`, 0
  corpus-wide). Output unchanged.
- **Note column no name record names** (CMHC2016_movers_T1 / _T2,
  EO2654_2011_Van, SP3_GPVU3L_00060221; 8 dimensions). Measured over the
  corpus: where a record names a note column it is `_Description` for English
  and `_ItemNotes2` for French on 260 of 260 dimensions. The column is read by
  its field name; its language is the one declared language without a note
  column (00060221), else not declared. **Output changed:** the 4 + 4 + 65
  member notes of the three English-only extracts have `language = NA`
  instead of `"fr"`. A description in such a column has no output column and
  is loud (`canivt_description_language`, 0 corpus-wide).
- **Code inside a custom label** (ord-08035_ct1_2021, members 84 and 314). The
  name is the label less its tokens, and the tokens are declared: the label
  contains `(<GEO_UID>)` and the flag that trails it equals the member's
  `DQ QD` value. Quiet where both hold, loud otherwise
  (`canivt_geo_name_subtracted`, 0 corpus-wide). **Output changed:** the two
  members' `tnr_short_form` is the rate their label states (5.9, 3.4) instead
  of NA, as on the other 789 members; geography snapshot row updated.
- **Still loud, by design:** SP_ORYADY_PRSIC2june2001 writes 11 values at
  industry slot 79, one past the 78 the `Code` column declares
  (`canivt_undeclared_slot`). They equal the declared Total row for Canada
  value for value, and Total equals the sum of the 77 industries on all 154
  groups without them — but nothing in the file says so, so they are dropped
  and counted.

## Files from outside the corpus: three limits and a language (2026-12-06)

The first tables not written by Statistics Canada (JODI's world oil database,
English / Spanish) and seven Statistics Canada extracts republished on
Alberta's open-data portal, most of them cut down and saved again in the
Beyond 20/20 browser. Nine ledger rows; **201 of 203 strict-clean** (the new
exception is `AB_lfs_employees_2016`: two member descriptions in a note
column whose language no record declares, `canivt_description_language`).
The 194 earlier rows are unchanged in all four fixtures.

| what the corpus never showed | tables | now |
|---|---|---|
| a page-directory entry with more than 256 bytes between used and allocated size (a page rewritten shorter keeps its block; up to 6,736 bytes) — read as an UNWRITTEN entry, so the page's cells vanished with no warning | `AB_dec2018_est_csd` (1,766 entries), `AB_dec17_canprov_est` (28), `AB_est_5csds` (106), `AB_est_esr_canada_2016` (2) | any `used ≤ allocated` is an entry; a written entry that still fails is counted and reported, `canivt_dir_entry_rejected` (0 corpus-wide) |
| head code `b3 = 0x0f` (224-byte index) | the two JODI tables (1,006 and 1,226 pages) — skipped loudly before | in `ivt_f2_marker_b3`; every one of the 19,500 status pages reads, 0 unreadable |
| a page directory that OPENS with thousands of unwritten entries (first written entry at 8,192) — the pre-flight sampled the first 4,096 slots and refused | `AB_dec2018_est_csd` | the pre-flight samples written entries |
| an outer stride above 65,536 — the span check walked back at most 65,535 entries from the top and refused | `AB_lfs_employees_2016` (nine dimensions, directory of 1,048,576) | the walk is over written entries, unbounded |
| a language id other than 1 / 2 | the two JODI tables (1 and 6: English, Spanish) — Spanish text was reported under `_fr` names | `metadata$languages`; names and the `language` argument follow the declared code (`_es`) |

Validation, with no published CSV for the Alberta extracts:

- **JODI** against JODI's own yearly CSVs: for 2015, 77,900 (primary) and
  294,407 (secondary) values compared, every difference in Peru; for 2024 the
  differences sit in five countries. The CSVs are a year older than the
  `.ivt`, so these read as revisions. Every `x` and `..` cell agrees.
- **`AB_dec2018_est_csd`**: 126,816 stored cells (77,563 before); the size
  ranges sum to their total on 45,178 of 45,178 coordinates.
  `AB_dec17_canprov_est`: 59,727 (56,155 before, silently).
  `AB_est_esr_canada_2016`: 11,064 (11,026 before, silently).
  `AB_Jun15_Est_CSD_NAICS6`: totals reconcile on 852,227 of 852,227.
- `canivt_status_unreadable` under `missing = TRUE` on the six Business
  Register extracts is the existing report for pages with no status tail
  (`no_tail_pages` in the status ledger), as on the Canadian Business
  Patterns tables.
