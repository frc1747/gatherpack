# BL-127: A confirmation message can vanish when the browser preloads a link at the same moment

| | |
|---|---|
| Kind | upstream bug (latent) |
| Priority | low |
| Status | not started |
| Added | 2026-12-12 |
| Fork base checked | `hbr/integration` `7e772b5f8` (v0.0.0-hbr.63) |
| Planned branch | to decide: see Change |
| Upstream issue / PR | none |

## Summary

Turbo preloads a link's page when the mouse rests on it. Sessions live in a cookie, and every signed-in response sends that cookie back. If a preload starts before a button is pressed and finishes after the button's own response, its older cookie replaces the one holding the "Undone…" (or "Saved…") message, and the next page shows no message. The action itself is saved; only the message is lost. It also makes a browser test fail now and then.

## Evidence

- Tag CI for v0.0.0-hbr.63 (run 48994573968, first attempt): `InventoryStockTest#test_record_used_from_the_item_page,_then_Undo,_on_a_phone` (`test/system/inventory_stock_test.rb:82`) found the item page with the undo recorded but no "Undone: Used 4 from Bin 1".
- Reproduced locally, once in 40 runs with the CPU fully loaded. Server log order in the failing run: `GET /inventory/changes/new?kind=moved` starts (the preload: after "Done" the mouse rests where "Move" appears); `POST …/undo` starts and finishes with its redirect; the preload finishes; the item page loads without the message. In a passing run the preload finishes before the POST starts.
- Any value a request puts in the session could be lost the same way, not only messages.

## Change

Choose when picked up:

1. A preload's response sends no session cookie (Turbo marks these requests `X-Sec-Purpose: prefetch`). Fixes it for people and tests. Check that it doesn't keep a session from timing out properly, or drop the nonce `content_security_policy_enforce.rb` keeps in the session.
2. Only steady the test: move the mouse off the action bar before "Undo".

## Tests

An integration test that a GET with the prefetch header returns no session `Set-Cookie`, and that the same GET without it still does. Then the undo browser test repeated under load.
