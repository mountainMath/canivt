# canivt 0.7.0

* canivt runs on R 4.2 and 4.3 as declared: it used base R's `%||%`, which
  exists only from R 4.4.
* The examples that download use the small table 98-10-0044; the two Borealis
  examples run only where an API key is set.
* **A download into a folder you name no longer returns another table's
  file.** `ivt_download()`, `statcan_ivt_download()` and
  `borealis_ivt_download()` reused *any* `.ivt` already in `dest_dir`; in a
  shared folder (`tempdir()`, say) that was whichever table got there first.
  They now reuse only the file of the table asked for. The package's own
  per-table cache folders behave as before.
* **`ivt_metadata()` prints as a summary.** Titles, the reference period, the
  size of the published grid, one row per dimension with its first members,
  and the geography's levels and columns -- a quick look at what a file holds
  before converting it, with no cell decoded. The result is still an ordinary
  list.
* **`ivt_parquet_metadata()` prints legibly.** Its result is still an ordinary
  list, now with a print method: title and universe, the source file, what
  the file holds, one line per dimension (members, column, id column, names
  in both languages), the data's columns, and where the rest is.
* **A download the server refuses says what the server said.** A Borealis file
  behind a guestbook, a restricted file or a rejected API key was reported as
  "could not reach … check your internet connection". The error now carries the
  server's HTTP status and its message. canivt now imports `curl` for this.
* **Borealis functions fail gracefully.** `borealis_ivt_download()` and
  `borealis_ivt_catalogue()` stopped with an error where their StatCan
  counterparts warn; a file that cannot be fetched or a search that cannot
  reach the server is now a warning and an invisible `NULL`.
* A StatCan page or file that needs a browser where no Chrome or Chromium is
  installed says so, with what to install, instead of "check your internet
  connection".
* A warning that quotes a server's message no longer fails on braces in it.
* **A note whose language the file does not declare has `language = NA`.**
  Three English-only custom extracts carry the French notes of their bilingual
  source in a column no name record names; they were labelled `"fr"` on the
  column's field name, with a warning. They are now reported with the language
  left `NA`, quietly. Where a file declares a second language and leaves
  exactly one note column unnamed, the column is that language's.
* Two geography reads the file's own columns back are no longer fallbacks: an
  aggregate geography that declares a label and nothing else takes the label
  as its `geo_name`, and a label with its code mid-name is split quietly where
  the code and quality flag removed equal the member's declared columns (the
  non-response rate such a label states is now reported). 193 of 194 corpus
  tables read with no fallback.

* **One Parquet file holds the whole table.** `ivt_write_parquet()` and
  `get_statcan_ivt()` now write a single file with nothing beside it: the
  data, and the table's metadata as plain JSON in the file's key-value
  metadata (keys `canivt`, `canivt_dimensions`, `canivt_footnotes`,
  `canivt_geography`), which any Parquet reader exposes.
  `ivt_parquet_metadata()` reads it back. It records the canivt version and a
  layout number, **where the `.ivt` came from** (the catalogue entry or URL
  `get_statcan_ivt()` resolved, and the file's own name, size and MD5 -- never
  a local directory), the titles and other table-level items, every
  dimension's members in both languages with descriptions, attributes and
  declared groups, the footnotes and the cell-status legend. The
  `_members.parquet` sidecar is no longer written by default
  (`members = TRUE` still writes one), and the `_missing.parquet` sidecar only
  for a store-only table (`complete = FALSE`): the published table already
  holds its flagged cells as rows, and `ivt_missing()` reads them from there.
  Beside its own keys the file carries the conventional footer entries of
  the r2parquet package (`title_en` / `title_fr`, `language`, `languages`,
  `columns` with `label_en` / `label_fr`, `primary_key`, `source_url`), so
  `r2parquet::parquet_metadata()` and `collect_parquet()` describe and label
  it as they would a file written there.
  Files and caches written by older versions still read; `get_statcan_ivt()`
  re-decodes a cached Parquet in the old layout the next time it is asked
  for.
