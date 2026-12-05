# BL-112: The To buy list and the pages after it show the team, not who asked for the item

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started (`feature/orders`) |
| Added | 2026-12-03 |
| Fork base checked | `feature/orders` `a0a8b83d9` |
| Planned branch | `feature/orders` |
| Upstream issue / PR | none |

## Summary

A buyer working through **To buy** needs to know who asked for each item: to ask about a part number, check a substitute, or tell them it's on its way. The request page shows the requester, but from To buy onward every screen shows only the request title and its team. The team matters less; most requests come from the same few teams.

Show **who asked** on every screen that lists order lines, and keep the team as the smaller line.

## Evidence

`OrderRequest belongs_to :requested_by` (`app/models/order_request.rb:17`), but none of these show it:

- `app/views/orders/purchases/to_buy.html.erb:69-72`: the Request cell is the title and `order_request.team.name`.
- `app/views/orders/purchases/new.html.erb:52-55` (recording a purchase): same.
- `app/views/orders/purchases/show.html.erb:82` (purchase lines) and `:131` (split by request): title only.
- `app/views/orders/deliveries/index.html.erb:40` (To receive): title only.
- `app/views/orders/deliveries/new.html.erb:8` (Receive one line): title only.
- `app/views/orders/requests/index.html.erb:28` (request list): team only.

## Fix

1. **A "Requested by" column** after Request on To buy, recording a purchase, and the purchase page's lines: the requester's name linked to their profile (where the viewer may see it), sortable and filterable through the existing heading filters, and listed in **Columns**. The Request cell keeps the title, with the team as the small grey line under it.
2. **List rows** (request list, To receive): the grey line reads "<requester> · <team> · …", requester first.
3. **Receive page header** and the purchase's "split by request" table: the request title followed by "for <requester>".
4. Add `requested_by` to the `includes` in `PurchasesController` (`:17`, `:105`) and the To buy and deliveries queries, so the column adds no queries per row.
5. To buy's filter bar gets **Requested by** (any of the people with lines waiting) alongside its existing filters.

No flag: it adds information to existing screens inside `feature_orders`.

## Tests

- `purchases_controller_test.rb`: To buy and the new-purchase page show each line's requester; the Requested by filter narrows To buy to that person's lines; the purchase page lines and split table show the requester.
- `deliveries_controller_test.rb`: To receive rows and the Receive page show the requester.
- `requests_controller_test.rb`: the request list row shows requester before team.
- `column_choosers_test.rb`: Requested by is listed and can be hidden on To buy.
- `menu_and_prefetch_test.rb` (or a query count): To buy with lines from several requesters makes no per-row person query.

## Fork notes

All files are the fork's own (`feature/orders`); no upstream file is touched.
