# BL-117: Signing up for family asks two confusing questions; ask one, "Who is this for?"

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started ([`feature/signups`](https://github.com/frc1747/gatherpack/tree/feature/signups)) |
| Added | 2026-12-06 |
| Fork base checked | `feature/signups` `66c37b3a5` |
| Planned branch | `feature/signups` |
| Upstream issue / PR | none |

## Summary

When a sheet lets members sign up their family, the sign-up dialog asks two questions: "Who's taking the place?" and "Who is it on behalf of?". The second question's first answer is "Whoever takes the place", already selected, followed by the signer's own name and their children. A parent who only wants to bring cookies has to work out the difference between taking a place and being the person it's on behalf of. The sheet's setup has the same split: a "Members can also sign up" tick list, then a three-way "A sign-up can be on behalf of" choice.

Replace both questions with one, **Who is this for?**, and replace the two setup choices with one tick list and one rarely used extra choice.

## Evidence

In production, a parents-only snack sheet allowed parents to sign up for their children. A parent reported that the only choice offered was to sign up on behalf of someone. The "on behalf of" question reads as required even though "Whoever takes the place" (meaning "me") is selected. Of three parents who signed up, two picked a child and one picked themselves. Before the sheet was limited to parents, a student had signed up for themself, and those sign-ups had to be moved to their guardian by hand.

- `app/views/signups/_form.html.erb:15-17`: "Who's taking the place?" radio, shown when the signer can sign up more than themselves.
- `app/views/signups/_form.html.erb:20-26`: "Who is it on behalf of?" radio. Its first answer is "Whoever takes the place" (blank), then `on_behalf_of_choices`, which repeats the signer's own name.
- `app/views/signup_sheets/_form.html.erb:42-56`: "Members can also sign up" relationship ticks, then the `on_behalf_of_mode` radio ("Only the person taking the place" / "Someone they're related to (as above)" / "Anyone the sheet is open to").
- `app/models/signup_sheet.rb:195` `takers_for` and `:204` `on_behalf_of_choices_for` compute the two lists separately.

## Change

### Sign-up dialog

1. **One question: "Who is this for?"** Answers: **Me (<first name>)**, selected by default, then each person the signer can sign up through the sheet's ticked relationships, filtered to the sheet's audience. Skip the question when "Me" is the only answer. No "Whoever takes the place" answer, and the signer's name never appears twice.
2. **Item positions** (bring something): the signer always brings it. `person` = signer, `on_behalf_of` = the answer.
3. **People positions** (a shift or a place): when the answer is someone else who could take the place themselves (in the audience and passing the position's badge and age rules), ask a second question, **Who's doing it?**, with answers **<their name>** (default) and **Me**. `person` = whoever does it, `on_behalf_of` = the answer to "Who is this for?". When only the signer could do it, skip the question and the signer takes the place.
4. **Covering another family** (the sheet's "anyone" choice, below): "Who is this for?" adds a last answer, **Someone else…**, which opens the existing picker (`signups/_on_behalf_of_picker`).
5. Editing a sign-up keeps its current answers offered and selected, as today.

### Sheet setup

1. Keep the **Members can also sign up** tick list. Rename it to **People can sign up their family**, with the hint "Tick a relationship to let someone sign up the people they're related to through it, for example a parent signing up their child." Ticking any relationship turns family sign-ups on, and no separate mode choice is needed.
2. Move "Anyone the sheet is open to" behind **More choices** as one tick: **Let people sign up for anyone on this sheet (covering for another family)**.
3. Remove the "A sign-up can be on behalf of" radio. Keep `on_behalf_of_mode` as stored data, set from the two controls on save: no ticked relationships and the extra choice off = `nobody_else`, relationships ticked = `related_people`, extra choice on = `anyone`.

### Data

Run a reversible data migration over existing sheets. A sheet with `related_people` and no ticked relationships becomes `nobody_else`, which matches what it already allowed. Nothing else changes. Existing sign-ups keep their `person` and `on_behalf_of`.

### What stays the same

Reminders and confirmations still go to `person`. The sign-up still appears in the `on_behalf_of` person's Your places. Commitments still credit `on_behalf_of`. The roster's "on behalf of" and "signed up by" columns are unchanged.

## Tests

- Dialog: with no relationships ticked, no question is shown. A parent with two children sees "Me (<name>)" plus the two children, with "Me" selected, and their own name appears only once.
- An item position for a child: `person` = parent, `on_behalf_of` = child.
- A people position for a child who passes the rules: "Who's doing it?" appears with the child as the default, and either answer saves the right `person`.
- A people position for a child who fails the age rule: no second question, and the parent takes the place.
- The anyone choice: "Someone else…" opens the picker. Without it, there's no such answer.
- Setup: each control combination saves the expected `on_behalf_of_mode`. The migration maps `related_people` with no types to `nobody_else` and back.
- Editing an old sign-up whose `on_behalf_of` is no longer a choice keeps it selected.

## Fork notes

- Fork-only views and model (`feature/signups`), so there are no upstream files to touch.
- Hooks: none new, and `signup_changed` still fires as today.
- Update `fork/specs/signups-spec.md` §3.2 and the sign-up dialog step in §3.8 to the one-question wording.
- Update the Northwind sample sheet to use a ticked relationship and no stored mode.

## Decisions made while building

- Family outside the sheet's audience: a signer in the audience can sign up all their family through the ticked relationships (a parent on a parents-only sheet signs up their child); a signer outside it gets only family who are in it.
- The data migration also maps `nobody_else` sheets that have relationships ticked to `related_people`: those ticks already let family sign up, so no sheet loses anything.
- An item is always brought by the signer, so the sheet page checks the signer's own rules for item positions.
