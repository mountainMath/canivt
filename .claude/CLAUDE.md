# CLAUDE.md — canivt

**canivt** decodes `.ivt` data tables (the format of the Beyond 20/20 table
browser; StatCan is the main publisher) into tidy data, Parquet (the faithful
export) or a zip archive of CSV files, with their metadata (dimension members,
geographic identifiers/DGUIDs, footnotes). Finding and downloading StatCan /
Borealis tables is a convenience on top. **The package is a decoder of the
file format, not a replacement for the product: user-facing text leads with
"`.ivt`" and names Beyond 20/20 at most once, as where the format comes
from.**

**Parsing must be driven by metadata and markers found in the file itself.**
External ground truth (2021 CSVs, the web viewer) is for *validation only* —
never a hidden hard-coded parsing path. Parsers must generalize to files the
test suite has not seen, and warn loudly on every fallback.

## Companion docs (`inst/notes/`)

| doc | role |
|-----|------|
| [`ivt-format.md`](../inst/notes/ivt-format.md) | authoritative byte-format reference. **Read before changing the parser.** (User-facing copy: `vignettes/ivt-format.Rmd`.) |
| [`markers.md`](../inst/notes/markers.md) | terse byte-marker catalog. Self-checked by `test-markers.R`. **Update in the same commit as the recognizer.** |
| [`code-map.md`](../inst/notes/code-map.md) | what every file in `R/` does, in full. **Read the relevant row before editing a file.** |
| [`coverage.md`](../inst/notes/coverage.md) | living completeness tracker + measured byte coverage. **Update when a gap opens or closes.** |
| [`decode-history.md`](../inst/notes/decode-history.md) | narrative changelog: how each table was cracked, per-table validation records, invariant derivations. Consult for the *why*. |
| [`testing.md`](../inst/notes/testing.md) | dev workflow: sample files, the three corpus ledgers, the parallel suite. |
| [`refactor-plan.md`](../inst/notes/refactor-plan.md) | what the consolidation removed and kept (nothing open; the 2026-07 plan is archived in `decode-history.md`). |
| [`onboarding-backlog.md`](../inst/notes/onboarding-backlog.md) | the repeatable per-table onboarding recipe. |

## What works today

