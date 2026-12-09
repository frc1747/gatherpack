# BL-121: To buy: items grouped by order, with "tick all" boxes

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started ([`feature/screen-kit`](https://github.com/frc1747/gatherpack/tree/feature/screen-kit), [`feature/orders`](https://github.com/frc1747/gatherpack/tree/feature/orders), [`feature/housekeeping`](https://github.com/frc1747/gatherpack/tree/feature/housekeeping)) |
| Added | 2026-12-07 |
| Fork base checked | `feature/orders` `a03c75844`, `feature/housekeeping` (select-all controller) |
| Planned branch | `feature/screen-kit` (shared controller), `feature/orders` (To buy) |
| Upstream issue / PR | none |

## Summary

On **To buy**, every item starts unticked, so recording a whole order (a 6-item McMaster-Carr quote, say) means ticking each item before pressing Record purchase. A store's card also mixes every approved request for that store in one flat list: two AndyMark quotes (7 and 2 items) showed as nine rows, and the buyer, who was buying only one of them, had to tell them apart by the Request column. Buyers usually buy one request's items together, often a quote or cart that is bought as a whole.

On each store's card, show the items under a heading row per request, with a tick box on that heading that ticks or clears that request's items, and a tick box in the table heading that ticks or clears the whole card, as the Housekeeping and Team move lists already do. Items still start unticked: buying is deliberate.

## Evidence

- `app/views/orders/purchases/to_buy.html.erb:47` (`feature/orders`): the first heading is an empty `<span class="visually-hidden">Buy</span>`.
- `:62`: each item is `check_box_tag "line_ids[]", ..., false, form: form_id`; the boxes sit in the table and join the card-footer form through the `form` attribute, so the Stimulus scope has to be the whole card, not the form.
- `app/models/orders/to_buy.rb:51-63` `selection`: nothing ticked refuses with "Tick at least one item."; items from two stores refuse with "Tick items from one vendor." A per-card tick all can't cross stores, so it can't trip the second.
- `app/models/orders/to_buy.rb:43-45,75-78` `line_order`: a card's items already sort by needed-by, approval time, then request id, so each request's items are already next to each other; grouping is a view change.
- `app/javascript/controllers/select_all_controller.js` exists only on `feature/housekeeping` (used by `housekeeping/index` and `team_moves/new`): an `all` target that sets every `item` target.

## Change

1. Move `select_all_controller.js` to `feature/screen-kit` so every feature uses one copy (identical file; `feature/housekeeping` keeps its copy until its next rebase, which then drops it). Extend it so the `all` box follows the items: ticked when every item is ticked, indeterminate when some are, clear when none (an `item` `change` action calls `sync()`).
2. Groups in the controller: an item may carry `data-select-all-group="<key>"`, and a `group` target with the same key ticks or clears just those items. `sync()` updates every group box and the `all` box (ticked / indeterminate / clear). Without groups it behaves as today.
3. To buy, per store card: `data-controller="select-all"` on the card (the item boxes join the footer form through `form:`, so the scope is the card). In the Buy heading, a tick box `aria-label="Tick all from <store>"` (`all` target). Then one `<tbody>` per request, in today's order, starting with a heading row: tick box (`group` target, `aria-label="Tick all from <request title>"`), the request title linked to the request, its requester, needed-by and "<n> items, estimated <total>". Each item box gets `select_all_target: "item"`, its group key, and `action: "select-all#sync"`. The Buy heading keeps `data-column-chooser-fixed`.
4. A card holding a single request still shows its heading row, so every card reads the same.
5. Heading sort and filters work within each request's `<tbody>` (heading rows stay on top); if the table sorter sorts only the first `<tbody>`, make it sort each one. Filtering hides a request's heading row when none of its items show.
6. Housekeeping and Team move get `sync` by adding the item action; no other change.

No setting.

## Tests

- System test on To buy, a store with two requests (3 and 2 items) and another store with one: each request shows under its own heading row; ticking one request's box ticks only its items, and Record purchase opens New purchase with exactly those; ticking the card box ticks all five and nothing on the other card; clearing one item makes its request box and the card box indeterminate.
- Sorting by Estimate keeps each request's items under its heading; filtering by Request hides the other request's heading row.
- Existing Housekeeping and Team move select-all tests still pass.

## Fork notes

Fork-only code. `feature/orders` already depends on `feature/screen-kit`; no upstream files touched.

## Decisions made while building

- The kit's select-all skips disabled items, so boxes never tick or count rows the table filter hides; it re-syncs when the filter enables or disables an item.
- A request's heading row is hidden with CSS when the filter hides all its items; sorting already works within each request's rows.
