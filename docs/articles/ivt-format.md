# The IVT file format

This vignette describes the `.ivt` binary table format – the files
Statistics Canada and other agencies distribute for the Beyond 20/20
table browser – as reverse-engineered for `canivt`, and how the
package’s functions map onto each part of the file. It is for anyone who
wants to understand, validate or extend the parser; for day-to-day use
see
[`?read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md).
Two fuller references are kept with the source, in the repository’s
[`inst/notes/`](https://github.com/mountainMath/canivt/tree/main/inst/notes)
folder (they are not installed): the byte-format spec (`ivt-format.md`)
and a catalog of every byte marker the decoder keys on (`markers.md`,
self-checked by the test suite). The `inst/notes/` paths below refer to
that folder.

## One layout, one decoder

Every `.ivt` opens with a 4-byte signature ending `00 20 00`. The
leading byte is a container generation: `04` for the census and custom
lineage, `02` for an older survey generation (below). Both are the same
design, and one descriptor-driven decoder reads them: it takes the
dimension structure from the header, nests **every** dimension into a
power-of-two positional grid (last dimension fastest), and walks the
value pages. It never asks what a dimension is called.

Each page carries a fixed **2048-bit (256-byte) presence record**, so
exactly one dimension straddles the page boundary: the dimensions inside
it are addressed by bits within a page, the ones outside it by entries
of the page directory. What used to be called “family 1” and “family 2”
are the two cases of that one rule:

- **A data dimension straddles** — the page holds only data dimensions
  and every geography has its own block of directory entries. Reference
  table **98-10-0241** (housing indicators by tenure; 166 geographies, 7
  dimensions).
- **Geography straddles** — the data dimensions fit inside one presence
  record with room to spare, so several geographies share a page.
  Reference table **98-10-0023** (age × gender down to dissemination
  areas; 63,404 geographies, 14.5 M cells).

[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
detects which case a file is; its `family` field only tags provenance.
Every `.ivt` in the 203-file test corpus decodes. That is not a promise
about unseen files:
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md)
refuses a file whose page geometry it cannot verify rather than emit
misindexed cells.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`canivt`](https://github.com/mountainMath/canivt)`)`\
`tab`` ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(`[`ivt_download`](https://mountainmath.github.io/canivt/reference/ivt_download.md)`(``"98100023"``)``)`\
`tab`\
`#> `\
`#> ``──`` ``IVT table 98100023`` ``──────────────────────────────────────────────────────────`\
`#> Age (in single years), average age and median age and gender: Canada, provinces`\
`#> and territories, census divisions, census subdivisions and dissemination areas`\
`#> 24347136 cells | 63404 geographies | 3 dimensions | 8 footnotes`\
`#> ``geography labelled by name + uid`\
`#> ``published grid: 23433112 values, 914024 flagged as missing`\
`#> ``cell status: every absent cell is classified by the file (15851 pages with a`\
`#> ``status tail): 914024 missing, every other absence a declared zero; legend .. X`\
`#> ``... F 0 s`

## File layout at a glance

