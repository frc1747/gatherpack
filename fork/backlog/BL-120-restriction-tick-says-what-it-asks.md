# BL-120: The restriction tick on Approve doesn't say what it asks

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started ([`feature/orders`](https://github.com/frc1747/gatherpack/tree/feature/orders), [`feature/mcp-orders`](https://github.com/frc1747/gatherpack/tree/feature/mcp-orders)) |
| Added | 2026-12-07 |
| Fork base checked | `feature/orders` `a03c75844` |
| Planned branch | `feature/orders` |
| Upstream issue / PR | none |

## Summary

When a request is paid from a restricted funding source, the approver's decision bar shows a required tick box: "This request fits the restriction of TSC Grant 2026-27". An admin approving their first grant-funded order couldn't tell what it meant, whether they had to tick it, or what the restriction was: the label names the source but not its terms, and nothing says Approve needs it.

Make the tick say what it asks: what the approver is confirming, the source's terms in words, and that approving needs it.

## Evidence

- `app/views/orders/requests/_decision.html.erb:104-110` (`feature/orders`): the label is `This request fits the restriction(s) of <source names>`. The restriction text itself isn't shown here; it's elsewhere on the record page, if at all, so the approver has to look it up.
- `:97`: the funding-source hint says "Approve then needs the tick", which leans on the same unexplained tick.
- The box is `required: true`, so pressing Approve without it gives only the browser's generic "Please check this box" bubble.

## Change

1. Label: **This order follows the funding terms** (bold), then "(needed to approve)" in muted text.
2. Under it, one line per restricted source: `<source name>: <restriction>` (italic restriction text, `simple_format`-free, escaped). With several sources, one line each, so "any of" isn't implied: the approver confirms all of them.
3. Funding-source hint (`:97`): "A restricted source shows its terms here once chosen; approving then needs you to confirm the order follows them."
4. MCP `decide_order_request` `fits_restriction` description: "The order follows the funding source's terms (its restriction); needed to approve one paid from a restricted source." No behavior change.

No setting: wording only.

## Tests

- `test/controllers/orders/request_decision_test.rb`: the decision bar for a request on a restricted source shows the new label, "needed to approve", and the source's restriction text; with two restricted sources, both names and both texts.
- Existing refusal test (Approve without `fits_restriction`) still refuses.

## Fork notes

Fork-only code on `feature/orders`; no upstream files touched.

## Decisions made while building

- On a phone each restricted source's line shows its name and two lines of terms with an ellipsis; the full text is in the Funding box. The page keeps 17rem free at the bottom for the bar (was 14rem).
- Approve's refusal now reads "Confirm the order follows the funding terms."
