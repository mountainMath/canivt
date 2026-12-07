# Changelog

## canivt 0.6.0

The package is described as what it is: a decoder of the `.ivt` file
format. The title, README and help pages lead with the format; finding
and downloading Statistics Canada and Borealis tables is a convenience
on top.

- The articles follow the same order. “Getting started” now reads and
  converts a local file (the bundled sample, no network); the Statistics
  Canada walk-through it used to be is
  [`vignette("statcan-tables")`](https://mountainmath.github.io/canivt/articles/statcan-tables.md);
  the “custom files” article is folded into “Getting started”.
- **[`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  writes a zip archive by default** (no path, or a path ending in
  `.zip`): `data.csv` with member ids beside the labels, the metadata as
  CSV files (`members.csv`, `geographies.csv`, `footnotes.csv`,
  `status_legend.csv`, `table_info.csv`, …), `columns.csv` describing
  every column of `data.csv` and what it joins to, and a `README.txt`
  generated for the table. A CSV file has room for the cells only; the
  archive is the form to hand to somebody who does not use R. Flagged
  cells are rows of `data.csv`, so there is no `_missing` file, and a
  missing value is an empty field. A path ending in `.csv` or `.csv.gz`
  writes the bare tidy table as before. **Changed default:**
  `ivt_write_csv(x)` with no path used to write `<pid>_<lang>.csv.gz`
  into the cache and now writes `<pid>_<lang>.zip`. Writing the archive
  needs the `zip` package or a `zip` program.
- **Smaller Parquet files.** The rows of a Parquet file are now written
  geography by geography (in member order) and, within a geography, with
  any large dimension (more than 255 members) varying slower than the
  small ones – instead of in the order of the dimensions in the `.ivt`.
  Columns then form long runs. Where the geography is the table’s last
  dimension – the census profiles – the file was five to eight times the
  size it is now (the 1981 enumeration-area profile: 25.4 MB before, 3.0
  MB now, from a 6.2 MB `.ivt`); moving a large dimension outward
  roughly halves a table where it varied fastest. A table without a
  geography is written in the order it was. A file converted a chunk at
  a time whose chunks do not arrive in geography order is put in order
  by a second pass over the written file. Compression is zstd at level 9
  where it was arrow’s default level (`compression_level` overrides it),
  and the member-id columns are written plain instead of
  dictionary-encoded, which is up to 31% smaller where a large dimension
  cycles inside the geography (`use_dictionary` overrides it). Column
  statistics are written for the columns a reader filters on – `geo_id`,
  the geography’s identifier and name, the dimension labels and the
  value – and no longer for the other member ids and geography
  attributes (`write_statistics` overrides it). Reading is no slower.
  **Changed:** the row order of a written Parquet file. The CSV
  archive’s `data.csv` is in the order it was.
- **`unique_labels`**, a new argument of
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md),
  [`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md),
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md),
  [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md),
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  and
  [`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md).
  The default, `TRUE`, is what was written before: a label two members
  of a dimension share is qualified by its ancestors.
  `unique_labels = FALSE` writes the labels as the file declares them
  (trimmed of indentation); the member ids tell the members apart. A
  Parquet file records the choice
  (`ivt_parquet_metadata(p)$unique_labels`).
- The examples of
  [`statcan_ivt_years()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_years.md)
  and
  [`statcan_ivt_download()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_download.md)
  run only in an interactive session: with `safeconduct` installed they
  open a browser, which a package check should not do.

Three limits that only files from outside the test corpus reached, found
on the first non-Statistics Canada tables tried (the JODI world oil
database) and on Statistics Canada extracts republished by the
Government of Alberta. The 203-table corpus (nine new) decodes; the 194
tables it held before read as they did.

- **Pages of a table saved again after being cut down were dropped
  without a warning.** A page rewritten shorter keeps its old block, and
  a page-directory entry whose block was more than 256 bytes larger than
  its page was read as an unwritten entry. Any entry with used \<=
  allocated is now read (`dec17_canprov_est.ivt`: 59,727 stored cells,
  not 56,155), and a written entry the reader still rejects is reported
  (`canivt_dir_entry_rejected`).
- **Page head code `0x0f`** (a 224-byte index) is read; such pages were
  skipped, loudly.
- **The support check no longer looks only at a window of the page
  directory.** It sampled the first 4,096 entries and walked back at
  most 65,535 from the last, so a subset opening with unwritten entries,
  or a nine-dimension table, was refused.
- **A table’s second language is the one it declares, not French.** The
  JODI tables are English and Spanish: their metadata is `title_es`,
  `dimension_names_es`, `members_es`,
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md)
  has `level_es`, `language = "es"` (or `"Español"`, the file’s own name
  for it) selects it in
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
  consumers,
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md),
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  /
  [`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  and
  [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md),
  and a Parquet file records `languages = ["es", "en"]`. New
  `metadata$languages` lists the declared languages (code, the file’s
  name for it, id) for every table. Nothing changes for an English /
  French table. Asking for a language the table does not declare is an
  error that names the ones it does. A table declaring more than two
  languages is not supported.

### Declared reads

The reader now follows what each file declares about itself – its page
directory, its dimensions’ members, labels, notes, groups and languages,
and its geography – and the content scans and recoveries that used to
stand in for those declarations are removed. Every table of the 194 then
in the corpus decodes, 193 of them with no fallback at all. Stored cell
values are unchanged throughout; what changed is metadata, the Parquet
layout and three arguments.

### Breaking changes

- **`geo_attributes` is removed** from
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
  and
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md).
  Every table carries its full geography attribute set on the default
  path.
