# BL-114: A form's page totals every question even when its column is hidden, and the "only people who answered another form" choice is hard to find

| | |
|---|---|
| Kind | fork-only (bug) |
| Priority | medium |
| Status | started (`feature/forms`) |
| Added | 2026-12-05 |
| Fork base checked | `feature/forms` `69b249bd2` |
| Planned branch | `feature/forms` |
| Upstream issue / PR | none |

## Summary

Two problems on a form's page (the merged results page from [BL-060](BL-060-one-form-results-page.md)):

1. **Totals ignore the Columns ticks.** A leader who wants the pizza order for one event's lunch unticks every question except the pizza one. The table narrows to that question, but the totals below it still show a card for every choice question on the form (the sub sandwich question included). The totals should follow the same ticks as the table.
2. **The other-form filter is hidden behind a vague "More choices".** Narrowing the page to people who answered a question on another form a certain way (everyone who said "Yes" to an event's "Are you coming?" form) is the main reason a leader opens this page for a meal order, but nothing on the page says the choice exists. Even a leader who has used it forgets that it lives in "More choices".

Checked and already right: the counts on the cards count only the people in the table. They follow the team filter, the status buttons, the other-form filter (`only: @population.ids`) and the table's heading filters (live recount). Only which cards appear is wrong.

## Evidence

All in `feature/forms` at `69b249bd2`:

- `app/views/forms/show.html.erb:5`: `tallied` is built from `@report.questions` (every question on the form), not `@questions`, the ticked set (`app/controllers/forms_controller.rb:67-68`). The cards render at `show.html.erb:178-187`, so unticking a question column removes it from the table and CSV (`:116-119`) but not from the totals.
- `app/models/form_report.rb:106-113`: `tally` counts only the rows passed in (`rows: @rows`), so the counts are correct for the filtered people.
- `app/views/shared/_filter_bar.html.erb:46-50`: the disclosure's summary is the fixed words "More choices". On the form page it holds three unrelated things (`show.html.erb:25-82`): Show (Active/Latest), Columns, and Who to include. The other-form choice is the second radio under "Who to include" ("People who answered a question", `app/views/forms/_population_fields.html.erb:13-15`), with no direction text and no example.
- When the other-form filter is on, nothing outside the disclosure says so; the page only looks like fewer people.

## Fix

### 1. Totals follow the Columns ticks

- Build `tallied` from `@questions` (the ticked questions), keeping the `form_tallyable?` check. Untick a question and its card goes; tick it and it comes back.
- Print already hides what's unticked; the totals now print the same way.
- With no question ticked, there are no total cards (and no empty "Totals" heading).

### 2. Make the other-form filter findable

- **Its own place.** "Who to include" moves out of "More choices" into the filter bar's visible row, as a one-line choice: **Who to include: Everyone the form asks / Only people who answered another form**. Picking the second opens the form, question and answer pickers inline (the same Turbo frame as now). "More choices" keeps Show and Columns.
- **A direction with an example** under the second choice: "Pick a form and the answers that count. For example, to order lunch for an event, pick the event's sign-up form and tick Yes."
- **The page says when it's on.** Above the table, in the state line: "Only people who answered "Are you coming?" on <form>: Yes. Change", where Change opens the choice. Totals and Print follow it, as they already do.
- **Name what's behind the disclosure.** `shared/_filter_bar` takes an optional `more_label:` (default "More choices"); the form page passes "More choices: show, columns". Other pages keep the default.

No flag: both parts correct what an existing screen shows and where a choice sits.

## Tests

- `forms` results/screen test: a form with two choice questions; untick one in Columns; the totals show a card only for the ticked one, and ticking it back restores the card.
- Same file: with no question ticked, no totals appear.
- Same file: choose "Only people who answered another form" with a source form, question and one answer; the state line names the form, question and answer; the totals count only those people (existing count behavior, now asserted alongside the line).
- Filter bar partial: `more_label:` renders as the disclosure's summary, and the default stays "More choices".

## Fork notes

All files are the fork's own (`feature/forms`, and `shared/_filter_bar` from `feature/screen-kit`). The `more_label:` option is a small addition to the screen kit partial; the form page change depends on it, so land it on `feature/screen-kit` first (or declare the dependency) per the manifest order. No upstream file is touched.