**Every `.ivt` in the corpus decodes**, and **the refusal ledger is empty**
(2026-07-26) — all 203 rows `supported = TRUE`, with no gate relaxed to get
there. One descriptor-driven, name/type-agnostic decoder (`decode.R`) plus one
shared metadata path (`ivt_f2_metadata()`) handle every vintage: 1981–2021
census and profiles, 2001/2006 F-series, 2016 `98-400-X` crosstabs, custom
cro/ord extracts, Canadian Business Patterns, the `02 00 20 00` survey
generation (byte 0 == `0x02`), and — since 2026-12-06 — the first files from
outside StatCan's own releases: the JODI world oil database (English /
Spanish) and extracts re-saved by Alberta's open-data portal, which lifted
three limits fitted to never-edited files (`coverage.md`, "Files from
outside the corpus"). **A table has a geography only where a
dimension declares one** — 65 of 203 do not (`ivt_f2_geo_dim_index()` returns
0, no `geo` column, the regional dimension is a data dimension). Whole-file pure-R decode
of the 7.5 M-cell reference table: ~3 s (~6.5 s completed to its 39.2 M
published rows). Per-table validation records: `decode-history.md`; what is and
isn't decoded: `coverage.md`.

The historical "family 1 / family 2" split is **not two formats** — it is one
power-of-two-nested positional layout differing only in *which* dimension
straddles the 2048-bit page boundary. `read_ivt()` auto-detects via
`ivt_family()`; `family` only tags provenance.

Key semantics:

- **`read_ivt()` returns the PUBLISHED TABLE, not the store** (`complete = TRUE`
  by default): one row per real grid coordinate, published zeros written out,
  flagged cells carrying `value = NA` + `symbol`/`status` factors. The rule is
  derived from the file's own bytes — *absent ⇒ published zero unless the page's
  cell-status block says otherwise* — never from a published CSV. A page whose
  tail cannot be read publishes its absences as zeros **and counts them**
  (`canivt_absent_unclassified`). `complete = FALSE` restores the store-only
  output; completion is refused above `getOption("canivt.max_cells", 1e8)` grid
  cells.
- **The store keeps only non-zero cells**, so an absent cell is *either* a zero
  or a missing value, and the page's **cell-status block** is the only thing
  separating them. **"Absent ⇒ zero" is FALSE in every vintage**; it merely looks
  true on tables that publish no missings.
- **The cell-status tail IS decoded**, opt-in: `read_ivt(missing = TRUE)` →
  `x$missing`. Both forms (`0x8` 1-bit absent mask, `0xa` reason-code array) come
  from one storage rule, and **what the codes MEAN is declared by the FILE** —
  header slot `@698` holds the table's own status legend (`ivt_f2_status_legend()`);
  seven distinct, mutually offset legends over the corpus, so a fixed table
  mislabels most of it. A code the legend does not name is counted, never
  translated. Tail words the index addresses PAST the mask restate it
  (`stale_words`) and never move a status bit. See `status.R` in `code-map.md`, and `ivt-format.md`, "The
  cell-status block".
- **Geography is a dimension like any other, read from its field dictionary**
  (`geography.R`, `ivt_f2_geo_dict()`): the dictionary names every attribute
  column, the `Code` column says which record is which member. One reader for
  all 135 geography-bearing tables; `metadata$geographies` packs every declared
  per-member column (bilingual labels, `geo_uid`, level/type, geocodes,
  `dqf_code`, `dqf_note`, `tnr_short_form`, and `geo_label_unof` — the
  "unofficial language" label, verbatim, content varies by product; all-NA
  columns dropped) on the
  DEFAULT path. **No declared text column is dropped**: the name vocabulary
  only names columns; a French copy is `<column>_fr`, an unrecognised column
  is passed through as `geo_<slug of its field name>`, and only a value-for-value
  duplicate of a surfaced column is left out. The dictionary's numeric columns
  are surfaced as well (`ivt_f2_dim_field_nums()`): `_Decimals` → member
  `decimals` and, from the geography axis where it is one value, the table's
  cell precision `metadata$decimals` (else the table record's decimals
  word, where set); `_Sort` → `sort` / `geo_sort`, `Order` → `order` / `geo_order`. A DATA
  dimension's text columns beside its labels (classification codes, units of
  measure, CANSIM ids) are passed through the same way, as
  `metadata$dimensions[[k]]$attributes` and `attr_<name>` in `ivt_members()`
  (`ivt_f2_dim_field_attrs()`). Neither
  ever rounds or reorders a value.
  **A declared column always wins over a token parsed from a label**; the
  split of a combined display label (`"name (code) type flag"`) is checked
  against the member's declared identifier (identifier column, else `Code`),
  and a code no column declares is loud (`canivt_geo_label_code`). A dictionary that does not parse yields NO geography, loudly
  (`canivt_geo_dict_declined`) — there is no second reader.

## Code map (`R/`) — full detail in [`code-map.md`](../inst/notes/code-map.md)

