# BL-121: To buy: a "tick all" box on each store's card

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | not started |
| Added | 2026-12-07 |
| Fork base checked | `feature/orders` `a03c75844`, `feature/housekeeping` (select-all controller) |
| Planned branch | `feature/screen-kit` (shared controller), `feature/orders` (To buy) |
| Upstream issue / PR | none |

## Summary

On **To buy**, every item starts unticked, so recording a whole order (a 6-item McMaster-Carr quote, say) means ticking each item before pressing Record purchase. Buyers usually buy a request's items together from one store.

Add a tick box in each store card's table heading that ticks or clears every item on that card, as the Housekeeping and Team move lists already do. Items still start unticked: buying is deliberate, and a card can hold several requests.

## Evidence

- `app/views/orders/purchases/to_buy.html.erb:47` (`feature/orders`): the first heading is an empty `<span class="visually-hidden">Buy</span>`.
- `:62`: each item is `check_box_tag "line_ids[]", ..., false, form: form_id`; the boxes sit in the table and join the card-footer form through the `form` attribute, so the Stimulus scope has to be the whole card, not the form.
- `app/models/orders/to_buy.rb:51-63` `selection`: nothing ticked refuses with "Tick at least one item."; items from two stores refuse with "Tick items from one vendor." A per-card tick all can't cross stores, so it can't trip the second.
- `app/javascript/controllers/select_all_controller.js` exists only on `feature/housekeeping` (used by `housekeeping/index` and `team_moves/new`): an `all` target that sets every `item` target.

## Change

1. Move `select_all_controller.js` to `feature/screen-kit` so every feature uses one copy (identical file; `feature/housekeeping` keeps its copy until its next rebase, which then drops it). Extend it so the `all` box follows the items: ticked when every item is ticked, indeterminate when some are, clear when none (an `item` `change` action calls `sync()`).
2. To buy: `data-controller="select-all"` on each store card; in the Buy heading, a tick box `aria-label="Tick all from <store>"`, `data: { select_all_target: "all", action: "select-all#toggle" }`; each item box gets `select_all_target: "item"` and `action: "select-all#sync"`. The heading keeps `data-column-chooser-fixed`.
3. Housekeeping and Team move get `sync` for free (no markup change needed beyond adding the item action).

No setting.

## Tests

- System test on To buy: ticking the heading box ticks every item on that card and none on another store's card; Record purchase then opens New purchase with all of them. Clearing one item makes the heading box indeterminate.
- Existing Housekeeping and Team move select-all tests still pass.

## Fork notes

Fork-only code. `feature/orders` already depends on `feature/screen-kit`; no upstream files touched.
