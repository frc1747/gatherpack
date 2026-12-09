# BL-123: Edit the price paid on a recorded purchase

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started ([`feature/orders`](https://github.com/frc1747/gatherpack/tree/feature/orders)) |
| Added | 2026-12-07 |
| Fork base checked | `feature/orders` `a03c75844` |
| Planned branch | `feature/orders` |
| Upstream issue / PR | none |

## Summary

A purchase's price each is set once, on Record purchase (defaulting to the estimate), and nothing changes it afterwards. Edit order changes shipping, tax, order number, dates, tracking, payment method, note and receipts, but not item prices.

That breaks a common case: an organization (a school, a parent group) buys for the team from a quote or cart, the items arrive before the final invoice, and the buyer records the purchase at the quoted prices to let people receive. When the invoice comes, shipping and tax can be added, but a price that changed can only be fixed in the database.

Let the buyer change the price paid for each item on **Edit order**, with the change on the request's timeline and the price tolerance checked as Record purchase does.

## Evidence

- `app/models/orders/update_purchase.rb:11` (`feature/orders`): `FIELDS = vendor_order_number ordered_on expected_on tracking_url shipping_cents tax_cents payment_method_id note`; no line prices.
- `app/models/orders/record_purchase.rb:71-77` `buy`: the only place `actual_unit_price_cents` is set; `:43` checks the request's price tolerance (`check_price_tolerance`), which can send lines back for re-approval.
- `app/views/orders/purchases/edit.html.erb` renders only `orders/purchases/_fields` (the purchase's own fields).
- `Orders::FundingNumbers#spent_cents` counts `line.cost_cents` (actual price) plus the purchase's shipping and tax share, so a wrong price misstates the funding source's spent total.

## Change

1. **Edit order** gets an **Items** table under the purchase fields: item, quantity, and a "Price each" currency box per line still on this purchase (cancelled-after-purchase lines included: they were paid for). Editable after delivery too, since the invoice often comes later.
2. `Orders::UpdatePurchase` takes `prices: { line_id => cents }`. In its transaction, for each changed line: update `actual_unit_price_cents`, log `:edited` on the line's request with `changes: { "actual_unit_price_cents" => [old, new] }` and comment "Price from <vendor>", then run `check_price_tolerance` for each affected request with the buyer, as Record purchase does (a rise past the tolerance sends those lines to re-approval).
3. MCP: no purchase-editing tool exists today; when one is added, it takes the same `prices`. Not in this item.
4. Same permission as Edit order (`PurchasePolicy#update?`, `full?`).

No setting.

## Tests

- `Orders::UpdatePurchase`: changing one line's price updates it, logs one timeline entry on its request, leaves other lines alone, and changes the funding source's `spent_cents` by the difference times quantity.
- A rise past the price tolerance sends the line to `needs_reapproval`; a drop doesn't.
- Controller/system: Edit order shows the Items table with current prices; saving a new price shows it on the purchase page; a received line's price can still be changed.

## Fork notes

Fork-only code on `feature/orders`; no upstream files touched.

## Decisions made while building

- Delivered, partly received and problem items skip re-approval (it would reset them to ordered); when this edit raises one and the request goes past its tolerance, the timeline entry says "over the approved price by" this edit's rise.
- An item bought with no price may stay blank. A blank box refuses only when it would clear an existing price.
