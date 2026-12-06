# canivt decode history

The narrative changelog: how each table / vintage was cracked, the per-table
validation record, and the derivations behind the invariants. Not needed
day-to-day — consult it for the *why*.

- [`CLAUDE.md`](../../.claude/CLAUDE.md) — the working guide (key invariants, doc index).
- [`code-map.md`](code-map.md) — what every file in `R/` does;
  [`testing.md`](testing.md) — the dev workflow and the regression ledgers.
- [`coverage.md`](coverage.md) — the **living** completeness tracker. Update *that*
  when a gap closes or opens, not this file.
- [`ivt-format.md`](ivt-format.md) — the authoritative byte-format reference;
  [`markers.md`](markers.md) — the byte-marker catalog.

## Per-table validation record

Grouped by lineage. Cell counts are non-zero stored cells; "viewer" = the Beyond
20/20 HTML viewer via the internal `R/ground-truth.R`.

### The six reference tables (byte-identical to the two former decoders)

| table | shape | validation |
|---|---|---|
| **98-10-0241** | 7-dim, Period straddles, 166 geos | 7,489,464 cells exact vs CSV; whole-file decode ~4–5 s |
| **98-10-0077** | 7-dim incl. a `0x0e` Year facet, Ages straddles | 174 geos, ~37M cells exact vs CSV |
| **98-10-0662** | 5-dim, Health straddles, mixed int16/int32, `0x80` per-geo stride | 91 geos exact vs CSV (silently mis-decoded pre-unification — it had been misrouted to the family-2 decoder) |
| **98-10-0023** | 3-dim Age×Gender, geography straddles → 4 geos/page | all 63,404 geographies |
| **98-10-0129** | 4-dim, geography straddles → 2 geos/page | 15,685,859 cells incl. the `0xa4` int32 marker |
| **1991 `1003011`** | 3-dim, geography straddles → 4 geos/page, int16/int32 | 330/330 exact; all 41,859 geographies exact vs the viewer member list |

### 2021 modern (DGUID) census

- **98-10-0013** (ADA, 5,447 geos) — its directory sits past 64 KiB, so under the
  plain u16 `@558` read the cell decode was silently EMPTY. With the pointer unwrap
  all 22 pages (18 distinct marker `b2` values) decode: **37,587/37,587 exact vs
  CSV** — the source of the b2 trailer formula.
- **98-10-0044** — tiny 3-dim collective dwellings, the whole table in one presence
  record (trivial geography straddle): **448/448 exact vs CSV**.
- **98-10-0174** (DAs) — Mother tongue is type `0x09` with **331** members; the u8
  read collapsed it to 1 and only member 1's cells decoded (a *silent* mis-decode,
  found via 97F0020X). Now 14,895/14,895 exact over 3 geographies.
- **98-10-0478** (CTs, 6,297 geos, type `0x0d`, groups `1,1,2,4,8,9`) — chunked
  DGUID codebook; `geo_label` == StatCan "Member Name" 6,297/6,297.

### 1996 census (pre-DGUID, viewer-validated)

**94F0009XDB96078** (13 geos, 5 dims, Years(2) facet) 572/572 · **95F0250XDB96001**
(5,544 CSDs; a **digit-led** dimension name the old uppercase-only descriptor anchor
dropped — the resulting 2-dim layout decoded misindexed cells that *passed* the
pre-flight, caught only by viewer validation) 72/72 · **95F0223XDB96001** (5,007
geos, duplicate member labels) 1,134/1,134 · **95F0200XDB96003** (43,234 EAs) 200/200.

### 2016 `98-400-X` crosstabs (supported container, zero code changes)

- **2016328** (18.7 MB, 5-dim, 4,868 geos): 360/360 vs viewer + **1,680/1,680 on
  deep-tail geographies** (member positions 3000+/4860+), pinning member order.
- **2016261** (86.8 MB, 6-dim, 14.4M cells): 154/154.
- **2016120** (income, all-float64, geo-straddle 4/page): 510/510 leading +
  1,432/1,432 deep-tail. **Suppression is WHOLE-GEOGRAPHY**: the `dqf_code`'s last
  digit is 9 for exactly the **888** geographies with no stored cells (888/888, zero
  crossovers) and the viewer renders precisely those blank. No per-cell sentinel.
- **2016203** (49.6M cells in ~23 s; 51 geos × Admission(47) × Immigrant(11B) ×
  Age(7A) × Selected(825) × Sex(3)) — formerly rejected for "non-exact `b2 == 0`
  pages"; the real bug was reading type `0x0a` as a u8 (Selected 825 read as **57**).
  Viewer-exact (39,516/39,516 multi-fixed over 4 geos incl. the last member of every
  fixed dim, + ~25k single-fixed over 9 more) and all 825 chunked EN/FR labels exact.
  Its viewer `d0` re-sorts geographies — **join viewer ground truth by NAME**.

### 2006 census

- **97-563-XCB2006072** (37.4 MB, 57,523 geos, Geo × Age(5) × Presence of income(9)
  × Sex(3), 6.5M cells in ~6 s) — the `b3 = 0x0a/0x0c` **head-block** vintage: the
  marker's fourth byte encodes a `32·(b3−8)`-byte auxiliary head before the value
  run, and its `b2 == 0` pages append per-(geo, age) absent-cell mask records after
  it (byte-exact reconstructible from the presence bitmap on 14,111/14,381 pages) —
  hence exact-fit is asserted only for `b2 == 0 && b3 == 08`. Viewer-exact:
  3,487/3,487 stored + 833 absent-as-zero over 32 geographies incl. deep tail
  (member 57,523) and wholly-empty ones; `has_data` flags the 1,999 suppressed DAs.
  Its truncated descriptor name ("Presence of inc") is repaired from the complete
  SECOND name copy.
- **97-555-XCB2006058** (twin lineage) — **4,166,909 cells** strict-clean once
  exact-fit was relaxed for its `b3 == 09` tails; Sex Total = M+F within ±11 on 96.7 %
  of count cells, the residual being exactly the non-additive income
  medians/averages/SEs (members 795–830).
- **cro0172986_ct.7/8** (BC custom-order CDs+CSDs) — geography now decodes: all 581
  EN **and** FR names + GEOUIDs, read positionally from dim 1's slot directory. Needed
  `ivt_f2_read_dir_at(relaxed = TRUE)` (these exports store `len2` = the *allocated*
  block size, 3024 → 3078) and `IVT_F2_INLINE_PAT2` for the code-in-trailing-parens
  form `"<name>, <type> (<code>)"`. Validated owner+renter+band = total per geography.

### Profile lineage (a 1-member "Values" placeholder FIRST, geography LAST)

- **97-570-X1981004** (5,989 geos, `Values(1) × Profile(79) × Geography(5989)`,
  418,400 cells). Two descriptor fixes unlocked it: double-01 counts reconciled
  against the slot-directory member block (the "Values" record's count byte reads a
  bogus 32; its codebook stores 1), and `ivt_f2_geo_dim_index()`. With true counts
  the **ordinary unified layout fits exactly** — geography straddles (3 windows of
  2048), Profile pages the directory at stride 4. Viewer-validated 5,989/5,989 member
  order + 1,264/1,264 cells (incl. window boundaries 2048/2049, 4096/4097). Identity
  via the master directory (`@40`/`@48` are zero); 10 footnotes under the numberless
  `FOOTNOTE:`/`RENVOI :` framing (adding it also surfaced missed notes on
  1996/2006/2011/2016). Strict-clean.
- **1991 profiles 98F0172X (CT Part B) + 95F0170X (CD/CSD Part B)** — the one new
  piece is the **dense `0x0_` page variant** (`[b0∈{02,04,08}][01][u16 count]` + one
  value per grid position, zeros stored LITERALLY, exact fit `4 + count·width == size`).
  The old "non-rectangular Σcount" puzzle was a truncated directory read (the `0x0_`
  markers were rejected, so `ivt_idx0()` fell back to the 0241 constant). Viewer-exact:
  11,638 + 10,580 cells over 42 geographies. Also fixed: `@48`/`@40` title blobs are
  NOT fixed language slots (98F0172X stores FR at `@48`; assigned by frscore), the
  legacy footnote header is spelled `Footnote(s)` here (39 notes each), and their
  master directories store a 4-byte-ALIGNED second length copy. Both strict-clean,
  1.77M/1.84M cells in ~0.4 s.
- **95F0490XCB01006** (2001 profile, Borealis SP3/NIQKF5) — read as *unsupported*
  because `ivt_f2_descriptor_name()` returned NA for a **prose-bled geography-LAST**
  record ("Geograph**yens (pGeography**tut de r"): its reoccurring-prefix fallback was
  gated to `first_record`. Gating it on any u16-count geotype record instead recovers
  Geography(1041)/Profile(621) → **538,064 cells strict-clean**, validated by the
  2001 labour-force identities (In LF = Employed + Unemployed; Total 15+ = In LF + Not
  in LF) across all 1,041 geographies to ±10 (base-5 random rounding).

### 2001 F-series

- **97F0020XCB2001070** (Geo(14) × Number(2) × Earning(8) × Selected(282) × Years(2))
  — formerly rejected on the capacity rule ("1124 presence bits vs 448-cell
  capacity"); the real bug was type `0x09` read as u8 (Selected **282** read as 1).
  Viewer-exact 34,968/34,968 over all 14 geographies. The same fix repaired
  98-10-0174 (above).
- **95F0378XCB01004** — 859,903 cells (still `canivt_descriptor_from_slots`: a
  footnote bleeds into its descriptor); Sex identity 99.6 % within ±11.
- **95F0489XCB01007** — the geotype name fix removed its `canivt_descriptor_lenient`
  fallback, cell count unchanged at 86,696 → strict-clean.

### Custom / one-off exports

- **ord-08035** (2021 CT export; Geo(791) × chars(79) × Tenure(4)) — the "different
  page encoding" was a MISREAD descriptor: `@32` points at the TITLE block, the real
  descriptor lives in the master dir. `ivt_f2_descriptor_offset()` validates `@32`
  then falls back master-dir → signature scan. BC pop 4,915,940; tenure Total = Owner
  + Renter + Band; geo names 789/791; labels from the plaintext "Variables:" list.
- **EO3278_T1_CDCSD** — chunked; the geography **field dictionary** matched the runs
  1-to-1: 5,146 EN+FR names + the file's declared `UID/IDU` SGC codes (`10`/`1001`/
  `1008001`). The earlier content heuristic had mis-picked the `Geo Code` column.
- **EO2654_2011_Van** — geography is descriptor dim 2 named "Geography"
  (`canivt_geo_by_name`); its slot dir over-declares 109 vs 92 real entries
  (`canivt_geo_dir_short`, validated by `ivt_f2_check_geo_count()`): 3,433 names +
  `CU…` uids.
- **97-563-XCB2006058** (Borealis 8-dim single-area, 75,913 cells) — read via *two*
  loud fallbacks. The hypothesis "the geo block directory must resolve the DGUID
  blocks" was wrong: its field dictionary declares only **name** columns and **no
  UID**, so there is no DGUID in the file. The double warning was dispatch order —
  the uid-only reader ran its byte scan before the data-style reader picked the table
  up. Step 5 is now gated on `enc != "custom" || ivt_f2_geo_field_has_uid()`.

### Commuting flows

Three encodings of the same residence→work product, all decoded (a flow decodes as
TWO geographies, POR/POW → `geo_res_*`/`geo_work_*`):

1. **`0x0f` packed flow** — 2011 `99-012-X2011032` (17,163 O-D flows; the u8 read
   took the high byte 67 and collapsed 27 data pages to 201 cells) and 2016 CSD
   `98-400-X2016325` (23,565 pairs, 100 % res/work names+uids).
2. **residence × work crosstab** — all 2021 (`98-10-0459/0466/0460`): a second
   geography-valued `Place of work` dimension, no `0x0f`; strict-clean.
3. **single-dim combined `"origin / dest"` labels** — 2016 CD/CMA
   `98-400-X2016391`/`-327`: same dedicated `origincode/destcode` uid array, just
   SHORTER codes (4-digit CD, 3-digit CMA). Needed `[0-9]{3,9}` and trying the flow
   reader BEFORE the plain inline reader; `327` also needed **`0x0b` added to the u16
   width-tag set** (u8 misread count 5 vs u16 1399). 391: 4,199 flows; 327: 1,399,
   both 100 % geography coverage.

**Member order VIEWER-VALIDATED** (2026-07-10) on every vintage: 100 % joined-value +
set-equal across sampled residences, after fixing each non-geography dim to its Total
member as the viewer does. Our order is residence-major, SGC ascending; the viewer
re-sorts within a residence for display, so a positional match isn't expected.

### `02 00 20 00` survey generation (container byte 0 == `0x02`)

All **23** corpus files strict-clean via `ivt_f2_descriptor_02()`, which retires the
descriptor block entirely for this generation and rebuilds it from the per-dimension
codebook the header slot table locates. **These tables have NO geography dimension** —
their REGION/GEOGRAPHY dims carry no geographic identifiers, so
`ivt_f2_geo_dim_index()` returns 0 and they stay ordinary data dimensions.