* **Parquet files are zstd-compressed by default** (`compression = "snappy"`
  restores arrow's default): 20--36 % smaller on tables of 1 M to 76 M rows,
  at no measured cost in write or read time.
* **The Parquet carries member ids and the geography's attributes.** Each
  data dimension is a label column plus an integer `<column>_id` (StatCan's
  member id); the geography is `geo_id` plus one column per attribute the file
  declares (`geo_uid`, `geo_name`, `geo_level`, `geo_type_abbr`, province,
  `dqf_code`, non-response rates, ...). `ivt_coordinate()` joins the ids into
  StatCan's `COORDINATE` on request -- kept as separate integers they cost
  about 2 MB on a 39.6 M-row table, where a coordinate string cost 165 MB.
  What a column that stays determines is stored once in the metadata instead
  of on every row: quality notes by `dqf_code`, area types (with their French
  wording) by `geo_level` + `geo_type_abbr`, and the other language's names
  only where they differ. French copies that are the English number with a
  decimal comma are not written. Every rule is checked on the table's own
  values and a column they do not determine stays a column.
  `ivt_parquet_geography()` returns the complete geography table.
* **Member labels are unique within their dimension**, in `ivt_tidy()`,
  `ivt_members()$level`, `collect_ivt()` factor levels and the Parquet/CSV
  output. Trimmed of its indentation a name can be shared by several members
  (43 dimensions on 42 corpus tables, 10,953 members -- `"0 to 4 years"` under
  both sexes), and a filter on it silently selected all of them, while
  `collect_ivt()` collapsed them into one factor level. A shared name is now
  qualified by its ancestors (`"Male > 0 to 4 years"`), as many as it takes,
  and by its member id in parentheses where the whole path still does not
  tell two members apart. Labels that were unique are unchanged; the label as
  the file declares it stays in `ivt_members()$label`. Geography names are
  not altered.

* **`metadata$reference_period` and `metadata$view`.** A time-series table's
  span is read out of its table record: `first` and `last`, the dates of the
  first and last period, and `periods_per_year` (1 annual, 12 monthly). The
  record does not name these words, but the dates equal the first and last
  date of the time dimension's own member table on all 19 corpus tables that
  have one; `NULL` on every other table. `metadata$view` is the layout the
  table was saved in (160 of 193 tables): one row per dimension with its
  `placement` (`"row"`, `"column"`, or `"other"` for a dimension held fixed)
  and its `order` there, counted from 0 as the file does. It is the layout
  Beyond 20/20 opens the table in and changes nothing about the data.
  `ivt_write_metadata()` writes the view as `view.csv` and the reference
  period into `table_info.csv`.
* **`metadata$decimals` on 48 more tables.** The table record carries the
  table's decimal places (1 or 2); it is now reported as `metadata$decimals`
  where no geography `_Decimals` column gives a table-wide value. On 47 of
  the 48 the stored values carry exactly that many decimals; the other holds
  whole numbers. Values are never rounded.

* **Titles, identity and table footnotes are read through the file's language
  table.** Each table carries one record per language it is published in,
  naming that language's title block and its notes / identity texts; the
  readers now follow it instead of assuming "first title block English, second
  French", scoring the identity texts for French, or searching the first 8,000
  bytes of the file for `Title:`. Visible changes, over the 193 corpus tables:
  `title_fr` is `NA` on three single-language custom extracts where it used to
  hold a second title block the file assigns to no language — that block is
  reported verbatim in the new `metadata$title_undeclared` (and in
  `table_info.csv`); two extracts gain their `title_en` / `universe` from an
  identity text lying deeper in the file; and one extract's title is corrected
  (the old read picked up a superseded copy). Footnotes are unchanged.
* **Member notes and descriptions are read from the dimension's own note
  columns.** Which member a footnote belongs to, and in which language, was
  inferred by counting notes off against a bitmap; the file states it, per
  member, and the readers now follow that. Changes on 50 of the 193 corpus
  tables: 601 footnotes that were reported with `scope = "dimension"` are now
  member notes with their `member_id` (most on the two largest 2021
  geographies, past member 4,096); member notes on three custom extracts
  move to the member they describe; 454 per-member descriptions that were
  dropped now appear in `description` / `description_fr`; and one dimension's
  descriptions, previously in file order, are on the right members. No
  footnote is lost. A dimension whose note columns do not parse is reported
  with a `canivt_notes_declined` warning.
* **Three more reads follow the file's declarations**, with no change in
  output on any of the 193 corpus tables. The data-quality-flag legend pairs each code's
  English and French text through the legend's own index instead of scoring
  the text for French (a legend whose index does not parse is now declined
  with a `canivt_dqf_legend_declined` warning). The full dimension names are
  taken from the `Variable List` line of each language's declared text rather
  than from the first 64 KB of the file. And the footnote scan of the file's
  last 200 KB is removed: it was reached on 87 tables and supplied a footnote
  on none.

# canivt 0.6.0

* **The fallback count recoveries and label scans are removed.** Member
  counts, slot positions and labels are read from each dimension's own
  declaration; the recoveries that used to stand behind that read (the
  chunk-run and allocation counts, the page-directory count extension and
  veto, the deleted-slot margin, the whole-file label scans) supplied nothing
  on any of the 193 corpus tables and are gone (about 1,000 lines). One
  visible change: a data dimension whose directory declares no labels is now
  reported without them, with a `canivt_labels_undeclared` warning, instead of
  a scanned guess (one 1-member dimension in the corpus, `00040231`'s `Date`).
  The classes `canivt_chunked_count`, `canivt_underdeclared_count`,
  `canivt_zero_count`, `canivt_container_count` and `canivt_deleted_slot` no
  longer exist.
* Two smaller consequences of the same clean-up. A valid page-directory
  entry that does not land on a decodable page is always counted in
  `canivt_skipped_pages` (a geometry screen used to excuse some). Two
  untagged label runs read positionally are reported in directory order with
  a `canivt_label_lang_undeclared` warning, not ordered by a content score.
  Neither occurs on any corpus table.
* Internal only: the geography has one entry point (`ivt_f2_geo_read()`; the
  internal full-table twin `ivt_f2_geographies()` and the unused member-notes
  reader are gone), and the header's free list is no longer read by the
  package at all. No output changes — metadata is identical on all 193
  corpus tables.
* **`geo_attributes` is removed** from `read_ivt()` and `get_statcan_ivt()`
  (breaking). Every table has carried its full geography attribute set on the
  default path since geography moved to the field dictionary; the argument
  only changed the shape of `metadata$geographies`.
* **Reader options are an argument: `ivt_options()`** (breaking). `read_ivt()`,
  `ivt_write_parquet()` / `ivt_write_csv()` (given a file path) and
  `get_statcan_ivt()` take `options = ivt_options(...)`, one object bundling
  `quieted_bit`, `max_cells`, `chunk_cells` and `strict`.
  `options(canivt.quieted_bit = )` is **no longer read** — ask per call with
  `read_ivt(path, options = ivt_options(quieted_bit = "missing"))`. The
  session options `canivt.max_cells`, `canivt.chunk_cells` and `canivt.strict`
  still work: they are the defaults `ivt_options()` starts from.
* **`ivt_parse_geo_label()`** splits a combined region label into name, code,
  type, quality flag and non-response rate for the four shapes StatCan's
  files use (`"name (code) type flag"`, `"name (code)"`, `"name [code]"`,
  `"code - name"`). It is for tables whose file declares no geography — the
  label is reported whole there (e.g. the Census of Agriculture tables) and
  this recovers the identifier in one line. It is text matching, checked
  against nothing in the file; `matched` says where a pattern applied.
* **A dimension is geography only where the file declares it.** The geography
  role used to fall to a dimension whose header name looked geographic
  (`canivt_geo_by_name`, three tables) and otherwise, silently, to dimension 1
  (28 tables with no geographic identifier of any kind). Both rules are gone.
  A dimension is now the geography when its field dictionary names a
  geography-only column (identifier, level, geocode, quality flag,
  non-response rate), or its combined `"name (code) flag"` labels reproduce
  the member's declared `Code`. **28 more tables now read as having no
  geography dimension**, like most of the `02 00 20 00` generation: the
  regional dimension is an ordinary data dimension — its column in `cells` is
  its own slug (`geography`, `prov`, …) instead of `geo`, its members are in
  `metadata$dimensions` with every declared column, and
  `metadata$geographies` is empty. This includes the three Census of
  Agriculture tables, whose `"Canada [000000000]"` labels are now reported
  verbatim instead of split (the bracketed code is in no declared column).
  Two `02`-generation tables that do declare a geocode column (EDDTAB16,
  EMPLOY1) gain a geography. No cell value changes.
* **The NaN-shaped mask word is now judged from the file's own values, and the
  user can choose how to read it.** Some files overwrite one cell-status bit in
  every 8-byte mask word that is NaN-shaped as a double. Whether a file does
  is measurable: a cell that holds a value at that bit contradicts it.
  `canivt_status_nan_quieted` now fires only for a table that shows the
  overwrite (9 corpus tables) or has no value to check against (5), states how
  many absent cells read as zero unverified, and is silent for a table whose
  bit verifies (4) and for 4-byte pages, which are never affected (it fired on
  47 tables before). `options(canivt.quieted_bit = "missing")` reports those
  cells as missing instead of zero (`canivt_status_nan_reassigned` message),
  so both readings can be compared; the default is unchanged. `x$cell_status`
  gains `nan_forced`, `nan_verified`, `nan_open` and `nan_reassigned`;
  `nan_words` now counts 8-byte words only. A page whose mask marks a valued
  cell "zero" anywhere but at that one bit is now `contradictory` (0 in the
  corpus).

* **The corpus ledgers gain StatCan's current release of 97F0007XCB2001042**
  (193 rows). The archive copy already in the corpus is an earlier release:
  the two agree on every number, and the later one withdraws 98,256 cells
  (two characteristics in 4,094 small geographies). No code change.
* **`metadata$table_record`.** The file's 32-byte record about the table as a
  whole is surfaced verbatim, one row per stored word (`offset`, `width`,
  `value`), and written by `ivt_write_metadata()` as `table_record.csv`. The
  file does not name its fields, so they are keyed by byte offset and nothing
  is converted. On 19 survey tables offsets 8 and 12 hold the first and last
  reference date (days since 0000-03-01) and offsets 6 and 20 the periods
  per year.
* **`product_id`, titles and footnotes no longer come from released blocks.**
  The header's first table, long read as a descriptor pointer and two title
  pointers, is the writer's free list: it names blocks the file no longer
  uses. On 13 corpus tables `metadata$product_id` was text or binary from such
  a block and is now `NA` (those files state no product id); two tables get
  their real `title_en`, one its `title_fr`; and four tables whose footnotes
  were being looked for in the wrong place now report them
  (`EO2654_2011_Van`: 130). The descriptor, the titles and the notes are read
  from the master directory only. Cells, dimensions and geography are
  unchanged.
* **The "second tail block" is identified, and no longer warns.** On 11 corpus
  tables some pages carry tail words past the absent mask. They are an older
  copy of part of that mask, in 16-bit words, left behind when the page's
  values were widened; every one of the 25,853 is a subset of the mask it
  sits beside. They are now checked against the mask and counted as
  `cell_status$stale_words`; `canivt_status_extra_block` fires only for a word
  that fails the check (none in the corpus). No value or status changes.
* **Geography codes read out of a display label are checked against the
  file's own identifier.** On every table whose labels read
  `"name (code) …"` or `"code - name"` the code equals the member's declared
  identifier, so nothing changes there. The three Census of Agriculture
  tables write `"name [code]"` and declare that code nowhere else; their
  `geo_uid` now comes with a `canivt_geo_label_code` warning. Custom
  extracts' labels are cut at their declared quality flag instead of at
  trailing digits: they no longer warn, and `CRO0166131_CT1_1`'s geography is
  named `"Vancouver CMA 933"` as written, not `"Vancouver CMA"`.
* **Declared member groups.** Where a table states which members a member is
  made of, `metadata$dimensions[[k]]$groups` now carries it (`member_id`,
  `child_id`, `kind`), geography included, and `ivt_write_metadata()` writes
  `dimension_groups.csv`. 99 dimensions in 42 corpus tables declare groups.
  Unlike the indentation-derived `parent_id`, a member can belong to several
  groups, and dimensions with flat labels can be fully structured.
* **A dimension's members are the slots its `Code` column marks live.** The
  2006-era Business Register tables' NAICS axis has 104 members, not 1,366
  (the other entries were codebook rows with no cells), and
  `CDCSDNAIC3dec2006` has 5,914 geographies, not 5,927 (13 were empty slots,
  12 of them returned with an `NA` name). Stored cells are unchanged.
* **Member codes of 13 characters and group pointers above 255 are read**, so
  seven dimensions (six of them geographies) that were reported as having no
  `Code` declaration are now read from it; `canivt_geo_undeclared`,
  `canivt_chunked_count` and `canivt_container_count` no longer fire on any
  corpus table.

* **The container is read as the file declares it.** Four things the parser
  used to infer are now read from structures every table carries:
  the page directory (record 1 of the header slot table at `@544`, with its
  entry count — no pointer unwrapping, anchor validation or marker scan), the
  padding of every nesting level (the coordinate width in each dimension
  record), a dimension's members and slot positions (the `Code` column of its
  field dictionary, across all its chunks), and data-dimension member labels
  (the dictionary's label columns, read at each member's slot). Stored cell
  counts are unchanged on all 192 corpus tables.
* **The provincial Business Patterns tables (1997–98) decode on the ordinary
  path.** Their industry axis is declared like any other, so the dedicated
  stride-measuring, reconciliation-gated reader is removed along with its
  `canivt_suba` / `canivt_suba_labels` warnings. Their industry labels are
  unchanged — read by slot they match the provisional assignment on every
  member — and five of the tables gain French labels. `CACMA3-2`'s industry
  dimension has 322 members (nine cell-less phantom members are gone).
* **Geography is read from the geography dimension's field dictionary** — the
  same column store every other dimension uses. The dictionary names each
  attribute column, the chunk index says where it is, and the `Code` column
  says which record belongs to which member; the chain of lineage-specific
  geography readers (and its `canivt_geo_datadim`, `canivt_geo_bare_codes`,
  `canivt_geo_unparsed`, `canivt_geo_count` warnings) is gone. All 159
  geography-bearing corpus tables are served by the one reader, in 78 s for the
  whole corpus (was 265 s; 427 s with `geo_attributes = TRUE`).
  - **The default path now carries the full attribute set** on the large
    DGUID tables (names, level, type, geocodes, `dqf_code`, `dqf_note` and its
    `dqf_note_truncated` flag, `tnr_short_form`). `geo_attributes = TRUE` no
    longer adds anything; it only returns `metadata$geographies` as a tibble
    that keeps its all-`NA` columns. `ivt_tidy()` on those tables
    returns `geo_label`, `geo_name`, `geo_uid`, `geo_level` where it returned
    `geo_uid` alone.
  - **A declared column wins over a token parsed from a label.** Corrections
    on ten tables: `95F0200XDB96003` had name and identifier swapped on 5
    members; `98100006` member 1 (Canada) was all `NA`; the CMHC movers tables,
    `CRO0163850_CT6` and `CRO0166131_CT1_1` reported the quality flag or a
    parsed token as `geo_uid` and now report the declared `UID` column (plus
    `geo_code`, `geo_level`, `dqf_code`); `EO2654_2011_Van`'s `geo_uid` is the
    declared `46514031`, with the `CU46514031` code as `geo_code`;
    `CDCSDNAIC3dec2006` no longer reads `(Part)` / `(Labrador)` as a code on 35
    members and keeps its label verbatim; `97-563-XCB2006058` member 1 is
    `Canada` with `dqf_code` `20000` rather than one fused string.
  - New column `geo_label_unof`: the file's "unofficial language" label
    (`Unof. / Non-of.`), which 57 pre-2021 tables fill for geography. It is a
    language-neutral short label — the bare name, the name and type, or a code
    — surfaced verbatim. On a few 2001 and 1986 tables it is the only place a
    second identifier is stored (the 7-digit CSD code beside a CMA-prefixed
    uid, the census-tract name).
  - **Every declared geography text column is now surfaced.** A column whose
    field name the reader does not recognise used to be read and dropped. Now:
    the French copy of a surfaced attribute is `<column>_fr` (`geo_type_fr`,
    `geo_type_abbr_fr`, `geo_level_fr`, `prov_abbr_fr`, `dqf_note_fr`,
    `tnr_short_form_fr` -- about 50 tables); the 2021 long-form non-response
    rate is `tnr_long_form` / `tnr_long_form_fr` (40 tables); anything else is
    passed through verbatim as `geo_<slug of the field name>` -- on the 2011 and
    2016 commuting-flow tables the per-side labels and non-response rates
    (`geo_por_gnr2al`, `geo_pow_gnr2al`, ...). A column that repeats a surfaced
    one value for value (the `_FR` copy of a code) is left out.
  - **Display decimals and display rank are surfaced.** The field dictionary's
    numeric columns are now read: `_Decimals` becomes `decimals` on a
    dimension (`metadata$dimensions[[k]]$decimals`, and a column of
    `ivt_members()`, the `_members` sidecar and `dimension_members.csv`) --
    it marks the rate members of a dimension that mixes counts and
    percentages. On the 2021 tables the geography axis carries one value for
    the whole table, reported as `metadata$decimals`: the precision of the
    table's cells (every stored value exact at that many decimals on 51 of 51
    tables measured). `_Sort` becomes `sort` (`geo_sort` in
    `metadata$geographies`), and a numeric `Order` column `order`
    (`geo_order`), both kept where a dimension has both. Values are never rounded by either.
  - **A data dimension's other text columns are surfaced too.** Whatever text
    column a dimension declares beside its labels -- a classification code
    (`NOC-S 2001`, `NAICS 2002`), a unit of measure (`UOM`, `Scalar`), a
    CANSIM id, a parent-region name -- is passed through verbatim as
    `metadata$dimensions[[k]]$attributes` and as `attr_<field name>` columns
    of `ivt_members()`, the `_members` sidecar and `dimension_members.csv`
    (12 corpus tables; other tables are unchanged).
  - Six geography dimensions do not declare their member slots and are read
    from the first *n* slots, with a `canivt_geo_undeclared` warning. A
    dictionary that does not parse yields no geography and a
    `canivt_geo_dict_declined` warning — there is no second reader.
  - 36 more corpus tables read with no fallback at all under
    `options(canivt.strict = TRUE)` (171 of 192, was 137). Two (`93-337-X`,
    `93-338-X`) go the other way: their geography was always read
    positionally, and that is now said.
  - The `canivt_dqf_note_truncated` warning, formerly raised only with
    `geo_attributes = TRUE`, now accompanies a default read of the tables it
    applies to.
