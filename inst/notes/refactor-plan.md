# Parser consolidation plan

**Nothing here is open work.** This file is the short record of what the
declared-container consolidation (2026-12-03 / 12-04) removed and what it
deliberately kept. The 2026-07 review that preceded it (its sections 1–8,
including the items resolved as WON'T DO) describes code that is now mostly
deleted; it is archived verbatim in
[`decode-history.md`](decode-history.md), "The 2026-07 consolidation plan".

Every step was gated on the same net: the corpus ledger
(`CANIVT_CORPUS_TESTS=1`, exact cell counts *and* that known fallbacks still
warn) FAIL 0, the geography snapshot identical, and metadata identical on
every corpus file.

## The declared container — DONE (2026-12-03 / 12-04)

Header slot table (`slots.R`), record `bits` geometry, `Code`-column member
declaration and slot-addressed data-dimension labels (`fields.R`);
**geography on the field dictionary** (`geography.R` — one reader, the
specializer chain deleted); `suba.R`, the `@558` anchor helpers, the directory
marker scan, the descriptor byte walk, `ivt_f2_descriptor_from_slots()` and the
by-name count oracle deleted (measured first: 0 of 192 corpus files reached
them).

1. **Undeclared dimensions and the fallback count witnesses — DONE
   (2026-12-04).** Re-measured over 193 files: 833 of 834 dimensions declare
   their members (the one left is 00040231's 1-member `Date`), and none of
   `canivt_chunked_count`, `canivt_underdeclared_count`, `canivt_zero_count`,
   `canivt_container_count`, `canivt_deleted_slot` fired. Deleted:
   `ivt_f2_slot_chunked_count()`, `ivt_f2_slot_chunk_multiset()`,
   `ivt_f2_dim_count_chunk_veto()`, `ivt_count_contradicted()`,
   `ivt_f2_dim_count_container()`, `ivt_dir_outer_count()`,
   `ivt_f2_dim_slot_expand()`, `ivt_f2_dir_member_count()`, the `02`
   generation's 256-chunk recovery, and the label scans
   (`ivt_f2_dim_member_labels()`, `ivt_f2_marker_labels()`,
   `ivt_f2_varlist_members()`, `ivt_f2_is_ordinal()`); with them
   `ivt_f2_find_directory()` and its per-page geography helpers, which only
   tests still called. `ivt_f2_dim_count_reconcile()` is now
   `ivt_f2_dim_slot_declared()` alone. Also the `02` generation's value-layout count probe
   (`canivt_descriptor_02_probe`). `R/` went from 12,098 to 11,050 lines.
2. **Still reached, so kept**: `ivt_f2_dim_dir_label1()` (dimensions whose
   dictionary label read declines — time dimensions, EDDTAB16's attribute
   table), `ivt_f2_dim_slot_alloc()` (padding where a record's `bits` cannot
   hold the members). The last four unreached helpers went the same day:
   `ivt_f2_dim_dict_en_first()` and `ivt_f2_label_lang_fallback()` (two
   untagged label runs on the positional path are now reported in directory
   order, loud `canivt_label_lang_undeclared`), `ivt_f2_02_schema_name()`
   (the records block names every dimension), and `ivt_skip_is_lost_page()`
   (every valid entry that lands off a page counts as a skipped page).
3. `ivt_f2_dim_dir()` → `ivt_slot_dir()` — **DONE (2026-12-04)**: one slot
   reader (`slots.R`), `ivt_slot_blocks()` for a slot's block list.
   **`ivt_f2_geographies()` — REMOVED (2026-12-04)**, with
   `ivt_f2_geo_list_to_tibble()` and `ivt_f2_geo_read(full = )`: the
   geography snapshot dropped its `full_hash` / `full_warnings` columns and
   `test-decode-f2.R` asserts on `ivt_f2_metadata()$geographies`. Removed in
   the same pass: `ivt_f2_dim_member_notes()` and the `include_notes`
   argument (its only caller passed `FALSE`; member notes are read by
   `ivt_f2_dir_footnotes()`), and `ivt_free_blocks()` moved out of `R/` into
   `tests/testthat/helper-free-list.R` (the package never reads the free
   list).
4. **Combined-label grammar: settled 2026-12-03, nothing left to consolidate.**
   No declaration of the grammar was found (the viewer shows the label whole;
   the view block `@572` was still not read for one; the
   `[code]` bytes of the Census of Agriculture labels occur nowhere else in
   the file), but the code token is the declared identifier on every other
   combined table, so the split is checked against it and loud where no
   column backs it (`canivt_geo_label_code`). See coverage.md, "The combined
   label, measured".
5. **One geography entry point (2026-12-04).** `ivt_f2_geo_light()` was folded
   into `ivt_f2_geo_read()`, and the geography snapshot's columns are plain
   `hash` / `warnings` — there is no second path left to tell apart.