| file | one line |
|------|----------|
| `utils-bytes.R` | low-level readers; **all offsets 0-based** |
| `options.R` | `ivt_options()` — the readers' one `options` argument (`quieted_bit`, `max_cells`, `chunk_cells`, `strict`); `ivt_local_options()` applies it per call |
| `lang.R` | which language is which: the readers hold two SLOTS (`en` / `fr` = the first / second DECLARED language); `metadata$languages` names them, `ivt_lang_declare()` / `ivt_lang_slots()` rename between slot names and declared codes (`title_es`, `members_es`). Internals take slots; every exported function renames at entry and declares what it returns |
| `fallback.R` | `ivt_fallback()` — every heuristic raises a classed `canivt_fallback`; `canivt.strict` upgrades to error; `ivt_quietly()` for probes |
| `slots.R` | **the header slot table** (`@544`, 32 × 14 B): every block directory the file declares — `ivt_slot_dir()`, and `ivt_page_dir()` (slot 1, base + entry count). The header's other table (`@32`) is the writer's free list — never read by the package |
| `container.R` | `ivt_idx0()` / `ivt_dir_n()` — the declared page directory's base and length |
| `decode.R` | **the unified cell decoder**: `ivt_layout()` + `ivt_decode()` |
| `container-f2.R` | the page-marker byte model + `ivt_dir_entry()` (one 8-byte directory entry, `[u32 off][u16 used][u16 allocated]`) |
| `decode-f2.R` | presence-bitmap primitives; the grid carries its bit addressing precomputed |
| `status.R` | the page cell-status tail + the `@698` reason-code legend |
| `complete.R` | the published table: grid fold, code → `symbol`/`status` factors |
| `records.R` | zero-suppressed fixed-width records (every `81 01` / `81 02` master-directory block): the title block, the 82-byte dimension records — **the primary descriptor read** — and **the language table** (`ivt_f2_languages()`), which declares each language's title block and text entries |
| `fields.R` | **the dimension field dictionary** (a dimension directory is a column store): `ivt_f2_dim_code_slots()` — the `Code` column, **the member declaration** — `ivt_f2_dim_field_labels()` — labels addressed by slot — and `ivt_f2_dim_groups()` — the declared member groups |
| `dimdir.R` | bilingual labels, dimension names, the `@824` header slot table, count reconcile |
| `geography.R` | **geography from the dimension's field dictionary**: `ivt_f2_dim_field_table()` (every text column by slot), `ivt_f2_geo_dict()` — the only geography reader |
| `codebook-f2.R` | the descriptor (records block, or the `02` generation's codebook), slot/time declarations, combined-label parsing helpers, slugs, the detection gate |
| `read-f2.R` | unified metadata + tidy, dimensions, footnotes |
| `read.R` | public `read_ivt()` / `ivt_metadata()` / `ivt_tidy()`, family detector + support gate; `print.ivt_metadata()` — a summary of a file without decoding a cell |
| `net.R` | the one network transport: `ivt_fetch_file()` / `ivt_fetch_html()` / `ivt_fetch_final_url()` — through `safeconduct` when installed (www12 is behind a Cloudflare browser check that a cleared browser passes ONCE per browser; page reads AND file downloads there get a fresh browser per request, retried on a 403/429, `ivt_read_page()`; needs safeconduct ≥ 0.1.1, whose read spills a body over 16 MB to a download; older hangs above ~24 MB), base R otherwise; failures are `canivt_offline`, a warning + `NULL` at every exported entry point, carrying the server's own status and message where it answered (`ivt_server_answer()`, through `curl`) and safeconduct's install advice where no Chrome can be opened (`ivt_transport_abort()`) |
| `stream.R` | chunked conversion — the published grid written a slice at a time |
| `collect.R` | `ivt_members()` / `collect_ivt()` factor levels + the `_missing` sidecar resolver |
| `write.R` | `ivt_write_parquet()/_csv()/_metadata()`; a `.csv` / `.csv.gz` path writes the bare tidy table (gzipped by default), anything else the bundle; label indentation → hierarchy; `ivt_unique_labels()` — written labels are unique per dimension (ancestor path, then member id) unless `unique_labels = FALSE` (`ivt_written_labels()`) |
| `bundle.R` | **the CSV bundle** (`ivt_write_csv()` to a `.zip`, the default): `data.csv` (the Parquet's table, geography reduced to id + identifier + name), the metadata CSVs, `columns.csv`, a generated `README.txt`; `IVT_BUNDLE_LAYOUT` |
| `parquet.R` | **the single-file Parquet layout**: ids beside labels, geography attributes as columns, all other metadata (canivt version, layout number, source of the `.ivt`, members in both languages, footnotes, geography dictionaries) as plain JSON key-value metadata; `ivt_parquet_metadata()` / `ivt_parquet_geography()` / `ivt_coordinate()` read it back. A geography column leaves the data only where the table's own values make it a function of one that stays. Rows are written **geography-major, then data dimensions in descriptor order with any of more than 255 members outermost** (no geography → as decoded; a streamed file whose chunks are out of geography order is re-sorted by a second pass, `ivt_parquet_resort()` in `stream.R`), zstd level 9, integer id columns plain-encoded, statistics only on `geo_id`, geography uid / name, labels and values |
| `get.R` | `get_statcan_ivt()` — resolve → download → decode → cache Parquet → Arrow connection |
| `ground-truth.R` | internal B20/20 viewer scraper for validation fixtures |

## Key invariants (don't regress)

The *rules*; the measurements and original bugs behind them are in
[`decode-history.md`](../inst/notes/decode-history.md) ("Invariant derivations")
and [`coverage.md`](../inst/notes/coverage.md).

### Geometry

- **There is ONE decode pattern** (`decode.R`) — nest every dimension
  power-of-two-positionally, data dims innermost (descriptor order, last
  fastest), geography outermost. Each page carries a fixed **2048-bit (256-byte)
  presence record**; the same nesting describes the in-page bits **and** the
  8-byte directory entries. **Exactly one dimension straddles** the 2048-bit
  boundary: its in-page part (`ipc = floor(2048/inner_block)`) stays in the
  bitmap, the rest becomes `window_count = ceil(count/ipc)` directory-paged
  windows. The "family" is just *which* dimension straddles
  (`ivt_layout()$geo_in_page`). The walk never asks which dimension is geography.
- **All nesting geometry — presence-bit AND directory strides — pads each
  dimension to `2^bits`**, the coordinate width in the low u16 of its 82-byte
  record's type word (`ivt_f2_dim_bits()`; identical layouts on 192/192). The
  `16 00` allocation (`ivt_f2_dim_slot_alloc()`), then `nextpow2(extent)`, are
  the fallbacks for a file with no records block or a width that cannot hold
  the members.
- Presence bytes are **pair-swapped** (`bitwXor(i, 1)`) and read **MSB-first**;
  the value stream is **not** swapped.
- **Value run start** = `4 + presence_len + trailer(b2) + 32·(b3 − 8)`
  (`ivt_value_trailer()`). Unknown markers **abort**
  (`canivt_unknown_marker`); valid entries pointing at them are skipped loudly
  (`canivt_skipped_pages`). **A page-directory entry is `[off][used]
  [allocated]`, `used ≤ allocated` with ANY slack** (a page rewritten shorter
  keeps its block — up to 6,736 bytes on re-saved extracts); a WRITTEN entry
  that fails is never an absence — it is counted and loud
  (`canivt_dir_entry_rejected`). Every page is extent-checked against its directory
  entry's u16 size, with **equality only when `b2 == 0` and `b3 == 08`**
  (`canivt_page_overrun`). Decoding stays presence-authoritative, so a tail never
  affects it.
- **The pre-value region is not padding — it is the tail's INDEX** (`status.R`):
  the whole `trailer + head` span is a bitmap, one bit per value-width word of
  the trailing cell-status block. Gate `popcount(index)·width == tail length`.
  Read only under `missing = TRUE`; it can never move a value.
- The marker's **low nibble is the value-width code** (`0x8`→float64,
  `0x4`→int32, `0x2`→int16); the high nibble selects the page's trailing
  cell-status block (`0x8` bare mask, `0xa` reason-code array — `0xa` **is** a
  suppression-bearing flag). A **zero high nibble is the DENSE page variant**
  (1991 profiles): bytes 3–4 are a u16 value COUNT, exact fit
  `4 + count·width == size` (`ivt_decode_page_dense()`).
- Directory entries are in **geography member-id order**; geos-per-page is
  **computed** (`geo_count / n_pages`), never assumed. Member id columns in
  `cells` are **1-based** (match StatCan Member IDs), as is the CSV ground
  truth's `Coordinate`.
- **The page directory is DECLARED**: `@544` is a table of 32 slot records
  `[u32 ptr][u32 alloc][u32 n][u16 chunked]` (`slots.R`), slot 1 is the page
  directory, and its `n` bounds every walk. `alloc == max(2, nextpow2(n))` and
  `chunked == (n > 4096)` are the gate; a slot failing them is a refusal — never
  re-anchor by validating page markers or scanning. (`@558` read as a u16 was
  the low half of slot 1's pointer.) The page-directory base floor is **1024**.
- **The header's first table (`@32`, 64 × 8 B) is the writer's FREE LIST** —
  blocks no directory refers to any more. **Never read a block through it.**
  `@32` / `@40` / `@48` were once a "descriptor pointer" and "title pointers";
  they only looked right on files never edited after their first write. The
  descriptor (entry 1), the table record (entry 2), the title blocks and the
  identity / notes blobs are all **master-directory** entries.

### Slots, counts and sparse directories

- **The bitmap addresses members by SLOT, and slots can have holes.** A dimension
  declares them in the **`Code` column of its field dictionary** (`fields.R`,
  markers.md §E.0): the column's chunks are `81 02 <alloc> 16 00` slot tables
  (22-bit per-slot records — live bit, unary code length over bits 1..17,
  bits 18–19 the zero-suppression mask of a u16 group pointer; ≤ 1024 slots
  each — §E.1a; an EMPTY chunk is valid)
  or it is one `81 02 <alloc> 08 00` time-series table (§E.1) — never both.
  `ivt_f2_dim_slot_declared()` adopts the live slots of ALL chunks as count and
  slot positions **quietly** (a declaration is not a fallback), on every
  descriptor path including the `02` generation's, gated on the codes each chunk
  predicts consuming its code array byte-exactly (`codes_ok`). **Live slots are
  the members.** A used-but-not-live slot is a RETAINED codebook entry (code
  and label kept, `_Sort` rank 0, no cell addresses it — the Business-Register
  NAICS axes: 104 members, 1,262 retained); it is never a reason to size the
  dimension by another witness (`slot_used` only tells the codebook readers
  which records to drop);
  `ivt_f2_dim_time_declared()` supplies the same from the time table, gated on
  every populated slot resolving to a plausible date. **There is no fallback
  where neither parses**: the dimension keeps its record's count at slots
  `1..n` (no corpus dimension). Extents drive the geometry,
  `ivt_f2_cell_grid(pos=)` maps bits to slots, and a value at a deleted slot
  warns `canivt_slot_hole`.
- **Member labels are read BY SLOT from the dictionary's text columns**
  (`ivt_f2_dim_field_labels()`): a text chunk is `[u16 n_slots]` + one
  `[len][text][00]` record per slot, plain (`01 01`) or zero-suppressed
  (`81 01` — the old "bit-headed dense array"); the label column of each
  language is the one its NAME RECORD names (`ivt_f2_name_pointers()`,
  records.R — bytes 18–19, a dictionary field number; 0 = the `Code` column,
  no label column; both languages naming one column = one label). The `lang`
  tag is only the fallback without name records; the untagged
  "dictionary order" rule was removed 2026-12-04. Needs `dim$declared`.
  The positional member-array read (`ivt_f2_dim_dir_label1()`) is the fallback,
  for a dimension whose label read declines; geography has its own dictionary
  read (`geography.R`).
- **The declared slot map also addresses the CODEBOOK member arrays**, not only
  the presence bitmap: a label array may be written one record per allocated
  slot, so an interior hole defeats the trailing-NA trim.
  `ivt_f2_dir_member_arrays(slots=)` accepts `v[slots]` only when
  `which(!is.na(v))` is *exactly* the declared slots.
- **Member GROUPS are declared** (`fields.R`, `ivt_f2_dim_groups()`): the slot
  record's u16 points at a zero-suppressed block `[u16 kind][u32 own slot]
  [u32 n][n × u32 member slot]` (0-based slots) listing the members a member is
  made of — 99 dimensions / 42 tables. It is not a tree (a member may sit in
  several groups), so it is surfaced as `metadata$dimensions[[k]]$groups`
  beside, not instead of, the indentation-derived `parent_id` / `depth`. Any
  gate failure declines the dimension loudly (`canivt_groups_declined`).
- **Every descriptor path reconciles** (`ivt_f2_dim_count_reconcile()`) —
  skipping it drops `$slots` for any dimension whose `Code` column declares
  live slots above 1.
- **The count is the declaration, and nothing second-guesses it.** A
  dimension's members are the live slots of its `Code` column (or time table);
  where neither parses, the count is the 82-byte record's. The four fallback
  "count witnesses" (declared allocation, chunk run, page-directory extension,
  chunk veto) and the deleted-slot margin (`ivt_f2_dim_slot_expand()`) were
  deleted 2026-12-04: measured over 193 files, none supplied a value. Do not
  re-grow a count recovery — a count that disagrees with the pages means the
  declaration was misread; find it. (On the `02` generation the first read is the codebook member array's
  length; the `Code` column overrides it where it parses.)
- **A "sparse" directory is a correct directory read against a wrong count.**
  Outer levels pad to `nextpow2()` and an unwritten window is a zero entry — the
  same absence as a suppressed geography. **The stride witnesses the count**
  (16 entry slots per outer member declares an 11-window dimension). A directory BASE may likewise open with
  unwritten entries (96 on Table-080) — the declared base is still the base.
- **A written page whose presence record is all zero is an ABSENCE, not a
  witness** — the same absence as an unwritten entry
  slot, one level down, and it must be counted out of any stride measurement.
- **Member labels have no content scan behind them.** Where the dictionary
  read and the positional member-array read both decline, the dimension is
  reported without labels, loudly (`canivt_labels_undeclared`; no corpus
  dimension). The doubled-name marker scan, the ordinal-delimited scan and the
  "Variable List" text match were deleted 2026-12-04.

### Descriptor and dimension identity

- **The `81 01` / `81 02` master-directory blocks are ZERO-SUPPRESSED fixed-width
  records** (`records.R`): a mask with one bit per record byte (pair-swapped,
  MSB-first, like a presence bitmap) followed by the non-zero bytes only. Gate:
  padding bits zero, no stored zero, block ends where its directory entry ends.
  Read them through `ivt_zs_block()`, never as text — "doubled names", "u8 vs
  u16 counts" and "a missing `01` separator" were all this storage seen without
  its mask.
- **`ivt_f2_descriptor()` reads the 82-byte dimension RECORDS block first**
  (`[u32 count][u16 bits][u16 class][u16 label field][u16][short name 16][description 50][u32 text entry]`),
  quietly, on an exact fit. `name` is the description when the short name is a
  leading copy of it, otherwise the short name. On the `02` generation the
  record count can exceed the member count, so the codebook stays the count
  source there and the records supply names only.
- **There is no byte-walk fallback.** The doubled-name walk (truncated first
  copies, the INVERTED layout, PROSE-BLEED names), the rebuild from the `@824`
  slot table and the by-name count oracle were deleted 2026-12-03: 0 of 192
  corpus files reached them. A file with no records block and no `02`-generation
  codebook descriptor has no descriptor and is refused — do not re-grow a
  content-driven recovery; find the declaration. The type is a
  storage/classification tag, **not** dimension identity. The header **`n_dim`
  field is unreliable** — gate on `length(d$dims)`.
- **The title is the title block's field, not text after a literal**: the
  signature is `FACET0<digit>` (a revision digit), and `metadata$title_en` /
  `title_fr` fall back to the block where the identity text has none.
- **The second language is whichever the file declares, not French.** The
  language table's id is 1 (English) / 2 (French) on StatCan files, 1 / 6
  (Spanish) on the JODI oil tables. Internals keep two slots; user-facing
  names follow the declared code (`lang.R`). More than two languages are
  declined. Never write a new `_fr` name into returned metadata without
  passing it through `ivt_lang_declare()`.
- **Which title block and which text is which language's is DECLARED** by the
  language table (master-directory entry 7, `ivt_f2_languages()`): one 32-byte
  record per language naming its title block and its notes / identity texts.
  Titles, identity and table-scope footnotes are read only through it — never
  "first block English, second French", never a French-content score, never
  a regex over the file head (all three removed 2026-12-04). The same holds
  for a LEGEND: entry 0 of a legend directory (`04 02`, `ivt_legend_index()`)
  names each code's record per language — cell-status legend and DQF legend
  alike; a DQF legend whose index does not parse is declined
  (`canivt_dqf_legend_declined`). A title block no
  record names is reported verbatim as `metadata$title_undeclared`; a
  single-language table has `title_fr = NA`.
- **Which member a note or description belongs to is DECLARED**
  (`ivt_f2_dim_notes()`, fields.R): the dictionary's type-12 columns
  `_Description` (English) and `_ItemNotes2` (French) hold, per slot, the
  entry number of that member's text — a sparse chunk is the `84 01` slot
  bitmap followed by one entry number per set bit, a dense chunk `04 01` with
  one per slot. A named text framed `Footnote N` / `Renvoi N` is a member
  note, any other the member's description. Which column is which
  language's is named by the name record (bytes 20–21). A note column no
  record names is still read — it is a system column, found by field name
  like `Code` — and its language is the one declared language whose record
  names none (00060221), else **NA: not declared** (the leftover French
  column of three English-only extracts — never called French on its field
  name or its text). Only a file with no name records at all takes the
  language from the field name, loudly (`canivt_note_column_unnamed`, 0
  corpus-wide). The DIMENSION's own
  text is the entry its name record names (bytes 22–23): footnote-framed →
  the dimension-scope note in that record's language, unframed → the
  definition, `metadata$dimensions[[k]]$text` / `text_fr`. A footnote
  nothing names has `scope = NA` (`canivt_note_unnamed`, 0 corpus-wide). Never count notes off against the bitmap, never score
  a description for its language, never map by directory order (all three
  removed 2026-12-04 — each was wrong on some tables). Unparsable columns → `canivt_notes_declined`,
  the notes no name record names with `scope = NA`, no descriptions.
- **A dimension is geography only where its own directory declares it**
  (`ivt_f2_geo_dim_index()`, `ivt_f2_dim_geo_declared()`): a geography-only
  dictionary column (identifier, level, geocode, quality flag, non-response
  rate), or combined labels whose code equals the member's declared `Code`,
  or the older content probes (combined `01 01` records, bare GEOUIDs). No
  evidence ⇒ **index 0, no geography** — never "dimension 1" by default and
  never by the dimension's name (both removed 2026-12-04; 28 `04`-generation
  and 31 of 34 `02`-generation tables). A user who wants a code out of such
  a label applies `ivt_parse_geo_label()` themselves; the reader never guesses it. Usually it is dimension 1; the profile
  lineage has a 1-member "Values" placeholder first and geography LAST.
  Identification is **never by type byte**: the geography type is a
  storage-width tag for the member count (**u16** for
  `0x10`/`0x0d`/`0x0a`/`0x0c`/`0x09`/`0x0f`, u8 otherwise). Use
  `ivt_f2_geo_count()` (the geography dimension's record) for any geography
  sizing. A reference-period / facet dimension is **not** geography-folded
  (the `0x0e` the byte walk reads as its "type" is a zero-suppression mask byte;
  the record's type word is 1).
- `cells` data columns are named by a purely generic, **name-agnostic slug**
  (`ivt_dim_slug()`), in descriptor order, so `geo` need not be first. **No code
  branches on dimension names or type bytes** — everything the decoder needs is
  structural. Labels come from the codebook at `tidy` time.

### Gates and fallbacks

- **`ivt_f2_decodable()` = descriptor + layout + `ivt_page_preflight()`** is the
  whole detection gate: extent within the entry size, exact fit for `b2 == 0`,
  presence count ≤ the page's real cell capacity, and the directory **spanning
  the outer entry cartesian**. A rejection often means **the descriptor was
  misread**, not that the container is alien. **The gate always returns a
  verdict** — entry indices are screened by `ivt_entry_addressable()`, never an
  integer-overflow `NA`.
- **Fallbacks are LOUD** (`ivt_fallback()`): every content-heuristic path (stride
  walks, regex/dedup scans, count-keyed labels, marker-scan directory location,
  fixed slot orders, tail windows) raises a classed `canivt_fallback` warning when
  it supplies values; `canivt.strict` upgrades these (and skipped pages) to
  errors. Detection probes stay quiet (`ivt_quietly()`). Wire every new fallback
  through it.

## Dev workflow

See [`testing.md`](../inst/notes/testing.md) for the sample-file env vars, the three
corpus ledgers and the parallel-suite rules. The short version:

```sh
CANIVT_CORPUS_TESTS=1 Rscript -e 'devtools::test(filter = "corpus")'
```

- `corpus-ledger.csv` (verdict / strict-cleanliness / stored cell count),
  `status-ledger.csv` (the cell-status tail) and `complete-ledger.csv` (the fold)
  are the three contracts; re-measure the latter two with `dev/msweep.R` and
  `dev/csweep.R`.
- When a gap is closed or a table onboarded, update the ledger row **and**
  `coverage.md` in the same commit.
- `expect_*()` must never be called from a forked child — the corpus sweeps read
  in a parallel pre-pass and assert serially.
- `.ivt` and large `.csv` files are git-ignored; never commit them.

## Open tasks

The decoder, unified metadata, uniform geography parsing, the attribute table,
commuting-flow decoding, footnote scope, geo-name completeness, the `16 00`
mid-section, the `0xa` reason codes and their `@698` legend are all **done**; the
onboarding backlog is cleared and the refusal ledger is empty. Since
2026-12-03 the page directory, the nesting padding, member counts/slots,
data-dimension labels and geography are **declared reads** (slot table, record
`bits`, field dictionary); the type-00 sub-A module, the geography specializer
chain and the descriptor byte walk are gone.

- **The "second tail block" is closed (2026-12-03): it is a stale 16-bit copy
  of the mask.** On 11 tables, index bits past the mask's `rec_bytes / width`
  words address int16-valued numbers whose bits are a subset of the mask's own
  bytes `2j, 2j + 1` (25,853 / 25,853 words) — the mask as it stood before the
  page's values were widened from int16. Checked per word
  (`ivt_status_stale()`), counted as `stale_words`, quiet; a word that fails is
  `extra_words`, loud (`canivt_status_extra_block`, 0 corpus-wide). The
  widening is an inference; do not build on it. See `ivt-format.md`, "Words
  past the mask".
- **Mask completeness caveats, reported not hidden.** A mask that stops short of
  the grid is a **statement**, not a gap: an unwritten word inside the index's
  reach declares that word all-zero. `covered_bits` is that reach and
  `canivt_status_beyond_mask` fires only past it — **0 corpus-wide**. **Some
  files overwrite one status bit per NaN-shaped `width = 8` mask word** (top
  mantissa bit; never on 4-byte pages). The file shows it: a cell holding a
  value there contradicts the bit (`nan_forced`: 9 tables) or agrees with it
  (`nan_verified`: 4 tables; never both). `canivt_status_nan_quieted` (via
  `ivt_source_truncation()`, so strict keeps it a warning) fires only for an
  affected table or one with no value to check against, never for a verified
  one. The unverifiable absent cells (`nan_open`) stay zero by default;
  `ivt_options(quieted_bit = "missing")` (a per-call `read_ivt(options = )`
  argument, not a session option) is the user's explicit override —
  do not choose for them. Count bits against the VALUES, never bit patterns
  alone.
- **A combined geography label's grammar is not declared; its tokens mostly
  are** (measured 2026-12-03, `coverage.md`, "The combined label, measured").
  The code inside `"name (code) type flag"` / `"code - name"` IS the member's
  declared identifier on all 63 such tables (488,696 members, none differing),
  so the split is verified, not guessed. Three things stay content-only and
  must not be "recovered" further: the `[code]` in the labels of the three
  Census of Agriculture regional dimensions (in no column; those tables
  declare no geography, so the label stays whole), the
  census labels' type and quality-flag tokens (no column on 57 of 61 tables),
  and whatever a custom extract writes inside its name (`"Vancouver CMA 933"`
  is kept whole: the label is cut only at its declared quality flag).
- **Every dimension declares its members** (834 of 834, 2026-12-05): the last
  holdout, 00040231's 1-member `Date`, was a misread time table — the `08 00`
  block is ZERO-SUPPRESSED 8-byte records `[u32 date][u32 0]`, read through
  `ivt_zs_block()`, never as "flag bytes then u24 dates". **Still accepted by
  design:** a dimension or geography without a parsable `Code` column is
  reported as the file gives it (loudly, `canivt_labels_undeclared`); do not
  build a recovery that guesses the codes. When one declines, suspect the
  reader first.
- **The dimension record's `class` word is its kind, not read**: 2 on exactly
  the 19 time dimensions, 1 on 14 regional dimensions of survey extracts
  (2 of 134 geographies), 0 otherwise. Its last u32 is a copy of the English
  name record's dimension-text entry (834 / 834), and bytes 8–9 — long called
  a "flag" — a copy of its label field number (834 / 834). Bytes 10–11 (1 on
  six LFHR dimensions) are the one word there not understood.
- **The table record is read for two things: the span and the decimals.**
  `metadata$reference_period` (first / last date, periods per year) is the
  record's words 8 / 12 / 6, named by the reader and checked against the
  file — equal to the time table's first and last date on 19 / 19. Its two
  tags: bytes 4–5 are the table's decimal places, read as
  `metadata$decimals` where set (1 / 2 on 48 tables) and no `_Decimals`
  column gives a table-wide value; bit 1 of bytes 2–3, measured not read, is set on every table whose pages carry status tails and on none
  of the 28 without (a corpus regularity — the page marker still decides,
  never the tag). Bit 0 and bytes 24–27 are not understood. The saved view
  (slot 2) is `metadata$view`: placement and order per dimension; "row" /
  "column" / "other" are the reader's names for codes 0 / 1 / 2.
- **Group `kind` is observed, not declared.** Over all 99 group dimensions
  (markers.md §E.1b): `kind` 1 = the group cell is the exact sum of its
  members' cells (33 dimensions, 8.2 M cells, none failing); `kind` 9 = the
  group member holds its own values (57 of 66 disagree with the sum). Surfaced
  verbatim, never used as arithmetic. **Groups and label indentation are complementary; keep both**: 71 of
  99 group dimensions have no indentation at all; where both exist 1,095
  groups equal the indentation children, 235 (the three Census of Agriculture
  regional dimensions) list only the leading consecutive run of them — the writer's
  list is INCOMPLETE there and the cells side with indentation — and 28 name
  members indentation cannot nest (a total at its components' level). Never
  derive one from the other. A retained slot is ranked 0 on 3,833 of 3,834;
  the exception (PRVNAIC1dec1998 SECTORS slot 1368) is a stale record of a
  deleted six-digit industry — the live bit, never the rank, declares a
  member.
- **`Rcpp` fast path** — only if pure-R decode becomes a bottleneck (~5 s for
  7.5 M cells is fine).

Two resolved behaviours are **accepted by design** (detail in
`decode-history.md`): source-side `DQF_NOTE` truncation (>252 chars, truncated by
StatCan's writer — `canivt_source_truncation` stays a warning under strict), and
synthetic-aggregate geographies whose `geo_uid` / `geo_level` are genuinely
absent and correctly stay `NA`.

## Provenance

The reverse-engineering started in a project on-boarding older census data into
CensusMapper; those import scripts seeded **canivt**.
