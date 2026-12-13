# BL-127: A confirmation message can vanish when the browser preloads a link at the same moment

| | |
|---|---|
| Kind | upstream bug (latent) |
| Priority | low |
| Status | started (`feature/security-series`) |
| Added | 2026-12-12 |
| Fork base checked | `hbr/integration` `7e772b5f8` (v0.0.0-hbr.63) |
| Branch | `feature/security-series` |
| Upstream issue / PR | none |

## Summary

Turbo preloads a link's page when the mouse rests on it. Sessions live in a cookie, and every signed-in response sends that cookie back. If a preload starts before a button is pressed and finishes after the button's own response, its older cookie replaces the one holding the "Undone…" (or "Saved…") message, and the next page shows no message. The action itself is saved; only the message is lost. It also makes a browser test fail now and then.

## Evidence

- Tag CI for v0.0.0-hbr.63 (run 48994573968, first attempt): `InventoryStockTest#test_record_used_from_the_item_page,_then_Undo,_on_a_phone` (`test/system/inventory_stock_test.rb:82`) found the item page with the undo recorded but no "Undone: Used 4 from Bin 1".
- Reproduced locally, once in 40 runs with the CPU fully loaded. Server log order in the failing run: `GET /inventory/changes/new?kind=moved` starts (the preload: after "Done" the mouse rests where "Move" appears); `POST …/undo` starts and finishes with its redirect; the preload finishes; the item page loads without the message. In a passing run the preload finishes before the POST starts.
- Any value a request puts in the session could be lost the same way, not only messages.

## Change

`config/initializers/preload_session.rb`: a preload (`X-Sec-Purpose` or `Sec-Purpose: prefetch`) sends no session cookie when the only thing it changed is the time of the last request.

- Any other change is still saved: a timeout's sign-out, a remembered sign-in, the page's script nonce, a message shown or added.
- The time is still saved once the stored one is five minutes old. Following a preloaded link makes no second request, so without this someone only reading would be signed out while active. A session can therefore end up to five minutes early.
- What remains: a preload that does save (one of the cases above) can still race a button press. This should be rare.

## Tests

`test/integration/preload_session_test.rb`: no cookie from a preload, a cookie from the same page opened normally; a message survives a late preload; preloads alone keep a session alive; a timeout, a message and the nonce are still saved. The undo browser test is repeated under load.