* **Unreached recovery code is deleted** (about 2,700 lines): the descriptor
  byte walk with its inverted-layout and prose-bleed handling, the rebuild of a
  descriptor from the header slot table, and the by-name count oracle
  (`canivt_declared_count`). All 192 corpus tables read their descriptor from
  the dimension records block (158) or the `02` generation's codebook (34); a
  file with neither is refused rather than guessed at.
* **Label corrections from the dictionary's language tag.** `EMPLOY1` returned
  French labels as `members` and no `members_fr`; `accs` had its fiscal-year
  dimension's English and French swapped; `00060221` returned English labels as
  `members_fr`. `EO2654_2011_Van`'s first dimension gains its 1,245 labels.

# canivt 0.5.3

* **Full dimension names on the 2021-era tables.** The writer cuts every
  dimension record name at 15 characters (`"Statistiques (3"`,
  `"Population and"`); the table's own `Variable List:` / `Liste de
  variables :` lines state them whole. Each entry is tied to its dimension by
  the record's member count and the writer's own cut, and adopted only when the
  whole list pairs one-to-one (else a `canivt_vl_names` fallback warning). On
  the 51 corpus tables that carry a list, `metadata$dimension_names` and
  `dimension_names_fr` now hold the full names **with their member-count
  suffix**, as StatCan's CSV column names do (`"Statistics (3C)"`,
  `"Gender (3)"`; English names used to be count-stripped). French names from the list replace
  the `Total - <name>` member's wording (98-10-0644: `"Âge"` is now `"Âge et la
  première langue officielle parlée (10)"`), and `"Percent, Census year"` is
  read as the two dimensions it is. `ivt_tidy(dim_names = "label")` column
  names change accordingly. No member, count or cell changes.