The region order is the same in every file: a small **header**, the
**page directory**, the **value pages** (typically 85–90 % of the file),
then the **codebook** — each dimension’s members, labels, identifiers
and notes. All multi-byte integers are little-endian, value runs often
begin on odd byte offsets, and offsets in the parser are 0-based.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`ggplot2`](https://ggplot2.tidyverse.org)`)`\
[`library`](https://rdrr.io/r/base/library.html)`(`[`dplyr`](https://dplyr.tidyverse.org)`)`\
\
`# Representative byte regions of the geography-straddle reference table`\
`# 98-10-0023 (142,016,485 bytes), in file order. Every IVT follows this order.`\
`regions`` ``<-`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(`\
`  region ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"Header"``, ``"Page directory"``, ``"Value pages (data)"``,`\
`             ``"Geography codebook"``, ``"Footnotes"``, ``"Dimension blocks (Age/Gender)"``)``,`\
`  size   ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``35950``, ``126800``, ``124122962``, ``17603000``, ``3000``, ``120485``)`\
`)`\
\
`# Allocate a 20x10 = 200-tile waffle grid: each region gets tiles proportional`\
`# to its byte size, but at least one tile so even the slivers show. The floor`\
`# replaces the old ad-hoc per-region "exaggeration" scaling.`\
`n_cols`` ``<-`` ``20L`\
`n_rows`` ``<-`` ``10L`\
`n_tiles`` ``<-`` ``n_cols`` ``*`` ``n_rows`\
\
`alloc_tiles`` ``<-`` ``function``(``sizes``, ``total``, ``min_tiles`` ``=`` ``1L``)`` ``{`\
`  ``tiles`` ``<-`` `[`rep`](https://rdrr.io/r/base/rep.html)`(``min_tiles``, `[`length`](https://rdrr.io/r/base/length.html)`(``sizes``)``)``     ``# everyone starts at the floor`\
`  ``extra`` ``<-`` ``total`` ``-`` `[`sum`](https://rdrr.io/r/base/sum.html)`(``tiles``)``                ``# tiles left to hand out`\
`  ``ideal`` ``<-`` ``extra`` ``*`` ``sizes`` ``/`` `[`sum`](https://rdrr.io/r/base/sum.html)`(``sizes``)``        ``# proportional, largest-remainder`\
`  ``base``  ``<-`` `[`floor`](https://rdrr.io/r/base/Round.html)`(``ideal``)`\
`  ``tiles`` ``<-`` ``tiles`` ``+`` ``base`\
`  ``short`` ``<-`` ``extra`` ``-`` `[`sum`](https://rdrr.io/r/base/sum.html)`(``base``)``                 ``# rounding shortfall`\
`  ``if`` ``(``short`` ``>`` ``0``)`` ``{`\
`    ``take`` ``<-`` `[`order`](https://rdrr.io/r/base/order.html)`(``ideal`` ``-`` ``base``, decreasing ``=`` ``TRUE``)``[`[`seq_len`](https://rdrr.io/r/base/seq.html)`(``short``)``]`\
`    ``tiles``[``take``]`` ``<-`` ``tiles``[``take``]`` ``+`` ``1L`\
`  ``}`\
`  ``tiles`\
`}`\
\
`regions``$``tiles`` ``<-`` ``alloc_tiles``(``regions``$``size``, ``n_tiles``)`\
\
`# One row per tile, filled in file order, then wrapped onto the grid reading`\
`# left-to-right, top-to-bottom.`\
`regions``$``region`` ``<-`` `[`factor`](https://rdrr.io/r/base/factor.html)`(``regions``$``region``, levels ``=`` ``regions``$``region``)`\
`tile_region`` ``<-`` `[`rep`](https://rdrr.io/r/base/rep.html)`(``regions``$``region``, ``regions``$``tiles``)`\
`idx`` ``<-`` `[`seq_along`](https://rdrr.io/r/base/seq.html)`(``tile_region``)`` ``-`` ``1L`\
`tiles`` ``<-`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(`\
`  region ``=`` ``tile_region``,`\
`  col    ``=`` ``idx`` `[`%%`](https://rdrr.io/r/base/Arithmetic.html)`  ``n_cols``,`\
`  row    ``=`` ``idx`` `[`%/%`](https://rdrr.io/r/base/Arithmetic.html)` ``n_cols`\
`)`\
\
`# legend label: real size plus the tile count it maps to`\
`human`` ``<-`` ``function``(``b``)`` `[`ifelse`](https://rdrr.io/r/base/ifelse.html)`(``b`` ``>=`` ``1e6``, `[`paste0`](https://rdrr.io/r/base/paste.html)`(`[`round`](https://rdrr.io/r/base/Round.html)`(``b`` ``/`` ``1e6``, ``1``)``, ``" MB"``)``,`\
`                     `[`ifelse`](https://rdrr.io/r/base/ifelse.html)`(``b`` ``>=`` ``1e3``, `[`paste0`](https://rdrr.io/r/base/paste.html)`(`[`round`](https://rdrr.io/r/base/Round.html)`(``b`` ``/`` ``1e3``)``,  ``" KB"``)``,`\
`                                      `[`paste0`](https://rdrr.io/r/base/paste.html)`(``b``, ``" B"``)``)``)`\
`labels`` ``<-`` `[`paste0`](https://rdrr.io/r/base/paste.html)`(``regions``$``region``, ``" — "``, ``human``(``regions``$``size``)``)`\
\
`# One colourblind-safe categorical order (Okabe-Ito), shared with the page`\
`# figure below so the two read as one system.`\
`ivt_pal`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(``"#0072B2"``, ``"#D55E00"``, ``"#009E73"``, ``"#E69F00"``, ``"#CC79A7"``, ``"#56B4E9"``)`\
\
[`ggplot`](https://ggplot2.tidyverse.org/reference/ggplot.html)`(``tiles``, `[`aes`](https://ggplot2.tidyverse.org/reference/aes.html)`(``x ``=`` ``col``, y ``=`` ``row``, fill ``=`` ``region``)``)`` ``+`\
`  `[`geom_tile`](https://ggplot2.tidyverse.org/reference/geom_tile.html)`(``colour ``=`` ``"white"``, linewidth ``=`` ``0.8``, width ``=`` ``0.95``, height ``=`` ``0.95``)`` ``+`\
`  `[`scale_y_reverse`](https://ggplot2.tidyverse.org/reference/scale_continuous.html)`(``NULL``, breaks ``=`` ``NULL``, expand ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0``, ``0``)``)`` ``+`\
`  `[`scale_x_continuous`](https://ggplot2.tidyverse.org/reference/scale_continuous.html)`(``NULL``, breaks ``=`` ``NULL``, expand ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0``, ``0``)``)`` ``+`\
`  `[`scale_fill_manual`](https://ggplot2.tidyverse.org/reference/scale_manual.html)`(``values ``=`` ``ivt_pal``, name ``=`` ``NULL``, labels ``=`` ``labels``)`` ``+`\
`  `[`coord_equal`](https://ggplot2.tidyverse.org/reference/coord_fixed.html)`(``)`` ``+`\
`  `[`labs`](https://ggplot2.tidyverse.org/reference/labs.html)`(``title ``=`` ``"IVT file layout — Table 98-10-0023 (142 MB)"``,`\
`       subtitle ``=`` ``"One tile ≈ 0.5 % of the file; regions fill in file order (≥1 tile each)"``)`` ``+`\
`  `[`theme_minimal`](https://ggplot2.tidyverse.org/reference/ggtheme.html)`(``base_size ``=`` ``11``)`` ``+`\
`  `[`theme`](https://ggplot2.tidyverse.org/reference/theme.html)`(``legend.position ``=`` ``"right"``, panel.grid ``=`` `[`element_blank`](https://ggplot2.tidyverse.org/reference/element.html)`(``)``,`\
`        plot.title.position ``=`` ``"plot"``)`

![Waffle chart of the IVT byte layout on a 20-by-10 grid of 200 tiles
filled in file order: header, page directory, the dominant value-pages
region (~175 tiles), the geography codebook (~24 tiles), footnotes and
dimension blocks. Each region's tile count is proportional to its byte
size, with a one-tile minimum so the slivers stay
visible.](ivt-format_files/figure-html/layout-plot-1.png)

### Inside a value page

A page has five regions in a fixed order, and its first four bytes give
the widths of everything after them:

    [4-byte marker][presence bitmap][index bitmap][value run][cell-status tail]

Two real pages, byte-exact:

\
`# Measured directly from the page directory of two corpus tables:`\
`# 98-10-0023 entry 1 (marker 88 01 20 08, float64, absent-mask tail) and`\
`# 98-10-0128 entry 3 (marker a2 01 03 09, int16, status-array tail).`\
`parts`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(``"Page marker"``, ``"Presence bitmap"``, ``"Index bitmap"``,`\
`           ``"Value run"``, ``"Cell-status tail"``)`\
\
`page_parts`` ``<-`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(`\
`  page  ``=`` `[`rep`](https://rdrr.io/r/base/rep.html)`(`[`c`](https://rdrr.io/r/base/c.html)`(``"98-10-0023, entry 1\n3,296 B · mask tail"``,`\
`                ``"98-10-0128, entry 3\n800 B · status array"``)``, each ``=`` ``5``)``,`\
`  part  ``=`` `[`factor`](https://rdrr.io/r/base/factor.html)`(`[`rep`](https://rdrr.io/r/base/rep.html)`(``parts``, ``2``)``, levels ``=`` ``parts``)``,`\
`  bytes ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``4``, ``256``,  ``4``, ``2776``, ``256``,`\
`            ``4``, ``256``, ``34``,  ``138``, ``368``)`\
`)`\
\
`page_parts`` ``<-`` ``page_parts`` ``|>`\
`  `[`group_by`](https://dplyr.tidyverse.org/reference/group_by.html)`(``page``)`` ``|>`\
`  `[`mutate`](https://dplyr.tidyverse.org/reference/mutate.html)`(``share ``=`` ``bytes`` ``/`` `[`sum`](https://rdrr.io/r/base/sum.html)`(``bytes``)``)`` ``|>`\
`  `[`ungroup`](https://dplyr.tidyverse.org/reference/group_by.html)`(``)`\
\
`# The value run keeps the colour the waffle gives "Value pages (data)": this`\
`# figure is a zoom into that region, so the region keeps its identity.`\
`page_pal`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(``"Page marker"`` ``=`` ``ivt_pal``[``1``]``, ``"Presence bitmap"`` ``=`` ``ivt_pal``[``2``]``,`\
`              ``"Index bitmap"`` ``=`` ``ivt_pal``[``4``]``, ``"Value run"`` ``=`` ``ivt_pal``[``3``]``,`\
`              ``"Cell-status tail"`` ``=`` ``ivt_pal``[``5``]``)`\
\
`# Label ink is chosen per fill, not per series, so the text stays legible.`\
`ink`` ``<-`` `[`c`](https://rdrr.io/r/base/c.html)`(``"Page marker"`` ``=`` ``"white"``, ``"Presence bitmap"`` ``=`` ``"white"``,`\
`         ``"Index bitmap"`` ``=`` ``"grey15"``, ``"Value run"`` ``=`` ``"white"``,`\
`         ``"Cell-status tail"`` ``=`` ``"white"``)`\
\
[`ggplot`](https://ggplot2.tidyverse.org/reference/ggplot.html)`(``page_parts``, `[`aes`](https://ggplot2.tidyverse.org/reference/aes.html)`(``x ``=`` ``share``, y ``=`` ``page``, fill ``=`` ``part``)``)`` ``+`\
`  ``# reverse = TRUE lays the segments left-to-right in FILE order;`\
`  ``# the 1.5pt surface gap keeps adjacent segments separable without a border hue`\
`  `[`geom_col`](https://ggplot2.tidyverse.org/reference/geom_bar.html)`(``width ``=`` ``0.55``, colour ``=`` ``"white"``, linewidth ``=`` ``1.5``,`\
`           position ``=`` `[`position_stack`](https://ggplot2.tidyverse.org/reference/position_stack.html)`(``reverse ``=`` ``TRUE``)``)`` ``+`\
`  `[`geom_text`](https://ggplot2.tidyverse.org/reference/geom_text.html)`(`[`aes`](https://ggplot2.tidyverse.org/reference/aes.html)`(``label ``=`` `[`ifelse`](https://rdrr.io/r/base/ifelse.html)`(``share`` ``>`` ``0.07``, `[`paste0`](https://rdrr.io/r/base/paste.html)`(``bytes``, ``" B"``)``, ``""``)``,`\
`                colour ``=`` ``part``)``,`\
`            position ``=`` `[`position_stack`](https://ggplot2.tidyverse.org/reference/position_stack.html)`(``vjust ``=`` ``0.5``, reverse ``=`` ``TRUE``)``,`\
`            size ``=`` ``3.1``, fontface ``=`` ``"bold"``, show.legend ``=`` ``FALSE``)`` ``+`\
`  `[`scale_x_continuous`](https://ggplot2.tidyverse.org/reference/scale_continuous.html)`(``NULL``, expand ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0``, ``0``)``,`\
`                     labels ``=`` ``function``(``x``)`` `[`paste0`](https://rdrr.io/r/base/paste.html)`(``x`` ``*`` ``100``, ``"%"``)``)`` ``+`\
`  `[`scale_y_discrete`](https://ggplot2.tidyverse.org/reference/scale_discrete.html)`(``NULL``, limits ``=`` ``rev``)`` ``+`\
`  `[`scale_fill_manual`](https://ggplot2.tidyverse.org/reference/scale_manual.html)`(``values ``=`` ``page_pal``, name ``=`` ``NULL``)`` ``+`\
`  `[`scale_colour_manual`](https://ggplot2.tidyverse.org/reference/scale_manual.html)`(``values ``=`` ``ink``, guide ``=`` ``"none"``)`` ``+`\
`  `[`labs`](https://ggplot2.tidyverse.org/reference/labs.html)`(``title ``=`` ``"Anatomy of one value page"``,`\
`       subtitle ``=`` `[`paste`](https://rdrr.io/r/base/paste.html)`(``"Regions in file order, as a share of the page."``,`\
`                        ``"The 4-byte marker is too small to see here."``)``)`` ``+`\
`  `[`theme_minimal`](https://ggplot2.tidyverse.org/reference/ggtheme.html)`(``base_size ``=`` ``11``)`` ``+`\
`  `[`theme`](https://ggplot2.tidyverse.org/reference/theme.html)`(``legend.position ``=`` ``"bottom"``, panel.grid ``=`` `[`element_blank`](https://ggplot2.tidyverse.org/reference/element.html)`(``)``,`\
`        axis.text.y ``=`` `[`element_text`](https://ggplot2.tidyverse.org/reference/element.html)`(``hjust ``=`` ``0``, lineheight ``=`` ``1.1``)``,`\
`        plot.title.position ``=`` ``"plot"``)`

![Two horizontal stacked bars, each showing one value page's byte
regions as shares of the page: page marker, presence bitmap, index
bitmap, value run and cell-status tail. On the 98-10-0023 page the value
run dominates at 2,776 of 3,296 bytes; on the 98-10-0128 page the value
run is only 138 bytes and the index bitmap plus cell-status tail
together take 402 of 800
bytes.](ivt-format_files/figure-html/page-anatomy-1.png)

The two pages are the same structure with the weights redistributed. On
the 98-10-0128 page 138 bytes hold the 69 stored values while 402 bytes
— half the page — describe what is *absent*, because that page’s grid is
mostly “not applicable” and the file says so cell by cell.

### The bitmaps, and what each one addresses

| bitmap | where | one bit / word per | read as |
|----|----|----|----|
| **Presence bitmap** | every page, right after the marker | grid cell in the page — 1 = a value is stored | pair-swapped bytes, MSB-first |
| **Index bitmap** | every page, between presence and values (the marker’s trailer + head span) | `width`-byte *word* of the cell-status tail — 1 = that word was written | pair-swapped, MSB-first |
| **Cell-status mask** (`0x8` pages) | the page tail, once the index is undone | grid cell — 1 = absent *and a genuine zero* | MSB-first, **not** pair-swapped |
| **Cell-status codes** (`0xa` pages) | the page tail, once the index is undone | grid cell, `W` bits each — a reason code, `0` = value or zero | MSB-first, not pair-swapped |
| **Slot table** | each dimension’s codebook block (`81 02 <alloc> 16 00`) | allocated member slot, 22 bits each — live / retained, code length, group pointer mask | pair-swapped, MSB-first |
| **Note-column bitmap** | a chunk of a dimension’s note column (`84 01`) | slot — 1 = this member has a text; its entry number follows the bitmap | slot order |

The presence and index bitmaps are read on every page; the tail only
under `read_ivt(complete = TRUE)` (the default) or `missing = TRUE`.
**The index bitmap is a bitmap over a bitmap**: the tail is stored
sparsely — all-zero words are not written — so the index says which
words are present, and the identity
`popcount(index) · width == tail length` proves the page was read
correctly. On the 98-10-0023 page the index is 32 bits, all set,
addressing 32 float64 words (the 256-byte tail); on the 98-10-0128 page
it is 272 bits with 184 set, addressing 184 int16 words (368 bytes).

## The header: one table of directories

Everything in the file is reached through the header; nothing is found
by scanning. Three fixed fields describe two tables:

| header offset | what it declares |
|----|----|
| `u32 @12`, `u16 @16`, `u16 @18` | **the slot table**: at 544, 32 records of 14 bytes |
| `u32 @20` | the largest directory stored unchunked (4096 entries) |
| `u32 @4`, `u16 @8`, `u16 @10` | the writer’s **free list**: at 32, 64 entries of 8 bytes naming released blocks. Nothing is read through it |

Each slot record, `[u32 ptr][u32 alloc][u32 n][u16 chunked]`, declares
one **block directory** of `n` entries (`alloc == max(2, nextpow2(n))`;
a directory of more than 4096 entries is stored as a table of chunk
offsets). A directory entry is `[u32 offset][u16 used][u16 allocated]`
and points at one block.

| slot | offset | directory |
|----|----|----|
| 0 | `@544` | the **master directory**: dimension records, table record, title blocks, identity and notes texts, and the language table saying which title and text belongs to which language |
| 1 | `@558` | the **page directory** — one entry per value page |
| 2 | `@572` | the saved view (`metadata$view`; see the end of this vignette) |
| 11 | `@698` | the cell-status legend |
| 12 | `@712` | the data-quality-flag legend |
| 20–31 | `@824 + 14·(k−1)` | dimension `k`’s codebook |

## Dimensions

The master directory’s first block holds one fixed-width **record** per
dimension, 82 bytes: a member count, a type word, a 16-byte short name
and a 50-byte description. Like every `81 01` / `81 02` block it is
stored *zero-suppressed* — a mask with one bit per record byte, followed
by only the non-zero bytes. (Read without its mask, the same bytes look
like a name written twice behind a count of varying width, which is how
they were first read.)

The dimension’s name in each language is a second record, 86 bytes, one
per language, kept in the dimension’s own directory. Where it sits there
is declared too: a master-directory block lists, per dimension, the
entry that holds it.

\
`meta`` ``<-`` `[`ivt_metadata`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md)`(`[`ivt_download`](https://mountainmath.github.io/canivt/reference/ivt_download.md)`(``"98100023"``)``)`\
[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(``dimension ``=`` ``meta``$``dimension_names``,`\
`           members   ``=`` ``meta``$``dimension_counts``)`\
`#>                                                 dimension members`\
`#> 1                                               Geography   63404`\
`#> 2 Age (in single years), average age and median age (128)     128`\
`#> 3                                              Gender (3)       3`

A dimension declares everything the decoder needs about it in two
places:

- **Its record carries a coordinate width**, the low 16 bits of the type
  word. `2^bits` is the dimension’s slot capacity, and every nesting
  level — presence bits and directory strides alike — pads the dimension
  to it. It is usually `ceil(log2(count))`, but not always: one Labour
  Force table gives a 10-member dimension 5 bits, and the Business
  Register industry dimension gives a few hundred members 11.
- **The first block of its codebook directory is a field dictionary**:
  one 34-byte record per column, giving its name, type, language tag and
  the index of its chunks. The dimension is a column store, addressed by
  **slot**:
  - the `Code` column’s chunks are slot tables — 22 bits per allocated
    slot: a *live* bit, the member code’s length, and a mask for a
    pointer to the member’s group. **The live slots are the members.**
    Slots can have holes, and a used-but-not-live slot is a retained
    codebook entry no cell addresses. A time dimension declares its
    slots in a date table instead (below);
  - text columns hold one value per slot, so a member’s label is the
    label column at the member’s slot. Which column is a language’s
    label column is named by the dimension’s *name record* for that
    language (an 86-byte record holding the dimension’s name, with three
    pointers: the label column, the note column, and the block holding
    the dimension’s own text). Other text columns (classification codes,
    units) are passed through as attributes;
  - two numeric columns sit beside them: `_Decimals`, the decimals a
    member is displayed with (on the geography axis of a 2021 table, the
    precision of the whole table), and `_Sort`, a display rank;
  - two note columns name, per slot, the block holding that member’s
    footnote or description (below);
  - where the table declares a hierarchy, the group pointer leads to a
    block listing the members a member is made of
    (`metadata$dimensions[[k]]$groups`).

The count is the declaration and nothing second-guesses it: a slot table
is trusted when the code lengths it predicts consume the code array
byte-exactly, and a dimension whose `Code` column does not parse (none
in the corpus) keeps its record’s count and is reported as such.

**Geography is a dimension like any other.** Its name, identifier (DGUID
or GEOUID), level, type, geocodes, quality flag and non-response rate
are more columns of the same dictionary, and a dimension *is* geography
only where its own dictionary carries such columns — 65 of the 203
corpus tables declare none, and their regional dimension is an ordinary
data dimension with no `geo` column. No declared text column is dropped:
a French copy surfaces as `<column>_fr`, an unrecognised column as
`geo_<its name>`. Only the older vintages’ combined display label
(`"Vancouver (5915022) CY 00000"`) has to be split by its content, and
the code that comes out is checked against the member’s declared
identifier.

## Case A — geography straddles (98-10-0023)

Geography (63,404) × Age (128) × Gender (3). Gender is padded to 4
slots, so one geography is 128 × 4 = 512 presence bits, four geographies
share each page, and the page directory is a flat list of 15,851 pages:

    [4-byte marker][4 × 64-byte presence records][index bitmap][value run][cell-status tail]

- The **marker**’s low nibble is the value width (`0x8` float64, `0x4`
  int32, `0x2` int16 — age counts are int16, the average and median ages
  float64); its high nibble selects the tail form; its third and fourth
  bytes give the length of the index bitmap.
- **Presence** bytes are stored **pair-swapped** (swap adjacent bytes)
  and read MSB-first: here a nibble per age, with Total / Men / Women at
  bits 3 / 2 / 1.
- **Values** are dense, little-endian, over the present cells only, in
  grid order. Only non-zero cells are stored.

## Case B — a data dimension straddles (98-10-0241)

Seven dimensions. The four innermost fill the presence record exactly:

| dimension | members | slots | where |
|----|---:|---:|----|
| Tenure | 7 | 8 | one presence byte; bits 7..1 are the members, bit 0 padding |
| Housing indicators | 6 | 8 | one byte each |
| Statistics | 3 | 4 | 8-byte blocks |
| Period of construction | 13 | 16 | 32-byte rows, **8 per page** — the straddling dimension, 2 windows |
| Household type | 16 | 16 | directory |
| Age of primary maintainer | 9 | 16 | directory |
| Geography | 166 | 256 | directory |

\
`# bits 7..1 of 0xFE flag the 7 tenure members; bit 0 is padding`\
[`bitwAnd`](https://rdrr.io/r/base/bitwise.html)`(`[`bitwShiftR`](https://rdrr.io/r/base/bitwise.html)`(``0xFE``, ``7``:``1``)``, ``1L``)`\
`#> [1] 1 1 1 1 1 1 1`\
`#> [1] 1 1 1 1 1 1 1`

The page directory uses the same nesting one level up. It is **one**
declared directory of 131,072 entry slots, in which each geography owns
a block of 2 × 16 × 16 = 512 entries (288 of them written — an unwritten
entry is all zero, the same absence as an unpublished geography).
Nothing here is a second format: the layout (`ivt_layout()`) computes
the straddling dimension and every stride from the declared widths, and
the same walk (`ivt_decode()`) reads both cases.

## Zeros, missing values, and the cell-status block

Only non-zero cells are stored. The published table has zeros in it, so
an absent cell is *either* a zero or a missing value — and the two are
not the same number. Which one it is **is written down in the file**:
every page can carry a *cell-status block* after its value run, and that
block is what separates an absent-but-zero cell from an
absent-and-missing one. So the familiar “absent means 0” shortcut is a
simplification in **every** vintage, not just the modern ones; it merely
looks true on tables that happen to publish no missing values.

### Two forms, one storage rule

Which form a page uses is the marker’s high nibble.

- **`0x8` — a bare one-bit-per-cell mask.** It flags a *subset* of the
  absent cells, and that subset is the genuine zeros; the unflagged
  remainder is the missing data (the Beyond 20/20 viewer prints `N`).
  Where a table has no missing values the mask is exactly the complement
  of the presence bitmap, which is the common case and the reason it
  long looked redundant. Verified against the viewer on the 2001 census
  profile `97F0020XCB2001070`.
- **`0xa` — a self-describing array of `W`-bit codes**, one per cell,
  which says not just *that* a cell is missing but *why*. `W` is a
  storage choice, not a dialect — one file may mix widths — and code `0`
  always means a value or a genuine zero.

Both are stored the same way, and it is the storage rule that makes them
one mechanism rather than two: a **sparse array of value-width words,
addressed by the page’s index bitmap**, with all-zero words simply not
written. The gate is the length identity
`popcount(index) · width == tail length`, which holds on all 1,810,626
mask and 1,273,173 status-array pages of the development corpus.
Rebuilding the block from that index is also what makes the `0xa`
array’s addressing general — it looked lineage-specific for years
because each table’s dropped words shifted its codes by a different
amount.

### What the codes mean is declared by the file

The `0xa` codes are numbered **per table**. A header slot holds the
file’s own status legend — one record per code, with the symbol and its
bilingual wording — and reading it is not optional, because the
numbering is not universal: the modern NDM tables start at `1 = ..`,
`2 = X`, `3 = ...`, while the 2016 `98-400-X` crosstabs and the older
profiles start one symbol earlier, and the survey lineages have
vocabularies of their own. Seven distinct legends appear across the
corpus. Code `1` is each file’s own *nothing here*: filler at a padded
grid position, the published symbol at a real cell — the grid decides
which.

\
`# the file's own legend, as read from its header`\
`canivt``:::``ivt_f2_status_legend``(`[`readBin`](https://rdrr.io/r/base/readBin.html)`(``path``, ``"raw"``, `[`file.size`](https://rdrr.io/r/base/file.info.html)`(``path``)``)``)`\
`#>    code symbol text_en`\
`#> 1     1 ..     Not available for a specific reference period`\
`#> 2     2 X      Suppressed to meet the confidentiality requirements …`\
`#> 3     3 ...    Not applicable`\
`#> 4     4 F      Too unreliable to be published`\
`#> 5     5 0 s    value rounded to 0 (zero) where there is a meaningful …`

Validated cell-exact against StatCan’s published tables on ten of them,
in both directions — every published symbol matched by a code count and
no code without a symbol — including 98-10-0128’s 1.86 M flagged cells.

### This is what makes the published table possible

**Both forms are decoded**, and together they are what lets the package
hand back the *published* table rather than the store:

\
`x`` ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(``path``)``     ``# the published grid, the default`\
`x``$``cells``                 ``# every real coordinate: values, published zeros, and`\
`                        ``` # flagged cells as `value = NA` + `symbol` / `status` ``\
[`attr`](https://rdrr.io/r/base/attr.html)`(``x``$``cells``, ``"legend"``)`` ``# the file's own legend: code, symbol, EN and FR text`

The completion rule is one sentence, and it is the block that licenses
it: *an absent cell is the published zero unless its page’s cell-status
block says otherwise.* Nothing in it comes from a published CSV — the
grid is the layout’s, the exceptions are the tail’s — which is why it
also applies to the tables that have no published CSV at all. Checked
cell-for-cell against StatCan’s downloads on five tables covering every
page class: every row present, none extra, no value differing, and every
published symbol matched.

The two deviations are deliberate. A flagged cell gets `value = NA`
where the CSV writes `0` beside the symbol, because a suppressed value
is not a zero. And the symbol is reported **verbatim from the file’s
legend**, so a table that stores `X` reports `X` even where the
published legend prints `x`; mapping it would mean writing external
ground truth into the parse path.

`read_ivt(complete = FALSE)` returns the store instead — smaller, and
then the old caveat is back in force, so pair it with `missing = TRUE`.
[`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md)
labels those coordinates exactly as
[`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)
labels the values, and
[`ivt_write_parquet()`](https://mountainmath.github.io/canivt/reference/ivt_write_parquet.md)
/
[`ivt_write_csv()`](https://mountainmath.github.io/canivt/reference/ivt_write_csv.md)
write them beside the store-only data table (a `_missing` sidecar, or
`missing.csv` in the CSV archive;
[`ivt_missing()`](https://mountainmath.github.io/canivt/reference/ivt_missing.md)
reads the sidecar back). A conversion of the published table needs
neither: its flagged cells are rows of the data.

### What is reported rather than hidden

Completeness is vintage-dependent, and every gap is counted rather than
folded in: a file may use a code its own legend does not name, and a
page whose index cannot reach the whole grid leaves the cells past it
unclassifiable — published as zeros, and counted
(`canivt_absent_unclassified`). (A mask that merely *stops short* is not
one of those cases: all-zero words go unwritten, and since the index can
address every word the grid spans on every corpus page, an unwritten one
is the file stating that the cells it covers hold no zeros.) Each of
those raises its own classed warning (`canivt_status_unreadable`,
`canivt_status_code_unknown`, `canivt_status_beyond_mask`, …), so a
missing count always comes with the caveats attached rather than hidden.

Whole-geography suppression is surfaced regardless, via
`metadata$geographies$has_data`. See `inst/notes/ivt-format.md` for the
byte layout, the legend’s own encoding, and the words past the mask (a
stale copy of it, counted and never used).

## The codebook: labels, identifiers, footnotes

Each dimension’s codebook is the column store described under
“Dimensions”, so reading it is a matter of following the dictionary.
Text is **Windows-1252** — the `0x80–0x9F` block carries real
punctuation, such as the curly apostrophe in `Tla'amin Lands` — and
every record is length-prefixed.

\
`# labelled long table; geography attributes are part of the default metadata`\
`tab`` ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(`[`ivt_download`](https://mountainmath.github.io/canivt/reference/ivt_download.md)`(``"98100023"``)``)`\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``tab``)`\
`#> ``# A tibble: 24,347,136 × 9`\
`#>    geo_label geo_name geo_uid        geo_level age   gender  value symbol status`\
`#>    ``<chr>``     ``<chr>``    ``<chr>``          ``<chr>``     ``<chr>`` ``<chr>``   ``<dbl>`` ``<fct>``  ``<fct>`` `\
`#> `` 1`` Canada    Canada   2021A000011124 Country   Tota… Total… 3.70``e``7 ``NA``     ``NA``    `\
`#> `` 2`` Canada    Canada   2021A000011124 Country   Tota… Men+   1.82``e``7 ``NA``     ``NA``    `\
`#> `` 3`` Canada    Canada   2021A000011124 Country   Tota… Women+ 1.88``e``7 ``NA``     ``NA``    `\
`#> `` 4`` Canada    Canada   2021A000011124 Country   0 to… Total… 6.01``e``6 ``NA``     ``NA``    `\
`#> `` 5`` Canada    Canada   2021A000011124 Country   0 to… Men+   3.09``e``6 ``NA``     ``NA``    `\
`#> `` 6`` Canada    Canada   2021A000011124 Country   0 to… Women+ 2.93``e``6 ``NA``     ``NA``    `\
`#> `` 7`` Canada    Canada   2021A000011124 Country   0 to… Total… 1.83``e``6 ``NA``     ``NA``    `\
`#> `` 8`` Canada    Canada   2021A000011124 Country   0 to… Men+   9.39``e``5 ``NA``     ``NA``    `\
`#> `` 9`` Canada    Canada   2021A000011124 Country   0 to… Women+ 8.92``e``5 ``NA``     ``NA``    `\
`#> ``10`` Canada    Canada   2021A000011124 Country   Unde… Total… 3.43``e``5 ``NA``     ``NA``    `\
`#> ``# ℹ 24,347,126 more rows`

Footnotes carry a **scope**, and the file declares it:

- **table** notes are the texts the master directory’s language table
  names;
- a **member** note is a text one of the dimension’s two note columns
  names for that member (`_Description` for English, `_ItemNotes2` for
  French). A chunk of such a column is a `84 01` slot bitmap followed by
  one block number per flagged slot, or, dense, one number per slot. A
  named text that is not framed as a footnote is the member’s
  *description* (`description` / `description_fr` in
  [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md));
- a **dimension** note is the text the dimension’s name record names as
  the dimension’s own, in that record’s language. Where that text is not
  framed as a footnote it is the dimension’s *definition*, reported as
  `metadata$dimensions[[k]]$text` / `text_fr`.

The texts are tagged `Footnote N` / `Renvoi N`. Pre-DGUID files instead
cite notes as `(N)` markers inside member labels, which are linked back
to the members carrying them.

\
[`str`](https://rdrr.io/r/utils/str.html)`(``meta``$``footnotes``[[``1``]``]``)`\
`#> List of 7`\
`#>  $ language   : chr "en"`\
`#>  $ number     : int 1`\
`#>  $ text       : chr "Age 'Age' refers to the age of a person (or subject) of interest at last birthday (or relative to a specified, "| __truncated__`\
`#>  $ scope      : chr "dimension"`\
`#>  $ dimension  : chr "Age (in single years), average age and median age (128)"`\
`#>  $ member_id  : int NA`\
`#>  $ member_refs: int(0)`\
[`length`](https://rdrr.io/r/base/length.html)`(``meta``$``footnotes``)`\
`#> [1] 8`

## Older vintages and the `02` generation

**The 1991 census files** (e.g. **1003011**, population by single year
of age × sex) are the same container in the geography-straddle case,
with int16 / int32 value pages, a combined geography label
`"<name> (<GEOUID>) <flag>"` whose name is bilingual
(`Newfoundland | Terre-Neuve`), and `(N)`-style footnotes. A few
1981/1991 profiles put a one-member “Values” placeholder first and
geography *last*; the positional nesting absorbs that without a special
case. The 1991 profiles also use a dense page variant: no presence
bitmap, just a value count followed by the values.

Pre-2016 tables predate the 8-digit `.zip` endpoint
[`ivt_download()`](https://mountainmath.github.io/canivt/reference/ivt_download.md)
uses, so fetch them through their catalogue row:

\
`row`` ``<-`` `[`subset`](https://rdrr.io/r/base/subset.html)`(`[`statcan_ivt_catalogue`](https://mountainmath.github.io/canivt/reference/statcan_ivt_catalogue.md)`(``)``, ``catalogue`` ``==`` ``"1003011"``)`\
`leg`` ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(`[`statcan_ivt_download`](https://mountainmath.github.io/canivt/reference/statcan_ivt_download.md)`(``row``)``)``   ``# 41,859 geographies, Age(110) × Sex(3)`\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``leg``)`\
`#> ``# A tibble: 13,813,470 × 8`\
`#>    geo_label geo_name geo_uid single             sex         value symbol status`\
`#>    ``<chr>``     ``<chr>``    ``<chr>``   ``<chr>``              ``<chr>``       ``<dbl>`` ``<fct>``  ``<fct>`` `\
`#> `` 1`` Canada    Canada   00      Total - Age Groups Total - S… 2.73``e``7 ``NA``     ``NA``    `\
`#> `` 2`` Canada    Canada   00      Total - Age Groups Male       1.35``e``7 ``NA``     ``NA``    `\
`#> `` 3`` Canada    Canada   00      Total - Age Groups Female     1.38``e``7 ``NA``     ``NA``    `\
`#> `` 4`` Canada    Canada   00      0-4 years          Total - S… 1.91``e``6 ``NA``     ``NA``    `\
`#> `` 5`` Canada    Canada   00      0-4 years          Male       9.76``e``5 ``NA``     ``NA``    `\
`#> `` 6`` Canada    Canada   00      0-4 years          Female     9.31``e``5 ``NA``     ``NA``    `\
`#> `` 7`` Canada    Canada   00      Under 1            Total - S… 3.94``e``5 ``NA``     ``NA``    `\
`#> `` 8`` Canada    Canada   00      Under 1            Male       2.02``e``5 ``NA``     ``NA``    `\
`#> `` 9`` Canada    Canada   00      Under 1            Female     1.92``e``5 ``NA``     ``NA``    `\
`#> ``10`` Canada    Canada   00      1                  Total - S… 3.95``e``5 ``NA``     ``NA``    `\
`#> ``# ℹ 13,813,460 more rows`

**The `02 00 20 00` generation** covers older survey products — Health
Statistics at a Glance (1999), the 1996 Census of Agriculture, the
provincial Canadian Business Patterns releases of 1997–2002. Pages,
values and codebook follow the same model. Two things differ in
practice:

- **Usually no geography.** Their `REGION` / `GEOGRAPHY` dimension
  declares no geographic identifiers, so it is an ordinary labelled data
  dimension.
- **Generated time labels.** A time dimension can have no code or label
  column at all, only a **date table** (`… 08 00`): zero-suppressed
  8-byte records, one per slot, holding a date in days since
  `0000-03-01`. It declares the dimension’s slots the way a `Code`
  column does — a dimension has one or the other — and the member labels
  are generated from the dates.

Values are complete numbers in the indicator’s own unit, with no decimal
scale to apply; the unit is in the member’s description.

\
`# Borealis-hosted; see vignette("borealis") for browsing and downloading`\
`path`` ``<-`` `[`borealis_ivt_download`](https://mountainmath.github.io/canivt/reference/borealis_ivt_download.md)`(``hits``[``1``, ``]``)``   ``# hits from borealis_ivt_catalogue()`\
`hsg``  ``<-`` `[`read_ivt`](https://mountainmath.github.io/canivt/reference/read_ivt.md)`(``path``)`\
[`ivt_tidy`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md)`(``hsg``)`

The 1997–98 provincial Business Patterns extracts keep their industry
members at scattered slots — in one file twenty at the bottom and two at
1,363–1,364 — and long looked like a container with undeclared geometry.
It is declared in the same two places as everywhere else: the record’s
11-bit coordinate width and the live slots of the `Code` column.

## What the file holds that `canivt` does not use

Every byte of the file belongs to a block the header accounts for; there
is no unexplained region. What remains is a short list of content that
is understood but not read, or carried through without interpretation
because nothing in the file names it. `inst/notes/coverage.md` (“What is
left”) is the maintained list.

| item | where | state |
|----|----|----|
| **Saved view** | slot 2 (`@572`), 169 of 203 files | Read as `metadata$view`: per dimension, its placement (row / column / other) and order. Two widths and a header record are skipped. Presentation only, but it is how the publisher laid the table out |
| **Table record** | master directory, 32 bytes | Surfaced verbatim as `metadata$table_record`; on the 19 time-series tables its first and last reference date and periods per year are read as `metadata$reference_period`, and its decimal places are read as `metadata$decimals` where set. One tag is understood but not read (whether the table’s pages record cell statuses); one bit and one word are not understood |
| **Group `kind`** | each member-group block | Surfaced verbatim. Observed: `1` = the group’s cell is the exact sum of its members’, `9` = the group holds its own values. Never used as arithmetic |
| **Dimension kind and label field** | the dimension record’s `class` word and bytes 8–11 | Skipped. `class` is 2 on a time dimension and 1 on a few regional ones; bytes 8–9 repeat the English name record’s label column; bytes 10–11 (set on six dimensions) are not understood |
| **Dimension record’s last word** | bytes 78–81 of the dimension record | Skipped. The directory entry of the dimension’s own text, a copy of what the English name record carries |
| **Combined-label tokens** | older geography labels | The code is checked against a declared identifier; the type and quality-flag tokens are declared by no column on most such tables and are split by content |
| **Free list, released blocks** | header `@32`; a zeroed 32,768-byte block before most chunked directories | No information; never read |

## How `canivt` maps to the format

| Region | Function(s) | Source file(s) |
|----|----|----|
| Header slot table, dimension records, layout | [`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md); (internal) `ivt_slot_dir()`, `ivt_f2_descriptor()`, `ivt_layout()` | `R/slots.R`, `R/records.R`, `R/decode.R` |
| Presence bitmap + value run (both straddle cases) | (internal) `ivt_decode()` | `R/decode.R`, `R/decode-f2.R` |
| Index bitmap + cell-status tail | [`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md), `read_ivt(missing = TRUE)`, [`ivt_missing()`](https://mountainmath.github.io/canivt/reference/ivt_missing.md), [`ivt_tidy_missing()`](https://mountainmath.github.io/canivt/reference/ivt_tidy_missing.md); (internal) `ivt_page_status()`, `ivt_f2_status_legend()` | `R/status.R`, `R/complete.R` |
| Members, labels, groups, notes | [`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md), [`ivt_members()`](https://mountainmath.github.io/canivt/reference/ivt_members.md); (internal) `ivt_f2_dim_field_labels()`, `ivt_f2_dim_groups()`, `ivt_f2_dim_notes()` | `R/fields.R`, `R/dimdir.R`, `R/read-f2.R` |
| Geography attributes | [`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md); (internal) `ivt_f2_geo_dict()` | `R/geography.R` |
| Titles, identity, table notes by language | [`ivt_metadata()`](https://mountainmath.github.io/canivt/reference/ivt_metadata.md); (internal) `ivt_f2_languages()` | `R/records.R` |
| Tidy / write outputs | [`ivt_tidy()`](https://mountainmath.github.io/canivt/reference/ivt_tidy.md), `ivt_write_*()` | `R/read.R`, `R/write.R` |

## Validation

External data is used only to validate, never to parse. Against
StatCan’s CSV and metadata downloads: 98-10-0241 matches on all 166
geographies and 7,489,464 cells, 98-10-0023 on all 63,404 geographies
and 14.5 M cells plus every geography attribute and label, and the 1991
table 1003011 on every geography scraped from the Beyond 20/20 web
viewer. The *published* table — the store completed with its zeros and
flagged cells — is checked separately, cell-for-cell against StatCan’s
CSVs on five tables covering every page class. Where no published copy
exists, tables are checked on internal identities (totals against their
parts) and against sibling files.

Three opt-in regression ledgers run the whole local corpus through
[`read_ivt()`](https://mountainmath.github.io/canivt/reference/read_ivt.md):
the stored cell count per table, the cell-status tail per table
(`unreadable` and `contradictory` stay at zero), and the fold
(`stored + zeros + flagged == rows == grid`). See
`inst/notes/coverage.md` and `decode-history.md` for the figures.
