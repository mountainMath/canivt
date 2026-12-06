# Read an `.ivt` file

Decodes a data table in the `.ivt` file format from its own bytes: the
cells and the codebook (dimension members, geographies, footnotes). No
companion CSV or metadata download is needed.

## Usage

``` r
read_ivt(path, missing = FALSE, complete = TRUE, options = ivt_options())
```

## Arguments

- path:

  Path to an `.ivt` file.

- missing:

  If `TRUE` (default `FALSE`), also return the flagged cells on their
  own as `missing`: the member-id columns of `cells`, then `symbol` and
  `status`. With `complete = FALSE` this is the only place the file's
  missing values appear.

- complete:

  If `TRUE` (default), return the **published table**: one row per grid
  coordinate, as in StatCan's CSV download. Absent cells are written out
  as zeros, and cells the file flags have `value = NA` with their
  `symbol` and `status`. `FALSE` returns only the stored (non-zero)
  cells, which is smaller and faster – but filling that table to a grid
  yourself turns every suppressed cell into a zero. Completion is
  refused above the `max_cells` of `options` (1e8 grid cells by
  default); convert a larger table with
  [`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
  or
  [`get_statcan_ivt()`](https://mountainmath.github.io/canivt/reference/get_statcan_ivt.md),
  which write it a slice at a time.

- options:

  Reader options from
  [`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md).

## Value

An `ivt` object, a list with:

- `cells` – one row per cell: a member-id column per dimension (1-based,
  StatCan's member ids), `value`, and under `complete = TRUE` the
  `symbol` / `status` factors;

- `metadata` – described below;

- `missing` (with `missing = TRUE`) and `cell_status` (whenever the
  status blocks were read);

- `path` and `family`, a provenance tag.

`metadata` holds what the file declares, verbatim:

- `product_id`, `title_en`, `title_fr` (`NA` for a table in one
  language), `universe`, and `title_undeclared` (titles the file assigns
  no language);

- `languages` – the languages the file declares: `code`, the file's own
  `name` for the language, and its `id` in the file. Every `_fr` name
  here and in the functions that take the result is the SECOND declared
  language: for a table in English and Spanish it is `title_es`,
  `members_es`, `level_es`, and `language = "es"` selects it;

- `dimensions` – per dimension its name and its members' labels in both
  languages and, where declared, its definition (`text` / `text_fr`),
  per-member `description`, `decimals` and `sort`, further text columns
  such as a classification code or a unit of measure (`attributes`), and
  `groups`: which members a member is made of (`member_id`, `child_id`
  and the file's `kind` tag). Groups need not form a tree and need not
  be complete; read them beside the indentation-derived `parent_id` of
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md);

- `geographies` – one row per geography with every column the file
  declares for it, commonly `geo_label`, `geo_name`, `geo_uid` (the
  DGUID, or the bare GEOUID on older tables), `geo_level`, `geo_type`,
  `geo_depth` / `geo_parent_id` (from label indentation), `dqf_code` /
  `dqf_note` (data quality) and `tnr_short_form` (non-response rate). A
  French copy is `<column>_fr`, and a column canivt has no name for is
  `geo_<its field name>`. `read_ivt()` adds `has_data`: whether the
  geography stores any value. `NULL` for a table without a geography;

- `footnotes` – each with its `language`, `number`, `text`, `scope`
  (`"table"`, `"dimension"` or `"member"`), `dimension` and the members
  it annotates (`member_id`, `member_refs`); `language` or `scope` is
  `NA` where the file declares none;

- `decimals` – the decimals the cells are published with, where the file
  gives one for the whole table. Values are never rounded;

- `reference_period` – `first`, `last` and `periods_per_year` of a
  time-series table;

- `view` – the layout the table was saved in: per dimension its
  `placement` (`"row"`, `"column"` or `"other"`) and `order`;

- `table_record` – the file's record about the table, word by word and
  uninterpreted;

- `dqf_legend` – the legend of the data-quality flags.

StatCan's writer cuts a `dqf_note` at 252 characters. The affected
geographies are marked in `dqf_note_truncated` and a
`canivt_dqf_note_truncated` warning is raised (a warning under strict
mode too); the full text is in StatCan's own metadata for the table.

## Details

Reads follow what the file declares. Where one falls back on a
heuristic, or a page cannot be decoded, a classed warning says so
(`canivt_fallback`, `canivt_skipped_pages`);
`options = ivt_options(strict = TRUE)` turns these into errors.

## Missing values

A file stores only its non-zero cells, so an absent cell is either a
zero or a missing value. A cell-status block at the end of each page
tells them apart: an absent cell is a published zero unless that block
flags it. A block either only marks cells as missing (`status = NA`, no
reason stated) or holds a reason code per cell. Each file numbers its
codes in its own legend (symbol and wording, in both languages), and
`symbol` and `status` are read from that legend; a code it does not name
is reported (`canivt_status_code_unknown`), never guessed.

What could not be read is reported as well: a page whose block is
unreadable has its absences published as zeros and counted
(`canivt_absent_unclassified`), and a file whose writer overwrote some
status bits is flagged (`canivt_status_nan_quieted`; see `quieted_bit`
in
[`ivt_options()`](https://mountainmath.github.io/canivt/reference/ivt_options.md)).

`cell_status` summarizes the reading for the table: page counts by kind
(`pages`), `n_missing`, the file's `legend`, the counts behind those
warnings and a one-line `verdict`.
[`vignette("ivt-format")`](https://mountainmath.github.io/canivt/articles/ivt-format.md)
describes the block itself.

## Examples

``` r
# A small real table (StatCan 98-10-0044) is bundled for examples/tests.
path <- system.file("extdata", "98100044.ivt", package = "canivt")
ivt <- read_ivt(path)
ivt
#> 
#> ── IVT table 98100044 ──────────────────────────────────────────────────────────
#> Type of collective dwelling and collective dwellings occupied by usual
#> residents and population in collective dwellings: Canada, provinces and
#> territories
#> 448 cells | 14 geographies | 3 dimensions | 10 footnotes
#> geography labelled by name + uid
#> published grid: 448 values, 0 flagged as missing
#> cell status: every absent cell is classified by the file (1 page with a status
#> tail): 0 missing, every other absence a declared zero; legend .. X ... F 0 s
head(ivt$cells)
#> # A tibble: 6 × 6
#>     geo  type collective  value symbol status
#>   <int> <int>      <int>  <dbl> <fct>  <fct> 
#> 1     1     1          1  24140 NA     NA    
#> 2     1     1          2 657920 NA     NA    
#> 3     1     2          1  13020 NA     NA    
#> 4     1     2          2 485320 NA     NA    
#> 5     1     3          1    300 NA     NA    
#> 6     1     3          2  11125 NA     NA    
```