- **Health Statistics 1999 `00060104`** (first of the generation): `Quantifier(1) ×
  Geography(13) × Period(37 = 1961–1997)` = **451 cells**; the int16 block decodes
  Canada's real total-fertility-rate series 3.84 → 1.55. **The "scaling" question is
  CLOSED — there is no integer scaling.** Values are complete integers in the
  indicator's own units, which the facet member's `_Description` states (TFR = "children
  born per 1,000 women"), so `3840` is literally a genuine value. Searched
  exhaustively: `b2` is only width/trailer, and the dec-"3"/dec-"0" facet codebooks are
  byte-identical. No scale warning is emitted.
- **Health at a Glance line generalised**: bound the descriptor record region at the
  **first value block** (the page directory's first entry) and add a **contiguity
  break** to the accept-all pass, so the walk stops before mining codebook labels.
  Ledger rows `00060108` (3,630 cells, Canada = Σ provinces + territories) and
  `00060208` (301). Also fixed `product_id` (the "Title:" LABEL was mistaken for the
  id) and the French dimension name (`ivt_f2_dim_name_fr_marker()` strips the English
  prefix off the doubled-name marker, guarded `fr != en`).
- **The `81 02 <alloc> 00 08 00` TIME-SERIES MEMBER TABLE** (`ivt_f2_time_members()`)
  is how B2020 stores a reference dimension with no code/label arrays: `alloc`
  one-byte member-slot flags + one **u24 LE date per member**, right-aligned. Epoch
  **0000-03-01** (proleptic Gregorian, the classic computational-calendar epoch) —
  every stored date lands on Jan 1 of its year; calibrated on three files at once
  (LFHR Table-051 1976–2010, h2530002 1975–2010 with the 1974 lead date clipped by the
  block length → extrapolated backward by the median step, tb611996 1995–97, whose
  three dates appear verbatim in LFHR's run). Labels are generated.
- **The flag bytes are BYTE-PAIR-SWAPPED and mark member SLOTS, which the presence
  bitmap addresses** — deleted members leave holes. tb611996's periods sit at slots
  {1,2,4}: exactly 1/3 of its stored values sat off the dense member grid until the
  layout became slot-aware. The swap direction is self-validating: h2530002's raw flags
  read hole-at-37 + member-at-38, which the swap turns into the dense 1..37 its
  fully-dense 296-cell store requires. tb611996: 4,020 cells, year mapping confirmed by
  the HAART signature (infectious/parasitic diseases 11.4 → 9.9 → 7.7 across 1995–97).
- **`00060117` ("mixed-width") needed NO width machinery**: positional nesting already
  places Quantifier(2) OUTSIDE the straddling REGION — 4 pages `[84,84,88,88]`, one
  width per page from each page's own marker, which `ivt_decode_page()` always read
  per-page. The real blocker was `ivt_f2_dim_dir()` accepting a 1-of-4-entry TRUNCATED
  directory; it now returns the FULLEST ok() candidate. 3,120 cells; Canada = Σ
  provinces ±2.
- **Chunked geography** (`ivt_f2_slot_chunked_count()`, the INVERSE of
  `ivt_f2_chunk_layout()`): with `R` attribute×language runs the geo directory holds
  `R` copies of every 256-chunk, so `R` = how many times the trailing PARTIAL chunk
  occurs, chunk count = arrays / R, true count = `(n_chunks−1)·256 + partial`.
  Over-determined (three consistency checks) → NA rather than a wrong count.
  **b34csd_1** (1996 census): 63 full + 3×168 partial → 22 chunks → **5,544**
  (cross-checks the descriptor's own `a8 15`), **2,240,847 cells** (Highest-schooling
  Total 22,628,925 = Σ sub-levels ±5). **EDDTAB16** (1996 Agriculture): 72 full + 8×11
  → 10 chunks → **2,315**, **60,468 cells** (Canada 277,000 farms ≈ the published
  276,548). *Known limitation*: EDDTAB16's geography carries a rich multi-field
  hierarchy dictionary with NO UID and six fields mapping to `geo_name`, which the
  shared reader cannot disambiguate — it stays a data dimension labelled by 9-digit
  geocode.
- **`PRSIC1dec1999`** (provincial SIC establishment counts, an EARLIER `02` generation)
  needed three small general gaps closed: a directory with **5 interior `(0,0)` null
  holes** beyond the fixed 4-null tolerance (now accepted when every declared slot is
  either captured or an explicit null); the **`0x10` dense-array marker**; and the
  `English Label` / `Etiquette` schema vocabulary (with binary bleed after the field
  name, so anchor on the leading boundary only). PROV/CAN(14) × DIVISIONS(19) ×
  EMP.SIZE(11) → **2,652 cells, strict-clean**; Canada = Σ provinces, Total = Σ
  divisions, Total(A) = Indeterminate(B) + Subtotal, Subtotal = Σ 8 ranges — all exact;
  Canada/Total = 1,996,322 establishments.

### `04`-gen survey lineage (Borealis)

- **`ucr2.2_3-2006`**, **LFHR `Table-051`**, **justice `h2530002`** — the pre-DGUID
  single-area lineage; the last two have **no descriptor block at all** and are
  synthesized from the `@824` slot table (`ivt_f2_descriptor_from_slots()`).
- **`table_6_c-ivt-2007`** (UCR clearance) — descriptor **inverted** behind an
  `81 02 04 00` sub-header ending `80 01`, which neither the forward walk nor the
  `81 02 03 00`-only inverted retry reached. `ivt_f2_descriptor_impl()` now falls back
  to the NAME-INDEPENDENT slot rebuild when the walks recover fewer than the
  authoritative count, adopted only at an exact count match. Geo(1) × ClearanceType(19)
  × Offences(187) × Year(1) → **1,952 cells**; the clearance accounting identities
  (Total = Not cleared + Cleared by charge + Total Cleared Otherwise, plus the nested
  Σ(5..9) and Σ(10..19) subtotals) hold EXACTLY across all 177 offences; national total
  2,192,656 incidents.
- **`table_5_c-ivt-2008`** — two stacked gaps about ALLOCATION PADDING the `04`
  families were assumed never to use: (1) `[used][allocated]` directory entries
  (`s1 < s2`, 16-byte-aligned slack) were accepted only for the `02`-gen, so `@558`
  validated no entries; now `used <= allocated` with ≤ 256 byte slack for all families.
  (2) A 16-byte alignment tail on a `b2==0/b3==08` page failed exact fit; relaxed to
  no-overrun + ≤ 32 byte undershoot. **35,237 cells**; total accused 1,110,371.
  *Known label limitation*: the Offences name block carries **216** records against
  **215** codes, so the reader keeps the numeric code labels rather than risk a
  mis-aligned mapping.
- **`00040231`** (Census of Agriculture overview) — `@32` points at the IDENTITY
  block and its real `81 02 03 00` descriptor sits *after* it, out of the backward
  retry's window. Added a **forward/master-directory variant** of the inverted retry,
  placed LAST so it never pre-empts a slot rebuild. Geography(2180) × Computers(3) →
  **6,216 cells**; Canada 122,678 farms use computers / 114,416 internet / 92,154
  high-speed (high-speed ⊆ internet ✓).
- **Census of Agriculture 2016 `00040200` / `00040207`** — both dropped the **`Date (2)`
  facet**, whose record uses the double-marker reference-period framing
  `[type][count] 01 02 <doubled name>` (`13 02 01 02 DateDate`) that the `01`-only
  anchor skipped; with the facet missing, geography fell to the slot rebuild and capped
  at one 256-chunk. Admitting `01 02` is **gated on `count < 0x20`** because the marker
  also appears mid-prose (in the sibling `00040231` the count byte lands on `s` = 0x73;
  its `Date` is a genuine 1-member facet that collapses harmlessly). Geography reads its
  real u16 **2,568** and stores its code inline in **square brackets** ("Canada
  [000000000]", `IVT_F2_INLINE_PAT3`). `00040200`: **92,584 cells**, Canada total farms
  2011 = 205,730 / 2016 = 193,492 (the published totals), Beef + Dairy = Cattle.
  `00040207`: **55,020 cells**, farms reporting manure 2016 = 66,227 = Σ 10 provinces
  exactly; solid-manure 2,483,220 acres × 0.404686 = 1,004,912 ha ≈ decoded 1,004,923.
- **LFHR `Table-023`** (Geo(11) × Sex(3) × Class(3) × Occupation(33) × Hours(10) ×
  Timeseries(276 monthly, 1987-01…2009-12)) — the first multi-dimensional long-series
  survey table, and the origin of the "doubled-window directory" puzzle. Three findings:
  1. **The u16 `alloc`.** Its Timeseries table has `alloc = 512 ≥ 256`, and
     `ivt_f2_time_members()` had guarded `raw[off+4] == 0x00`. Reading `alloc` as a full
     u16 recovers the 6-dim descriptor.
  2. **Hours is 10 members, not 9** (2026-07-22). The first read shipped 4,986,342
     cells — dropping "Average usual hours (main job)" (785,590 cells) and shifting every
     Hours label. The descriptor block reads count `0x0a` correctly, but the forward walk
     recovers only 5 of 6 dims so the slot rebuild pre-empts it, and Hours stores its
     member *descriptions* in a bit-headed dense array whose post-bitmap marker is
     **`0x20`** — a variant `ivt_f2_dir_entry_members()` did not admit, so the count fell
     to the member CODE array (9 entries; "Total employed" carries no code). Widening the
     reader restores **5,771,932 cells**; validated by additivity (Σ 7 buckets = 11,714.4
     = Total employed; 430,271.4 / 11,714.4 = 36.73 ≈ the file's "Average usual hours"
     36.7).
  3. **The doubled window — RESOLVED (2026-07-23) as DECLARED metadata.** It was
     reverse-engineered as strides `[1,8,512,2048,8192]` = the census pow2 model with the
     straddle-window dimension padded to double its `nextpow2`, and shipped behind a
     structural page-size probe (`ivt_survey_double()`) while the geometry stayed open —
     explicitly because "if the doubling is real there should be a field that DECLARES
     it." There is: the `81 02 <alloc-u16> 16 00` member-code block's leading u16 is a
     per-dimension **slot allocation**, and Hours declares **32 slots for 10 members**.
     `ivt_layout()` pads to it; the probe was deleted; Table-023 re-validated at the
     identical 5,771,932 cells with no fallback. See "Declared slot allocation" below.
- **`accs` adult criminal court** (7 dims, 4,573,026 cells) — had been deferred as
  `Table-024`-class (its directory spans the DOUBLED cartesian) but is a **DELETED
  MEMBER SLOT**: Sex's codebook carries SIX label records (`Total | Males | Females |
  Company | Unknown | Company`) against a declared 5, with **slot 3 deleted** (it keeps
  its label, carries no data). Using the physical extent 6 gives a CLEAN pow2 nesting
  `estride [1,8,64,512,4096]` and every identity holds: Males 664,830 + Females 106,433
  + Company 32,991 + Unknown 5,159 = Total 809,413, the deleted slot decodes 0 cells,
  Σ age groups = Total, Single + Multiple = Total Cases 361,788. The bug chain that hid
  it: the first descriptor record frames its doubled name with a **bare `02` separator**
  (`10 04 02 Fiscal yearCASEYEAR`) so the strict walk found 6 of 7 dims and fell to the
  slot rebuild, which miscounted Sex as 3 because its dense label array uses the
  post-bitmap marker **`0x08`**. Three general fixes: admit `0x08`; admit the bare-`02`
  separator; `ivt_f2_dim_slot_expand()` expands a count to the physical extent on a
  SMALL codebook surplus (≤ 2), LOUD as `canivt_deleted_slot`. Structurally distinct
  from Table-023's *present-but-empty* 392-byte padding pages — an interior gap with
  **no directory entry** (occupancy `{0,8,16,32,40}` per 64-block).
- **`98-313-XCB2011025`** (810 cells) — warned `canivt_descriptor_from_slots` ("a
  footnote bleeds into the descriptor"), implying a location bug. It is not one: this
  table's descriptor carries **no per-dimension records at all** — after the fixed
  header the block is one contiguous 2,103-byte printable run (title + an embedded
  `Note:` paragraph) running straight into the codebook. The dimension names live solely
  in the `@824` slot directories, so reading them there is the *correct* metadata-driven
  path, not a recovery. `ivt_f2_descriptor_impl()` now adopts the slot rebuild
  **quietly** when: both walks recovered zero records, one large printable run (≥ 400 B)
  fills ≥ 85 % of the span up to the first `81 02 02 00`, and the slot table resolves
  exactly the authoritative count. Strictly narrower than the loud rebuild that follows,
  so it can only convert a warning into a clean read.

### Canadian Business Patterns (Business Register)

Establishment counts by geography × NAICS/SIC × employment size. Descriptor signature
ends `80 ff`; the geography record has NO `01` separator and varies position by year;
bare-numeric-code geography codebook. 8 of 9 corpus files onboarded at the time (`Dec09DA` was then recorded as a
corrupted source download; it reads cleanly on the declared path and was
ledgered as `CBP2009DA` on 2026-12-05 -- see `coverage.md`).

- **`CDNAIC3_LOC-1`** (Dec 2010; Geo(314) × SUB-SECTORS(26628) × EMP.SIZE(11)) —
  flagged for **20,523 `canivt_skipped_pages`**, which was a **false alarm**. The
  directory is very sparse (282 real data pages; 21 of 314 geographies carry data), so
  the full cartesian walk (65,626 coordinates) must resolve ~65k absences; 20,523 landed
  on bytes `ivt_dir_entry()` accepts but that point at CODEBOOK text — only **644
  distinct offsets**, all checked, **none a real page**. Ground truth is byte-exact
  internal additivity on EMP.SIZE: `Subtotal = Σ(ranges)` holds **21,681 / 21,681 with
  max deviation 0**, `Total = Indeterminate + Subtotal` **21,675 / 21,681** (the 6
  exceptions are source-suppressed at the anomalous geography 306). The fix was to the
  **tripwire**, not the decode: `ivt_skip_is_lost_page()` now validates the target's page
  GEOMETRY (recognised width/page nibbles, and the presence record + tightest possible
  value run fitting the entry's allocated size) instead of counting every unrecognised
  marker — a real page fits by construction, a codebook block does not. 0 false skips
  here; the doctored-`b3` unit test still fires. *Known limitation*: EMP.SIZE labels were
  shifted (a fixed-width `[80 10][len]…` member array the generic scans misread — values
  and member ids are correct, additivity proves it). The 133,217 vs 162,127 cell question
  was settled on 2026-07-26 in favour of **162,127** — see "Sparse directories" below.

  **To (re-)validate this lineage**: pivot `x$cells` by `emp` within each `(geo, sub)`
  group and assert `member1 = member2 + member3` and `member3 = Σ(member4…member11)`
  with the member ORDER `Total (A) | Indeterminate (B) | Subtotal (A−B) | 1-4 … 500+`.
  A label fix must reproduce that order — validate new labels against these value
  positions, not the other way round. Source: Borealis DOI `10.5683/SP3/PAWNKX`;
  `CDNAIC3_LOC-1.ivt` is byte-size-identical to `CDNAIC3_LOCdec2010.ivt` → the December
  2010 vintage.

### Type-00 sub-A provincial Business-Patterns (`R/suba.R`, 2026-07-24)

The older provincial SIC tabulations (`byte 0 == 0x02`, no geography,
`PROV/CAN|CA/CMA × INDUSTRY × EMPCLASS`) resisted the unified layout for two reasons
absent from any declared allocation:

1. **The outer directory stride is a physical CONSTANT** — 16 windows for the industry
   straddle, the same whether a geography uses one window (PROVIND: 13 provinces, one
   each) or five (PROVSIC3: windows {0,1,2,3,13}), and independent of geo count; the
   declared industry allocation (1024) predicts 8. Three candidate rules (constant 16,
   `nextpow2(empclass)`, `nextpow2(⌈entries/geo⌉)`) are indistinguishable on the corpus,
   so the stride is **measured** from the page directory by an arithmetic-progression
   scan of the geography window-0 entries (robust to spurious far entries that a max()
   estimate trips on).
2. **The industry codebook UNDER-declares its count** (161 of 321), lays the detail
   members in a contiguous run at a file-specific offset (right-aligned for multi-chunk,
   left-aligned for single-chunk — no unified rule), and stores a grand-"Total" member
   whose slot varies by vintage: FAR at a high window (`PROVSIC3june1997`, slot 1671),
   CONTIGUOUS-FIRST (`PROVSIC3-1`, member 1), or dense-first (`PROVIND`).

There is **no ground truth** (Borealis and Odesi carry only the `.ivt`; the open
Canadian Business Counts CSVs are modern NAICS — a different vintage *and*
classification, confirmed by web search + Dataverse API on DOIs SP3/PAWNKX, SP/OWUF3P,
SP/VB0LLW). So values are validated GROUND-TRUTH-FREE by a **reconciliation identity**
— industry-`Total` == Σ detail per geography × employment size (or geography `Canada`
== Σ provinces) — which `ivt_f2_suba_annotate()` ENFORCES as the decode gate: it
measures the stride, recovers the count/slot map from the codebook chunks, tries each
candidate total placement, and COMMITS only the one that reconciles exactly.

Onboarded: `PROVINDjune1997` (dense DIVISIONS, **2,031** cells), `PROVSIC3june1997`
(chunked total-far, **22,581**), `PROVSIC3-1` (chunked total-first, **29,463**). Left
honestly UNSUPPORTED and ledgered `FALSE` as gate guards: `CACMA3-2` (hierarchical, 330
codes over 415 slots), `PROVSIC4-2` (SIC-4, 1,254 classes), `PROVSIC4dec1997` (an `idx0`
mis-detection). (All three were onboarded 2026-07-26 once the stride was measured as a
directory TILING rather than a progression, and the `idx0` diagnosis turned out to be the
blank-led-entry bug — see the tiling entry at the end of this file.)

**What reconciliation cannot verify is the LABEL assignment** — a uniform relabel leaves
the sums unchanged — so the industry axis labels are surfaced PROVISIONAL via the loud
`canivt_suba` / `canivt_suba_labels` fallbacks.

### Historical Census of Agriculture — `optab12` / `optab13` (2026-07-25)

Two small `04`-gen tables that had been sitting in the local corpus with **no
ledger row**, so nothing regression-tested them. They need no code change: both
decode through `ivt_f2_descriptor_from_slots()` (no descriptor block) with
`canivt_geo_datadim` geography, `strict_clean = FALSE` on those two known
fallbacks. `optab12` is Geography 11 × Variables 13 × Census year 2 (farm-operator
injuries, 1996/2001, **261** cells); `optab13` is Geography 11 × Variables 62 ×
Years 14 (the long agriculture series 1921–2001, **8,638** cells).

Validated internally against Canada == Σ the 10 provinces (the geography is Canada
plus provinces, no territories):

- `optab12` — the two count variables match to StatCan's published rounding-to-5
  (385,605 vs 385,610; 15,465 vs 15,455). The percentage variables are correctly
  **non**-additive, and the structure confirms itself exactly: the "Total"
  percentage row is 100.0 for Canada and 1000.0 across the provinces — ten
  geographies each summing to 100 %.
- `optab13` — split by variable kind: counts/acres 451/465 groups exact, worst
  relative error 1.8e-4 (6,313 of 35.2M acres of wheat — provincial rounding);
  hectares 66/140 exact, same 1.8e-4 bound plus conversion rounding; averages
  0/215, as ratios must be.

Two other unledgered corpus files were promoted to `supported = FALSE` guards in
the same pass — `SP3_NAZQV2_Table-210` and `SP_IE56KT_CDCSDNAIC3dec2006`, both
already diagnosed in the refusal ledger of the time (`unsupported-formats.md`,
removed 2026-12-05 once every file decoded). Every
file under `CANIVT_IVT_CACHE` now carries a ledger row, so the gate cannot start
emitting values for one of them unnoticed.

### Chunked-count generalisation (the metadata-harvest sweeps)

- **2026-07-23**: `ivt_f2_slot_chunked_count()` (written for the `02`-gen above) was
  simply not wired into the generic `04`-gen path, where the count comes from the slot
  directory and stops at the first 256-member chunk. `ivt_f2_dim_count_reconcile()` now
  probes it for any dimension read as exactly 256 and adopts a `>256` chunk-run count
  (LOUD `canivt_chunked_count`; the probe returns NA for a single-chunk 256-member dim,
  so a genuine 256 is untouched). **8 files onboarded** in one fix: `95f0487xcb01003`
  (Geo 256→1585, 134,238 cells), `95f0494xcb01001` (Profile 409 × Geo 5108, 248,780),
  `100801` (529 × 5602, 1,844,241), `95f0338xcb01006` (528,575), `95F0377XCB01005`
  (3,048,793), `97-554-XCB2006027` (362,761), `95f0491xcb01003` (105,001),
  `97F0007XCB2001042` (Geo 5108 × Characteristics 508 × Mother-tongue, **9,021,645** —
  both capped dims recovered). All with `geo_name_NA = 0`. The same sweep found a
  genuine NA-subscript crash in `ivt_f2_inline_name_subtract()` (an NA uid `code` put an
  NA into the `empty` logical index), guarded with `!is.na(code)`.
- **2026-07-24**: the reconcile no longer requires a `256` descriptor count. The 1991
  enumeration-area census tables (e.g. **PID=128 / catalogue 1006454**, "N9101 —
  Population 15+ by Age Groups (17) and Marital Status (6)…") read `type 0x0e count 52`
  for geography — and **52 is the CHUNK count**: 52 full 256-member chunks + a 60-member
  tail, true count **13,372**. The probe now runs on every dimension and is adopted
  whenever it EXCEEDS the descriptor's (self-gating: NA unless the codebook physically
  holds ≥ 2 full 256-arrays + a consistent partial). **8,308,875 cells** across 13,372
  EAs, `geo_name_NA = 0`; Canada Total-Sex 21,304,740 = Male 10,422,145 + Female
  10,882,595 exactly (counts random-rounded to base 5; the fractional values are the real
  Labour-Force *rate* members stored as float64).

### Under-declared member counts — allocation as the second count witness (2026-07-25)

The SP3/RHUXA9 income lineage (Borealis, "Income in Canada" / SLID-era tables
`103`, `404`, `405`, `501`, `701`, `703`) read a geography count of **5** or **4**
from a `[type][count][01][01]` descriptor record — the *double-01* shape that
`ivt_f2_dim_count_reconcile()` already treats as ambiguous, because it is shared by
the reference-period record and the profile "Values" placeholder. Here the "5" of
`1e 05 01 01` is not a member count at all.

The signal that resolves it is **metadata already in the file**: the dimension's
`81 02 <alloc-u16> 16 00` member-code block declares its slot allocation. On every
validated table the allocation is the `nextpow2` of the member count — measured
corpus-wide, `alloc <= 2 * nextpow2(count)` without exception. A dimension that
declares **4× that** is declaring more members than the descriptor was read to
hold. `ivt_f2_dim_count_reconcile()` now, for any dimension whose allocation
exceeds `4 * nextpow2(count)`, reads the codebook member array's own length
(`ivt_f2_dir_member_count()`) and adopts it when it lies strictly between the
descriptor count and the allocation (LOUD `canivt_underdeclared_count`). The
replacement is the *array length*, never the allocation, so a dimension that merely
over-allocates is untouched — the accs "Offences" case (40 members, 64 stored
labels, alloc 64) stays below the 4× gate and never fires. The loop runs *before*
the double-01 pass, which then sees a count consistent with its slots and leaves it
alone. Geography recovers 5→**30** (`103`, `404`) and 4→**13** (`405`, `501`,
`701`, `703`).

**The page-head model widened at the same time.** With the corrected geography
count, `404` still decoded only 473,932 cells and skipped 395 pages loudly
(`canivt_skipped_pages`) on markers `a4 01 08 0b` and `a2 01 dc 0d`: `b3` values of
`0x0b`/`0x0d`/`0x0e`, outside the then-catalogued `{08,09,0a,0c}`. The head is a
contiguous run of 32-byte blocks (`32·(b3−8)`), so that set was the observed span,
not a closed enumeration; on this lineage the head grows with the geography
dimension's slot allocation. `ivt_f2_marker_b3` is now `{08 … 0e}`.

That widening cannot be validated by the page-size equation on these files — *every*
page here, including the already-accepted `b3 ∈ {0a, 0c}` ones, carries 1,528–2,344
bytes of allocation slack, so only `≤` applies. It is validated at the data level
instead, and decisively: `404`'s age axis reconciles **14,520/14,520** groups
("All age groups" == Σ of the six detail groups) with max |d| = 3, exactly the
bound for six values rounded to thousands, 7,370 of them exact. The single sharpest
datum is one previously-*skipped* page: its "25 to 34 years" cell decodes as
**1956**, precisely the `7975 − 6019` residual the published "All age groups" total
requires. Cells 473,932 → **807,273**, no skipped pages.

Per-table validation, all metadata-internal (no external ground truth exists for
this lineage):

| table | cells | check | result |
|-------|-------|-------|--------|
| `404` | 807,273 | All age groups == Σ 6 age groups | 14,520/14,520 (max \|d\| = 3) |
| `405` | 12,000 | Σ 5 quintiles == Total of quintiles | 1,199/1,199 |
| `501` | 21,412 | Σ 5 quintiles == Total of quintiles | 1,162/1,162 |
| `701` | 42,884 | Σ 5 quintiles == Total of quintiles | 3,444/3,444 |
| `703` | 43,224 | Σ 5 quintiles == Total of quintiles | 3,597/3,597 |
| `103` | 9,326 | Both sexes == M + F; All earners == Σ 3 work-activity; Canada == selected CMAs + other areas | 3,096/3,096; 959/959; 312/312 (all max \|d\| = 1, values in thousands) |

`801` in the same collection was rejected cleanly by the new integer-overflow
guard in `ivt_layout()` rather than throwing, and ledgered `supported = FALSE`
until the `08 00` time table was wired into the count reconcile (below).

### `SP3_RHUXA9_801` — the time table is the count declaration (2026-07-25)

The last UNSUPPORTED file of the SLID-era income collection. Its descriptor reads
`Geography 1 × Rural and urban 5 × Low income cut- 2 × Family size 7 × Date 3386`
— a 237,020-cell cartesian in a **16.7 KB** file, so the pre-flight rejected it.
The `16 00` work of the same day showed the first four counts are *declared*
(1/5/2/7, all `codes_ok`), which isolated the problem to "Date": alone among the
five it carries **no `16 00` block at all**. It carries an `08 00` time-series
member table instead, and that table has been read correctly by
`ivt_f2_time_members()` since the `02`-generation onboarding — 23 populated
slots, dates 1980-01-01 … 2002-01-01, an annual series. The count reconcile
simply never asked it.

The fix is the same shape as the `16 00` one, not a new mechanism:
`ivt_f2_dim_time_declared()` presents the time table's slots in the shape
`ivt_f2_dim_slot_declared()` already consumes, and that function tries it whenever
the `16 00` table is absent or does not validate. Both blocks declare exactly the
same two things — how many members, and at which slots — and a dimension carries
one or the other, never both. The gate is the **dates**: the block is accepted only
if every populated slot resolves to a plausible date and labels are generated, which
a run of bytes that merely looks like a flag array cannot do. Nothing is inferred,
so it stays quiet, exactly as the `16 00` declaration does.

1 × 5 × 2 × 7 × 23 = **1,610 cells**, and the store is completely dense — the table
is a small published matrix of low-income cut-offs, not a sparse count table.
Validation, four internal invariants over the decoded values plus one external
check, all of which a mis-nested layout would break:

| check | result |
|---|---|
| LICO strictly increases with family size, within every (area, base, year) | 230/230 groups |
| after-tax LICO < before-tax LICO, same area × size × year | 805/805 cells |
| LICO strictly increases with year (the series is CPI-indexed), within every cell | 70/70 series |
| LICO strictly increases with community size, within every (base, size, year) | 322/322 groups |

The community-size ordering is the sharpest of the four: the member labels sort
alphabetically into a *different* order than their codebook ordinals (…100,000 to
499,999 before …30,000 to 99,999), so the monotone result confirms the ordinals
drive the nesting, not the labels. Externally, the 1992 column reproduces StatCan's
published 1992-base before-tax cut-offs exactly — 1 person: 11,186 / 12,829 /
13,787 / 13,883 / 16,186 rural → 500,000+; 4 persons: 21,050 / 24,142 / 25,945 /
26,126 / 30,460.

Ledgered `TRUE,FALSE,1610` — `strict_clean = FALSE` because the descriptor still
resolves through the accept-all structural walk (`canivt_descriptor_lenient`),
which is a pre-existing loud fallback of this lineage, not new.

### The detection gate must always return a verdict (2026-07-25)

`ivt_layout()`'s guard covers the stride *accumulator*; it does not cover the
places that later multiply a stride back out by a member count. A header-cache
parse sweep over 1 005 harvested files surfaced the second site — the outer
entry cartesian in `ivt_page_preflight()`'s directory-span check:

```r
for (k in (ocount * ostride - 1L):max(0L, ocount * ostride - 65536L))
```

On `Alternative.cfm_PID_1195_EXT_IVT` (a 53 KB body whose descriptor reads out to
four dimensions of 3 386 / 3 373 / 3 383 members, striding 33 554 432 entries) the
product is **113 514 643 456** — about 440× the addressable extent. In integer
arithmetic it is silently `NA` ("NAs produced by integer overflow"), and the `NA`
reached `ivt_dir_entry()` as `"NA/NaN argument"`, so **`ivt_is_supported()` threw
instead of returning `FALSE`**. A detection gate that errors is worse than one
that rejects: callers sweeping a catalogue cannot tell "not an IVT we model" from
"canivt is broken".

The rule, now shared by all three sites that turn an entry index into a byte
offset (`ivt_entry_addressable()`): entries are 8 bytes and are reached as
`idx0 + 8L * k`, so any index above `(.Machine$integer.max - idx0) %/% 8L` is not
merely absent from the file — it is unrepresentable, hence a misread descriptor.
Indices are computed in **double** and checked before coercion.

- **span check** — unaddressable top ⇒ `FALSE` (clean unsupported verdict).
- **doubled-corner overshoot probe** — unaddressable corner ⇒ *skip the probe*.
  That corner is deliberately outside the modelled cartesian, so on a legitimately
  large layout it can exceed the range on its own; no entry there is exactly what
  a `NULL` read means, and treating it as evidence against the nesting would
  reject good files.
- **`ivt_decode()`** — checked once before the cartesian is materialised, since
  decode is reachable without the gate (directly, or with a caller-supplied
  `lay`).

The search window is unchanged (`ktop:max(0L, ktop - 65535L)` is the same 65 536
entries as the old expression, verified for every top value). Gates after the
fix: corpus ledger FAIL 0 / PASS 346 with cell counts unchanged, geo snapshot
FAIL 0 / PASS 238, unit suite FAIL 0 / PASS 1110.

### The `16 00` mid-section — the file declares its members (2026-07-25)

`81 02 <alloc-u16> 16 00` was known to declare the slot *allocation*
(2026-07-23, below); what followed the four header bytes before the member-code
array was not. It is **22 bits per allocated slot**, byte-pair-swapped and
MSB-first like every other bitmap in the format, the run padded up to an even byte
count. Bit 0 is LIVE; bits 1..12 are the member code's length in **unary** (`L`
ones then a zero); bit 18 says one extra byte follows this slot's code; bit 19 is a
rare flag of undetermined meaning (1 028 slots corpus-wide); bits 13..17, 20 and 21
are never set on any file in the corpus; an all-zero record is a slot that was
never allocated. Field table in [`markers.md`](markers.md) §E.1a.

> **Corrected 2026-12-03.** Two of those readings were wrong, and they are why
> eight dimensions looked undeclared. The unary length runs over bits 1..17
> (13-character codes exist). Bits 18 and 19 together are the zero-suppression
> mask of a u16 stored after the code — low byte, high byte, each present only
> when non-zero — and that u16 is the directory entry of the member's group
> block (§E.1b). With both, 2,248 of 2,248 chunks fit. It came out of asking
> why the Business-Register NAICS axis declares 104 live members while 1,366
> were being decoded: the 104 are the members (cells byte-identical either
> way), the rest retained codebook entries.

The decisive check is that the mid-section **predicts the byte layout of the array
that follows it**. Walking the used slots in slot order — a live slot spends
`[u8 len][code]` with `len == L`, a *deleted* slot spends `L` bare code bytes with
**no length prefix**, then `+1` byte if bit 18 — consumes the member-code array
byte-exactly, zero leftover, on **459 of 459** corpus dimensions that own exactly
one such block. A wrong field width or a missed per-slot byte desynchronises within
a few slots and cannot land on the block's end. `ivt_f2_dim_slot_table()` returns
`codes_ok = FALSE` when it does not, and nothing downstream trusts a table that
fails its own walk.

So the count, the deleted slots and the slot *positions* are all **declared**, not
inferred. `ivt_f2_dim_slot_declared()` adopts them and stays quiet — it is reading
a declaration, which is not a fallback. `ivt_f2_dim_slot_expand()`, the margin
heuristic that widened a count to the physical extent, is demoted to the fallback
for dimensions with no readable declared table (chunked codebooks, arrays that do
not walk byte-exactly). The heuristic kept the geometry right but could not tell a
deleted slot from a member: accs "Sex" emitted a phantom sixth "Company" member and
CBP's "EMP. SIZE RANGE" a 12th member `"19"`, both now declared deleted.

The correctness payoff is a data bug it had been hiding. **CBP2008DA and CBP2010DA
were losing 20 live industries each**: "NAT. INDUSTRIES" is 929 members over 949
used slots, the 20 deleted ones scattered from slot 458 to 836, and a count-only
read cropped the array at 929 — discarding the live members at slots 930..949. With
the declared table the industry Total equals the sum of the 928 six-digit NAICS
leaves in **all 312 417** geography × emp-size groups, and the recovered tail
labels are real NAICS (454319 Other Fuel Dealers … 712115 History and Science
Museums). Ledger cell counts 3 957 641 → **4 059 594** and 3 970 492 →
**4 075 156**. Slot positions also need not start at 1 — LFHR `Table-210`'s
10-member "Education level" sits at slots **10..19** of 32, and `table_5_c`'s 215
"Offences" skip slot **98** — so the member arrays are now selected by slot rather
than by a leading run.

Two side findings. SP3_RHUXA9_801's garbage descriptor counts (3338/3386/3378/3338)
read as 1/5/2/7 from the declared tables, which isolated its remaining problem to
the one dimension carrying no `16 00` block and led straight to its onboarding
later the same day (see above). And the accs "Offences" labels, long suspected of a slot misalignment,
were never misaligned — the declared table shows 40 used == 40 live slots
contiguous from 1. They came out in **French on the English path** for an unrelated
and much older reason: a member label may carry a **trailing CR/LF** (one English
record reads `"Criminal Code (without traffic)\r\n"` while the short French array is
unterminated), and the member-run screen rejected any array containing a control
character, so one terminated record discarded the whole English array. The
terminator is record framing and is stripped before the screen; interior control
characters still reject, because those are the footnote/definition prose blobs the
screen exists to exclude. The same rejection had been pushing that file's
*geography* through the entire specializer chain down to the loud last-resort net
(`canivt_geo_unparsed`, English names only); it now reads through the quiet schema
path with both `geo_name` and `geo_name_fr`. Gates: unit suite FAIL 0 / PASS 1128,
corpus ledger FAIL 0 / PASS 346, geo snapshot FAIL 0 / PASS 286 (fixture
regenerated — four rows lose a now-unnecessary `canivt_deleted_slot` /
`canivt_zero_count` fallback, accs changes hash, and the regen picks up 24 corpus
tables the fixture predated).

### Slot-addressed member arrays, and the nine deferred files (2026-07-25)

The nine files the earlier sweeps had diagnosed and deferred were re-fetched into
the corpus. Four of them turned out to need **no further layout work** — the
`16 00` slot table, the under-declared-count reconcile and the `08 00` time table
had already opened them — which is the recurring lesson of this ledger: a
pre-flight rejection is usually a misread descriptor.

`Table_6_c-2009` decoded but read its 225 offences as `"1"`, `"2"`, `"3"`, …
Its `16 00` table declares alloc 256, 225 live members, and used slots
**1..107, 109..226** — an interior hole at 108. The EN and FR label arrays are
**256 records long**, with NAs at exactly slot 108 and 227..256, i.e. the array is
addressed **by slot**, not by member. `ivt_f2_dir_member_arrays()` had two
acceptance shapes — an array of exactly `cnt` records, or one whose *trailing*
padding trims back to `cnt` — and an interior hole fits neither, so the run was
rejected on length alone and the classifier fell through to the ordinal array.
The declared slots resolve it exactly: select `v[slots]`, accepted only when the
non-NA positions are precisely those slots, so a coincidentally long array cannot
sneak in. This is the third thing the slot map turns out to describe, after the
presence bitmap and the member-code array.

Same table, second bug: its geography read `action=loc; form.submit();}">Mandatory
reading`. Every dimension's block directory in this lineage carries a copy of the
UCR **documentation blob** — the "Mandatory reading" HTML — and
`ivt_f2_dir_is_text_block()` did not recognise it, because that recognizer had
been written from the geo-tail note blobs (`[01 01][u16 len-4][01]<text, no NUL>`)
and required both the `01` byte and a payload with no `0x00` at all. The
documentation blob has neither property: its text starts immediately after the
length, and it is NUL-terminated. The framing that *does* separate them is the
member array's own: a member array opens with a u16 record count that must fit the
payload (each record ≥ 2 bytes) and leaves an interior NUL after every record but
the last; a text blob opens with latin1 text, whose first two bytes read as a u16
of at least `0x2000`, and has no interior NUL. All three UCR tables — the new 2009
file and the already-ledgered `table_6_c-ivt-2007` and `table_5_c-ivt-2008`, which
had the same wrong label — now read `Selected Police Services` /
`Services de police sélectionnées`.

Validation of the four onboarded tables is tabulated in
[`coverage.md`](coverage.md); the two sharpest results:

- **`PRNAIC6dec2000`** (Business Register, 14 geo × 930 NAICS-6 × 11 employment
  sizes, 71,794 cells) reconciles **exactly, zero residual, on all four** of the
  file's identities: Canada == Σ 13 provinces/territories (10,230/10,230),
  Total (A) == Indeterminate (B) + Subtotal (13,020/13,020), Subtotal == Σ the 8
  size bands (13,020/13,020), NAICS Total == Σ the 929 industries (154/154).
- **`Table-024`** (LFS 1987–2010, 506,131 cells) is estimate data rounded to 0.1
  thousand, so its additive identities cannot be exact — but the residuals are
  **one-sided in the informative way**. The negative tail never exceeds the
  rounding bound of the number of summands (−0.1 for 2 summands, −0.2 for ≤6
  occupation children, −0.3 for the 7 hours bands, −0.4 for the 10 provinces:
  all within ±0.05 per component), while the positive tail runs to 6.7 — the
  suppressed components the store does not carry. A mis-nested layout produces
  two-sided residuals of arbitrary size, so this shape is itself the evidence.
  The independent structural check is exact-by-construction and covers every
  margin at once: `Average usual hours == Total usual hours / Total employed`
  within 0.05 on **68,312 of 68,589** cells. Externally, Canada total employed
  reads 12,333.0 thousand for 1987 and 17,041.0 for 2010, matching the published
  LFS.

`Table_6_c-2009`'s own check is the sharpest test of the label fix: the offence
hierarchy is defined by the labels' indentation, so `parent == Σ children`
**520/520 exact** could not hold if the 225 labels were assigned to the wrong
slots. The clearance identities (`Total == NotCleared + ByCharge + ClearedOtherwise`
and `ClearedOtherwise == Σ its 16 reasons`) are 225/225 exact each.

Gates: corpus ledger FAIL 0 / PASS 374 (131 tables), marker corpus sweep FAIL 0 /
PASS 609, geo snapshot FAIL 0 / PASS 312 (fixture regenerated — the three UCR
rows' hashes change with the recovered name, plus the nine new ledger rows), unit
suite FAIL 0 / PASS 1144 with the two long-standing loud fallbacks (98-10-0662's
synthetic-aggregate `geo_name` fill and `ord-08035`'s inline name subtraction).

The five that still fail the gate are ledgered `supported = FALSE` (`Table-080`,
`PROVSIC2june1998`, `PRVNAIC1dec1998`, `PRSIC2june2001`, `PRVNAIC3_LOC-1`; all
five were onboarded on 2026-07-26 — see "Sparse directories", the directory-tiling
entry and the blank-page/sparse-slot entry below). `test-corpus.R` now asserts
that **every** corpus folder holding an `.ivt` has a ledger row, so a file cannot
again sit un-regression-tested.

### 95f0437xcb01001 / pid59227 — "256 geographies" was the chunk size (2026-07-25)

The second header-harvest sweep turned up two 2001 census tables that decoded
**cleanly** and reported exactly **256 geographies**. 256 is not a census
geography count; it is the codebook's chunk size, and that is what it turned out
to be.

*How it happened.* Both files are the 2001 F-series prose-bleed lineage: French
description text bleeds *between* the two copies of a dimension name
(`"Geographyment.Geographydu tableau est modifi…"`). The doubled-name anchor
therefore drops records — 2 of 3 recovered on one file, 3 of 4 on the other —
and with too few records `ivt_f2_descriptor()` gives up and the descriptor is
rebuilt from the header slot table. That rebuild has no count field of its own,
so it sizes each dimension from its **codebook member array**, which is written
in 256-member chunks. A 53,488-member geography reads back as one chunk: 256.

Both files still passed the gate because a 256-geography layout is perfectly
self-consistent — it just decodes 1/209th of the table (2,510 cells instead of
539,931). This is the same class of failure as the 98-10-0174 mother-tongue
collapse: the misread is in the *descriptor*, and everything downstream is
faithful to it.

*The fix is a declaration, not a heuristic.* The descriptor record was never
missing — only its name framing was unusable. The rebuild does recover the
dimension NAME (from the codebook), so `ivt_f2_desc_declared_count()` scans the
descriptor block for `[u16 count][type][01]<name>`, restricted to the u16-count
storage tags (§D.1 of markers.md — only those can declare > 255) and required to
resolve **uniquely**. `f0 d0 10 01 "Geography"` = 53488; `eb d0 10 01` = 53483.
Wired into both rebuild paths (`ivt_f2_dims_from_slots()` and
`ivt_f2_descriptor_from_slots()` — the second file reaches only the latter) and
strictly one-directional: a declaration may RAISE a chunk-capped count, never
lower a good one. LOUD (`canivt_declared_count`).

*The container is the witness.* With the recovered count the page directory's
outer entry cartesian equals the page count **exactly** — 418 == 418 (ipc 128)
and 6686 == 6686 (ipc 8). No other geography count produces that equality, so
the file's own page geometry confirms the descriptor field independently of the
codebook that mis-sized it. `ivt_page_preflight()` passes on both.

*A second defect underneath.* With the right count the cells were right but the
geography LABELS were shifted by 512 — two chunks — past a point: Ontario's real
4,219,410 sat at member 17342 while member 17854 carried the "Ontario" label, and
Toronto's 943,080 appeared at two adjacent members. The positional reader
`ivt_f2_geo_inline_dir()` was assembling 622 of the 624 blocks the 209-chunk group
geometry needs, because `ivt_f2_is_ordinal()` had classified two directory entries
(396 and 771) as ordinal delimiters. They were not: the 2001 DA codebook stores
geographically consecutive DAs, so a 256-member chunk can be perfectly consecutive
(`35210433, 35210434, …`) and is byte-indistinguishable from an ordinal run. Two
blocks short, geography fell through to the loud dedup/regex scan, which
reassembles chunks in the wrong order.

An ordinal run **indexes members**, so it cannot exceed the member count. Bounding
the test on `n` (`max(iv) <= n`) separates the two cleanly — DA codes are eight
digits, ordinals run to 53,488. Applied at the `ivt_f2_geo_inline_dir()` call site,
which is the one with a count in hand. The positional reader now returns all
53,488 members with **zero duplicate uids**.

*Validation, on the files' own arithmetic.* Both are random-rounded to base 5, and
that is exactly what makes them self-validating — every additive residual must be a
multiple of 5 and bounded by the number of summands, which an incorrect layout
cannot fake:

- `95f0437xcb01001` (539,931 cells): of its four "2000 Household" members only
  *Number* is additive (the others are average / median / standard error). On it,
  Canada == Σ 13 provinces at all three household sizes with residuals 0 / −5 / −5,
  and the 288 CDs — the true 2001 count — over-sum by 25 across 288 units. The
  household-size marginal 2,976,875 + 8,586,100 vs 11,562,980 is one step again.
  Canada's 11,562,980 households, 2,976,875 one-person households, $58,360 average
  and $46,752 median 2000 household income all land in the right cells.
- `pid59227` (2,334,008 cells, 53,483 geo × 4 tenure × 9 construction period × 4
  condition): **all 144** dimension combinations have Canada − Σ provinces ≡ 0 mod 5,
  range ±20, mean −0.4; across the 288 CDs all 144 likewise ≡ 0 mod 5, range ±85.
  Each dimension's Total == Σ its members with max deviation 25 / 40 / 20. The
  rounding signature holds across the whole four-dimensional nesting.

### Sparse directories — the container is the third count witness (2026-07-26)

The last sizeable UNSUPPORTED cluster was labelled "sparse / over-walked
directory": the Business-Register CD/CSD and provincial NAICS tables, plus the
`CDNAIC3_LOC-1` file that *was* supported but knowingly partial. The label was
wrong in an instructive way — **nothing about those directories is sparse in a new
sense.** The directory pads the outer levels to powers of two exactly like every
other level, and a window the writer never populated is a zero entry, the same
"absent" the decoder already understands for a wholly suppressed geography. What
made them look fragmented was reading a correct directory against a **wrong
count**.

*The measurement that settles it.* `CDNAIC3_LOC-1`'s sub-sector dimension spans
11 windows (1,366 members at `ipc = 128`), so the directory allocates
`nextpow2(11) = 16` entry slots per geography. Walking its 5,024-entry cartesian:
314 non-zero entries, **every one at window slot 0**. `CDCSDNAIC3dec2006`: 94,832
entries, 4,305 non-zero, all at slot 0. And the referenced pages are
**byte-contiguous** — every inter-page gap is exactly 0 across the data region —
so no unreferenced page hides between them. These products publish the 3-digit
NAICS level only (their names say `NAIC3`) while the codebook ships the whole
hierarchy: Total + 103 three-digit + 328 four + 2 five + 931 six + 1 blank = 1,366.
The 6-digit sibling `PRNAIC6dec2000` populates all 8 windows of the identical
model, which is what makes this structural rather than a special case.

That also answers the older 133,217 vs 162,127 question. **The stride is the count
witness**: 16 slots per geography is the file declaring an 11-window dimension —
a ~104-member dimension gets one slot — so 1,366 is right and 162,127 cells is the
whole file, not a partial read.

*The general lesson, wired in.* There were two count witnesses (the descriptor
record, then the codebook). The container is the third, and the only one that can
outvote both: `ivt_dir_outer_count()` (decode.R) builds the layout the earlier
witnesses imply, walks the **outermost paged dimension** across its own allocated
capacity, and extends the count to the last member whose entry decodes **and
carries cells**. Three gates keep it honest:

- it needs ≥ 2 paged levels — with one, the entries count *windows*, not members;
- it declines where the dimension has slot holes (the declared slot map already
  owns that geometry);
- the scan cannot stop at the first gap, because an empty geography is a real
  member — `CDCSDNAIC3dec2006` has two of those among the 13 members it recovers —
  and it cannot run away into the codebook, because an offset that is not a page
  ends the scan.

It runs last inside `ivt_f2_dim_count_reconcile()`, only ever raises, and is LOUD
(`canivt_container_count`).

*What `CDCSDNAIC3dec2006` needed beyond the count.* Its descriptor under-declares
geography by 13 (5,914 vs 5,927 — the recovered members are exactly the provinces
and territories, summing to 2,311,337). Its geography codebook arrays are
**positional**: interior blank records are members, not padding. The first
alignment attempt dropped blanks and the leading record, and CD == Σ CSD then held
on only 9 % of rows with absurd values; the file's own `_Sort` code array (entry
17, 1,024 values) decided it — a 100 % match at the positional offset, so blanks
are members and record 1 ("Newfoundland and Labrador") is a real province-level
member. Positional assembly gives CD == Σ CSD exact on 142,948 rows. Its labels are
combined strings in a **code-first** shape, `"<code> - <name>"` ("1001101 -
Division No.  1, Subd. V"), added as `IVT_F2_INLINE_PAT4` — the code must be ≥ 3
digits and the pass runs last, after all three code-trailing forms, so no existing
vintage is touched. And the inline reader had to be allowed to run at all: it used
to decline on the mere *presence* of a geography field dictionary. A **DGUID**
schema does mean the positional attribute layout, but a **custom** dictionary
(`"English Label"`, `"Etiquette"`, `"Type"`, `"_Sort"`) names the file's own
combined columns, so the guard now distinguishes the two.

*Validation, on the files' own arithmetic and against each other* (no external
ground truth exists for the Business Register at this vintage): `CDNAIC3_LOC-1`
162,127 cells with four identities exact and zero residual (EMP Total ==
Indeterminate + Subtotal 26,438/26,438; Subtotal == Σ the 8 bands 24,899/24,899;
NAICS Total == Σ the 103 three-digit industries 3,306/3,306; province == Σ its CDs
+ residue 10,903/10,903). Cross-file: its 13 province rows equal
`PRVNAIC3_LOC-1`'s cell-for-cell on 10,903 (geo, sub, emp) triples, max abs 0 —
two files whose dimension order and straddle geometry differ, agreeing exactly.
`PRVNAIC3_LOC-1` 12,022 cells, Canada == Σ 13 provinces 1,119/1,119.
`CDCSDNAIC3dec2006` 740,237 cells, province == Σ CD 11,002/11,002 exact (which
covers the 13 recovered members); CD == Σ CSD exact on 98.83 % of rows, the 16
differing CDs carrying unlisted CSD detail (max 1,663), not misalignment.

Still refused: `PROVSIC2june1998` and `PRVNAIC1dec1998`, whose directories put
each province's pages at slot 0 **plus slot 10** (or 0 and 5) of a 16-entry
stride, where the positional model produces consecutive window slots — a genuinely
different packing, not a count problem. (Both onboarded later the same day: the
first by the directory-tiling stride rule, the second by the blank-page and
sparse-slot rules — see the two entries at the foot of this file.)

### 97-570-X1981006 / -007 — the container vetoes a chunk-run count (2026-11-10)

Issue #3 reported `97-570-X1981007` (1981 CT profile, Part B) refused while its
siblings "decode fine". One of those siblings did not: **`97-570-X1981006`
(Part A) decoded WRONG** — 209,516 cells on 37 of its 73 characteristics, spread
over geography ids up to 6,666 — behind a `canivt_chunked_count` warning. It was
never in the ledger, so nothing caught it.

Both files declare 3,338 geographies, and the chunk-run recovery replaced that
with 6,666. The geography codebook is laid down as **four** copies of
`13 × [256] + [10]`, but two of the four 10-member partials read as ordinal runs
and are skipped, so `ivt_f2_slot_chunked_count()` saw 52 full chunks against two
partials: two runs of `26 × 256 + 10`. The arithmetic is self-consistent; it is
just counting the wrong thing.

The page directory says which count is right, twice over:

- **Windows per member.** 3,338 geographies need two 2048-position windows,
  6,666 need four. The directories hold exactly `2 × members` contiguous entries
  (146 = 2 × 73; 828 = 2 × 414). Read four-wide, 006 folds two characteristics
  into each "member" and reaches member 37 of 73 — past the span check's halfway
  line by one — while 007 reaches 207 of 414 and fails it by one. The refusal
  and the misdecode are the same bug on either side of an inequality.
- **The last window's padding.** Under 6,666 the last window holds 522 real
  positions, yet its pages carry ~1,275 values. A value in the padding tail has
  no member to belong to. (`ivt_decode()` drops that tail silently, which is
  how 006 lost cells without a word.)

`ivt_count_contradicted()` (decode.R) asks exactly that of a set of counts —
the detection gate, plus no value past `count − (windows − 1)·ipc` in the last
window — and `ivt_f2_dim_count_chunk_veto()` (dimdir.R) makes the chunk-run
adoption provisional: withdrawn when the container contradicts it and does not
contradict the descriptor. Every table where the descriptor really was short
keeps the recovery, because there the descriptor's count cannot read the pages
either. Corpus effect: the two new rows, nothing else moved.

Validation (file-internal, no external truth): both decode strict-clean at
1 × 73 × 3,338 = 236,341 stored / 243,674 grid and 1 × 414 × 3,338 = 1,234,912
stored / 1,381,932 grid (15,318 flagged, all legend-named). 36 CMA/CA rows +
3,302 tracts in each, identical geography names; each CMA's population within
random-rounding distance of the sum of its tracts in Part A (max |d| 85 over
36); Part A 100 % population vs Part B 20 %-sample population correlate at
0.999997 over all 3,338 geographies. St. John's reads 154,820.

Left open: the padding-tail drop in `ivt_decode()` is still silent, and the
chunk-run reader still skips partial chunks that look ordinal — the veto guards
the consequence, not the cause.

### ea_profile_1986_2A / 2B — a description + code dictionary is not an EN/FR pair (2026-11-10)

Issue #5: the 1986 EA profiles returned `geo_uid = NA` for all 44,042
geographies, with the 8-digit EA identifier in `geo_name_fr`. The geography is
stored data-style (`ivt_f2_geo_datadim()`), and its field dictionary is
`Geography desc. | Geography code | _Sort` — a description and a code, no
language pair. The generic label reader knows only the English / French
vocabulary, so it took the two dense runs for a language pair by content score
(loudly) and the code landed in the French column. `ivt_f2_geo_field_role()` did
not recognise "Geography code" at all (`GEO.?CODE` allowed one character between
the words).

`ivt_f2_geo_datadim_declared()` now reads such a dictionary by its own
declaration, ahead of the generic reader: the dense (non-`_`) fields must all
carry a role, exactly one of them the name, none French, at least one a code,
and be as many as the dimension's text runs — then run *i* is field *i*. A
declared code with no separate UID column is the member's identifier and is
surfaced as `geo_uid`. Still `canivt_geo_datadim` (loud); the content-score
language warning no longer fires on these files.

Validation: 44,042 unique 8-digit `geo_uid`s, set-equal to `EAUID` in the 1986
geographic attribute file (0 missing either way), identical and in the same
order in 2A and 2B. The description is the EA's CSD name with its type appended
("BRIGUS T", "NORTH RIVER CO"): `CSDNAME` is a prefix of it on 99.0 % of EAs.

Left open: `canivt_descriptor_reloc` ("`@32` does not resolve; located by
signature scan") fires 17 times in one `ivt_metadata()` call on these files.

### ea_profile_1981_2B — rows 418–422 are wrong IN THE SOURCE FILE past EA 4,096 (2026-11-10)

Issue #6: the last five characteristics (the shelter-cost rows: average gross
rent, rent > 25 %, owner one-family households, average owner payments, owner
payments > 25 %) decode to implausible values. **The decode is right; the file
does not hold the expected values.** Recorded so it is not re-investigated.

- Layout: 2,048 EAs per page, 21 windows × 422 characteristics. All 8,862
  directory entries are populated and the pages tile bytes 165,652–29,720,040
  exactly — no gap, no overlap, nothing unreferenced. All five rows carry the
  same `82 01 80 08` (int16) pages as their neighbours; no cell is flagged.
- The break is at **EA 4,096 exactly** (two pages), on all five rows and on no
  other. Before it the rows are plausible (rent median $253; rows 419/422 97–98 %
  multiples of 5; row 420 correlates 0.94 with owned dwellings). After it they
  are not (rent median $29; 3 % and 19 % multiples of 5; rows 420/421 nearly
  empty — their pages shrink from ~3,500 to ~550 bytes).
- EA 4,096 is `24001253`, mid-Quebec: the break is not geographic. Row 420's EA
  sum is 9.7 % of the Canada total; 4,096 / 41,197 is 9.9 %.

The original is dated 2008-08-11, two years after the other three EA profile
files of the same delivery. No warning was added: it could only be a content
plausibility heuristic, and the file's own status mask says nothing here.

### ea_profile_1981_2A — a descriptor head detached from its records (2026-11-10)

The second file of issue #3: the 1981 EA profile 2A read **0 dimensions** while
its sibling 2B decoded. Nothing about the container was different. `@32` is
zero, so `ivt_f2_descriptor_offset()` went to the master directory, took the
first row carrying the `81 01 20 00 f0` signature, and walked 4,000 bytes from
it — but that row points at a copy of the 15-byte head at 6,009,508, followed by
codebook bytes. The dimension records sit at 1,433, where they always do, behind
a head slot at 1,418 that has been overwritten.

The master directory had been saying so all along. Measured over the corpus, its
row [2] is the records block (`81 02 <ndim> 00 <u16 len>`) and row [3] the head;
the old comment called them "the descriptor" and "a 15-byte EOF trailer". The two
are adjacent on almost every file, which is why one offset had always been
enough. `ivt_f2_detached_records()` checks the head row for an `81 02` block at
its end and, finding none, starts the walk at the records block named in the row
before — returned as `records − 15` so every caller's window reads the bytes it
reads on an attached layout. Both blocks come from the directory; nothing is
scanned, so the path is quiet.

Result: `Characteristics EA '2A' Profile` (70) × `Geography` (41,197), 2,257,784
stored / 2,883,790 grid, EN + FR member labels. Validation: the 41,197 geography
codes are identical to 2B's, member for member; EA populations sum to 24,342,875
against the published 24,343,181 (every count is a multiple of 5 — random
rounding); population == age total and both dwelling totals agree exactly on
every EA; male + female, husband-wife + lone-parent, owned + rented each within
±10 of their total on 100 % of EAs; 8.28 M households, 6.32 M families. Not
strict-clean: the geography record is framed `[u16 count][10]<name>` with no `01`
separator, the same `canivt_descriptor_lenient` 2B raises.

One other table moved. `CRO0163850_CT6` has a valid `@32` head whose inline
records are a **stale copy** (framing bytes overwritten, pre-rename names such as
"Household Income CAN Quartile Ranges (7)" on a 5-member dimension); the live
block is the directory's. It now reads the live names with the strict walk and
no lenient warning — the same names its sibling CT7 carries — with counts and
all 545,481 cells unchanged. Its `cells` column slugs change accordingly. 24
`02`-generation files resolve to the records block the same way with identical
dimensions and warnings.

What that paragraph used to list as left open — the concatenated names and the
`FACET04` literal — is the next entry.

### The descriptor was never text: zero-suppressed records (2026-11-10)

Two loose ends from the entry above looked unrelated. The custom-extract names
came back concatenated ("Housing TenureHousing tenure (5)"), because the
"doubled name" splitter expects the second copy to repeat the first. And the
title was whatever followed the literal `FACET04`, so the files signed
`FACET01`–`03` had none.

Looking for a length field ahead of the title text turned up something else. The
title block opens `81 01 04 03 ff ff ff ff …`; `0x0304` is 772, and the run of
`ff` is exactly as long as a bitmap over 772 bytes would be if the text were
dense at the front. Read as a mask — pair-swapped, MSB-first, the same
addressing as a value page's presence bitmap — its popcount equals the number of
bytes that follow, to the byte, and those bytes dropped into the set positions
give `FACET04`, then three strings each starting on a 255-byte boundary. The
block is a 772-byte record with its zeros removed.

The same rule was then tried on every `81 01` / `81 02` block in every master
directory in the corpus: **790 blocks, 790 exact fits** (padding bits zero, no
stored zero, end at the directory entry's end). The dimension records block is
`81 02 <ndim> 52 00` — `0x52` = 82 bytes per dimension:

```
[u32 count][u32 type][u32 flag][char name[16]][char description[50]][u32]
```

That one layout explains every special case the byte walk had accumulated:

- the "truncated first copy (~14 chars)" is a 16-byte field with a terminator;
- "u16 counts are tagged by the type byte" is a u32 whose zero bytes are absent;
- the Business Patterns "geography record with no `01` separator" has flag 0;
- the "double-01 ambiguity" is count 1 beside flag 1 with type 0 between them;
- prose "bleeding into" a 2001 descriptor ("Geographyens (pGeographytut de r")
  is stale buffer content left in the name field AFTER its NUL terminator — the
  string ends at the NUL, and the record reads "Geography" / "Geography".

`ivt_f2_descriptor()` now unpacks the block first (`records.R`). Corpus effect,
measured by snapshotting every file's descriptor before and after: support
verdicts and member counts identical on every file but one; **38 files lose
their descriptor fallback warnings** (`canivt_descriptor_lenient`,
`_from_slots`, `canivt_declared_count`, several `canivt_chunked_count`), because
the count that used to be rebuilt from the codebook is simply declared; 51 files
get corrected names. The one count change is `00040231`, whose block declares a
third dimension — a one-member "Date" the walk never saw; its 6,540 published
rows are unchanged and gain a `date` column, like its siblings `00040200/207`.
Thirteen ledger rows become fully `strict_clean`; stored cell counts are
identical on all 178.

Two things the declared read does **not** settle:

- On the `02 00 20 00` generation the record count is not always the member
  count — the sub-A Business-Register files declare PROV/CAN 15 where the
  reconciled read has 13, CA/CMA 255 for 141. Adopting it lost the sub-A
  reconciliation on five files, so that generation keeps the codebook as its
  count source and takes names and types only.
- Which text field is "the name" is a choice. The rule adopted compares the two
  fields of the record and nothing else: description when the short name is a
  leading copy of it, short name otherwise. It reproduces what the walk returned
  on the census lineage and on `CRO0166131`, and makes its sibling `CRO0163850`
  consistent with it ("Housing Tenure", not the concatenation).

The lesson is the one the cell-status tail taught in July: a region that needs a
growing list of framing exceptions is being read at the wrong level. The mask
was in plain sight as the descriptor "signature" — `f0 .. .. 80` are the first
mask bytes of the 32-byte head record.

## Milestones — how the architecture arrived

### The published table becomes the default output (2026-07-28)

The brief was blunt: *the output should resemble the StatCan CSV in terms of
which rows are included and how the symbols and codes are handled; the user does
not care how the data was stored.* Which meant the sparse store had to stop
being the public shape.

**What the CSV actually publishes had to be measured, not assumed.** The census
CSV download is WIDE — `REF_DATE, GEO, DGUID, <dims>, Coordinate,
<lastdim>:member[i], Symbol, …` — with `Coordinate` holding dotted 1-based member
ids for every dimension but the last. Unrolled, 98-10-0040 comes to 12,528 rows
= 174 × 9 × 8: **the entire cartesian grid**, zeros written out explicitly, a
`Symbol` column beside every value. So "which rows are included" is not a
question about the store at all; it is the grid, and the grid is a property of
the layout the decoder already computes.

**The completion rule is the cell-status block's job.** *An absent cell is the
published zero unless its page's status block says otherwise.* Both halves are
read off the file: the grid from `ivt_layout()` (enumerating `coords_of()` over
the whole entry cartesian reproduces `prod(lay$counts)` exactly, no duplicates),
the exceptions from the tail decoded the day before. The rule was then checked
against StatCan's own CSVs on five tables spanning every page class — mask-only,
array-only, no-tail, and mixed:

| table | grid | values | flagged | zeros | rows only in CSV / only in grid | max\|diff\| |
|---|---:|---:|---:|---:|---:|---:|
| 98-10-0040 | 12,528 | 12,469 | 59 | 877 | 0 / 0 | 0 |
| 98-10-0019 | 4,941 | 4,941 | 0 | 1 | 0 / 0 | 0 |
| 98-10-0021 | 890,112 | 835,578 | 54,534 | 130,534 | 0 / 0 | 0 |
| 98-10-0478 | 484,869 | 478,016 | 6,853 | 305,900 | 0 / 0 | 0 |
| 98-10-0655 | 11,154 | 8,554 | 2,600 | 3,650 | 0 / 0 | 0 |

Every symbol cross-tab is diagonal. An independent witness agrees from outside
the file: WDS `getCubeMetadata`'s `nbDatapointsCube` equals stored + flagged on
every sparse cube checked (98-10-0040 11,651 = 11,592 + 59; 98-10-0241
28,599,656 = 7,489,464 + 21,110,192; 98-10-0393 259,297,429 = 27,508,287 +
231,789,142).

**The confirming half is the tables that write no tail.** 36 corpus tables carry
no status information whatsoever (CBP2007/2008/2010DA, the Business-Register /
UCR / older-survey lineages). Under the rule their absences complete to zeros —
the same treatment the CSV-backed tables get for their own tail-less pages, and
98-10-0019 is the proof in miniature: 4,941 grid cells, 4,941 published values,
one of them a zero the store does not hold, no flags anywhere.

**Two deliberate deviations from the CSV**, both stated rather than papered over:
canivt emits `value = NA` for a flagged cell where the CSV writes `0` with a
symbol (missing values are NA, not zero), and it reports the symbol **verbatim
from the file's own `@698` legend**, so `X` where the published legend prints
`x`. Mapping the casing would mean hard-coding external ground truth into the
parse path, which this package does not do.

**Two implementation traps worth remembering.** The per-entry loop had to become
a single-pass `repeat` (every `next` → `break`) so that a directory entry with no
page still emits its coordinates — a geography the file never wrote is still
published, as zeros. And the "unclassified" tally cannot be computed as
`value == 0 & code == 0`: that conflates a *stored* zero with an absence. It
needs an explicit `known` mask over the presence rows and the flagged rows.

**Scale is the real cost.** The corpus grid totals 4,297,528,389 rows against
365,994,134 stored cells — ~11.7×, and nine tables exceed 100 M grid cells (the
largest, `CBP2008DA`, 522.6 M, with no status information at all). Hence
`ivt_complete_budget()` and `getOption("canivt.max_cells", 1e8)`: a clear refusal
naming the size and both escapes, rather than dying in an allocation. StatCan's
own zips for those tables run 279–947 MB, so they publish the full grid too.

### The cell-status block: the IVT does encode missing data (2026-07-27)

The question that opened it: *if a derived CSV has missing values, they must have
come from somewhere in the IVT.* The entry point was the local CMHC 2016 movers
crosstabs (T1/T2/T3) and the CSVs derived from them.

**The CMHC premise did not hold, and that was informative.** Those CSVs have no
missing values at all — every one of T1's 3,024,000 cells is a number, 1,956,209
of them zeros, which complement the presence bitmap exactly (ledger row
`CMHC2016_movers_T1` = 1,067,791 stored cells). Their pages *do* carry an
undecoded trailing block, but it is a bare **1-bit-per-cell absent mask** —
verified across all 87,630 pages as the exact complement of the presence bitmap,
**0 mismatched cells**. Adding it to the page equation closed the byte
accounting completely (`4 + rec_bytes + trailer + popcount·width + tail == size`,
byte-exact on every page), which is what proved there was no room left for a
hidden third state *in those files*.

**The find was on a different marker variant.** Sweeping the corpus for pages
whose slack was not a 1-bit mask turned up `b0` high-nibble `0xa` pages carrying
a block that opens with a 5-byte self-describing descriptor, `[form][02][W]`,
where `W` is **bits per cell**. The `0x55` filler byte was the tell: `0x55` =
four 2-bit `01`s, and the `W = 4` tables fill with `0x11` = two 4-bit `1`s.

Validation used StatCan's own published tables (`getFullTableDownloadCSV`), the
IVT never consulted for anything but its own bytes:

| table | IVT code 2 / code 3 | published `x` / `...` |
|---|---|---|
| 98-10-0040 | 10 / 49 | 10 / 49 |
| 98-10-0655 | 0 / 2,600 | 0 / 2,600 |
| 98-10-0658 | 0 / 1,348 | 0 / 1,348 |
| 98-10-0128 | 389,888 / 1,466,488 | 389,888 / 1,466,488 |

Four tables, both codes, exact — 98-10-0128 alone flags 1.86M cells. Position,
not just count: on 98-10-0655, indexing the array at the presence-bitmap cell
index reproduces the published symbols over all 11,154 cells with **zero errors**;
98-10-0040 joins 59/59 with nothing unmatched either way.

**The consequence for the documented model.** Cross-tabulating presence bit ×
status code × published value on 98-10-0655:

| presence bit | status code | published |
|---|---|---|
| present | 0 | real non-zero value (4,904) |
| absent | 0 | `0.0` — a genuine zero (3,650) |
| absent | 3 | `...` — not available (2,600) |

So "an absent cell is a zero" is **false** wherever a status array exists:
absence is the union of genuine zeros and true missings, and the block is the
only thing separating them. The old note that `0xa` "is **not** a suppression
flag" was wrong; the high nibble selects the tail's kind, and the correlation is
exact over the sampled corpus. (I also wrote here that "an absent cell is a
zero" stays true for every `0x8`-page file. That is wrong too — see the next
section.)

Two traps worth recording. First, a false negative: my first cross-tab reported
3,650 absent cells with *non-zero* published values, which would have broken the
whole model — the published values are written `"0.0"`, and the string test was
`== "0"`. Second, a false positive: on 98-10-0128 the `x` codes aligned perfectly
(389,888/389,888) under an addressing model that is demonstrably wrong for that
table, because its suppression is blockwise, so any within-page permutation
preserves it. Exact agreement on a clustered signal is not evidence of correct
addressing; the scattered `...` signal is what actually tests it.

**What remains open** is addressing, not semantics. 98-10-0655/0658 index at the
padded presence-grid cell index; 98-10-0040 packs tighter (24-byte geography
stride against a padded 128 codes); 98-10-0128 lays per-member sub-blocks shaped
`[8][48 filler][variable data][48 filler]` whose data length varies page to page
(208/200/152 observed) while the counts still come out exact. Until one rule
covers all three there is no parser. Tracked in `coverage.md`.

### The 1-bit mask is a SUBSET, not a complement (2026-07-27, same day)

The prompt for this was a correction and a hypothesis: the CMHC CSVs came out of
the Beyond 20/20 browser, so they are authoritative and not circular; and the
1-bit mask probably encodes a collapsed form of what the 2-bit array says
cleanly. Both turned out right.

The mask is a **strict subset** of the absent cells:

    masked absent    ⇒ genuine zero            (viewer prints `0`)
    UNMASKED absent  ⇒ missing / not available (viewer prints `N`)

Where a table has no missing values the two sets coincide — which is exactly the
CMHC case, and why the block read as redundant. The CMHC measurement is not
refuted by this; it is the *confirming* half. 87,630 pages, 0 unflagged absent
cells, and B20/20-derived CSVs in which every cell is a number.

**The proof needed a table with missings.** `97F0020XCB2001070` (2001, economic
families by income; `counts 14,2,8,282,2`, `ipc 2,282,2`, `straddle 3`, `wc 4`,
1128 cells/page, entry `k = (geo−1)·8 + (number−1)·4 + (earning_window−1)`)
delivered it against the Beyond 20/20 viewer:

| | |
|---|---|
| present cells | 7,396 / 7,396 value-exact |
| absent cells | 474 published `0` + **26 published `N`** |
| `absent − popcount(tail)` | **exactly 4** on all 104 pages of geographies 1–13 |
| | **exactly 0** on all 8 pages of geography 14, never negative |

4 = 2 `N` per earning member × 2 earning members per page; scraping `d2 = 0`,
`1`, `2` separately gives 2 non-numeric each, always at member rows 36 and 46.
The clincher is geography 14 (Nunavut), which publishes `0` at those *same*
coordinates and whose pages have gap 0 — the signal is data-dependent, so it can
only be coming out of the file. Independently, geographies 1, 6, 7, 10 and 11
carry marker `84 01 00 08` — no head and **no tail at all** — and their only
absent cells in the slice are precisely the 2 `N` cells, with zero published
zeros. No tail ⇒ nothing is a zero.

Corpus incidence, over the 106 tail-bearing tables with straddle-window padding
excluded (the padding of the last window otherwise fakes a gap: 98-312's only
gap page was its last, 945 = 9 padding geography slots × 105 cells) and pages
where flagged > absent required to be absent: **six** tables show a real subset
gap — `97F0020XCB2001070` 1.95 %, `SP3_AVQOPM_97F0007XCB2001042` 6.02 %,
`SP3_GPVU3L_00060208` 6.96 %, `SP3_GPVU3L_00060210` 10.27 %,
`SP3_H7WG5V_EDDTAB16` 58.74 %, `SP3_NIQKF5_95f0487xcb01003` 3.24 %. Everything
else is exactly 0.

A two-way census on the marker/symbol correlation, which the new result does not
disturb: 98100045 / 98100466 / 98100179 have zero `0xa` pages and publish no
symbols (98100179 over 5.2M rows); 98100478 / 98100129 / 98100023 have 68 /
1,652 / 1,226 of them and publish 6,853 / 1,485,120 / 913,992 `x`. On 98100023,
**all 2,458 symbol-bearing geographies sit on `0xa` pages and none of the 58,500
`0x8` geographies publishes a symbol**, over a complete 63,404-geography census
— and 98100023's `0x8` gap is exactly 0, so the two findings are consistent.

Three things this does **not** establish, recorded so nobody builds on them:

- the test is a **popcount**, which is invariant to the run-length coding's
  dropped all-zero units. Positional addressing of the mask on run-length pages
  is untested.
- `popcount` can **exceed** the absent count — 97-563-XCB2006072 shows
  `UNFLAGGED −50` with 7 negative pages, `SP3_AAV9RM_97-563-XCB2006058` shows
  −4,101 with 25. That is the writer slack already documented for that lineage,
  but it means a raw count difference is not a safe universal detector.
- `SP3_AVQOPM_97F0007XCB2001042` agrees qualitatively but not cell-exactly:
  `view_N − gap` runs 8–10 on 11 of 12 sampled geographies (only Rainy River
  District matched: gap 40 == `N` 40, flagged 822 == `0` 822), and on some
  geographies `absent ≠ view_N + view_0` by ~2. Stored zeros are ruled out — 0
  zeros in all 9,021,645 stored cells, 0 for the specific geography checked.
  Candidates: per-page writer slack inflating `popcount`, or a viewer
  geography-order/pivot offset. Unresolved.

Two measurement traps cost real time here. `lay$ipc` is indexed by **in-page**
position, not global dimension index, so `lay$ipc[lay$straddle]` silently
NA-subscripts on wide tables — it dropped 32 tables from the corpus sweep,
including all three CMHC ones, and manufactured false gaps on 98100659/98100662.
The offset is `lay$ipc[straddle − (length(counts) − length(ipc))]`. And the
first sweep counted pages with *no tail at all* (the survey and Business-Patterns
lineages) as all-unflagged; `sl > 0` is required.

### The mask is index-addressed — and it is wired in (2026-07-27, same day)

The subset finding above was a **popcount** result: it said how many absent cells
the file calls zeros, not *which*. Turning it into a parser needed the mask's
position, and the position turned out to be stored — in bytes that had been
catalogued as pad since the beginning.

**The tail is a sparse array of value-width words, and the index is the whole
pre-value region.** Not a prefix of it: the `b2` trailer *plus* the `32·(b3−8)`
head, exactly what `ivt_value_trailer()` already computes, read in the
container's usual byte-pair-swapped MSB-first convention, one bit per
`width`-byte word. All-zero words are simply not written; index bits past the
last written word are zero. That reframes `b3` as an **index-size code** — a page
needs a bigger index precisely when it has more words to address, which is why
`b3` grows with the geography allocation on the SP3 income lineage.

The gate is a length identity, and it is what makes the reading safe:

    popcount(index) · width == tail length        (tail length from the directory entry's u16 size)

**20,322 / 20,322 tail-bearing pages** across all 106 tail-bearing corpus tables,
then **1,342,037 / 1,342,037 mask pages, 0 unreadable**, re-measured through the
finished decoder. Sizing the index at `rec_bytes / (8·width)` instead — exactly
the words a full mask needs, the obvious guess — truncates it on every page that
also carries the second block, and the identity then fails on 6 of 106 tables.
That failure is how the whole-region reading was found.

Scattering the written words back to their indexed positions rebuilds the block;
its first `rec_bytes` are the mask. Two conventions, both settled by measurement
against the alternative: the mask bytes are **not** pair-swapped (the one bitmap
in the container that isn't), and they are addressed at the **padded
presence-grid bit** (`lay$grid$bit`), not by real-cell ordinal.

**The x87 signalling-NaN artefact.** On float64 pages a mostly-ones mask word is
NaN-shaped, and the writer's x87 load/store quiets it by forcing the top mantissa
bit — destroying one status bit *in the source file*, unrecoverably. The evidence
is a clean split: **0** signalling NaNs survive in 63,582 `width = 8` mask words,
against **374 of 94,893** (5.9 % of the NaN-shaped ones) on `width = 4`, where no
such quieting applies. Counted as `nan_words`; a page with any is not allowed to
report a contradiction. *(Superseded 2026-12-03 — see "The NaN bit, measured
against the values" below: the split is per FILE, not per width, and the
`width = 4` figure was cells with values, not survivors.)*

**The second block, chased and not cracked.** Index bits past `rec_bytes/width`
address a further array on 8 corpus tables (`97-555` 11,463 words down to
`95f0491xcb01004` 3). Its content is packed flag words — `0x3333`, `0x1111`,
`0x33FF`, all-ones, nibbles confined to `{0,1,3,7,b,f}` — written as numbers in
the page's own value type. A 16-variant sweep over per-cell code-array encodings
(widths, orders, offsets, swap conventions) reached a best of **3 / 400 pages**,
and `97F0007` 0 / 107 under every one; its size correlates with no per-cell
quantity. Two false leads are recorded so they are not re-run: it does **not**
resemble the `0xa` `W = 4` form, and it is **not** the cause of `97F0015X`'s
implausible missing count. Left counted (`extra_words`) and reported.

**The second block, cracked (2026-12-03).** The sweep above asked the wrong
question — it looked for a per-cell *code* array laid out from the block's
start. Comparing each word with the mask at the word's own INDEX settled it in
one pass: the word at index `j`, read as a number in the page's value type, is
the mask's u16 at byte `2j` (22,476 of the 23,885 words equal, every one a
subset). The mismatches were then all cleared bits at the end of the run — a
bit-prefix of the mask on 2,135 of 2,322 pages — and the words are
sign-extended (`d8 80 ff ff`, `-1.0`), i.e. int16 values converted with the
page's values. A stale copy of the mask from before the page was widened;
three further tables the ledger had since gained (`94-581-XCB2006004`,
`95F0171X`, `95F0495XCB2001004`) passed the same per-word check unchanged.
What stays unexplained and is not needed: where exactly the copy stops (it
ends before the first value that does not fit int16 on most pages, but not at
it), and why the two Census of Agriculture tables' copies are subsets rather
than prefixes. `ivt_status_stale()`; `stale_words` quiet, `extra_words` loud.

**Wiring it in.** `R/status.R` + `read_ivt(missing = TRUE)` → `x$missing`, a
coordinate tibble shaped like `cells` minus the value, with a per-page-class
tally attached. Off by default for two reasons: the corpus ledger asserts exact
`nrow(cells)` and exact warning sets, which a default-on read would churn; and
completeness is vintage-dependent, so default-on would inject unvalidated claims
into every read. Same precedent as `geo_attributes = FALSE`. The `coords_of()`
extraction in `ivt_decode()` is a pure refactor of the existing coordinate build
— verified by a full-corpus sweep, 0 cell-count mismatches over 133 tables — and
the status read happens **before** `ivt_decode_page()` so a wholly-suppressed
page still contributes its missings.

Every gap is a classed warning, never a silent guess: `canivt_status_unreadable`,
`canivt_status_code_unknown` (a `0xa` reason code the file's own status legend
does not name; it was `canivt_status_block_undecoded` while the array itself was
undecoded), `canivt_status_legend` (no legend declared, so the built-in NDM
vocabulary is standing in), `canivt_status_extra_block`,
`canivt_status_beyond_mask`, and `canivt_status_nan_quieted` (raised through
`ivt_source_truncation()`, so strict keeps it a warning — it is damage in the
source, not a canivt fallback).

**The `beyond` diagnostic, and what it resolved.** A dropped all-zero word means
the mask can stop short of the grid, and every cell past that point reads as
unmasked for want of a word rather than by the file's statement. `covered_bits`
records where the mask actually stops and the decoder counts how many reported
missings fall past it: **2,290,657 of the corpus's 3,674,333**, concentrated in
`97F0015X` (1,929,312 of 2,080,404) and `97F0007` (360,765 of 1,586,079). That
is also the answer to the `97F0007XCB2001042` discrepancy left unresolved in the
section above — its mask stops early (`unm = 18 × (42 − mask_words)`, the
multiples of 108 = 12 × 9), which is neither a viewer offset nor writer slack.

The validated case comes out exactly right: `97F0020XCB2001070` reports 94 mask
pages + 18 no-tail pages, 344 missings over the 86 tail-bearing pages of
geographies 1–13, **0 beyond**, and **0** for Nunavut — reproducing the viewer
measurement cell-for-cell. Ledgered in `fixtures/status-ledger.csv`
(`tests/testthat/test-status.R`), whose two structural columns must never move:
`unreadable == 0` and `contradictory == 0` everywhere.

**Re-measured on the grown ledger (170 tables, same day).** The figures above
were taken over the 133-table ledger; ledgering the remaining corpus folders
added 37 tables (a 38th, `98100044`, was a byte-identical duplicate of the
already-ledgered `98-10-0044` and was removed from the corpus), and
`dev/msweep.R` re-swept the lot. Every one of the 100 existing
`status-ledger.csv` rows reproduced **exactly** — a re-measurement, not a
rebaseline — and both that fixture and `geo-snapshot.csv` now carry one row per
corpus table (the geo regen likewise reproduced all 133 pre-existing rows
byte-exactly, and the 37 new tables raise **no** geography fallback warning at
all). What moved is only incidence: **1,810,626 / 1,810,626 mask pages** (0
unreadable, 0 contradictory) over 105 mask-bearing tables, 1,273,173 `0xa`
status pages over 47 tables, 435,947 `nan_words`. What did **not** move is every
semantic figure: 3,674,333 missings, 2,290,657 of them beyond, 23,885 extra
words, and the same eight missing-bearing and eight second-block tables with
identical per-table counts. The new tables are 2021 NDM and 2016 crosstab
vintages — `0xa` lineages that report no missings of their own.

### The mask says it, and the arithmetic agrees (2026-07-27, same day)

The `beyond` diagnostic above was the one place the mask decoder still guessed.
It counted missing cells past the last mask word a page *writes*, and read that
as doubt: maybe the trailing cells really are all missing, maybe the writer
stopped. 2,290,657 of 3,674,333 reported missings carried the caveat. Both legs
of the answer turned out to be measurable.

**Structural: the index's reach is the real boundary.** The last *written* word
is not an epistemic limit, because the words are addressed by an index whose size
the marker fixes ahead of time. If the index has a bit for word *k* and that bit
is clear, the file is *stating* that word *k* is all-zero — which is exactly
"none of these absent cells is a genuine zero", i.e. all of them are missing.
Only a word the index cannot address at all is unclassifiable. Measured over
every mask page of the corpus:

    index words = 8·(trailer + head)   >=   ceil((max grid bit + 1) / (8·width))
    1,810,626 / 1,810,626 mask pages, 0 short

So `covered_bits` became `min(index words, mask words) · width · 8` and the
corpus `beyond` count went **2,290,657 → 0**, with every missing-cell count
unchanged. The sparse index was never hiding anything; the diagnostic was
measuring sparsity and calling it truncation.

**Semantic: the tables' own arithmetic separates the two halves.** A dimension
with a `Total` member over its detail is a test the file cannot fake, because the
total is published even where the detail is suppressed:

    every absent detail cell masked  =>  Total − Σ detail ≈ 0   (random rounding only)
    detail cells reported missing    =>  Total − Σ detail  > 0   (real, unpublished values)

`dev/mvalidate.R` runs it, self-calibrating: the fully-masked coordinates are the
CONTROL and establish both that the dimension is additive and how much noise the
vintage's rounding adds; the missing-bearing coordinates are the treatment.

| table | dim | control n | control median | within tol | treatment (median residual by #missing) |
|---|---|---:|---:|---:|---|
| `97F0015X` | Age (7) | 34,616 | 0 | 100 % (±21) | 5 · 10 · 15 · 25 · 30 · **35** (`frac > 0` → 1.000) |
| `97F0015X` | Sex (3) | 271,008 | 0 | 84.5 % | 15 · 30 |
| `97F0007XCB2001042` | Sex (3) | 3,053,547 | 0 (mean −0.2) | 89.5 % | 25 · 30 |
| `97-563-XCB2006072` | Age (5) | 457,336 | 0 | **100 %** | — (its missings are elsewhere) |
| `97-563-XCB2006072` | Sex (3) | 679,186 | 0 | 95.1 % | — |

The dose-response is the point: if "unmasked absent" meant zero, both groups
would sit at 0. Instead the shortfall grows monotonically with the number of
cells the decoder calls missing, and where all six age groups are missing the
total exceeds the (empty) detail sum on **69,506 of 69,506** coordinates.

`97F0015X` was the case that looked like a length bug — 93 % of its missings sat
past the last written word, and its per-page unmasked count is a pure function of
mask length (`unm = 18·(42 − mask_words)`, multiples of 108 = 12 × 9). That
relation is a *tautology* of "the writer stops at the last flagged cell". The
arithmetic settles what the shape could not: 38,999 age-Total cells of ≥ 30 have
all six age groups absent, and every one of them is reported missing, **none**
masked — while the cells the mask does call zeros under an all-absent detail run
sit at totals of 10–20, precisely the window base-5 random rounding can produce
from six sub-5 parts. The mask's boundary lands exactly where the arithmetic
says it must.

This also closes the `97F0007XCB2001042` discrepancy (viewer `N` running 8–10
per geography over the *popcount*): the popcount era could not see dropped
all-zero words. www12 was unreachable while this was written, so the viewer was
not re-scraped — the evidence here is internal, and stronger for it, being
3M coordinates rather than 12 sampled geographies.

### The `0xa` reason-code array: one addressing rule after all (2026-07-27, same day)

The mask half shipped with a live gap beside it: 1,273,173 pages over 47 corpus
tables carry the *other* status form, a self-describing array of per-cell reason
codes, and its addressing was on record as lineage-specific. Three packings had
been measured and none generalised — 98-10-0655/0658 indexing at the padded
presence-grid cell, 98-10-0040 "packing tighter" (a 24-byte geography stride =
96 codes against a padded 128), 98-10-0128 in per-member sub-blocks shaped
`[8 codes][48 filler][variable data][48 filler]` with a page-varying data
length. Counts came out exact on every one; only the positions were wrong.

**They were the same rule, read without the sparse rebuild.** The array is
stored exactly like the mask — value-width words selected by the index bitmap in
the pre-value region, all-zero words simply not written — and the earlier probes
read the codes straight off the raw tail bytes. Every dropped word shifts
everything after it, and each table's typical zero-run length produced its own
apparent packing. 92,790 of the corpus's `0xa` pages drop an interior word.
Rebuild first, and the code array sits at a fixed offset addressed at the same
`lay$grid$bit` as the presence record, MSB-first and not pair-swapped, exactly
like the mask.

**The intro is `[01][W]`, not a literal `01 02`.** With the rebuild in place the
first corpus sweep still decoded only 1,099,887 of the 1,273,173 pages, and the
undecoded remainder was *entirely* the `W = 4`, `W = 8` and `W = 1` tables. The
gate had been written against `01 02` — the intro of a `W = 2` page — where the
byte is the width repeated: a `W = 4` page opens `01 02 04 01 04`. Fixing that
took the decode to **1,273,173 / 1,273,173**, and the repeated width is a
genuinely useful gate: a page whose intro disagrees with its header is not a
status array.

Four checks, three of them needing no external ground truth:

| check | result |
|---|---|
| length gate `popcount(index)·width == tail length` | 1,273,173 / 1,273,173 pages, 0 short |
| a cell that carries a value has code 0 | every page, every `W` |
| padding ⇒ code 1 | 166,965,381 cells, every width, no exception |
| code 2 / 3 counts vs StatCan's published `x` / `...` | exact on 7 tables |

The padding check is the strong one: the padding set comes from descriptor and
slot geometry alone and the codes come from tail bytes alone, so two wholly
independent derivations agree cell-for-cell over 167 M positions. The published
counts add 98-10-0023 (913,992 `x`), 98-10-0129 (1,485,120) and 98-10-0478
(6,853) to the four validated earlier.

It shipped that day at `W = 2` only, on a reading of the padding check that was
**one implication too strong** — see the next section, which corrects it.

**What it changes.** `x$missing` gains a `status` column, or `NA` where only the
bare mask spoke. Corpus missings go 3,674,333 → **622,290,283** over 43 tables
(624,500,113 over 54 once the width gap closed, below),
dominated by sparse NDM crosstabs whose grid is mostly `...` (98-10-0393 alone:
231,789,142 against 27,508,287 stored cells). Nothing else moved: `dev/msweep.R`
reports 0 cell-count mismatches, 0 errors, and `unreadable` / `contradictory`
still 0 corpus-wide — the latter now also enforcing present ⇒ code 0 across
1.1 M status pages.

### `W` is a storage choice: one vocabulary at every width (2026-07-27, same day)

The gap left above was "the `W = 1/4/8` vocabularies are unvalidated", and the
argument for it was two measurements: codes **above 3** occur (2,106,327 absent
cells), and code 1 lands on 68,850 **real** cells — "so `1` is not filler
there". The second half of that was the mistake. The padding check is
`padding ⇒ code 1`, which is what was measured; it was written down as an
equivalence, and the 68,850 counterexamples to the *converse* were then read as
evidence that the wider widths meant something else.

They are not counterexamples. Code 1 says **"nothing here"**, and the grid — not
the code — says which nothing: at a padded position it is filler, at a real cell
it is the published `..`, *not available for a specific reference period*. The
decoder never has to choose between them, because `coords_of()` already drops
padded positions on geometric grounds; whatever survives that filter is `..`.

Three things then fall out at once:

- **Width is storage.** `ord-08035_ct1_2021` and `SP_U649IE_optab13` each mix
  `W = 2` and `W = 4` pages, and 98-10-0002 splits its 612 `..` as 12 on `W = 1`
  pages plus 600 on `W = 2` pages — the same code, the same meaning, across a
  width change inside one file. A page uses the narrowest width holding its
  largest code (`W = 8` pages, topping out at code 8, are the one over-wide
  case).
- **Code 3 was mislabelled.** The published legend is `..` = *not available for
  a specific reference period* and `...` = *not applicable*; code 3 is `...`, so
  its `status` string moves from `"unavailable"` to `"not applicable"`, and the
  new code 1 takes `"not available"`.
- **The validation closes in both directions.** Ten NDM tables, every published
  symbol matched by a code count and no code left without a symbol: `..`
  98-10-0002 (612), 98-10-0013 (330), 98-10-0010 (0); `x` 98-10-0023 (913,992),
  98-10-0040 (10), 98-10-0128 (389,888), 98-10-0129 (1,485,120), 98-10-0478
  (6,853); `...` 98-10-0655 (2,600), 98-10-0658 (1,348), 98-10-0040 (49),
  98-10-0128 (1,466,488), 98-10-0002 (735), 98-10-0013 (212). Present + absent
  reproduces each published grid exactly. `E` and `r` never appear, which is the
  confirming detail: they attach to cells that *carry* values, and every present
  cell is code 0.

The measurement was `dev/wtruth.R` — a whole-corpus census of code × cell class
(present / padding / absent) at every width, the class derived from the layout
alone. It is dev-only by design: the package must never learn a code from a
published CSV.

**What was left.** Codes 4, 5, 7 and 8 — 2,106,327 absent cells over 13 tables —
were counted and named (`canivt_status_code_unknown`) and contributed no missing
cell. That gap was recorded as blocked on ground truth: 98-400-X2016203's Beyond
20/20 viewer is retired (every `Rp-eng.cfm` / `CompDataDownload.cfm` request
302s to `srvmsg404.html`) and the `SP3_*` / `SP_*` Borealis deposits ship the
`.ivt` alone. It closed the same day, from the file itself — see below.

### The codes are numbered by the FILE: header slot `@698` (2026-07-27, same day)

"One vocabulary at every width" is true *within a file* and false across the
corpus. The search for a published CSV to read codes 4/5/7/8 off was the wrong
search: **every table carries its own status legend**, and the header points
straight at it. Header slot **`@698`** is a u32 to an 8-byte entry array — the
same `[u32 off][u16 len][2B]` shape as `@712`'s data-quality-flag legend
(`ivt_f2_dqf_legend()`), which is why the structure was recognisable on sight
once the pointer was found.

- Entry 0 is the **index array**: `[04 02][u16 n_codes][u16 per_code]` followed
  by `n_codes · per_code` u32 entry indices. `per_code` is the records-per-code
  stride — **2** where the legend is bilingual (EN then FR), **1** where the file
  writes English only (`ord-08035_ct1_2021`). Reading it as a constant 2 is what
  made that file look like it had no legend at all. Entry 1 is blank; code `k`
  is the record at index `per_code · (k − 1) + 1`.
- Each record is `[82 01 | 02 01][u16][flag bytes][u8 sym_len incl NUL][symbol]
  [00][u16 text_len][text]`, latin-1 (`95 95` = `..`, `78` = `x`, `ae` = `®`).
  The flag run is 1, 5 or 7 bytes, so the symbol is found by scanning for the
  promised NUL terminator rather than at a fixed offset. A record **may append a
  second string** — the survey lineage writes its default-missing-value wording
  after the label — so the gate is "the text fits", not "the text consumes the
  record exactly"; requiring exact consumption is what left code 1 unnamed on
  `SP3_A2FD0W_02560006` and `SP3_WLOGGX_00040207`.

Four distinct vocabularies fall out, and the previously hard-coded one is only
the first of them:

Seven distinct legends over the 115 corpus tables that declare one:

| lineage | n | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---|--:|---|---|---|---|---|---|---|---|---|
| NDM census (`98-10-xxxx`) | 51 | `..` | `X` | `...` | `F` | `0 s` | | | | |
| profiles 1981–2011, 2016 `98-400-X`, 2021 custom | 31 | `-` | `..` | `x` | `...` | `F` | | | | |
| 2011 NHS (`98-312-X`, `99-012-X`) | 2 | `-` | `..` | `x` | `...` | | | | | |
| Business Register / Business Patterns | 13 | `-` | | | | | | | | |
| Borealis survey (UCR, `00040xxx`, `SP3_RHUXA9_*`) | 13 | `•` | `••` | `0 s` | `x` | `®` | `•••` | `  ` | `F` | `z` |
| Borealis justice (`table_5_c` / `table_6_c`) | 3 | `-` | `#2` | `#3` | `#4` | `#5` | `#6` | `#7` | `#8` | |
| Borealis `optab` | 2 | ` ` | `..` | `--` | `x` | `...` | `F` | `xx` | | |

So 98-400-X2016203's 1,275,435 code-4 cells are `...` **not applicable** — its
legend simply starts one symbol earlier than NDM's — not the `F` the
cross-classification argument above guessed at. Codes 7 and 8 on the `SP3_*`
tables are *data not available for this reference period* and `F` *too
unreliable to be published*; code 5 on `SP_BXW0XU_optab12` is `...`.

Three confirmations that this is the right structure and not a coincidence that
parses:

- **The validated NDM counts do not move.** Codes 1/2/3 on 98-10-0002 / 0013 /
  0023 / 0040 / 0128 still reproduce every published symbol count exactly, which
  they must — the NDM legend *is* the vocabulary that was hard-coded.
- **A grid closes that could not close before.** `SP3_A2FD0W_02560006`:
  230 published + 130 missing (68 code 1 "No data" + 62 code 7 "Data not
  available for this reference period") = 360, its whole grid.
- **Coverage is total where it matters.** All 47 corpus tables that write a
  `0xa` array declare a legend; `n_unknown` is 0 across the ledger. The tables
  that declare none (`@698` = 0) are older 02-gen survey files and mask-only
  lineages, which never write a reason code.

This also fixed a **shipped correctness bug**: the hard-coded vocabulary
mislabelled the 2016 `98-400-X`, 2021 custom and all `SP*` lineages, whose codes
1–3 are not NDM's. `x$missing` now carries a `symbol` column alongside `status`,
the legend travels on `attr(x$missing, "legend")`, and `IVT_STATUS_VOCAB`
survives only as a loud fallback (`canivt_status_legend`) for an unseen file
that declares nothing.

### Unified cell decode & metadata

One `ivt_layout()` + `ivt_decode()` (`decode.R`) decodes every table, reproducing the
two former decoders **byte-identical** on all six reference tables, fully
name/type-agnostic. `read_ivt()` / `ivt_metadata()` run **one** descriptor-driven
metadata path for every family; the hard-coded `IVT_DIMS` / `ivt_read_codebook()` /
`ivt_pick_english_block()` table is gone, as are the family-1 branches in `ivt_tidy()` /
`print.ivt()` and the separate `ivt_f2_read()`.

Member labels are anchored on the codebook's per-dimension **doubled-name marker**
(`81 02 02 00` + name, the same string the header descriptor stores), which sits
immediately after each dimension's EN member block. That anchor closed the last label
gaps: 98-10-0077's `Ages`(18) (its EN block carries 2 leading framing records) and
`Year`(2) (a reference period with no ordinal block), and 98-10-0662's two 6-member
language dimensions, which share a count and collapsed under the old count-keyed store —
`ivt_f2_dimensions()` resolves same-count dimensions **by name**. Full dimension names
come from the header Variable List matched to the descriptor **by count** (display order
≠ storage order in 98-10-0241, and the `(3C)`-style flagged count is parsed).

### Declared slot allocation — the paging geometry is metadata (2026-07-23)

A corpus-wide census of the `81 02 <u16> 16 00` member-code blocks (and the `08 00` time
tables) found their leading u16 is a per-dimension **member-slot allocation**, present
for EVERY dimension of EVERY corpus table across all generations. It equals
`nextpow2(count)` on every supported dimension except exactly one — Table-023's Hours,
32 slots for 10 members — which is precisely the lone table that had needed the doubled
directory (windows-of-4 over 32 allocated slots = 8 directory slots).

`ivt_layout()` now pads every nesting level (presence bits **and** directory strides) to
the declared allocation, falling back to `nextpow2(extent)` only when the declaration
cannot hold the members (chunked >1024-member dims declare a block-local 1024).
Byte-identical corpus-wide; a full directory scan confirmed the padding is genuinely
empty. `ivt_survey_double()` deleted. Retro-confirmation: the deferred Table-024 "ipc
mismatch" (in-page occ 2, 17 windows) is exactly what the rule predicts (Hours 32 ×
Timeseries 32 = 1024-bit inner block).

Same pass: the dense-array pre-records marker is accepted as the single-bit-byte CLASS
(Table-023's English Sex block carried the never-catalogued `0x04` and was silently
dropped, labelling the dimension French); and `ivt_f2_dim_dict_en_first()` reads the
remaining declared `04`-gen language vocabularies (`Description`/`Description_FRA`,
`English`/`French|Français`, bleed-tolerant leading-boundary match inside the tagged
`22 00` dict block), so the content-score language fallback now fires on **zero** survey
dims with a declared pair. The `16 00` block's mid-section, still undecoded here, was
cracked on 2026-07-25 (above); the accs Offences labels it was expected to fix turned
out to be a trailing-CR/LF rejection, not a slot misalignment.

### Uniform, content-free geography parsing

Geography is dimension 1 (except the profile lineage) with the same `81 02 02 00`
doubled-name marker as every data dim. There are **two storage strategies**: the 2021
census tables store it as **separate schema-named arrays**, while every **schema-absent**
table stores it as the inline combined block `"<name> (<code>) [<type_abbr>] <dqf>
[(<pct>%)]"`. **DGUIDs are 2021-specific, not "2016+"** — the 2016 `98-400-X` tables
carry no schema and no DGUID.

- **Combined-block (1991/2006/2011/2016)** — the uid is **character**: a bare code (2016
  `01`, 2006 `1001105`), a dotted census-tract code (2011 `0010001.00`), never a DGUID.
  Exact member counts, viewer-validated: 1991 41,859, 2006 57,523, 2011 5,447, 2016
  (98-400-X2016387) 174.
- **2021 chunked DGUID** — no year literal, no hard-coded slot table:
  `ivt_f2_geo_slot_map()` reads each attribute's slot from the file's own schema field
  list; `ivt_f2_geo_groups_chunked()` segments the 256-member groups structurally; the
  fast uid scan hits on the DGUID **shape** `<YYYY><level letter>`, vintage-agnostic.
- **Bilingual names** — `geo_label`/`geo_label_fr` (the display **Member Name**) and
  `geo_name`/`geo_name_fr` (the schema **GEO_NAME**, a bare code for CTs / unnamed DAs).
  Language is decided per group by `ivt_f2_frscore()` because the physical EN/FR order is
  EN-first in most groups but **FR-first in the root group** (0023 stores
  `Terre-Neuve-et-Labrador` first).
- **Member-ordering tail artifacts — FIXED.** The byte-ascending scans with
  first-appearance dedup misordered chunks stored out of byte order; the positional
  directory read exposed silent misorders of 2,435/41,859 (1991), 18,432/57,523 (2006),
  1,351/5,447 (2011), each then validated exact against the viewer's `d0` option order
  (the definitive member-order ground truth).
- **98-10-0013 ADA, three separate bugs**: (a) a `length ≥ 150` floor dropped the last
  group's 71-member trailing partial — the floor is now structural (a small clean member
  array is kept only when it immediately follows a full one); (b) its attribute
  dictionary sits ~14 KB *before* the codebook pointer, outside the old window — now
  located by following the file's own `@824` metadata directory; (c) its first ("root")
  chunk is stored in **reverse byte order**, so the byte-ascending scan reversed its
  logical block order (5,191/5,447, NA'd/scrambled attributes) — fixed by reading the
  root chunk positionally.
- **Drive *all* groups from the directory's block order.** `ivt_f2_geo_attrs_dir()` is
  the **primary** chunked reader (stride path only when the directory is
  absent/irregular): every attribute read positionally, no strides, no byte-ascending
  scan, no content-located TNR. Fixed latent stride slot bugs on tables carrying
  `TNR_LONG_FORM` (0478 `pr_code`/`dqf_code`/`tnr_short_form` wrong for 1,278/327/1,897;
  0129 `tnr_short_form` wrong for 237).
- **Attributes are positional-exact.** Every attribute validates exact vs the StatCan
  metadata CSVs on 0662 (91/91 × 11 — its aggregate member 26 has NO attributes; the
  scanner had shifted every uid after member 25), 0023 (63,404 × 11 incl. **DQF_NOTE
  100 %**, was ~99.8 %), 0129, 0478 (incl. the formerly-NA 153 code partials) and 0013.
- **Consolidation, recover-then-specialize (2026-07-17, refactor-plan §7).** Six layout
  readers reached through two separate fallthrough ladders, each re-implementing Stage 1.
  Now: `ivt_f2_geo_entries()` walks the geo block directory ONCE with lazy, memoized
  per-entry accessors (laziness is load-bearing — eagerly scanning 0023's 6,244 entries
  measured ~17 s, so the uid-only O(1) probe must never touch the run-scanner), and a
  single dispatcher `ivt_f2_geo_read(raw, full)` runs one ordered specializer chain both
  entry points share. This **fixed a latent bug**: the full path used to return an all-NA
  tibble for a schema-less custom/bare table. Gated at every step on a byte-identical
  geography snapshot plus corpus FAIL 0.
- **Stage 3 assemble-then-decipher.** The last-resort net (`canivt_geo_unparsed`,
  loud/strict-error) became a schema-free *full* reader: `ivt_f2_geo_assemble_runs()`
  reconstructs the codebook's parallel arrays with the same group/chunk geometry
  `attrs_dir` uses, inferring the run count from the block count. Column identity is
  **metadata-driven where the file declares it** (`ivt_f2_geo_field_schema()` +
  `ivt_f2_geo_field_roles()` map runs by the file's own field names); the content
  heuristic is the fallback. This closed EO3278 and EO2654 (above).
- **Every geography member decodes a non-NA `geo_name`** (2026-07-06). Two loud
  metadata-driven fills close the last gaps: `ivt_f2_inline_name_subtract()` recovers
  names the fixed-position regex misses (code embedded mid-name; bare code-only
  geographies) by subtracting the code/flag/pct tokens held from the file's own arrays;
  `ivt_f2_geo_fill_label()` backfills from `geo_label` for synthetic aggregates. Both
  fill only NAs.
- **Enriched geography metadata on the DEFAULT path** (2026-07-05). `metadata$geographies`
  packs every decoded per-member column, all-NA dropped; the inline vintages expose the
  formerly-DISCARDED `geo_type_abbr` and `tnr_short_form` captures plus `dqf_code`. The
  stored combined display string stays verbatim as **`geo_label`** (the viewer member-order
  join key = the OLD `geo_name`); `geo_name`/`geo_name_fr` are its EN/FR halves —
  `" | "` (1991's dedicated language separator) always splits, but `" / "` needs
  **positive French evidence** so dual English names ("Kootenay Boundary E / West
  Boundary") and neutral pairs ("Greater Sudbury / Grand Sudbury") stay combined. The
  inline parse runs under **PCRE**: TRE reads `[^0-9\s]` as not-digit/backslash/'s' and
  let a leading space into the type token. Corpus-validated: `geo_uid` order
  byte-identical on all supported tables; old `geo_name` == new `geo_label` everywhere.

### Footnotes, notes & the metadata directory

- **Footnotes are dimension-attributed**: each is an entry of its owning dimension's
  slot directory (texts set-equal to the old tail scan, which survives as fallback).
- **Scope (table / dimension / member) is complete** and matches StatCan's WDS links
  exactly (validated on 98-10-0241/0077/0023/0129). Member notes come from a `84 01`
  member bitmap opening each dimension's footnote region (pair-swap/MSB-first → member
  positions; the first `popcount` text entries are member notes, the rest dimension
  notes); table notes from the master-directory identity blob.
- **The legacy `(N)`-superscript linkage is decoded too**: a member cites a note by
  embedding `(N)` in its label → `scope = "member"` + `member_refs` (one-to-many).
- The **master directory at offset 992** (slot `@544`) bounds the legacy footnote read,
  and the **`@712` DQF legend** is decoded and exposed as `dqf_legend`.
- **Per-dimension `depth` on `ivt_tidy(depth = TRUE)`** (opt-in) from label indentation.

### Parser consolidation & sharpening (2026-07-11, refactor-plan §5/§6)

- **Page-directory anchor single-sourced** (§5.2): the low-16-bit `@558` unwrap lives
  once in `ivt_f2_dir_anchor_header()`. Previously only the decode side unwrapped, so the
  metadata-side finder fell to the loud marker scan on a >64 KiB directory.
- **`ivt_geo_arrays()` retired** (§6.3), removing the last year/country literals
  (`"^2021[A-Z]"`, `texts[1] == "Canada"`). A full-corpus branch trace proved its content
  fallback was **never reached**, so it went away by deletion.
- **`ivt_f2_geo_schema()` window scan made LOUD** (§6.4): all 12 schema'd tables resolve
  through the header slot table, so the ±128 KiB content-window fallback fires on zero
  tables. Kept as a last resort but now warns when it actually supplies a schema.
- **Doubled-name marker identified STRUCTURALLY** (§6.2): within a validated slot
  directory the marker is the unique entry OPENING `81 02 02 00` and carrying a name —
  152/155 dimension directories have exactly one (never >1); the 3 nameless cases are the
  ord-08035 custom export, where the descriptor name also fails. Byte-identical to the old
  name-match on all 155 directories; the win is robustness — a dimension with a
  misread/NA name still reads its labels, demoting the `ivt_f2_descriptor_name()` recovery
  stack from load-bearing to a cross-check.

## Invariant derivations & historical bugs

Why the "Key invariants" in `CLAUDE.md` are what they are — the measurements and the
original bugs behind each rule.

- **Index stride `0x1000` (166 geographies).** Striding by `0x8000` silently reads only
  every 8th geography — the original bug.
- **The b2 trailer formula** `2·(b2>>4) + 2·(low nibble(b2)>0)` was derived from
  98-10-0013's 22 pages (18 distinct b2 values, trailers 6–14, each anchored byte-exact
  vs the StatCan CSV); it reproduces the formerly hard-coded constants (88/20→4,
  a8/41→10, 84/40→8, 82/80→16, a4/82→18). The old `32/width | 64/width+2` width formula
  only coincided because b2 was constant per marker family before 0013.
- **The b3 head formula** `32·(b3−8)` generalises the former "+32 on `0xa2` pages"
  (every corpus 0xa2 page is `a2 01 03 09`) and unlocked the 2006 vintage (97-563:
  b3=0a/0c).
- **`@558` stores only the LOW 16 BITS of the directory offset.** 98-10-0013's directory
  is at `44761 + 65536` — under the plain u16 read its cell decode was silently EMPTY
  (idx0 fell back to the 0241 constant, 0 pages); 95F0250XDB96001 needs `k = 2`. The
  page-directory entry floor is **1024** (past the header region), not 1e5 — the old
  100 KB guess truncated 98-400-X2016387's directory to 6 of 22 pages.
- **The pre-flight rejects misread descriptors, not just alien containers.** The span
  rule flagged 97-570-X1981004 (a bogus Values count of 32 — really 1), the exact-fit
  rule flagged 98-400-X2016203 (Selected 825 read as 57), and the capacity rule flagged
  97F0020X (Selected 282 read as 1) — all three decode cell-exact under the corrected
  descriptors. The legacy 0x1000-stride family-1 probe was removed because it granted
  family 1 to any file with marker bytes at the 0241 offsets, bypassing validation.
- **The geography type byte is a storage-width tag, never an identity.** `0x10`
  (modern 2021/DGUID), `0x0d` (2011 CTs; 1981/1991 profile geographies), `0x0a`/`0x0c`
  (profile characteristics/geography) carry a **u16** count; `0x08` (family-1 reference)
  a **u8**; `0x09` a u16 width tag for a *data* dimension (97F0020X Selected(282),
  98-10-0174 Mother tongue(331)). Original bugs: `type == 0x10` misread 0241's geography
  count as 16383; `0x0d` as u8 misread 2011's 5447 geographies as 21; `0x0a` as u8
  misread 2016203's 825 as 57 (faked "non-exact" pages); `0x09` as u8 collapsed
  97F0020X's Selected to 1 and silently mis-decoded 98-10-0174.
- **Double-01 records are ambiguous.** The reference-period record `[type][count][01][01]`
  ("Year (2)": `0e 02 01 01`) shares its shape with the profile "Values" placeholder
  (`00 20 01 01`, whose count is 1 not 32); counts are reconciled against the
  slot-directory member block (`ivt_f2_dim_count_reconcile()`).
- **Descriptor records are anchored on the doubled name.** The first copy may be
  truncated (~14 chars) and the name may start with a digit ("1995 Household Income (3)"
  in 95F0250XDB96001 — the uppercase-only anchor silently dropped it, and the 2-dim
  layout decoded misindexed cells that passed the pre-flight; only viewer validation
  caught it). The header `n_dim` field is unreliable (95F0200XDB96003 reads 1026 with 4
  clean dims; 97-570-X1981004 reads 770) — gate on `length(d$dims)`. **INVERTED layout**
  (97-570-X1981002, 98-400-X2016019): dimension records sit *before* the signature block;
  `ivt_f2_descriptor()` retries the region between the last `81 02 03 00` before D and D.
  **PROSE-BLEED names** (2001 F-series 97F0015X): French description text bleeds into and
  between the two name copies, so two count-anchored fallbacks in
  `ivt_f2_descriptor_name()` recover them (data-dim names end in `(count)`; the geography
  name is the longest prefix that reoccurs later in the run).
- **The `0xa` high nibble is not a suppression flag *for the value decode*** —
  `0xa*` pages carry real inline data and the high nibble only changes the
  pad/`0xFF` trailer length. Superseded on the other side (2026-07-27): it
  **also** selects which cell-status block the page appends (`0x8` → the 1-bit
  absent mask, `0xa` → the reason-code array), so it does carry suppression
  information — just not any that moves a value.
- **A reference-period / facet dimension (`0x0e`) is not geography-folded:** in 98-10-0077
  *Year* is the innermost in-page dimension (the value run carries 2020 then 2015
  consecutively). The legacy `ivt_geography_count()` (0x1000 stride, since removed)
  returned 348 here only as an artefact of striding a directory whose real
  per-geography stride is 0x2000.
- **A directory base may open with UNWRITTEN entries** (2026-07-26). The `@558` anchor
  validator required entry 0 of a candidate base to be a page marker. But the directory
  pads every level to its declared allocation, so the *base's own* leading slots can be
  legitimately unwritten — the sparse-directory model (2026-07-26) applied one level up.
  Measured leading blanks: 96 entries (`Table-080`), 1 (`Table-210`), 3
  (`PROVSIC4dec1997`); `PROVSIC2june1998` and `PRVNAIC1dec1998` have 0, which is how we
  know the anchor was never *their* blocker. The bound (`IVT_DIR_LEAD_BLANK_MAX = 1024`)
  keeps a run of header padding from being walked into an unrelated page marker, and the
  strict pass runs across **all** wraps before the tolerant one so a blank-led `k` can
  never be preferred to a populated one. Table-080's directory read from 1920 then gives
  594 non-zero entries, every one a valid `88 01 20 08` page marker, exactly
  `prod(ent_counts)`.
- **The `descriptor_from_slots` early return must reconcile too** (2026-07-26). Every
  other path in `ivt_f2_descriptor_impl()` reaches `ivt_f2_dim_count_reconcile()` at the
  bottom; returning the rebuild directly skipped it, so a dimension whose `16 00` block
  declares **live slots above 1** never got its `$slots`. `Table-080` declares "Sex" at
  slots 4..6 of 8 — exactly where the directory's entries sit — so `slot_pos` stayed NULL,
  the Sex level walked slots 1,2,3 (all zero entries), and the file decoded **0 cells**
  while looking structurally fine. The rebuild sizes each dimension from its codebook;
  the reconcile is what reads the file's declaration of *where* those members sit.
- **A chunk run may carry a LEADING partial, not only a trailing one** (2026-07-26).
  `ivt_f2_slot_chunked_count()` pinned the tail on "exactly one partial chunk size", which
  `SP_VB0LLW_PROVSIC4dec1997` breaks: its SIC-4 industry codebook is
  `[94][256][256][256][256][137]` per language copy = 1,255 members (the sibling
  `PROVSIC4-2` reports ~1,254, corroborating). `ivt_f2_slot_chunk_multiset()` takes the
  general form — the multiset of array lengths must partition into `R` identical runs, `R`
  = gcd of the multiplicities and required to be ≥ 2 — which is what makes it a
  measurement rather than a guess. It is only ever reached when the trailing-partial rule
  declines, so no existing verdict moves.
- **Aggregate-identity validation has two standing traps.** (i) Suppressed small cells are
  *absent* from the store, so `total ≥ Σ parts` with a positive skew — restrict every
  identity to slices where all parts are present or it will read as a decode error
  (Table-080 first ran 20–60 % "exact", actually 100 %). (ii) **Rate members are not
  additive** across any dimension: Table-210's Characteristics 8/9/10 are rates, and
  including them held the pass rate at 71 % until they were filtered out. The strongest
  check that remains is cross-dimensional: recomputing `U/LF`, `LF/Pop`, `E/Pop` from the
  count members and matching the file's own published rate members (100 % over ~1.8 M
  comparisons).

### The declared container (2026-12-03)

A review of what the parser inferred against what the files state found that
most of the hard-won heuristics were re-deriving three declarations.

**The slot table.** `@544`, `@558`, `@572`, `@698`, `@712` and the `@824`
dimension slots had each been discovered separately. They are records of one
32 × 14-byte table whose location, count and record size sit at `@12..@19`.
Record 1 is the page directory, with a u32 pointer (the "low 16 bits at `@558`"
was a u16 read of it) and an entry count. Reading it removed the pointer unwrap,
the first-entry validator, the blank-led base walk and the marker scan. First
attempt refused 18 files: a one-entry directory is allocated two, so the
identity is `alloc == max(2, nextpow2(n))`.

**The coordinate width.** The dimension record's type word is `[u16 bits]
[u16 class]`. Padding every nesting level to `2^bits` gave layouts identical to
the existing ones on 192 / 192 — including the LFHR "doubled window" and the
sub-A stride of 16, which had needed a declared-allocation read and a directory
tiling measurement respectively.

**The field dictionary.** Entry 0 of a dimension directory lists its columns;
each column has a chunk index. Reading the `Code` column across ALL its chunks
(the old read took a single `16 00` block) declared 764 of 830 dimensions at
once. Two recognizer bugs hid the rest: a chunk with no members is a bare mask
(the length check `>=` rejected it), and the per-slot "extra byte" is a compact
integer that takes two bytes from `0x80` up (`ba 01` on CACMA3-2). With both,
822 are declared — every sub-A industry axis among them, at exactly the slots
the tiling-and-reconciliation module had recovered. That module was then
switched off; seven files lost cells because the `02`-generation descriptor
never consulted the declaration, and with that one call added the corpus was
back to 192 / 192 on cell counts with the module gone.

**Labels.** The "bit-headed dense array" (`81 01`, a bitstream, a single-bit
marker byte, records with absent members skipped) is the plain member array
stored zero-suppressed — the marker byte is the high byte of the slot count.
One walk reads both, and because a text chunk has a record per SLOT, a label is
found at its member's slot with nothing to align. Diffed against
the previous parser on the 173 tables under 60 MB (710 dimensions), labels
change on nine tables and every change is a correction: French gained on five
sub-A tables and EMPLOY1, English/French confusion fixed on EMPLOY1 and accs
(the dictionary's `lang` tag, where the old read matched field-name
vocabularies), 00060221's upper-case labels replaced by the columns the
dictionary addresses, EO2654's 1,245 labels gained, CACMA3-2 down nine phantom
members. The sub-A industry labels — "provisional" since 2026-07-24 because
nothing could check the code → member assignment — came out identical when read
by slot.

One trap on the way: the first comparison was run after the new read had been
wired in, so it compared the reader with itself and reported a label shift on
the CBP employment-size dimensions that does not exist. The numbers above are
from a `git archive HEAD` copy of the old parser.

Not done here: geography onto the dictionary, the eight dimensions with no
parsable `Code` column, and deleting the descriptor byte walk.

### The header's first table is a free list (2026-12-03)

Asked what the "unnamed scalar header slots" were, the answer for the slot
table was short: there are none. Every one of them (`@548`, `@560`–`@570`,
`@576`/`@580`, `@702`/`@706`, `@716`/`@720`) is an `alloc`, `n` or `chunked`
field of slot records 0, 1, 2, 11 and 12, already read and gated.

The header's other table was the finding. Bytes 4–11 declare it (offset 32, 64
entries, 8 bytes each), and its first three entries are the long-standing
"descriptor pointer `@32`" and "title pointers `@40`/`@48`". Three
measurements over the 192 corpus files say it is the writer's free list:

- none of its 380 populated entries is referenced by any declared directory;
- header + directories (allocation-sized) + listed blocks + these blocks tile
  each file with no overlap, exactly on 147 files; the rest leave one zeroed
  32,768-byte region (two on 3 files) and one file a single byte. The region
  sits immediately in front of chunk 0 of 47 of the 57 chunked directories
  (54 at slot 1, 3 at slot 20; each is `[chunks, contiguous][chunk table]`),
  and it is a released block: on 5 files the list's entry 0 is its offset
  with a length of 0, which cannot be reused. 32,768 B is a 4096-entry
  directory, the largest that is not chunked, so it reads as the directory
  before it was chunked — an inference; and nothing found separates the 10
  chunked page directories without one;
- on 144 files it holds a copy of the 32-byte table record differing from the
  live one (master-directory entry 2) in the same single byte, `@24`, 0 → 1.

The other freed blocks are old field dictionaries, status-legend entries,
notes text and title strings. A file written once frees the early table record
and, on the older exports, its two title strings first, which is why the three
"pointers" worked on the reference tables. On an edited file they name
something else, and the reader had been:

- taking `product_id` from a freed block on 13 tables (binary or a stray character on 9, a French
  title on 95F0171X, `"Need Criteria (6)"`, a list of DA codes, a `Source:`
  line), and a wrong `title_en` on two;
- choosing the footnote reader by whether entries 1–2 were populated, which
  sent 4 tables with framed footnotes (CMHC movers T1/T2, EO2654_2011_Van,
  b34csd_1 — 4, 130 and 6 notes on the three checked) to the legacy reader,
  which found none;
- locating the descriptor at `@32` first and by a byte signature second. The
  signature `81 01 20 00 f0 .. .. 80 [03|ff]` was the table record's block
  header, mask and first stored byte; it holds on only 61 of 192 live records.

All of it is replaced by the master directory, whose entry 1 is the dimension
records block and entry 2 the table record on 192 / 192. Removed:
`ivt_f2_descriptor_offset()`, `ivt_f2_is_descriptor()`,
`ivt_f2_detached_records()`, `ivt_f2_scan_descriptor()`,
`ivt_f2_geo_is_inline()`, `ivt_f2_legacy_identity()`,
`ivt_f2_header_geo_count()`, `ivt_f2_02_desc_reference_name()`, the 200 KB
tail window of the legacy footnote reader and the `canivt_descriptor_reloc`
warning. A before/after snapshot of `ivt_metadata()` over the corpus differs
on 15 tables, all in identity or footnotes as listed; no dimension, member,
geography or cell changed.

The table record's fields are described in `ivt-format.md`; nineteen survey
tables declare a reference span and frequency there. Surfaced verbatim as
`metadata$table_record`, keyed by byte offset.

### Two vintages of 97F0007XCB2001042 (2026-12-03)

The corpus holds this 2001 table twice: `SP3_AVQOPM_97F0007XCB2001042` (the
Borealis archive copy, 82,825,306 bytes) and `97F0007XCB2001042` (StatCan's
current download, `Download.cfm?PID=55693`, 82,633,586 bytes). They are two
releases. Decoded cell by cell over the 31,138,368-cell grid:

| Borealis | StatCan: value | StatCan: zero | StatCan: missing |
|---|---|---|---|
| value | 8,997,653 | 0 | 23,992 |
| zero | 0 | 20,456,380 | 74,264 |
| missing | 0 | 0 | 1,586,079 |

Every number both files hold is identical. The 98,256 cells the later release
withdraws are exactly two characteristics — "With partner of opposite sex" and
"With partner of same sex" — in 4,094 geographies, all 24 cells each: a block
suppression applied after the first release. The rest of the metadata is the
same but for four `dqf_code` values (Hamilton and three Cross Lake reserves)
and one more character of each stored title.

StatCan's SDMX file for the table (prepared 2012-03-15; `OBS_STATUS` `N`) and
the web viewer were compared with both: they match the current IVT on every
one of the 31,138,368 cells, flags included, and so differ from the Borealis
copy by the same block. **Validate a StatCan publication against the StatCan
vintage of the file** — a mismatch against an archive copy may be a re-issue,
not a decode error.

The comparison started as a test of the x87 NaN artefact (`ivt-format.md`,
"The cell-status block"): the Borealis copy has 163,479 NaN-shaped mask words
and 151,271 cells whose status bit the quieting may have overwritten. It could
not test it. The SDMX file and the viewer flag 1,279 of those cells, all inside
the withdrawn block, and read the other 149,992 as zero — as the current IVT
does (162,078 NaN-shaped words). Sources derived from the IVT repeat its
bits. What the comparison does establish is that the mask is read correctly
and the bit is really forced: over the 15,324 pages, a mask bit saying "zero"
on a cell that carries a value occurs 12,208 times at the quiet-bit position
of a NaN-shaped word and never at any other position.

### The NaN bit, measured against the values (2026-12-03)

Counting bit patterns ("does a signalling NaN survive?") was the wrong
measurement: a quiet bit of 0 in a NaN-shaped word is not a survivor, it is a
mask bit correctly saying "this cell is not a zero". The right one holds the
bit against the presence record. A cell that stores a value must have mask bit
0, so at the top mantissa bit of each NaN-shaped word:

| | tables | value stored, bit 1 (wrong) | value stored, bit 0 (right) | absent, bit 1 | absent, bit 0 |
|---|---|---|---|---|---|
| 8-byte pages, affected | 9 | 30,352 | 0 | 405,603 | 0 |
| 8-byte pages, clean | 4 | 0 | 82 | 1,336 | 0 |
| 8-byte pages, no value at the bit | 5 | 0 | 0 | 49 | 0 |
| 4-byte pages (float32 quiet bit) | 39 | 0 | 3,562 | 104,009 | 0 |

(Real grid cells only; the absent columns count 479,727 / 0 over all bit
positions on 8-byte pages.) All or nothing per file, and nothing in the file
tells the groups apart: both hold `FACET04` files (the affected group also
`FACET03`), stale mask words and the free list do not separate them, and no
writer version is recorded (byte 0 and the `FACET0n` digit are the only
revision marks; the `02` generation has no NaN-shaped 8-byte mask word at
all). The four clean tables are the two 1991 profiles 98F0174X / 95F0170X and
the two `cro0172986` custom extracts.

In the affected files the bit depends on the word's alignment only, never on
the data. 97F0007XCB2001042 (StatCan copy; 16 characteristics x 4 mother
tongues per word): the same neighbour pattern that makes a word NaN-shaped,
tested at each of the 16 characteristic positions, gives at position 14 (the
quiet bit) 12,086 valued cells all marked "zero" and 149,992 absent cells none
marked missing; at the other 15 positions 149,422 valued cells none marked
"zero" and 2,058,379 absent cells with 1 marked missing. The contradicted
values are ordinary counts (multiples of 5, median 15, max 1,365). So the
expected number of flags really lost in that table is about 0.07, and where
the bit is trustworthy corpus-wide such a cell is missing 0 times in 105,345.

Hence the reporting rule (`ivt_status_report_quieted()`): warn when the file
shows the overwrite or cannot be checked, stay quiet when its bit verifies,
never touch a 4-byte word; `options(canivt.quieted_bit = "missing")` lets a
user take the conservative reading. The contradiction gate tightened with it:
a NaN-shaped word used to exempt its whole page, now only that one bit is
exempt — still 0 contradictory pages in 1,863,282.

Also learned on 97F0007XCB2001042: the block StatCan withdrew between the two
releases is exactly the places under 5,000 population (4,088 geographies
under 5,000, all withdrawn; 6 between 5,000 and 5,410; none above).

One thing learned on the way, for anyone testing a lost flag by arithmetic: in
sample-data (20 %) census tables counts under 10 are rounded to 0 or 10 — the
value 5 is essentially absent — so "total 0 beside a component 10" is ordinary
random rounding there, not evidence of a missing total.

### The recoveries behind the declarations, deleted (2026-12-04)

Every count witness in this file — the 256 chunk cap and the chunk run, the
under-declared allocation, the page directory as third witness and as veto,
the deleted-slot margin — was found while the member count was still read
from places that only correlate with it. Each was a correct observation about
one family of files, and each stood in for the same missing read: the `Code`
column of the dimension's field dictionary, whose live slots are the members.

With that read in place (2026-12-03) the recoveries were measured rather than
argued about: every corpus file read with `missing = TRUE`, every internal
function instrumented for reach, every warning class counted. 833 of 834
dimensions are declared; none of the recovery classes fired; the label scans
were reached by a single 1-member dimension (00040231 `Date`), for which they
returned `"P"` — a scan hit that no declaration of that dimension backs. So they were deleted rather
than kept "in case": a recovery nothing exercises is untested code that will
answer confidently, and wrongly, on the first file that reaches it. A file
that does is refused or reported, and the declaration is what to look for.

Metadata before/after is identical on 192 of 193 files (the 193rd loses the
`"P"`); ledgers unchanged.

### Languages and legends, declared (2026-12-04)

Three rules decided which text was English: position ("the first title block
is the English one"), a French-content score over text blobs, and a regex
over the first 8,000 bytes of the file. All three were right on the census
tables and wrong on custom extracts in different ways — a single-language
extract's second title block was reported as its French title; an identity
text lying past byte 8,000 was missed; a superseded title in a released
block was preferred to the live one.

The file says it outright. Master-directory entry 7 is a table of 32-byte
records, one per language, each naming that language's title block and its
notes / identity texts by entry number (193 / 193 files; 185 with two
records, 8 English only). Reading titles, identity and table footnotes
through it changed six tables' identity, each for the better, and no
footnote.

The same shape then turned up one level down: a legend directory opens with
an index, `04 02 <codes> <languages>` and one entry number per code and
language. The cell-status legend had been read that way since 2026-07-27;
the DQF legend, found a year earlier, was still walking its records and
scoring their text for French (`ivt_f2_pick_en()`). It now reads the index,
with identical output on all 58 legend-bearing tables. The first cut
declined on every one of them, usefully: entry 1 of that directory is blank,
and the reader had used the blank-dropping directory read, so every entry
number was off by one. Entry numbers index the POSITIONAL directory.

Two things went with it. The `Variable List` lines are read from the
declared texts rather than a window of the file head, and the footnote tail
scan — the oldest reader in the package, kept as a fallback since the slot
directories were found — was measured (reached on 87 files, supplying none)
and deleted.

**The member bitmap was a column.** The same sweep asked where per-member
description prose is declared, and the answer rewrote the footnote read. The
`84 01` block "opening the footnote region" had been read since 2026-07-09 as
a bare bitmap of the members carrying a note, with the note texts counted off
against it in directory order. It is one chunk of a dictionary column: the
bytes after the bitmap, never read, are the entry numbers of the flagged
members' texts. There are two such columns, `_Description` (English) and
`_ItemNotes2` (French), and a dense `04 01` form beside the sparse one.

Reading them changed 50 tables, and every change went the declaration's way
when checked against the member's own label or text: notes past the first
4,096-slot chunk and all dense-form notes had been reported as dimension
notes (601); on three custom extracts the bitmap also flagged unframed
descriptions, so the count-off landed notes on the wrong member (a mobility
definition on `Women+`); 454 unframed member texts had been dropped; and one
dimension's 17 descriptions were in directory order, not member order. The
original validation against WDS (98-10-0241 / 0077 / 0023 / 0129) still
holds — those tables have one chunk, sparse, and no descriptions, which is
exactly why the positional read looked exact.

### The sub-A outer stride is a TILING, not a progression (2026-07-26)

> Superseded 2026-12-03 — see "The declared container" above.


The last open onboarding-backlog item asked a specific question about
`SP_VB0LLW_PROVSIC4dec1997`: its page directory lays **11 industry windows per
province at entry slots 3..13** of a 16-slot group, against the positional model's
10 windows from slot 0. The shape matches a dimension whose live slots start above
1 — exactly what a `16 00` slot table declares elsewhere — so the item was to
measure whether such a table declares them here.

**It does not, and the hypothesis was wrong.** No dimension in any file of this
cluster carries a `16 00` slot table: `ivt_f2_dim_slot_table()` returns NULL
throughout. There is no declaration to read. That is the whole reason the stride is
a *measured* physical constant in this cluster and an unmeasurable one is a
refusal — the file states nothing about it.

The real defect was in how it was being measured. `ivt_f2_suba_dir_stride()` looked
for a **progression** in the populated entry indices, which quietly assumes the run
begins at window 0. It never does on this file, so the rule found nothing it could
confirm and the gate refused. The directory's actual invariant is a **tiling**:
every geography occupies `S` consecutive entry slots and writes the *same* window
residues inside them. Rewritten to test periodicity, the rule takes the smallest
`S` for which the populated entries fall into `geo_count` groups with an identical
residue set and nothing is populated beyond `geo_count · S`. That last clause is
load-bearing — without it a divisor of the true stride passes, which is how
`PRNAIC6dec2000` (true 8) had been reading as 4. A couple of wholly-empty groups
are tolerated, since suppression here is whole-geography and a geography with no
cells writes no entries at all. The stride on `PROVSIC4dec1997` was **16 all
along**; only the blank leading window hid it.

Measuring the stride was necessary but not sufficient. The file strides exactly as
the positional model does, so the "model is already correct" early return fired and
the geometry was still read as 10 windows from slot 0 — `ceil(1255/128)`, sized
from the member count alone. That reads a prefix of the axis: 41,260 cells running
419…1254 with no `Total` member, whose aggregate identities miss by millions. The
window residues the rule now returns are the witness for how far the axis actually
reaches, so they gate the early return too.

A second placement was added alongside: the **detached total** — the `Total` member
alone in window 0 with the detail run right-aligned to the top of the group, which
is how `PROVSIC2june1998` lays out (its pages at window slots 0 and 5 had been
written off as "irregular"). Every candidate placement stays gated on exact
reconciliation, so nothing is ever adopted on shape alone.

Four files onboarded — `PROVSIC4dec1997` **63,305**, `PROVSIC4-2` **63,872**,
`CACMA3-2` **152,628**, `PROVSIC2june1998` **8,809** — with every
previously-supported file in the cluster byte-identical and the whole 13-file
cluster running in 12.6 s. `PROVSIC4dec1997` reconciles on five independent
identities with **zero residual** (industry `Total` == Σ detail, 142/142 groups;
`Canada` == Σ provinces, 8,369/8,369 cells with no one-sided cell; and three
employment-class identities at 9,209/9,075/9,209). The EMPCLASS labels read
`Total`, `0`, `Total (excl. 0)`, …, `500 +`, corroborating the arithmetic from the
metadata side.

**The decisive check is cross-file.** `PROVSIC4-2` and `PROVSIC2june1998` come from
different Borealis deposits, carry different classifications (1,255 SIC-4 vs 77
SIC-2 members), and decode via different candidate placements — yet report the
identical grand total 7,945,034, and rolling the SIC-4 file up by 2-digit SIC
prefix reproduces the SIC-2 file **cell-for-cell: 8,667/8,667 exact, maxdiff 0,
zero one-sided cells**. Two independent decodes of the same underlying data
agreeing at every cell is the strongest evidence available in a cluster with no
published ground truth. (`PROVSIC3-1` carries a different grand total, 7,290,572,
so it is a different reference period and correctly does not roll up to either.)

Industry **labels remain PROVISIONAL** (`canivt_suba_labels`, loud). Reconciliation
validates sums, not the code → member assignment. Manual evidence gathered here
goes past what reconciliation can do: in SIC only leaf codes carry establishments,
and at shift 0 **855/855** populated members are leaves, where shifts −2/−1/+1/+2
scatter 272–318 members onto aggregate codes. Two members that first looked like
populated aggregates were genuine leaves whose codes happen to end in 0 (`4010
Residential Building and Development`, `010 - Other Agricultural Industries,
N.E.C.`) — worth recording, because that false signal nearly became a "misalignment"
finding. The parser does not run this test, so the loud flag stays.

Two incidental fixes. `attr()` **partial-matches by default**: `attr(d, "suba")`
was resolving to the sibling `suba_unverified` flag added the day before, returning
an atomic `TRUE` and throwing `$ operator is invalid for atomic vectors` — so the
file was *erroring*, not mis-striding, and the earlier diagnosis was partly reading
that regression. Both read sites now pass `exact = TRUE` (`R/decode.R`,
`R/read-f2.R`). And the detail aggregate in the reconciliation sweep is memoized on
its member range, since the total-far sweep reuses one range across up to a few
hundred candidates.

Still refused at that commit: `PRVNAIC1dec1998`, whose pages sit at window slot 0
**plus slot 10** — neither a contiguous run nor a detached total, so no stride
confirmed and the geometry stayed unverified. Closed the same day; see below.
`ivt_f2_suba_dir_stride()` is unit-tested on synthetic directories
(`tests/testthat/test-suba.R`) covering the blank-led run, the
resumes-past-extent rejection, empty-geography tolerance, ragged residues and the
single-outer-member decline.

### `PRVNAIC1dec1998` — a blank page and a sparse axis (2026-07-26)

The corpus's **last** `supported = FALSE` row, onboarded at **2,814 cells**. The
refusal ledger is now empty, and nothing in the gate was relaxed to get there:
`ivt_f2_decodable()` is untouched and the sub-A reconciliation gate is *stricter*
on this path than on the chunked one.

Two facts, found by measurement, had kept it out.

**The three "extra" entries were stubs.** Ten of the thirteen provinces populate
window slots `{0, 10}` of their 16-slot group; provinces 5, 6 and 12 populate
`{0, 8, 10}`. Ragged residue sets, so the tiling rule declined and the file was
refused as unverifiable. But the residue-8 pages decode to **nothing**: marker
`82 01 00 08`, size 260 = 4 + the 256-byte presence record + no value run, presence
popcount **0**. A page with no present bits carries no cells, so it cannot witness
where the members sit — it is exactly the absence an unwritten entry slot is, one
level down. Once `ivt_f2_page_blank()` counts them out the tiling is the plain
`{0, 10}` at stride 16 that every province shares. This is the fourth time in this
cluster that "the parser can't reach it" turned out to be "we read a correct
directory wrongly."

Blast radius, measured before anything else was touched: two other files carry one
blank window each (`PROVSIC2june1998` and `CACMA3-2`, both slot 13, both dropping
from `{0,13}` / `{0,1,2,3,13}` to `{0}` / `{0,1,2,3}`). Neither verdict nor any
cell count moves — every one of the eleven other cluster files stays byte-identical
to its ledger row.

**The members are not contiguous, and cannot be counted by their codes.** Every
placement the chunked case enumerates is an `(offset, length)` run plus a total.
This file's 20 NAICS sectors sit at slots 1..20 and then `Total` and
`00 - Not Classified` sit alone in window 10 at slots **1363 and 1364** — a
1,342-slot gap. And `ivt_f2_suba_industry_codes()`, which counts members by taking
each label's leading numeric token, reports 19 of 22: three of the twenty sectors
are NAICS **ranges** (`31-33`, `44-45`, `48-49`), which are not numeric tokens, and
it picks up a stray 6-digit leaf on top. The SIC vintages never exposed that because
SIC divisions are single tokens.

So the sparse-slot case does not parse codes at all. It reads the dimension's
member arrays as the bilingual codebook writes them — in directory order, in EN/FR
**pairs**, each pair trusted only as far as the two copies agree in length:

```
[5]  EN  20 records   "11 - Agriculture, Forestry, Fishing and Hunting", ...
[7]  FR  20 records   "11 - Agriculture, foresterie, pêche et chasse", ...
[16] EN   3 records   "Total", "00 - Not Classified", "523998 - All Other Misc..."
[20] FR   2 records   "Total", "00 - Non classé"
```

`min(3, 2) = 2` discards the orphan English-only record (a stale 6-digit leaf the
writer left behind), giving **22** members with both languages. The occupied slots
under the measured stride number **22** as well. Two independent witnesses agreeing
leaves nothing to guess: the members *are* the occupied slots in ascending order —
no offset, no alignment, no candidate sweep. Language assignment stays structural
(`ivt_f2_dim_dict_en_first()` reads the dictionary field order; this lineage uses
`English Label` / `Etiquette`).

The gate is tightened to match. Where the chunked case keeps the best-reconciling
candidate, the sparse case requires that **exactly one** slot equal the sum of all
the others over every geography × employment-size group — and that its codebook
label be the one the codebook calls the total. That second clause is the only place
in `suba.R` where a LABEL is checked rather than assumed: a shifted assignment puts
a sector's name on the reconciling slot. Slot 1363 is the unique solution and its
label is `Total`.

Validation, all four identities exact over every cell of the table: sector `Total`
== Σ other 21 (143/143 groups, maxdiff 0); `Canada` == Σ 12 provinces (235/235,
maxdiff 0); `Total (A)` == `Indeterminate (B)` + `Subtotal (A − B)` (286/286); and
`Subtotal (A − B)` == Σ 8 size classes (286/286). Cross-file against
`PRSIC1dec1999`, which shares the universe and decodes by a path that never touches
`suba.R`: Canada 1,795,130 (Dec 1998) → 1,996,322 (Dec 1999), every province moving
by a plausible one-year rate, and the 1999 file carrying a fourteenth geography —
**Nunavut**, created April 1999, correctly absent from the 1998 file, with NWT
splitting 3,065 → 2,558 + 652. Labels stay PROVISIONAL for the rest of the axis.

An incidental tightening while wiring the labels through: the `suba$labels`
override in `ivt_f2_dimensions()` applied to *any* non-geography dimension whose
count happened to match, and now applies only to the industry dimension. The French
copy is carried through the same way (`suba$labels_fr`), which is what gives this
file bilingual member labels at all — its `ivt_f2_dim_dir_labels()` read returns
NULL for all three dimensions.

### The 2026-07 consolidation plan (archived 2026-12-04)

What follows is `refactor-plan.md` as it stood before the declared container:
the findings of the 2026-07-10 parser review, every item landed between
2026-07-10 and 07-23. **Most of the functions it names no longer exist** — the
geography specializers, the stride walk, `ivt_f2_geographies()`, the directory
anchor helpers and the label scans were all replaced by declared reads
(2026-12-03 / 12-04, above). It is kept for the measurements and for the
reasoning behind the items resolved as WON'T DO. Section numbers are the ones
older comments and notes cite (§5.1, §5.3, §6.1, §7, §8).

#### 1. Correctness-adjacent fixes — DONE

- [x] **Reserved the `geo`/`value` slugs** (`ivt_dim_slugs()`, codebook-f2.R).
  A dimension whose leading word slugs to `value` — *"Value of dwelling"* is a
  real census dimension — had its member-id column silently overwritten by
  `out$value <- …` and then dropped by `ivt_f2_tidy()`.
- [x] **`canivt_fallback` umbrella class** is appended by `ivt_fallback()` itself
  (warning **and** strict-mode `_error` classes). `canivt_skipped_pages` /
  `canivt_descriptor_reloc` previously lacked it, so `ivt_quietly()` did not
  muffle them and umbrella-keyed handlers did not see them.

#### 2. Dead code retired — DONE

`ivt_f2_read_block_dir()`, `IVT_F2_REC_BYTES` / `IVT_F2_PRESENCE_LEN`,
`ivt_geography_count()` + `ivt_entry_valid()` + `IVT_IDX_STRIDE` (the legacy
0x1000-stride counter; test-decode.R keeps the 174-geography fact and a comment
recording the 348 artefact). **`ivt_f2_header_layout()` was KEPT deliberately**:
it is the reference implementation of the header map documented in
ivt-format.md / the vignette, a diagnostic entry point, not part of decode.

#### 3. Per-read parse context — DONE (as a transparent memo)

There was no memoization anywhere: `ivt_f2_descriptor(raw)` was re-parsed from 13
call sites, `ivt_f2_geo_dim_index()` from 12, `ivt_f2_geo_count()` from 9, and
each dimension's block directory decoded at least three times.

Landed as `R/memo.R` — `ivt_memo(raw, key, compute)`, a single slot keyed by
`identical(raw, slot$raw)` (byte-exact, so a doctored copy never reuses the
original's parse) — rather than a `ctx` argument threaded through ~40 signatures:
same wins, no signature churn, internals stay directly callable with a plain raw
vector. Memoized: `ivt_f2_descriptor`, `ivt_layout`, `ivt_f2_dim_dir` (per k),
`ivt_f2_geo_dim_index`, `ivt_f2_geo_count`, `ivt_f2_geo_schema`
(and `ivt_f2_find_directory`, deleted 2026-12-04).

- **Warnings raised inside a memoized compute are recorded and REPLAYED on every
  hit**, so a warm cache is exactly as loud as a cold one; errors are never
  cached (strict stays strict). `read_ivt()`/`ivt_metadata()` clear the slot on
  exit.
- `ivt_f2_dim_slots()` is gone (2026-12-04): a dimension's directory is read
  from the header slot table (`ivt_slot_dir()`), which needs no descriptor, so
  there is no descriptor → reconcile → slots cycle left to break.
- The memo made the gates free to consult, which exposed the real hot spot:
  `ivt_f2_geo_inline()`'s marker-region fallback scan had no schema gate, so
  every large schema'd table walked its multi-MB geography codebook through the
  pure-R Pascal scanner. Gated: `ivt_metadata(98-10-0023)` 20 s → 1.7 s.

#### 4. Duplicated logic → shared helpers — DONE

- [x] **Chunk-group geometry** extracted to `ivt_f2_chunk_layout(n)` — the
  group-sizes → group-start → per-chunk-size → member-position walk that four
  walkers (`ivt_f2_geo_dguids_dir`, `ivt_f2_dim_dir_label_chunks`,
  `ivt_f2_geo_attrs_dir`, `ivt_f2_geo_inline_dir`) had copied verbatim. Their
  **block-alignment tolerances were left untouched** — each set is load-bearing
  for specific vintages. Verified `identical()` output on all corpus tables.
  - **NOT pursued: one parameterized consumer carrying all four behaviors.** The
    number of runs (2 / 2·nattr / discovered) and the block→member alignment
    differ so much that a single consumer degenerates to the shared geometry plus
    per-walker `place_chunk`/`combine_runs` callbacks — scattering the
    load-bearing logic into closures with no maintainability gain. (Same finding
    as §7's risk register.)
- [x] **Strict-first entry parsing** — `ivt_f2_dim_dir_label1()` /
  `ivt_f2_dim_dir_ordinal1()` read values strict-first through the shared
  `ivt_f2_dir_member_arrays()` iterator (run-scanner as fallback). The flow reader
  already was. `attrs_dir`/`inline_dir` keep run-scanner **classification** by
  design (their `k == 2·nattr·Σsizes` gate needs a stable block set; their VALUES
  are already strict-first).
- [x] Shared helpers: `ivt_f2_pick_en(a, b)` (EN/FR pair pick),
  `ivt_f2_name_match(a, b)` (name prefix-match, 4 copies),
  `ivt_f2_stem_col()` (schema-stem → column),
  `ivt_bits_pairswap_msb(bytes, bit)` (backs both `ivt_f2_record_present()` and
  `ivt_f2_footnote_bitmap()`), `ivt_dir_entry(raw, o, n)` (5 inlined copies),
  `IVT_GEO_COLS` + `ivt_geo_col_order()` (the two entry points previously imposed
  *different* geography column orders).
- [x] **Marker byte model single-sourced**: `ivt_f2_marker_b0` is DERIVED from
  `IVT_MARKER_WIDTHS {2,4,8} × high nibble {0x8,0xa}`, and `ivt_value_trailer()` /
  `ivt_decode_page()` / `ivt_page_preflight()` use the same constant, so the two
  expressions of the model cannot drift.
- [x] **uid naming — WON'T DO.** The internal reader columns (`dguid` in the
  attribute table, `geouid` in the inline table) deliberately mirror the file's
  own field vocabulary and are asserted throughout the suite as the reader
  contract; the public surface is already uniformly `geo_uid`, renamed at exactly
  the two path boundaries.

#### 5. Harmonization — DONE

- [x] **§5.1 `ivt_f2_geo_light()` vs `ivt_f2_geographies()` — WON'T MERGE.** The
  premise ("parallel ladders over the same readers") does not hold: they are
  **different reader sets** with **two deliberately-different, separately-tested
  contracts**. For big chunked tables the light path is uid-only (a fast
  positional DGUID scan) while the full path runs the ~30 s attribute scan; the
  full tibble **keeps all-NA columns by design** (asserted by tests) while the
  lean default drops them. Collapsing would force one contract on the other. The
  only genuinely shared step is ~3 lines. Both carry a cross-reference comment.
- [x] **`ivt_idx0()` vs `ivt_f2_find_directory()`** — the low-16-bit `+ k·65536`
  unwrap lives once in `ivt_f2_dir_anchor_header()`; `ivt_idx0()` is a thin
  wrapper. Both the decode and metadata sides resolve a >64 KiB directory
  positionally (98100013 k=1 / 95F0250 k=2 verified equal) instead of the metadata
  finder falling to the loud marker scan. The scan's `mk >= 1e5` floor is now
  truly last-resort (only if `@558` is absent/corrupt).
- [x] **§5.3 Loudness of content-based language assignment — philosophy.** The
  geography block language order genuinely varies per group (most EN-first, the
  geography ROOT group FR-first), so there is no schema-declared order to pin
  against: `ivt_f2_frscore()` is the correct **primary** read there, hence silent.
  That is the opposite of `ivt_f2_dim_dir_label1()`, whose dictionary schema block
  DOES fix the order, making frscore a genuine (loud) fallback when the block is
  absent. Same function, different status by context — stated once at
  `ivt_f2_pick_en()`, cross-referenced from `ivt_f2_label_lang_fallback()`.

#### 6. Sharpening toward metadata-driven — DONE

- [x] **`ivt_survey_double()` retired (2026-07-23)** — the paging geometry is
  DECLARED: the `81 02 <alloc-u16> 16 00` block's u16 is the dimension's slot
  allocation and `ivt_layout()` pads every nesting level to it
  (`ivt_f2_dim_slot_alloc()`), reproducing the pow2 model corpus-wide and
  Table-023's "doubled" strides exactly. `canivt_survey_directory` is gone. Same
  pass: the dense pre-records marker is accepted as the single-bit-byte class
  (fixed Table-023's Sex EN/FR), and `ivt_f2_dim_dict_en_first()` reads the
  declared `Description`/`Description_FRA` and `English`/`French|Français` pairs,
  retiring the content-score language fallback on every `04`-gen dim with a
  declared pair.
- [~] **§6.1 Decode the `[81 01]` dense bitstream — hypothesis FALSIFIED.** It is
  **not** the `[84 01]` member-presence convention. Measured on 98-10-0662's six
  bit-headed dense arrays: `nbits` (449, 446, 641, …) ≫ the ~91 members, and the
  bitstream's **popcount == the records-region byte length + 1** exactly
  (282 = 281+1, 279 = 278+1, 474 = 473+1). It is a **per-byte** map of the packed
  records region, not per-member — it cannot place members positionally. The
  sibling-alignment heuristic (spread dense values into the NA pattern of the
  entry's plain-array siblings) is correct and already decodes these cell-exact
  (98-10-0662: 91/91). **No format gap to close here.**
- [x] **Doubled-name marker entry identified STRUCTURALLY.** Within a slot
  directory already validated by index + `n_entries`, the marker is the entry that
  OPENS with `81 02 02 00` **and carries a printable name** — and there is never
  more than one (152 of 155 dimension directories have exactly one; the other 3,
  the ord-08035 custom export, have none, exactly where the descriptor name also
  fails). Nameless `81 02 02 00` stubs (`len ~16`) are excluded.
  `ivt_f2_dir_marker_entry()` keeps the descriptor name only to disambiguate the
  never-observed >1-named case — so a dimension whose name is misread still
  resolves its labels, demoting `ivt_f2_descriptor_name()`'s five-heuristic
  recovery from load-bearing to a cross-check.
- [x] **`ivt_geo_arrays()` retired.** A full-corpus branch trace showed **no**
  table ever reaches the content fallback, so the last year/country literals
  (`"^2021[A-Z]"`, `texts[1] == "Canada"`) went away by deletion;
  `ivt_f2_geo_simple()` is schema-only. (The minimum patch — a cardinality-based
  name block — was tried and rejected: it picked the inline-combined block over
  the clean-names block, since the `"Canada"` literal was silently disambiguating
  the two.)
- [x] **`ivt_f2_geo_schema()`'s ±128 KiB content window made LOUD.** All 12
  schema'd tables resolve the dictionary through the header slot table, so the
  window scan fires on zero tables; kept for robustness on unseen layouts but it
  now warns `canivt_fallback` *only when it actually supplies a schema the slot
  table could not*.

#### 7. Geography: unify on recover-then-specialize — DONE (2026-07-17)

All six migration steps landed. Architecture:

```
ivt_f2_geo_read(raw, full = FALSE) →                # replaces geo_light + front of geographies
  gi   <- ivt_f2_geo_dim_index(raw)                 # same locator as data dims
  ents <- ivt_f2_geo_entries(raw, gi)               # Stage 1 (SHARED): locate once, lazy accessors
  for spec in SPECIALIZERS:                         # Stage 2: flow → inline → schema → custom → bare
     g <- spec(raw, ents, full)                     #   first non-NULL wins
     if (!is.null(g)) return(finalize(g))
  finalize(ivt_f2_geo_combined(ents))               # Stage 3: verbatim, LOUD (canivt_geo_unparsed)
```

- **§7.1 Snapshot harness (built FIRST).** `helper-geo-snapshot.R` +
  `fixtures/geo-snapshot.csv` + opt-in `test-geo-snapshot.R`: a deterministic
  hash of each read plus the ordered `canivt_*` warning set, light for every
  ledger table and full for the `GEO_SNAP_FULL` set (incl. **98100013**, the only
  table whose full read exercises the stride walk — the corpus ledger reads only
  the default path, so the snapshot is what pins it). The warning assertion
  compares **distinct classes**, not the raw multiset: the §3 memo replays
  warnings on every hit, so counts shift with benign refactors while
  distinct-class still catches any new or vanished fallback.
- **§7.2 Stage 1** `ivt_f2_geo_entries()` locates the geo block directory ONCE and
  exposes LAZY memoized per-entry accessors (`$records`/`$strict`/`$values`/
  `$dense`). **Laziness is load-bearing**: eagerly scanning all 6,244 entries of
  98-10-0023 measured ~17 s, so `dguids_dir`'s O(1) probe must never touch
  `$records`. Cache subtlety: entries are stored via `x[r] <<- list(v)`, never
  `x[[r]] <<- v` (a NULL strict parse via `[[<-` deletes the slot and misaligns
  the cache).
- **§7.3 Single dispatcher** — `full` selects ONLY the schema step; flow / inline
  / custom / bare are SHARED, which **fixed a latent bug**: the full path used to
  return an all-NA tibble for custom/bare tables.
- **§7.4 Stage 3** `ivt_f2_geo_combined()` — verbatim last resort, loud
  (`canivt_geo_unparsed`, strict error), engages on ZERO corpus tables.
  **Scope: it deliberately does NOT assemble a multi-chunk attribute codebook** —
  a mis-stitched chunk order would mislabel members; that is a specializer's job.
  (Later upgraded to a full schema-free reader — see coverage.md.)
- **§7.5** The byte-scans (`ivt_f2_geo_dguids`, the stride walk) were confirmed
  already explicit, loud and last-resort inside their specializers; no change.

##### Risk register — load-bearing tolerances that MUST survive byte-identical

These are why §4 declined a single parameterized consumer; they stay **inside**
their specializers, fed from shared `ents`:

1. `attrs_dir` per-chunk **dense re-alignment** via the plain-array NA-hole
   pattern + the `k == 2·nattr·Σsizes` gate (98-10-0662 aggregate member 26).
2. `inline_dir` **partial-first rotation** + `skip`-prefix search (2006 vintage;
   98-400-X2016120/0328 auxiliary blocks).
3. `flow_dir` is a **code-join, not positional** — keep as its own specializer.
4. The **stride-walk full read** is the ONLY full reader for `98100013` — demoted
   to last resort, **not** deleted.
5. Per-group **language order** varies (root group FR-first) — `ivt_f2_pick_en()`
   stays the per-group primary.
6. `dguids_dir` **identical-copy** check + the byte-scan last resort
   (98-10-0013's reverse-root chunk below the marker region).

**Explicitly NOT collapsed** into a shared assembler: the flow code-join (#3), the
98100013 stride walk (#4), the dense re-alignment (#1). The win is the shared
Stage-1 recovery, the single dispatcher and the safety net — not a mega-parser.

#### §8 Unify geography with data-dimension parsing — ARC COMPLETE (2026-07-18)

**Premise (validated on 12 tables across every lineage):** every dimension —
geography AND data — stores its codebook the same way: a `81 02 <nfields> 00`
field dictionary naming its columns in ONE shared vocabulary
(`Code / English Desc / Desc Français / … / UID/IDU / Level`), followed by the
member-value runs. Geography's dictionary is a data dimension's plus geo-specific
columns.

**The load-bearing subtlety (measured, not assumed):** the dictionary is a
faithful MANIFEST of logical columns, but columns have TWO storage disciplines, so
`n_dense_runs < n_fields`:

- **Dense** (Code / English Desc / Desc Français): one slot per member, pow-2
  padded, NA for absent. "Code" is the ordinal — a framing, not a label run.
- **Sparse, bitmap-gated** (`_Description` / `_ItemNotes`): a `84 01` member
  bitmap picks which members carry a value; only those texts are stored
  (popcount = record count). When no member carries one, bitmap AND text vanish
  though the dictionary still names the column. **Measured 1:1 across the corpus:
  `_Description`/`_ItemNotes` in the dictionary ⟺ exactly the EN+FR `84 01`
  bitmaps.** These are what `ivt_f2_dir_footnotes()` already decodes.
  (Dimension-level footnotes appear WITHOUT a bitmap and are not dictionary
  columns.)

So the unification is **not** "map runs 1:1 to fields" — it is "classify each
DENSE run's ROLE (ordinal / EN label / FR label / uid), the dictionary supplying
the vocabulary + EN-before-FR order, never a positional guess."

- [x] **§8.1** `ivt_f2_geo_field_schema()` generalized to
  `ivt_f2_dim_field_schema(raw, dir)` (dim-members.R); one field-dictionary read
  for all dimensions.
- [x] **§8.2** `ivt_f2_dim_members(raw, k)` → per-dimension member tibble
  (`member_id`, `ordinal`, `label_en`, `label_fr`, `uid`), role-inferred.
  `ivt_f2_dim_dir_label1()` delegates to it — data-dim label parity **173/173
  byte-identical**. Also materializes the sparse `notes_en`/`notes_fr` column from
  the `84 01` bitmap (opt-in `include_notes`; removed 2026-12-04, unused), verified 173/173 identical to
  `ivt_f2_dir_footnotes()`'s member-scoped output.
- [x] **§8.3 — migration BLOCKED (assessed, no code change).** A unified
  dim-members-style geography read reproduces the current output for **exactly
  one table** (EO3278, 6 fields = 6 runs), which the schema branch already
  handles. Every other schema-carrying geography breaks the 1:1 field↔run
  assumption: EO2654 5f/4r (`Geo Code` unstored), CRO0163850_CT7 5f/6r (extra
  `GNR`), CMHC2016_T1 6f/5r (sparse `_Sort`/`DQ`), 98-400-X2016203 6f/9r, the
  modern DGUID tables 25–27 fields vs 24–26 runs. Forcing a 1:1 map would regress
  or fall back to the very content heuristic the schema work replaced.
  **Conclusion: the geography specializers are irreducible.**
- [x] **§8.4** `ivt_f2_dir_is_geo()` identifies a geography dimension from its own
  field dictionary first: a `81 02` block is geography when it names `GEO_NAME`,
  the `POR/POW` / `LDR/LDT` flow schema, or a `UID/IDU` column together with
  `Level/Niveau` or `Geo Code`. The inline-pattern CONTENT probe is now the
  fallback for schema-thin vintages. Byte-identical; no data dim carries the geo
  vocabulary.
- [x] **§8.5** The schema-driven geography path emits EVERY column the file's
  dictionary declares, under its canonical role by the file's OWN field name
  (`ivt_f2_geo_field_role()`: `English Desc`→`geo_name`, `Desc Français`→
  `geo_name_fr`, `UID/IDU`→`geo_uid`, `Geo Code`→`geo_code`, `Level/Niveau`→
  `geo_level`, `DQ`→`dqf_code`, `GNR`→`tnr_short_form`). The positional run→field
  map is SELF-VALIDATED (name run reads as text, uid run as a bare code), so a
  codebook whose run order ≠ dictionary order falls through to the heuristic
  instead of emitting mis-aligned columns. The modern DGUID schema reader is
  deliberately NOT folded in — two genuinely distinct schema blocks and
  vocabularies, both now following the same "file's own field name → role"
  principle.
- [x] **§8.6** `ivt_f2_geo_encoding(raw)` classifies the encoding family purely
  from the dictionary (`dguid`/`flow`/`bare`/`custom`/`none`), non-overlapping
  corpus-wide; the dispatcher routes `dguid`/`bare` on it, so "why this reader" is
  an auditable metadata decision. The combined-string families share the
  self-detecting inline entry, so a mis-classification cannot mis-read. **KEY
  LIMIT:** the dictionary declares logical columns but NOT the physical STORAGE.
- [x] **§8.7 — NEGATIVE RESULT: there is no metadata marker for
  combined-vs-parallel storage.** The variation is **per-file** (it tracks the
  export tool: EO3278/EO2654 parallel; the census inline vintages + cro/CMHC/CRO/
  ord combined), and the same-tool `cro0172986_ct7`/`_ct8` pair stores identically
  yet differs in the dictionary field-struct bytes — so that struct is per-file
  layout noise, not a flag. Every candidate location checked: the `81 02` dict
  header is IDENTICAL across both storages (`88 0a ff af`), the descriptor type
  byte is a width tag (`0x0d` spans parallel AND combined), the geo slot's 2nd u32
  is an allocation size, and a full 1 KB header scan yielded only that same
  allocation byte read coincidentally. The format does not encode it because
  Beyond 20/20 never needed to — it reads the DISPLAY LABEL and shows it;
  decomposing it into name/uid/code is *our* goal, not the file's. So the robust
  design is the one in place: read the display label from metadata, then
  STRUCTURALLY probe for parallel attribute arrays. **Do not invent a marker
  heuristic from the 2 parallel exemplars.**

### Archived from `ivt-format.md` (2026-12-04)

The sections below were removed from the format reference when it was
rewritten around the declared reads. They are the record of how the page
geometry, the codebook and the 1991 / "family 2" variants were first worked
out, kept verbatim. Much of it is **superseded**: the page directory, counts,
labels and geography are declared reads now, and several functions named here
no longer exist. Read `ivt-format.md` for the format; read this for the path.

#### The b3 head block and run-length absent tails (2006 vintage; b3 ≥ 0x0a)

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

#### Geography index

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

#### Pages (positional coordinate)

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

#### Presence bitmap + value codec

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

#### Codebook (labels, geo ids, footnotes)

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

##### Value-entry block framings (strict positional parse)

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

##### Footnotes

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

##### Chunked member-label blocks (data dimensions > 256 members)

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

#### The 1991 census variant (E9101 / `1003011.IVT`)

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

##### What is solved & verified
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

###### Inline combined-block format variants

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

###### The geography layout is NOT declared in the header

Earlier notes read header `@40`/`@48` as out-of-line title pointers whose
presence signalled the "legacy" format, and a u16 at `@32 + 52` as the
geography count. Both were readings of the free list (see "Header layout
map"): they held on the reference tables because a file written once frees
those blocks first. The geography count is the geography dimension's record
(`ivt_f2_geo_count()`); the geography itself is read from its field dictionary
whatever the vintage; identity comes from the texts the language table names
(master-directory entry 7), never from text found at a fixed position.

###### The dimension descriptor (`ivt_f2_descriptor()`) — all dimensions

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

###### The geography dimension is not always dimension 1 (`ivt_f2_geo_dim_index()`)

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

###### The geography read is checked against the declared count

The dimension record declares the geography **count** (`ivt_f2_geo_count()`),
and there is one geography reader for every vintage: `ivt_f2_geo_read()`
returns the dimension's field-dictionary columns (`ivt_f2_geo_dict()`, see
"Geography is a dimension" above) only when their row count equals it, and
`ivt_f2_check_geo_count()` reports a mismatch — so a dropped or duplicated
codebook chunk is caught against the file's own count rather than trusted.
`ivt_tidy()` and the metadata both key geography on `geo_uid`. (Until
2026-12-03 a DGUID attribute parser and an inline parser were dispatched here
behind `ivt_f2_geographies()`; both are gone.)

###### How much of the 2021 code carries over (geography)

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

##### Sparse-geo cell presence (solved: pair-swapped positional)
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

#### 1991 vs 2021 — similarities & differences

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

#### Two B2020 container families (important)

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

##### Family-2 fully decoded and ported to `canivt` (98100023, validated cell-exact)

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

##### The geography attribute schema (fully mapped)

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

##### Group structure — fully decoded (historical reader; the groups are the dictionary columns' chunk lists)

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

## The first files from outside the corpus (2026-12-06)

Two sources were tried to see whether the reader is a reader of the format or
of Statistics Canada's files: the JODI world oil database (two tables,
English / Spanish — the only non-StatCan `.ivt` found in the open) and the
126 `.ivt` resources of Alberta's open-data portal (all StatCan-derived,
many subsetted and re-saved). The declared reads held: dimensions, members,
the monthly time axis, descriptions and JODI's own status legend came through
with no warning. What failed were three numeric limits fitted to files that
were written once and never edited, and one naming assumption.

- **The entry is `[used][allocated]`, and 256 was not a property of the
  format.** `ivt_dir_entry()` required the two u16s to agree to within 256
  bytes. A page rewritten shorter keeps its block (264 bytes used of 6,976),
  so the entry failed — and a failed entry was indistinguishable from an
  unwritten one, which is an absence. Two files decoded "cleanly" and short
  (56,155 of 59,727; 11,026 of 11,064). The fix is the rule the block
  directories already had (`used ≤ allocated`), and the lesson is the second
  half: **a rejected WRITTEN entry is not an absence**, and is now counted
  (`canivt_dir_entry_rejected`).
- **`b3 = 0x0f`.** The head is a run of 32-byte blocks; the set was the
  observed span, and JODI's int16 pages need one more.
- **The pre-flight's windows.** It validated pages among the first 4,096
  entry slots and searched for the top entry within 65,535 of the last. A
  subset whose leading outer members were deleted opens with 8,192 unwritten
  entries; a nine-dimension table strides 131,072. Both are now walks over
  the written entries (the "search window is unchanged" note above, under
  the overflow fix, is superseded).
- **The second language is declared.** The language table's id was read as
  "1 English, 2 French" because nothing else occurred. JODI declares 1 and 6.
  The readers keep two slots; what is returned is named by the declared code
  (`lang.R`), with the file's own word for each language in
  `metadata$languages$name` — the name of the dictionary column its name
  record points at ("English", "Español"; "English Desc" / "Desc Français"
  on a census table).

Per-table records are in `coverage.md`, "Files from outside the corpus".
The other 119 Alberta files were decoded once in the survey and are not in
the corpus.
