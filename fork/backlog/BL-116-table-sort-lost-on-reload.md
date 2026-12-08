# BL-116: A table's sort is lost when someone changes the page's choices, columns or print type

| | |
|---|---|
| Kind | fork-only (bug) |
| Priority | medium |
| Status | started ([`feature/screen-kit`](https://github.com/frc1747/gatherpack/tree/feature/screen-kit)) |
| Added | 2026-12-05 |
| Fork base checked | `feature/screen-kit` `d0f6fb529` |
| Planned branch | `feature/screen-kit` |
| Upstream issue / PR | none |

## Summary

BL-115 lets a table sort by one column, then another (click Name, then Pizza). The sort doesn't stick: as soon as someone changes anything else on the page (a filter bar choice or More choices, ticking a column in Columns, or switching the print type on a print view), the rows go back to the page's own order and the headings lose their arrows. A leader setting up a printout usually sorts first and then adjusts what shows, so they have to sort again after every change, and often print the wrong order without noticing.

## Evidence

In `feature/screen-kit` at `d0f6fb529`:

- `app/javascript/controllers/table_filter_controller.js:92-94`: `connect()` always starts with `this.filters = new Map()` and `this.sorts = []`. Nothing reads `tf_sort`, `tf_dir` or `tf[...]` back from the page's URL, so any reload starts unsorted and unfiltered.
- `app/javascript/controllers/filter_bar_controller.js:29-33`: a filter bar with `auto_submit:`, and every More choices change, calls `requestSubmit()`. The form isn't marked `data-table-filter-carry`, so its GET carries only its own fields; the page reloads and the heading sort and filters are dropped.
- Print views: the print-type control (list, labels and the like) reloads the print page from its own fields, without the `tf_*` params the Print button carried in, so the printed list falls back to the loaded order. `TableFilterParams` (`app/models/table_filter_params.rb`) is applied only when those params arrive.
- Columns: `column_chooser_controller.js` only hides and shows cells and saves to localStorage (`:160-168`), so it doesn't reload. The owner sees the sort drop after column changes too; reproduce on a form's page (tick a column after sorting by two) and find what resets it as part of this fix (a Show submit or a Turbo re-render reconnecting `table-filter` are the likely paths).

## What it does

- **The sort and heading filters stay until someone clears them.** Changing a choice, the columns or the print type keeps the same sort, arrows, numbers and "Sorted by Pizza, then Name" line, and the same ticked heading filters.
- **The page's URL holds them.** Each sort or heading-filter change writes `tf_sort`, `tf_dir` and `tf[...]` into the current URL with `history.replaceState` (no new history entry), and `connect()` reads them back, using the same keys and escaping as `carriedParams()`. A reload, Back, or a copied link opens the table as it was left. Unknown keys are ignored, as `TableFilterParams` does.
- **Forms on the page carry them.** The filter bar form and the print view's type control carry the current `tf_*` params on submit (the existing `carry` path, applied to the filter bar form and the print controls), so the server-side print and the reloaded page get the same order.
- **A sorted column that is hidden keeps sorting.** Unticking it in Columns hides it but leaves it in the sort, so the order doesn't change under the reader; the "Sorted by" line still names it. Clear sort removes it.
- **Clear sort and Clear filters** remove their params from the URL too.

Decision: the URL, not localStorage. The sort belongs to this view of this page (BL-115 chose not to remember it between visits), and a URL survives every kind of reload, Turbo visit and print hand-off with one mechanism.

No flag: this fixes BL-115's behavior.

## Tests

- `table_filter` system test: on a page with an auto-submitting filter bar, sort by Name then Pizza, change a filter bar choice; after the reload rows are still by pizza, then name, and the line reads "Sorted by Pizza, then Name".
- Same with a More choices change, and with a heading filter ticked (it stays ticked).
- Same: untick a column in Columns after sorting; the order and the line stay. Untick the sorted column itself; the order stays.
- Print view: sort on screen, Print, switch the print type; the printed rows are in the same order.
- Reload the page after sorting: the sort is restored. Clear sort, reload: loaded order, no `tf_sort` in the URL.
- `table_filter_params_test.rb`: unchanged rules, still pass.

## Fork notes

Both controllers and `TableFilterParams` are the fork's own (`feature/screen-kit`); keep the URL format in step with `TableFilterParams` and update the controller's header comment (it now restores from the URL). Every page with the Columns chooser gets the fix with no change of its own, except print views whose type control needs the carry. No upstream file is touched.
