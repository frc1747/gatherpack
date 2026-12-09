# BL-124: Fix an item's price: a huge exponent ties up a server worker

| | |
|---|---|
| Kind | fork-only (bug) |
| Priority | low |
| Status | started ([`feature/orders`](https://github.com/frc1747/gatherpack/tree/feature/orders)) |
| Added | 2026-12-08 |
| Fork base checked | `feature/orders` `72129d8d0` |
| Planned branch | `feature/orders` |
| Upstream issue / PR | none |

## Summary

Fixing an item's price on a request (`Orders::LineEditsController#price_cents`) parses the box with `BigDecimal` and multiplies by 100 before anything checks its size. `BigDecimal` accepts scientific notation, so a price like `1e900000000` builds an integer of about 3 billion bits: in a check during BL-123's review, the same expression took 15 seconds and about 370 MB in plain Ruby. Only someone who may fix the item can send it, so the risk is low, but one request ties up a worker.

## Evidence

- `app/controllers/orders/line_edits_controller.rb:54-60` (`feature/orders`): `(BigDecimal(value.to_s.delete("$,").strip) * 100).round`, with only `ArgumentError` rescued.
- `app/models/orders/request_form.rb:207-212` already checks the text with `/\A\d+(\.\d{0,2})?\z/` first. BL-123's `Orders::UpdatePurchase#price_cents` does the same, with an optional leading `-`.

## Change

Check the text against the same pattern (after removing `$`, `,` and spaces) before `BigDecimal`. Anything else gets today's refusal: "Enter the price as a number, like 12.50." Better still, share one parser across the three places.

## Tests

- `1e900000000` and `12.50.00` are refused with the message at once, and nothing changes.
- `$1,299.50` still reads as 129 950 cents.

## Decisions made while building

- All four price boxes (request form, Fix an item, Record purchase, Edit order) check the text against one pattern (accepts ".99") and one limit, `Orders::MAX_PRICE_CENTS`, with a "too big" message.