* **The master directory is read in full** (#9). Header `@544` points at a
  fixed table of 16 entry slots whose entries are `[used][allocated]`; the old
  reader stopped at the first block written short of its allocation, which cut
  the directory off on 77 of the 192 corpus tables. Those tables gain the title
  blocks, dimension records and French blobs the cut-off hid: 17 table titles
  that read `NA` are filled (every corpus table now has one), dimension types
  and five tables' dimension names are corrected, and four tables lose a descriptor or footnote fallback warning. No
  member, count or cell changes.

* **French dimension names are read from their records**, not as text. A
  dimension's name block is two 86-byte zero-suppressed records, English then
  French; read as text it produced names such as `"SEXods"` and
  `"erPériodes"`. `metadata$dimension_names_fr` gains or corrects names on
  128 tables (`"Profil des régi"` is now `"Profil des régions
  métropolitaines de recensement"`).

* **A catalogue snapshot ships with the package** (#1). When there is no cached
  catalogue and the live index cannot be scraped -- no connection, StatCan's
  browser check refusing a client without `safeconduct`, or `rvest` / `xml2`
  not installed -- `statcan_ivt_catalogue()` and the catalogue-number lookup in
  `get_statcan_ivt()` fall back to the bundled snapshot (3,016 products, scraped
  2026-12-02) with a `canivt_bundled_catalogue` warning naming its date, instead
  of returning `NULL`. The snapshot is never written to the cache, so the next
  session tries the live index again. `dev/bundle-catalogue.R` refreshes it.

* **`safeconduct` 0.1.1 is on CRAN and is now the Suggests floor**; install it
  with `install.packages("safeconduct")`. When `Download.cfm?PID=` answers with
  the datasets index instead of the file, the error now says so: StatCan has
  turned that redirect on for every client, a real browser included, more than
  once (2026-11-01, and again on 2026-12-02), so the fix is to try again later
  rather than to check the connection.

* **A www12 file that every headless browser is refused falls back to an
  escorted download** (`safeconduct::fetch()`, which passes the check at the
  file's own URL and may open a browser window wanting one click), bounded at
  10 minutes and refused if it lands on a page (#4). When that is refused too,
  the error says the server's browser check refused the file -- not "check your
  internet connection" -- and gives the URL to download by hand and the exact
  path in the ivt cache where `get_statcan_ivt()` / `statcan_ivt_download()`
  pick the `.ivt` up, with how to make that cache outlast the session.

* **The 1986 enumeration-area profiles carry `geo_uid`** (#5). Their
  geography declares its own fields (`Geography desc.` | `Geography code` |
  `_Sort`), and the 8-digit EA identifier is now read as the declared code
  rather than as a French name: `ea_profile_1986_2A` / `2B` give 44,042 unique
  `geo_uid`, none `NA`, matching the 1986 GAF. Their descriptor is found through
  the master directory instead of a signature scan, so a read no longer raises
  18 `canivt_descriptor_reloc` warnings.

* **14 more tables are verified in the corpus ledgers** (178 -> 192 rows), with
  no decoder change beyond the above: the two 1986 EA profiles, the 1981 EA
  profile 2B, and 1004521, 93-337-X, 93-338-X, 94-581-XCB2006004 / 007,
  95F0168X, 95F0171X, 95F0182XDB, 95F0495XCB2001004, 98F0173X and 98F0174X.
  Rows 418-422 of the 1981 EA profile 2B are wrong in StatCan's source file past
  EA 4,096 (#6); they decode as written.

# canivt 0.5.2

* **The dimension descriptor and the table title are read as records, not as
  text.** Every `81 01` / `81 02` block of the master directory is a block of
  fixed-width records stored zero-suppressed -- a mask with one bit per record
  byte, then only the non-zero bytes. The descriptor is an 82-byte record per
  dimension (member count, type, short name, description) and the title a field
  of the title record; both are now read that way (`R/records.R`), with the
  earlier byte walk kept as the loud fallback. 38 corpus tables lose their
  descriptor fallback warnings and 13 more become strict-clean; stored cell
  counts are unchanged everywhere.

* **Dimension names change on some tables, and with them the `cells` column
  names.** A dimension is named by its short name unless that is a leading copy
  of its description: the custom extracts' `"Housing TenureHousing tenure (5)"`
  is `"Housing Tenure"`, the survey tables' `"Timeseries"` is `"Year"` or
  `"Month"`, and truncated 2001 names are complete. 51 corpus tables are
  affected.

* **`metadata$title_en` / `title_fr` are filled from the title record** where
  the identity text has none (custom extracts, Business Patterns, several
  survey tables).

* **The page directory can veto a member count taken from a chunk run.** On the
  1981 census-tract profiles (97-570-X1981006 / 007) the run arithmetic doubled
  the geography count; 006 had decoded wrong and 007 was refused. Both now
  decode with the descriptor's own count.

* **A descriptor head detached from its records block is followed through the
  master directory**, which onboards the 1981 enumeration-area profile 2A
  (2,257,784 stored cells).

# canivt 0.5.1

* **`read_ivt()` reports what the file did about zero-versus-missing, as
  `x$cell_status`.** Whenever the page status tails are read (`missing = TRUE`
  or the default `complete = TRUE`) the result carries a table-level record:
  how many pages wrote a bare mask, a reason-code array, no tail, an unreadable
  or a contradictory one (`pages`), the missing-cell count, whether any page
  states a reason, the file's own `@698` legend, the NaN-quieted and
  second-block word counts, and a one-line `verdict`; `print()` shows the
  verdict. The point is to tell "this file declares every absent cell a zero"
  from "the status was not read": the same tally was only reachable as
  `attr(x$missing, "pages")` before. Prompted by the 1991 census profiles
  (95F0170X, 98F0172X, 98F0174X), whose suppressed income cells read as zeros:
  every one of their income pages carries a readable mask, and the mask covers
  every absent cell, so the file itself states those cells are zeros -- the
  suppression is lost at the source, and `cell_status` now says so (GitHub
  issue #2).

* **Every network access goes through one transport (`R/net.R`), which uses
  the `safeconduct` package when it is installed.** StatCan's
  `www12.statcan.gc.ca` host — the census datasets index that
  `statcan_ivt_catalogue(refresh = TRUE)` scrapes, the `Download.cfm?PID=`
  endpoint every pre-2021 table downloads from, and the Beyond 20/20 viewer the
  ground-truth scraper reads — now answers every plain HTTP request with a
  Cloudflare browser check, so `download.file()` and `xml2::read_html()` get a
  403 page. With `safeconduct` (a new soft dependency, Suggests) installed,
  `ivt_fetch_file()`, `ivt_fetch_html()` and `ivt_fetch_final_url()` make a
  plain request first and open a real Chrome only when it is refused; without
  it they use base R as before and a refusal on that host says how to install
  it. Either way a failure is still the classed `canivt_offline` error, so the
  exported entry points degrade to a warning + `NULL` as they did. The Borealis
  download (which carries an API-key header) and the `www150` Beyond 20/20 zips
  are not challenged and keep their plain path. On the challenged host a page
  read gets a fresh browser per request and is retried (up to six times) while
  the host answers with a check or a rate limit: `www12` lets a cleared browser
  through once and challenges its every later read, so a catalogue refresh
  (eleven index pages) takes about three minutes of fresh browsers rather than
  a kept one. `httr2` is no longer used.

  On that host a file is fetched the same way, as an in-page read from a fresh
  browser (safeconduct's own download route, a document navigation to the
  file, is challenged there every time): `Download.cfm?PID=` answers with the
  bare `.ivt`, and the pre-2021 tables come through `statcan_ivt_download()`
  byte-identical in well under a minute (seven tried, 49 KB to 27.8 MB). This
  needs `safeconduct` 0.1.0.9000 or later, the Suggests floor, whose read
  hands a body over 16 MB to the browser as a download; an older read hangs
  above about 24 MB. (On 2026-11-01 the endpoint answered every client with a 301
  to the datasets index; it served the files again the next day.)

# canivt 0.5.0

* **`read_ivt()` now returns the published table, not the store.** `x$cells`
  spans the whole grid — one row per real coordinate, the way StatCan's own CSV
  download publishes it — with the published zeros written out, flagged cells
  carrying `value = NA`, and two new factor columns, `symbol` and `status`,
  naming the reason the file states for each flagged cell. The rule is read off
  the file, never off a published CSV: *an absent cell is the published zero
  unless its page's cell-status block says otherwise*. A page that writes no
  tail is a page with nothing to flag; a page whose tail cannot be read has its
  absences published as zeros **and counted**, loudly
  (`canivt_absent_unclassified`).

  Validated cell-for-cell against StatCan's published CSVs on five tables
  covering every page class — 98-10-0040, 0019, 0021, 0478, 0655 — with every
  row present, no extra row, `max|difference| = 0` on every value and every
  published symbol matched. Corroborated independently by the WDS
  `nbDatapointsCube` count, which equals stored cells plus flagged cells on
  every sparse cube checked.

  `read_ivt(complete = FALSE)` restores the previous store-only output. Because
  completion multiplies the row count (~12× over the development corpus, far
  more on a sparse crosstab), it is refused above
  `getOption("canivt.max_cells", 1e8)` grid cells with a message naming the size
  and both ways forward.
* **The page loop was cut down to what it must do**, since completing the grid
  is now the default and the fold is where a large table spends its time. The
  presence record is read and counted once per page rather than once per reader;
  the bit addressing every page reads through — byte index and shift, for the
  presence record, the absent mask and the status array at each of its four code
  widths — is a property of the cell grid, so it is computed once for the whole
  table instead of once per page; a `W`-bit status code is lifted out with one
  shift and one mask rather than `W` separate bit reads; the status index is
  unpacked by table lookup; and `ivt_complete_cells()` no longer builds a
  character vector as long as the grid to recover a code → label mapping the
  file's own legend already states. Completing 98-10-0241 — 7,489,464 stored
  cells folded out to 39,154,752 published rows — takes about 6.5 s, and the
  store-only decode of the same table about 3 s. Every corpus ledger number is
  unchanged, which is what makes these safe to have done.
* **`ivt_write_parquet()` and `ivt_write_csv()` convert a chunk at a time.**
  Hand either of them the *path* of an `.ivt` instead of an `ivt` object and the
  table is decoded, written and dropped one slice at a time, so the completed
  grid is never held whole — which is what makes converting a large table
  possible on a small machine. The fold is positional: the entry cartesian's
  outermost paged dimension varies slowest, so a slice of it is a contiguous run
  of output rows (`ivt_decode(outer = )`), and the chunk size is
  `getOption("canivt.chunk_cells", 5e6)` grid rows. The result is the same file:
  validated cell-for-cell against the whole-table decode on every sliceable
  corpus table, at the finest slice and at a multi-member plan. Converting
  98-10-0241 (39,154,752 published rows) to Parquet peaks at **1.1 GB instead of
  6.3 GB** for a byte-identical output. `get_statcan_ivt()` takes this path
  automatically.
* **`ivt_write_csv()` gzips by default.** The published table repeats every
  dimension's labels on every one of its grid rows, so it compresses about an
  order of magnitude — 30.9 MB → 1.4 MB on 98-10-0066, and the 39-million-row
  98-10-0241 lands at 185 MB — for a format `readr`, `arrow`, `pandas` and
  `duckdb` all open directly. The extension always tells the truth about the
  file: `.gz` is appended to a path that lacks it, a path that already ends in
  `.gz` is compressed regardless, and the path actually written is what is
  returned. `compress = FALSE` writes plain `.csv`. A chunked write is a single
  gzip stream, not concatenated members.
* **`read_ivt(missing = TRUE)` decodes which absent cells are genuine zeros and
  which are MISSING**, returning them as `x$missing` — a coordinate tibble
  shaped like `x$cells` minus `value`, with a per-page-class tally in
  `attr(x$missing, "pages")`. The store keeps only non-zero cells, so an absent
  cell is *either* a published zero or a missing value; the page's trailing
  cell-status block is the only thing that separates them, and **"absent means
  zero" is false in every vintage** — it merely looks true on tables that
  publish no missings. Reproduces the Beyond 20/20 viewer exactly on the 2001
  profile `97F0020XCB2001070` (344 missings over the 86 tail-bearing pages of
  geographies 1–13, none for Nunavut).
* The bytes between a page's presence record and its value run — the `b2`
  trailer plus the `32·(b3 − 8)` head, previously documented as padding — are
  the **index bitmap** for that trailing block, one bit per value-width word, so
  `b3` is in effect an index-size code. The gate is the length identity
  `popcount(index) · width == tail length`, which holds on all 1,810,626 mask
  pages of the development corpus with no unreadable and no contradictory page.
  Value decoding is unchanged and stays presence-authoritative: the tail is read
  separately, only under `missing = TRUE`, and can never move a value.
* **The `0xa` reason-code array is decoded too**, by the same rule. Its
  addressing looked lineage-specific for years; it was the block being read
  without the sparse rebuild, each table's dropped all-zero words shifting its
  codes by a different amount. Rebuild first and one rule covers the corpus: the
  gate passes on all 1,273,173 status-array pages, a cell that carries a value
  has code 0 on every one of them, and every one of the 166,965,381 grid
  positions the decoder independently computes as padding carries code 1.
* **The array's code width `W` is a storage choice, not a dialect**, so the codes
  are read at every width; `0` is always a value or a genuine zero, and `1` is
  *nothing here* — filler at a padded grid position, and the published symbol at
  a real cell, the grid deciding which.
* **What the codes MEAN is declared by the file, not by the format.** Header slot
  `@698` holds each table's own status legend — symbol plus bilingual wording,
  one record per code, in code order — and the corpus holds four vocabularies
  that are offset from each other, so no fixed table can serve them all. `x$cells`
  is untouched; `x$missing` gains `symbol` and `status` columns taken from the
  file's legend, and the legend itself rides on `attr(x$missing, "legend")`.
  Validated cell-exact against StatCan's published tables in **both** directions
  on ten of them (98-10-0002, 0010, 0013, 0023, 0040, 0128, 0129, 0478, 0655,
  0658): every published symbol is matched by a code count and no code is left
  without a symbol. All 47 corpus tables that write a reason-code array declare a
  legend, and none of them uses a code the legend does not name. 54 corpus tables
  report missing cells — sparse NDM crosstabs whose grid is mostly `...`, every
  one of those cells having previously read as a published zero.
* The feature is off by default because completeness is vintage-dependent, and
  every gap raises its own classed warning rather than being folded silently
  into the count: `canivt_status_legend` (the file declares no legend, so the
  built-in vocabulary stands in), `canivt_status_code_unknown` (a code the
  file's own legend does not name),
  `canivt_status_unread` (a status array whose header this reader does not
  recognise), `canivt_status_extra_block` (a second,
  undecoded tail array on eight corpus tables), `canivt_status_beyond_mask`
  (cells past the last mask word a page writes — unmasked for want of a word
  rather than by the file's statement), `canivt_status_unreadable`, and
  `canivt_status_nan_quieted` (a NaN-shaped mask word quieted by the writer's
  x87 load/store, which destroys one status bit in the source file; a warning
  even under `canivt.strict`, since it is source damage rather than a fallback).
* **The cell status now survives export.** An exported table carries only the
  cells that *have* a value, so on its own it cannot say which of the rest are
  zeros — anyone completing the grid fills a suppressed cell with `0`. New
  `ivt_tidy_missing()` labels the missing-cell table exactly as `ivt_tidy()`
  labels the values, so the two line up column for column;
  `ivt_write_parquet()` / `ivt_write_csv()` write it beside the data as a
  `<name>_missing.parquet` / `.csv` sidecar (default `missing = TRUE`, skipped
  when the table carries no status block); `get_statcan_ivt(missing = TRUE)`
  decodes and caches it, attaching a lazy connection as `attr(., "missing")`;
  and `ivt_missing()` returns it from any of those forms. Unlike the member
  sidecar this one keeps the language marker (`<key>_en_missing.parquet`),
  because its coordinates — and the wording of `status` — are language-specific.
* `ivt_tidy(x, missing = TRUE)` returns the two together instead: the missing
  cells appended as `value = NA` rows, with `symbol`/`status` columns. That is
  the form to use when the result will be completed to a full grid, since an
  absent row is otherwise indistinguishable from a published zero. The writers
  keep the sidecar rather than this merged form by default, so exporting a
  sparse crosstab does not multiply the table by its absences.

# canivt 0.4.3

* **Breaking:** `collect_ivt()` no longer takes a `geography` argument, and
  `ivt_members()` no longer emits geography rows. Geography is an identity axis
  rather than a category — `geo_uid` is the language-neutral key you join on,
  the member list runs to tens of thousands of entries on the large tables, and
  its ordinal is a hierarchy traversal rather than the analytic order that makes
  a data dimension worth levelling. The geography columns stay `character`. The
  geography rows were 99.7% of the `_members.parquet` sidecar (1.832 MB → 6 KB
  on the 1991 profile `1003011`). A sidecar written by an earlier version is
  still accepted; its geography rows are ignored rather than levelled.
* `metadata$geographies` gains `geo_depth` / `geo_parent_id`: the hierarchy
  implied by the display label's indentation, as a depth and the `member_id` of
  each member's nearest shallower ancestor. This is the one piece of per-member
  context the geography member rows uniquely held, now carried one row per
  geography rather than once per geography column. Both columns are omitted when
  the geography axis is flat, like any other column a vintage does not store.
* `ivt_label_depth()` / `ivt_label_parent()` gained a `unit` argument, and
  `ivt_label_indent_unit()` reads the spaces-per-level off the label set itself
  (the gcd of the observed indents) rather than assuming two. The
  census-of-agriculture geography axis (`00040200`, `00040207`, `00040231`)
  indents one space per level over Canada / province / CAR / CD / CCS, which a
  fixed unit of 2 collapsed into three levels, making each census division a
  sibling of the agricultural region containing it. Geography now infers the
  unit; data dimensions keep the validated default of 2.
* `collect_ivt()` honours `dim_names = "label"` on the Arrow / Parquet forms
  too (previously silently ignored there), and the result carries the member
  table it used and the source Parquet path as `members` / `path` attributes, so
  `label_ivt_columns()` composes with `collect_ivt()` in **either order**.

# canivt 0.4.0

* The page/presence nesting geometry is now driven by each dimension's
  **declared member-slot allocation** (the u16 opening its codebook member-code
  block `81 02 <alloc-u16> 16 00` or time-series table `... 08 00`) instead of
  re-deriving `nextpow2(count)`. The two coincide on almost every table, but
  the declared value is authoritative: LFHR `Table-023`'s Hours dimension
  allocates 32 slots for 10 members, which *is* the formerly-mysterious
  "doubled-window" directory. The structural page-size probe
  (`ivt_survey_double()`) and its `canivt_survey_directory` fallback are
  retired; the table decodes byte-identically with no fallback, and the
  deferred `Table-024` record-packing puzzle is predicted by the same rule.
* English/French member-label attribution on the `04`-gen survey tables now
  reads the file's own field dictionary: the declared
  `Description`/`Description_FRA` and `English`/`French|Français` column pairs
  (matched tolerant of field-struct byte bleed) join the previously recognized
  vocabularies, so the loud content-score language fallback no longer fires on
  any dimension with a declared pair.
* The bit-headed dense member-array reader accepts its pre-records marker as
  the structural single-bit-byte class rather than an enumeration; this parses
  Table-023's English "Sex" block (marker `0x04`), fixing that dimension
  labelling French, and harmonizes the Business Patterns lineage (CBP 2008/2010
  now expand the same deleted 12th employment-size slot as CBP 2007/CDNAIC).

# canivt 0.3.0

* Cleared the 2026-07 onboarding backlog: a fresh random re-sample of the
  StatCan and Borealis catalogues surfaced 7 previously-unseen tables that did
  not read strict-clean; all 7 now decode, validated against external ground
  truth (accounting identities / published counts). Every `.ivt` in the corpus
  now decodes.
* Onboarded an earlier `02 00 20 00` container generation (provincial SIC
  establishment counts, `PRSIC1dec1999`): tolerates block directories with
  interior null holes, a `0x10`-marked dense member array, and the
  `English Label` / `Etiquette` schema vocabulary.
* Onboarded the UCR survey cross-tabulation lineage (`table_6_c-ivt-2007`),
  whose descriptor is stored inverted before a `…80 01` signature — rebuilt
  from the header slot table when the forward walk finds nothing.
* Geography of uid-less custom single-area extracts is now read directly from
  the file's field dictionary instead of triggering a spurious DGUID byte-scan.
* Recovered several profile / F-series / 2006 census tables that previously
  failed the family gate (geography-last prose-bleed dimension names; page
  pre-flight relaxed for `b3 >= 9` pages carrying an allocation/mask tail).

# canivt 0.2.0

* Decodes the older `02 00 20 00` "split-definition survey" container
  generation alongside the modern `04 00 20 00` census/custom lineage —
  covers Health Statistics at a Glance (1999), the 1996 Census of
  Agriculture, and the 1996 Small Area Business survey. These tables have
  no geography dimension (a single area per file) and can carry a
  time-series reference dimension whose member labels are generated from an
  on-disk date table rather than a stored codebook.
* Onboards the Canadian Business Patterns lineage (Business Register
  establishment counts by dissemination area x NAICS x employment size).
* Onboards the 2016 custom cross-tabulation extract lineage (`CRO0163850`
  / `CRO0166131`), documented in a new "Onboarding custom IVT files"
  vignette.
* Geography for schema-less custom exports is now mapped through the
  file's own field dictionary rather than a content heuristic, recovering
  two custom exports that previously fell back to verbatim labels.
* Added a byte-marker catalog (`inst/notes/markers.md`) and a
  self-checking test suite that fails if a newly-onboarded `.ivt` uses an
  undocumented marker.
* Fixed `borealis_ivt_catalogue()` erroring on search result pages that
  carry nested (non-atomic) columns.
* Expanded the corpus regression ledger and the `ivt-format` vignette /
  byte-format reference to document the new container generation.

# canivt 0.1.0

* Initial release.
* `read_ivt()` decodes Statistics Canada Beyond 20/20 `.ivt` tables — both the
  data cells and the codebook (dimension members, geographic identifiers /
  DGUIDs, footnotes) — straight from the file bytes, with no companion CSV or
  metadata download. A single descriptor-driven decoder handles every vintage in
  the corpus (1981–2021 census tables, profiles, F-series, large crosstabs and
  commuting-flow tables).
* `ivt_tidy()`, `ivt_metadata()`, `ivt_members()` and `collect_ivt()` produce
  labelled long tables, metadata and full-level factors.
* `ivt_write_parquet()`, `ivt_write_csv()` and `ivt_write_metadata()` export the
  decoded table and codebook.
* `get_statcan_ivt()`, `ivt_download()`, `statcan_ivt_catalogue()` and the
  Borealis Dataverse helpers download and cache tables from their public sources.
* A small sample table (`inst/extdata/98100044.ivt`, StatCan 98-10-0044-01) is
  bundled for examples and tests.