- **Reader options are an argument:
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md).**
  [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md),
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  /
  [`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  (given a file path) and
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  take `options = ivt_options(...)`, one object bundling `quieted_bit`,
  `max_cells`, `chunk_cells` and `strict`. The session options
  `canivt.max_cells`, `canivt.chunk_cells` and `canivt.strict` still
  work as the defaults
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md)
  starts from; `canivt.quieted_bit` is not a session option.
- **One Parquet file holds the whole table** (below). The
  `_members.parquet` sidecar is no longer written by default
  (`members = TRUE` still writes one), and the `_missing.parquet`
  sidecar only for a store-only table (`complete = FALSE`).
- **A dimension is geography only where the file declares it** (below):
  28 tables that used to get a `geo` column from their first dimension
  now report that dimension as an ordinary data dimension under its own
  name.
- **A dimension’s members are the slots its `Code` column marks live.**
  The 2006-era Business Register tables’ NAICS axis has 104 members, not
  1,366 (the rest were codebook rows with no cells), `CDCSDNAIC3dec2006`
  has 5,914 geographies, not 5,927, and `CACMA3-2`’s industry dimension
  322 members.
- Warning classes that no longer exist, because the read they reported
  is gone: `canivt_chunked_count`, `canivt_underdeclared_count`,
  `canivt_zero_count`, `canivt_container_count`, `canivt_deleted_slot`,
  `canivt_declared_count`, `canivt_suba`, `canivt_suba_labels`,
  `canivt_geo_by_name`, `canivt_geo_datadim`, `canivt_geo_bare_codes`,
  `canivt_geo_unparsed`, `canivt_geo_count`.

### Parquet output

- **A single file, with its metadata inside.**
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  and
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  write the data plus the table’s metadata as plain JSON in the file’s
  key-value metadata (keys `canivt`, `canivt_dimensions`,
  `canivt_footnotes`, `canivt_geography`), which any Parquet reader
  exposes.
  [`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)
  reads it back: the canivt version and a layout number, **where the
  `.ivt` came from** (the catalogue entry or URL, and the file’s own
  name, size and MD5 – never a local directory), the titles, every
  dimension’s members in both languages with descriptions, attributes
  and declared groups, the footnotes and the cell-status legend. The
  published table already holds its flagged cells as rows, and
  [`ivt_missing()`](https://mountainmath.github.io/canivt/reference/ivt_missing.md)
  reads them from there. The file also carries the conventional footer
  entries of the r2parquet package, so
  [`r2parquet::parquet_metadata()`](https://mountainmath.github.io/r2parquet/reference/parquet_metadata.html)
  and `collect_parquet()` describe and label it. Files and caches
  written by older versions still read;
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  re-decodes a cached Parquet in the old layout the next time it is
  asked for.
- **Member ids and the geography’s attributes are columns.** Each data
  dimension is a label column plus an integer `<column>_id` (StatCan’s
  member id); the geography is `geo_id` plus one column per attribute
  the file declares.
  [`ivt_coordinate()`](https://mountainmath.github.io/canivt/reference/ivt_coordinate.md)
  joins the ids into StatCan’s `COORDINATE` on request. What a column
  that stays determines is stored once in the metadata instead of on
  every row (quality notes by `dqf_code`, area types by `geo_level` +
  `geo_type_abbr`, the other language’s names only where they differ);
  every such rule is checked on the table’s own values, and a column
  they do not determine stays a column.
  [`ivt_parquet_geography()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_geography.md)
  returns the complete geography table.
- **zstd compression by default** (`compression = "snappy"` restores
  arrow’s default): 20–36 % smaller on tables of 1 M to 76 M rows, at no
  measured cost in write or read time.
- **Member labels are unique within their dimension**, in
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md),
  `ivt_members()$level`,
  [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)
  factor levels and the Parquet / CSV output. A name shared by several
  members (`"0 to 4 years"` under both sexes; 10,953 members on 42
  corpus tables) used to select all of them in a filter and collapse
  into one factor level. It is now qualified by its ancestors
  (`"Male > 0 to 4 years"`) and, where that still does not tell two
  members apart, by its member id. Labels that were unique are
  unchanged, the label as declared stays in `ivt_members()$label`, and
  geography names are not altered.

### Looking at a file

- **[`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md)
  prints as a summary**: titles, the reference period, the size of the
  published grid, one row per dimension with its first members, and the
  geography’s levels and columns – a quick look at what a file holds
  before converting it, with no cell decoded.
  [`ivt_parquet_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_parquet_metadata.md)
  prints the same way. Both results are still ordinary lists.

### Downloads

- **Every download fails gracefully and says why.** The Borealis
  functions stopped with an error where their StatCan counterparts warn;
  a file that cannot be fetched or a search that cannot reach the server
  is now a warning and an invisible `NULL` everywhere. A download the
  server refuses (a Borealis guestbook, a restricted file, a rejected
  API key) carries the server’s HTTP status and message instead of
  “check your internet connection”, and a page that needs a browser
  where no Chrome or Chromium is installed says so, with what to
  install. canivt now imports `curl`.
- **A download into a folder you name no longer returns another table’s
  file.**
  [`ivt_download()`](https://mountainmath.github.io/canivt/reference/ivt_download.md),
  [`statcan_ivt_download()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_download.md)
  and
  [`borealis_ivt_download()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_download.md)
  reused *any* `.ivt` already in `dest_dir`; in a shared folder
  ([`tempdir()`](https://rdrr.io/r/base/tempfile.html), say) that was
  whichever table got there first. They now reuse only the file of the
  table asked for. The package’s own per-table cache folders behave as
  before.
- canivt runs on R 4.2 and 4.3 as declared: it used base R’s `%||%`,
  which exists only from R 4.4.

### Geography

- **Geography is read from the geography dimension’s field dictionary**,
  the same column store every other dimension uses. The dictionary names
  each attribute column and the `Code` column says which record belongs
  to which member; one reader serves every geography-bearing table and
  the chain of lineage-specific readers is gone. A dictionary that does
  not parse yields no geography and a `canivt_geo_dict_declined` warning
  – there is no second reader.
- **A dimension is geography only where the file declares it**: its
  field dictionary names a geography-only column (identifier, level,
  geocode, quality flag, non-response rate), or its combined labels
  reproduce the member’s declared `Code`. The role no longer falls to a
  dimension with a geographic-looking name, nor silently to dimension 1.
  On the 28 tables this affects the regional dimension keeps its own
  column name in `cells`, its members are in `metadata$dimensions`, and
  `metadata$geographies` is empty – including the three Census of
  Agriculture tables, whose `"Canada [000000000]"` labels are reported
  verbatim. Two `02`-generation tables that do declare a geocode column
  (EDDTAB16, EMPLOY1) gain a geography.
- **[`ivt_parse_geo_label()`](https://mountainmath.github.io/canivt/reference/ivt_parse_geo_label.md)**
  splits a combined region label into name, code, type, quality flag and
  non-response rate for the four shapes StatCan’s files use. It is for
  tables that declare no geography; it is text matching, checked against
  nothing in the file, and `matched` says where a pattern applied.
- **Every declared geography column is surfaced, on the default path.**
  The large DGUID tables carry names, level, type, geocodes, `dqf_code`,
  `dqf_note` (with `dqf_note_truncated`) and `tnr_short_form` without
  being asked. The French copy of an attribute is `<column>_fr`, the
  2021 long-form non-response rate is `tnr_long_form`, the file’s
  “unofficial language” label is `geo_label_unof`, and a column the
  reader has no name for is passed through verbatim as
  `geo_<slug of its field name>`. Only a value-for-value duplicate of a
  surfaced column is left out.
- **A declared column wins over a token parsed from a label**, and a
  code read out of a display label is checked against the member’s
  declared identifier (a code no column declares raises
  `canivt_geo_label_code`). This corrects geography on ten tables –
  swapped name and identifier, quality flags reported as `geo_uid`,
  `(Part)` read as a code – and custom extracts’ labels are cut at their
  declared quality flag, so `CRO0166131_CT1_1`’s geography is
  `"Vancouver CMA 933"` as written.

### Dimensions and members

- **Counts, slots and labels come from each dimension’s own
  declaration**: the `Code` column of its field dictionary (or its time
  table) declares the members and their slot positions, and labels are
  read at each member’s slot from the column the file names for each
  language. Member codes of 13 characters and group pointers above 255
  are read. A dimension whose directory declares no labels is reported
  without them (`canivt_labels_undeclared`; no corpus dimension).
- **Declared member groups.** Where a table states which members a
  member is made of, `metadata$dimensions[[k]]$groups` carries it
  (`member_id`, `child_id`, `kind`), geography included, and
  [`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md)
  writes `dimension_groups.csv` (99 dimensions in 42 corpus tables).
  Unlike the indentation-derived `parent_id`, a member can belong to
  several groups.
- **Decimals, rank and other attribute columns.** The dictionary’s
  numeric columns are read: `_Decimals` becomes a member’s `decimals`
  and, where the geography axis carries one value or the table record
  states one, the table’s `metadata$decimals`; `_Sort` and `Order`
  become `sort` / `order` (`geo_sort` / `geo_order`). A data dimension’s
  other text columns – a classification code, a unit of measure, a
  CANSIM id – are passed through as
  `metadata$dimensions[[k]]$attributes` and `attr_<field name>` in
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md).
  Values are never rounded or reordered by any of these.
- **Label corrections.** `EMPLOY1` returned French labels as `members`;
  `accs` had its fiscal-year dimension’s English and French swapped;
  `00060221` returned English labels as `members_fr`;
  `EO2654_2011_Van`’s first dimension gains its 1,245 labels; five
  provincial Business Patterns tables gain French labels.

### Titles, notes and table-level metadata

- **Titles, identity and table footnotes are read through the file’s
  language table**, not by assuming “first title block English, second
  French” or scoring text for French. `title_fr` is `NA` on three
  single-language custom extracts (the block the file assigns to no
  language is in the new `metadata$title_undeclared`), two extracts gain
  their `title_en` / `universe`, and one title is corrected. The
  data-quality-flag legend pairs its English and French text through its
  own index.
- **`product_id`, titles and footnotes no longer come from released
  blocks.** The header’s first table is the writer’s free list and is
  not read any more. `metadata$product_id` is `NA` on 13 tables that
  state none (it was text from a released block), three titles are
  corrected, and four tables now report footnotes that were looked for
  in the wrong place.
- **Member notes and descriptions are read from the dimension’s note
  columns**, which state per member which text is whose. On 50 corpus
  tables: 601 footnotes reported with `scope = "dimension"` are member
  notes with their `member_id`, 454 dropped per-member descriptions
  appear in `description` / `description_fr`, and notes on three custom
  extracts move to the member they describe. A note whose language the
  file does not declare has `language = NA`. Unparsable note columns
  raise `canivt_notes_declined`.
- **`metadata$reference_period`, `metadata$view` and
  `metadata$table_record`.** A time-series table’s span (`first`,
  `last`, `periods_per_year`) is read from its table record and agrees
  with the time dimension’s own first and last date on all 19 tables
  that have one. `view` is the layout the table was saved in, one row
  per dimension with its `placement` and `order`. `table_record` is the
  32-byte record verbatim, keyed by byte offset.
  [`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md)
  writes `view.csv` and `table_record.csv`, and the reference period
  into `table_info.csv`.

### Cell status

- **The NaN-shaped mask word is judged from the file’s own values.**
  Some files overwrite one cell-status bit in every 8-byte mask word
  that is NaN-shaped as a double; a cell holding a value at that bit
  shows whether a file does. `canivt_status_nan_quieted` fires only for
  a table that shows the overwrite or has no value to check against, and
  says how many absent cells read as zero unverified (it fired on 47
  tables before). `ivt_options(quieted_bit = "missing")` reports those
  cells as missing instead. `x$cell_status` gains `nan_forced`,
  `nan_verified`, `nan_open` and `nan_reassigned`.
- **The “second tail block” is identified, and no longer warns.** Tail
  words past the absent mask (11 tables) are an older 16-bit copy of
  part of that mask; they are checked against it and counted as
  `cell_status$stale_words`. `canivt_status_extra_block` fires only for
  a word that fails the check (none in the corpus).

### Removed recovery code

- **The container is read as declared**: the page directory and its
  entry count from the header slot table, and every nesting level’s
  padding from the dimension record – no pointer unwrapping, anchor
  validation or marker scan. The provincial Business Patterns tables
  (1997–98) decode on the ordinary path, and their dedicated reader is
  gone.
- **About 3,700 lines of fallback are deleted**, none of which supplied
  a value on any corpus table: the descriptor byte walk and its rebuild
  from the header slot table, the by-name count oracle, the chunk-run,
  allocation and page-directory count recoveries, the deleted-slot
  margin, the whole-file label and footnote scans. A file with no
  dimension records and no `02`-generation codebook is refused rather
  than guessed at.
- A valid page-directory entry that does not land on a decodable page is
  always counted in `canivt_skipped_pages`.

### Packaging

- The development notes (`inst/notes/`: byte-format spec, marker
  catalog, code map, decode history) are no longer installed with the
  package. They stay in the repository, and the file-format vignette
  links to them.

## canivt 0.5.3

- **Full dimension names on the 2021-era tables.** The writer cuts every
  dimension record name at 15 characters (`"Statistiques (3"`,
  `"Population and"`); the table’s own `Variable List:` /
  `Liste de variables :` lines state them whole. Each entry is tied to
  its dimension by the record’s member count and the writer’s own cut,
  and adopted only when the whole list pairs one-to-one (else a
  `canivt_vl_names` fallback warning). On the 51 corpus tables that
  carry a list, `metadata$dimension_names` and `dimension_names_fr` now
  hold the full names **with their member-count suffix**, as StatCan’s
  CSV column names do (`"Statistics (3C)"`, `"Gender (3)"`; English
  names used to be count-stripped). French names from the list replace
  the `Total - <name>` member’s wording (98-10-0644: `"Âge"` is now
  `"Âge et la première langue officielle parlée (10)"`), and
  `"Percent, Census year"` is read as the two dimensions it is.
  `ivt_tidy(dim_names = "label")` column names change accordingly. No
  member, count or cell changes.

- **The master directory is read in full**
  ([\#9](https://github.com/mountainMath/canivt/issues/9)). Header
  `@544` points at a fixed table of 16 entry slots whose entries are
  `[used][allocated]`; the old reader stopped at the first block written
  short of its allocation, which cut the directory off on 77 of the 192
  corpus tables. Those tables gain the title blocks, dimension records
  and French blobs the cut-off hid: 17 table titles that read `NA` are
  filled (every corpus table now has one), dimension types and five
  tables’ dimension names are corrected, and four tables lose a
  descriptor or footnote fallback warning. No member, count or cell
  changes.

- **French dimension names are read from their records**, not as text. A
  dimension’s name block is two 86-byte zero-suppressed records, English
  then French; read as text it produced names such as `"SEXods"` and
  `"erPériodes"`. `metadata$dimension_names_fr` gains or corrects names
  on 128 tables (`"Profil des régi"` is now
  `"Profil des régions métropolitaines de recensement"`).

- **A catalogue snapshot ships with the package and is the default**
  ([\#1](https://github.com/mountainMath/canivt/issues/1)).
  [`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)
  and the catalogue-number lookup in
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  use the bundled snapshot (3,016 products, scraped 2026-12-02) until
  you call `statcan_ivt_catalogue(refresh = TRUE)`, so a first session
  scrapes nothing. A catalogue a month or more old – the snapshot, a
  cached scrape or the cached Borealis catalogue – warns once per
  session (`canivt_catalogue_stale`) with the number of days it is out
  of date, the call that refreshes it and what a refresh takes: 3-4
  minutes and `safeconduct` in an interactive session for StatCan, about
  90 seconds and the API key for Borealis. A lookup that finds nothing
  says the same, and a refresh that fails keeps the catalogue you had
  (`canivt_catalogue_not_refreshed`). `dev/bundle-catalogue.R` refreshes
  the snapshot.

- **`safeconduct` 0.1.1 is on CRAN and is now the Suggests floor**;
  install it with `install.packages("safeconduct")`. When
  `Download.cfm?PID=` answers with the datasets index instead of the
  file, the error now says so: StatCan has turned that redirect on for
  every client, a real browser included, more than once (2026-11-01, and
  again on 2026-12-02), so the fix is to try again later rather than to
  check the connection.

- **A www12 file that every headless browser is refused falls back to an
  escorted download**
  ([`safeconduct::fetch()`](https://mountainmath.github.io/safeconduct/reference/fetch.html),
  which passes the check at the file’s own URL and may open a browser
  window wanting one click), bounded at 10 minutes and refused if it
  lands on a page
  ([\#4](https://github.com/mountainMath/canivt/issues/4)). When that is
  refused too, the error says the server’s browser check refused the
  file – not “check your internet connection” – and gives the URL to
  download by hand and the exact path in the ivt cache where
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  /
  [`statcan_ivt_download()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_download.md)
  pick the `.ivt` up, with how to make that cache outlast the session.

- **The 1986 enumeration-area profiles carry `geo_uid`**
  ([\#5](https://github.com/mountainMath/canivt/issues/5)). Their
  geography declares its own fields (`Geography desc.` \|
  `Geography code` \| `_Sort`), and the 8-digit EA identifier is now
  read as the declared code rather than as a French name:
  `ea_profile_1986_2A` / `2B` give 44,042 unique `geo_uid`, none `NA`,
  matching the 1986 GAF. Their descriptor is found through the master
  directory instead of a signature scan, so a read no longer raises 18
  `canivt_descriptor_reloc` warnings.

- **14 more tables are verified in the corpus ledgers** (178 -\> 192
  rows), with no decoder change beyond the above: the two 1986 EA
  profiles, the 1981 EA profile 2B, and 1004521, 93-337-X, 93-338-X,
  94-581-XCB2006004 / 007, 95F0168X, 95F0171X, 95F0182XDB,
  95F0495XCB2001004, 98F0173X and 98F0174X. Rows 418-422 of the 1981 EA
  profile 2B are wrong in StatCan’s source file past EA 4,096
  ([\#6](https://github.com/mountainMath/canivt/issues/6)); they decode
  as written.

## canivt 0.5.2

- **The dimension descriptor and the table title are read as records,
  not as text.** Every `81 01` / `81 02` block of the master directory
  is a block of fixed-width records stored zero-suppressed – a mask with
  one bit per record byte, then only the non-zero bytes. The descriptor
  is an 82-byte record per dimension (member count, type, short name,
  description) and the title a field of the title record; both are now
  read that way (`R/records.R`), with the earlier byte walk kept as the
  loud fallback. 38 corpus tables lose their descriptor fallback
  warnings and 13 more become strict-clean; stored cell counts are
  unchanged everywhere.

- **Dimension names change on some tables, and with them the `cells`
  column names.** A dimension is named by its short name unless that is
  a leading copy of its description: the custom extracts’
  `"Housing TenureHousing tenure (5)"` is `"Housing Tenure"`, the survey
  tables’ `"Timeseries"` is `"Year"` or `"Month"`, and truncated 2001
  names are complete. 51 corpus tables are affected.

- **`metadata$title_en` / `title_fr` are filled from the title record**
  where the identity text has none (custom extracts, Business Patterns,
  several survey tables).

- **The page directory can veto a member count taken from a chunk run.**
  On the 1981 census-tract profiles (97-570-X1981006 / 007) the run
  arithmetic doubled the geography count; 006 had decoded wrong and 007
  was refused. Both now decode with the descriptor’s own count.

- **A descriptor head detached from its records block is followed
  through the master directory**, which onboards the 1981
  enumeration-area profile 2A (2,257,784 stored cells).

## canivt 0.5.1

- **[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
  reports what the file did about zero-versus-missing, as
  `x$cell_status`.** Whenever the page status tails are read
  (`missing = TRUE` or the default `complete = TRUE`) the result carries
  a table-level record: how many pages wrote a bare mask, a reason-code
  array, no tail, an unreadable or a contradictory one (`pages`), the
  missing-cell count, whether any page states a reason, the file’s own
  `@698` legend, the NaN-quieted and second-block word counts, and a
  one-line `verdict`; [`print()`](https://rdrr.io/r/base/print.html)
  shows the verdict. The point is to tell “this file declares every
  absent cell a zero” from “the status was not read”: the same tally was
  only reachable as `attr(x$missing, "pages")` before. Prompted by the
  1991 census profiles (95F0170X, 98F0172X, 98F0174X), whose suppressed
  income cells read as zeros: every one of their income pages carries a
  readable mask, and the mask covers every absent cell, so the file
  itself states those cells are zeros – the suppression is lost at the
  source, and `cell_status` now says so (GitHub issue
  [\#2](https://github.com/mountainMath/canivt/issues/2)).

- **Every network access goes through one transport (`R/net.R`), which
  uses the `safeconduct` package when it is installed.** StatCan’s
  `www12.statcan.gc.ca` host — the census datasets index that
  `statcan_ivt_catalogue(refresh = TRUE)` scrapes, the
  `Download.cfm?PID=` endpoint every pre-2021 table downloads from, and
  the Beyond 20/20 viewer the ground-truth scraper reads — now answers
  every plain HTTP request with a Cloudflare browser check, so
  [`download.file()`](https://rdrr.io/r/utils/download.file.html) and
  [`xml2::read_html()`](http://xml2.r-lib.org/reference/read_xml.md) get
  a 403 page. With `safeconduct` (a new soft dependency, Suggests)
  installed, `ivt_fetch_file()`, `ivt_fetch_html()` and
  `ivt_fetch_final_url()` make a plain request first and open a real
  Chrome only when it is refused; without it they use base R as before
  and a refusal on that host says how to install it. Either way a
  failure is still the classed `canivt_offline` error, so the exported
  entry points degrade to a warning + `NULL` as they did. The Borealis
  download (which carries an API-key header) and the `www150` Beyond
  20/20 zips are not challenged and keep their plain path. On the
  challenged host a page read gets a fresh browser per request and is
  retried (up to six times) while the host answers with a check or a
  rate limit: `www12` lets a cleared browser through once and challenges
  its every later read, so a catalogue refresh (eleven index pages)
  takes about three minutes of fresh browsers rather than a kept one.
  `httr2` is no longer used.

  On that host a file is fetched the same way, as an in-page read from a
  fresh browser (safeconduct’s own download route, a document navigation
  to the file, is challenged there every time): `Download.cfm?PID=`
  answers with the bare `.ivt`, and the pre-2021 tables come through
  [`statcan_ivt_download()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_download.md)
  byte-identical in well under a minute (seven tried, 49 KB to 27.8 MB).
  This needs `safeconduct` 0.1.0.9000 or later, the Suggests floor,
  whose read hands a body over 16 MB to the browser as a download; an
  older read hangs above about 24 MB. (On 2026-11-01 the endpoint
  answered every client with a 301 to the datasets index; it served the
  files again the next day.)

## canivt 0.5.0

- **[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
  now returns the published table, not the store.** `x$cells` spans the
  whole grid — one row per real coordinate, the way StatCan’s own CSV
  download publishes it — with the published zeros written out, flagged
  cells carrying `value = NA`, and two new factor columns, `symbol` and
  `status`, naming the reason the file states for each flagged cell. The
  rule is read off the file, never off a published CSV: *an absent cell
  is the published zero unless its page’s cell-status block says
  otherwise*. A page that writes no tail is a page with nothing to flag;
  a page whose tail cannot be read has its absences published as zeros
  **and counted**, loudly (`canivt_absent_unclassified`).

  Validated cell-for-cell against StatCan’s published CSVs on five
  tables covering every page class — 98-10-0040, 0019, 0021, 0478, 0655
  — with every row present, no extra row, `max|difference| = 0` on every
  value and every published symbol matched. Corroborated independently
  by the WDS `nbDatapointsCube` count, which equals stored cells plus
  flagged cells on every sparse cube checked.

  `read_ivt(complete = FALSE)` restores the previous store-only output.
  Because completion multiplies the row count (~12× over the development
  corpus, far more on a sparse crosstab), it is refused above
  `getOption("canivt.max_cells", 1e8)` grid cells with a message naming
  the size and both ways forward.

- **The page loop was cut down to what it must do**, since completing
  the grid is now the default and the fold is where a large table spends
  its time. The presence record is read and counted once per page rather
  than once per reader; the bit addressing every page reads through —
  byte index and shift, for the presence record, the absent mask and the
  status array at each of its four code widths — is a property of the
  cell grid, so it is computed once for the whole table instead of once
  per page; a `W`-bit status code is lifted out with one shift and one
  mask rather than `W` separate bit reads; the status index is unpacked
  by table lookup; and `ivt_complete_cells()` no longer builds a
  character vector as long as the grid to recover a code → label mapping
  the file’s own legend already states. Completing 98-10-0241 —
  7,489,464 stored cells folded out to 39,154,752 published rows — takes
  about 6.5 s, and the store-only decode of the same table about 3 s.
  Every corpus ledger number is unchanged, which is what makes these
  safe to have done.

- **[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  and
  [`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  convert a chunk at a time.** Hand either of them the *path* of an
  `.ivt` instead of an `ivt` object and the table is decoded, written
  and dropped one slice at a time, so the completed grid is never held
  whole — which is what makes converting a large table possible on a
  small machine. The fold is positional: the entry cartesian’s outermost
  paged dimension varies slowest, so a slice of it is a contiguous run
  of output rows (`ivt_decode(outer = )`), and the chunk size is
  `getOption("canivt.chunk_cells", 5e6)` grid rows. The result is the
  same file: validated cell-for-cell against the whole-table decode on
  every sliceable corpus table, at the finest slice and at a
  multi-member plan. Converting 98-10-0241 (39,154,752 published rows)
  to Parquet peaks at **1.1 GB instead of 6.3 GB** for a byte-identical
  output.
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md)
  takes this path automatically.

- **[`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  gzips by default.** The published table repeats every dimension’s
  labels on every one of its grid rows, so it compresses about an order
  of magnitude — 30.9 MB → 1.4 MB on 98-10-0066, and the 39-million-row
  98-10-0241 lands at 185 MB — for a format `readr`, `arrow`, `pandas`
  and `duckdb` all open directly. The extension always tells the truth
  about the file: `.gz` is appended to a path that lacks it, a path that
  already ends in `.gz` is compressed regardless, and the path actually
  written is what is returned. `compress = FALSE` writes plain `.csv`. A
  chunked write is a single gzip stream, not concatenated members.

- **`read_ivt(missing = TRUE)` decodes which absent cells are genuine
  zeros and which are MISSING**, returning them as `x$missing` — a
  coordinate tibble shaped like `x$cells` minus `value`, with a
  per-page-class tally in `attr(x$missing, "pages")`. The store keeps
  only non-zero cells, so an absent cell is *either* a published zero or
  a missing value; the page’s trailing cell-status block is the only
  thing that separates them, and **“absent means zero” is false in every
  vintage** — it merely looks true on tables that publish no missings.
  Reproduces the Beyond 20/20 viewer exactly on the 2001 profile
  `97F0020XCB2001070` (344 missings over the 86 tail-bearing pages of
  geographies 1–13, none for Nunavut).

- The bytes between a page’s presence record and its value run — the
  `b2` trailer plus the `32·(b3 − 8)` head, previously documented as
  padding — are the **index bitmap** for that trailing block, one bit
  per value-width word, so `b3` is in effect an index-size code. The
  gate is the length identity `popcount(index) · width == tail length`,
  which holds on all 1,810,626 mask pages of the development corpus with
  no unreadable and no contradictory page. Value decoding is unchanged
  and stays presence-authoritative: the tail is read separately, only
  under `missing = TRUE`, and can never move a value.

- **The `0xa` reason-code array is decoded too**, by the same rule. Its
  addressing looked lineage-specific for years; it was the block being
  read without the sparse rebuild, each table’s dropped all-zero words
  shifting its codes by a different amount. Rebuild first and one rule
  covers the corpus: the gate passes on all 1,273,173 status-array
  pages, a cell that carries a value has code 0 on every one of them,
  and every one of the 166,965,381 grid positions the decoder
  independently computes as padding carries code 1.

- **The array’s code width `W` is a storage choice, not a dialect**, so
  the codes are read at every width; `0` is always a value or a genuine
  zero, and `1` is *nothing here* — filler at a padded grid position,
  and the published symbol at a real cell, the grid deciding which.

- **What the codes MEAN is declared by the file, not by the format.**
  Header slot `@698` holds each table’s own status legend — symbol plus
  bilingual wording, one record per code, in code order — and the corpus
  holds four vocabularies that are offset from each other, so no fixed
  table can serve them all. `x$cells` is untouched; `x$missing` gains
  `symbol` and `status` columns taken from the file’s legend, and the
  legend itself rides on `attr(x$missing, "legend")`. Validated
  cell-exact against StatCan’s published tables in **both** directions
  on ten of them (98-10-0002, 0010, 0013, 0023, 0040, 0128, 0129, 0478,
  0655, 0658): every published symbol is matched by a code count and no
  code is left without a symbol. All 47 corpus tables that write a
  reason-code array declare a legend, and none of them uses a code the
  legend does not name. 54 corpus tables report missing cells — sparse
  NDM crosstabs whose grid is mostly `...`, every one of those cells
  having previously read as a published zero.

- The feature is off by default because completeness is
  vintage-dependent, and every gap raises its own classed warning rather
  than being folded silently into the count: `canivt_status_legend` (the
  file declares no legend, so the built-in vocabulary stands in),
  `canivt_status_code_unknown` (a code the file’s own legend does not
  name), `canivt_status_unread` (a status array whose header this reader
  does not recognise), `canivt_status_extra_block` (a second, undecoded
  tail array on eight corpus tables), `canivt_status_beyond_mask` (cells
  past the last mask word a page writes — unmasked for want of a word
  rather than by the file’s statement), `canivt_status_unreadable`, and
  `canivt_status_nan_quieted` (a NaN-shaped mask word quieted by the
  writer’s x87 load/store, which destroys one status bit in the source
  file; a warning even under `canivt.strict`, since it is source damage
  rather than a fallback).

- **The cell status now survives export.** An exported table carries
  only the cells that *have* a value, so on its own it cannot say which
  of the rest are zeros — anyone completing the grid fills a suppressed
  cell with `0`. New
  [`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md)
  labels the missing-cell table exactly as
  [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)
  labels the values, so the two line up column for column;
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  /
  [`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  write it beside the data as a `<name>_missing.parquet` / `.csv`
  sidecar (default `missing = TRUE`, skipped when the table carries no
  status block); `get_statcan_ivt(missing = TRUE)` decodes and caches
  it, attaching a lazy connection as `attr(., "missing")`; and
  [`ivt_missing()`](https://mountainmath.github.io/canivt/reference/ivt_missing.md)
  returns it from any of those forms. Unlike the member sidecar this one
  keeps the language marker (`<key>_en_missing.parquet`), because its
  coordinates — and the wording of `status` — are language-specific.

- `ivt_tidy(x, missing = TRUE)` returns the two together instead: the
  missing cells appended as `value = NA` rows, with `symbol`/`status`
  columns. That is the form to use when the result will be completed to
  a full grid, since an absent row is otherwise indistinguishable from a
  published zero. The writers keep the sidecar rather than this merged
  form by default, so exporting a sparse crosstab does not multiply the
  table by its absences.

## canivt 0.4.3

- **Breaking:**
  [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)
  no longer takes a `geography` argument, and
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md)
  no longer emits geography rows. Geography is an identity axis rather
  than a category — `geo_uid` is the language-neutral key you join on,
  the member list runs to tens of thousands of entries on the large
  tables, and its ordinal is a hierarchy traversal rather than the
  analytic order that makes a data dimension worth levelling. The
  geography columns stay `character`. The geography rows were 99.7% of
  the `_members.parquet` sidecar (1.832 MB → 6 KB on the 1991 profile
  `1003011`). A sidecar written by an earlier version is still accepted;
  its geography rows are ignored rather than levelled.
- `metadata$geographies` gains `geo_depth` / `geo_parent_id`: the
  hierarchy implied by the display label’s indentation, as a depth and
  the `member_id` of each member’s nearest shallower ancestor. This is
  the one piece of per-member context the geography member rows uniquely
  held, now carried one row per geography rather than once per geography
  column. Both columns are omitted when the geography axis is flat, like
  any other column a vintage does not store.
- `ivt_label_depth()` / `ivt_label_parent()` gained a `unit` argument,
  and `ivt_label_indent_unit()` reads the spaces-per-level off the label
  set itself (the gcd of the observed indents) rather than assuming two.
  The census-of-agriculture geography axis (`00040200`, `00040207`,
  `00040231`) indents one space per level over Canada / province / CAR /
  CD / CCS, which a fixed unit of 2 collapsed into three levels, making
  each census division a sibling of the agricultural region containing
  it. Geography now infers the unit; data dimensions keep the validated
  default of 2.
- [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)
  honours `dim_names = "label"` on the Arrow / Parquet forms too
  (previously silently ignored there), and the result carries the member
  table it used and the source Parquet path as `members` / `path`
  attributes, so
  [`label_ivt_columns()`](https://mountainmath.github.io/canivt/reference/label_ivt_columns.md)
  composes with
  [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)
  in **either order**.

## canivt 0.4.0

- The page/presence nesting geometry is now driven by each dimension’s
  **declared member-slot allocation** (the u16 opening its codebook
  member-code block `81 02 <alloc-u16> 16 00` or time-series table
  `... 08 00`) instead of re-deriving `nextpow2(count)`. The two
  coincide on almost every table, but the declared value is
  authoritative: LFHR `Table-023`’s Hours dimension allocates 32 slots
  for 10 members, which *is* the formerly-mysterious “doubled-window”
  directory. The structural page-size probe (`ivt_survey_double()`) and
  its `canivt_survey_directory` fallback are retired; the table decodes
  byte-identically with no fallback, and the deferred `Table-024`
  record-packing puzzle is predicted by the same rule.
- English/French member-label attribution on the `04`-gen survey tables
  now reads the file’s own field dictionary: the declared
  `Description`/`Description_FRA` and `English`/`French|Français` column
  pairs (matched tolerant of field-struct byte bleed) join the
  previously recognized vocabularies, so the loud content-score language
  fallback no longer fires on any dimension with a declared pair.
- The bit-headed dense member-array reader accepts its pre-records
  marker as the structural single-bit-byte class rather than an
  enumeration; this parses Table-023’s English “Sex” block (marker
  `0x04`), fixing that dimension labelling French, and harmonizes the
  Business Patterns lineage (CBP 2008/2010 now expand the same deleted
  12th employment-size slot as CBP 2007/CDNAIC).

## canivt 0.3.0

- Cleared the 2026-07 onboarding backlog: a fresh random re-sample of
  the StatCan and Borealis catalogues surfaced 7 previously-unseen
  tables that did not read strict-clean; all 7 now decode, validated
  against external ground truth (accounting identities / published
  counts). Every `.ivt` in the corpus now decodes.
- Onboarded an earlier `02 00 20 00` container generation (provincial
  SIC establishment counts, `PRSIC1dec1999`): tolerates block
  directories with interior null holes, a `0x10`-marked dense member
  array, and the `English Label` / `Etiquette` schema vocabulary.
- Onboarded the UCR survey cross-tabulation lineage
  (`table_6_c-ivt-2007`), whose descriptor is stored inverted before a
  `…80 01` signature — rebuilt from the header slot table when the
  forward walk finds nothing.
- Geography of uid-less custom single-area extracts is now read directly
  from the file’s field dictionary instead of triggering a spurious
  DGUID byte-scan.
- Recovered several profile / F-series / 2006 census tables that
  previously failed the family gate (geography-last prose-bleed
  dimension names; page pre-flight relaxed for `b3 >= 9` pages carrying
  an allocation/mask tail).

## canivt 0.2.0

- Decodes the older `02 00 20 00` “split-definition survey” container
  generation alongside the modern `04 00 20 00` census/custom lineage —
  covers Health Statistics at a Glance (1999), the 1996 Census of
  Agriculture, and the 1996 Small Area Business survey. These tables
  have no geography dimension (a single area per file) and can carry a
  time-series reference dimension whose member labels are generated from
  an on-disk date table rather than a stored codebook.
- Onboards the Canadian Business Patterns lineage (Business Register
  establishment counts by dissemination area x NAICS x employment size).
- Onboards the 2016 custom cross-tabulation extract lineage
  (`CRO0163850` / `CRO0166131`), documented in a new “Onboarding custom
  IVT files” vignette.
- Geography for schema-less custom exports is now mapped through the
  file’s own field dictionary rather than a content heuristic,
  recovering two custom exports that previously fell back to verbatim
  labels.
- Added a byte-marker catalog (`inst/notes/markers.md`) and a
  self-checking test suite that fails if a newly-onboarded `.ivt` uses
  an undocumented marker.
- Fixed
  [`borealis_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/borealis_ivt_catalogue.md)
  erroring on search result pages that carry nested (non-atomic)
  columns.
- Expanded the corpus regression ledger and the `ivt-format` vignette /
  byte-format reference to document the new container generation.

## canivt 0.1.0

- Initial release.
- [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
  decodes Statistics Canada Beyond 20/20 `.ivt` tables — both the data
  cells and the codebook (dimension members, geographic identifiers /
  DGUIDs, footnotes) — straight from the file bytes, with no companion
  CSV or metadata download. A single descriptor-driven decoder handles
  every vintage in the corpus (1981–2021 census tables, profiles,
  F-series, large crosstabs and commuting-flow tables).
- [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md),
  [`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md),
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md)
  and
  [`collect_ivt()`](https://mountainmath.github.io/canivt/reference/collect_ivt.md)
  produce labelled long tables, metadata and full-level factors.
- [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md),
  [`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
  and
  [`ivt_write_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_write_metadata.md)
  export the decoded table and codebook.
- [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md),
  [`ivt_download()`](https://mountainmath.github.io/canivt/reference/ivt_download.md),
  [`statcan_ivt_catalogue()`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)
  and the Borealis Dataverse helpers download and cache tables from
  their public sources.
- A small sample table (`inst/extdata/98100044.ivt`, StatCan
  98-10-0044-01) is bundled for examples and tests.
