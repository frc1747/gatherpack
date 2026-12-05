# BL-115: Tables sort by one column only; let them sort by one column, then another

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started (`feature/screen-kit`) |
| Added | 2026-12-05 |
| Fork base checked | `feature/screen-kit` `c860b9ae6` |
| Planned branch | `feature/screen-kit` |
| Upstream issue / PR | none |

## Summary

Every table people read can be sorted by clicking a heading, but only by one column. A leader printing a meal-choice form's list wants it sorted by the pizza choice, and within each pizza by name (first name when names show first name first), so each stack of boxes can be handed out in order. Today, clicking Name and then the pizza column gives pizza order with names in the order the page loaded, not by name.

Tables should sort by a column, then by another: the column clicked last decides first, and the earlier ones break its ties.

## Evidence

In `feature/screen-kit` at `c860b9ae6`:

- `app/javascript/controllers/table_filter_controller.js:318-349`: `sort(text)` keeps a single `this.sorted = { text, ascending }`. Ties are broken by each row's position when the page loaded (`this.positions`, `:329-330`), not by the current order, so an earlier sort is thrown away. The header comment says so (`:12-13`, "only the last sort counts").
- `app/models/table_filter_params.rb:25-54`: the server's mirror (used by Print, CSV, labels and totals through `data-table-filter-carry`) takes one `tf_sort` key and one `tf_dir`, with the same tie rule (`:18-20`).
- Names sort by the text the cell shows (its `data-sort-value`, else its text), so a table showing "First Last" already sorts by first name. No change is needed there.

## What it does

- **Click order is sort order.** Clicking a heading makes it the first sort; the columns clicked before it stay as tie-breakers, most recent first. For the meal list: click Name, then the pizza column: rows are grouped by pizza, and by name within each pizza. Clicking the first sort's heading again reverses it, as now, and leaves the tie-breakers alone. Clicking a tie-breaker's heading moves it to the front.
- **At most three** columns are kept; a fourth click drops the oldest.
- **The headings show it.** The first sort's arrow is as now; tie-breakers show their arrow with a small number (2, 3). Beside "Clear filters", a line says what it is: "Sorted by Pizza, then Name". **Clear sort** returns the rows to the page's own order. When only one column is sorted, the line doesn't show, so a plain one-click sort looks exactly as it does today.
- **Print, CSV, labels and totals follow it.** Carried as `tf_sort=<key>,<key>` and `tf_dir=asc,desc` (one direction per key, in the same order). A single key still works, so old links keep working.
- Not remembered between visits, like the filters today.

Decision: click order, not Shift-click or a "Sort by…" dialog. Nobody discovers Shift-click, and a dialog is a setting on a reading screen. "Click Name, then Pizza" is what people try first, and today it nearly works.

No flag: it changes how an existing control behaves only when someone clicks a second heading, which today throws the first sort away.

## Tests

- `table_filter` system test: a table with Pizza and Name columns, loaded out of order; click Name, then Pizza; rows are by pizza, then by name; the Name heading shows "2"; the line reads "Sorted by Pizza, then Name".
- Same: clicking Pizza again reverses pizza order and keeps names ascending within each.
- Same: Clear sort restores the loaded order; four clicks on four columns keep only the last three.
- `table_filter_params_test.rb`: `tf_sort=Pizza,Name` and `tf_dir=asc,asc` sort the same way; a single `tf_sort` with one `tf_dir` works as before; a mismatched or unknown key is ignored.
- A form page Print carries both sorts (the printed list is in the on-screen order).

## Fork notes

Both files are the fork's own (`feature/screen-kit`); keep the controller and `TableFilterParams` in step and update both header comments ("only the last sort counts" goes). Every page using the Columns chooser gets it with no change of its own. No upstream file is touched.
