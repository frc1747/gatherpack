# BL-119: Weekly Infodump "To do": forms and sign-ups, grouped by who has to act

| | |
|---|---|
| Kind | fork-only (feature) |
| Priority | medium |
| Status | started ([`feature/digests`](https://github.com/frc1747/gatherpack/tree/feature/digests), [`feature/digests-forms`](https://github.com/frc1747/gatherpack/tree/feature/digests-forms), [`feature/digests-signups`](https://github.com/frc1747/gatherpack/tree/feature/digests-signups)) |
| Added | 2026-12-06 |
| Fork base checked | `feature/digests` `9b265d217`, `feature/forms` `ff716e3a5`, `feature/signups` `66c37b3a5` |
| Planned branch | seam on `feature/digests`; connectors `feature/digests-forms`, `feature/digests-signups` |
| Upstream issue / PR | none |

## Summary

The Weekly Infodump carries announcements and Summaries sections, but nothing about forms someone still owes or sign-ups coming up. A family has to piece that together from separate form reminders and per-sign-up emails.

Add a **To do** part to the Weekly Infodump, grouped by **who has to act**. First come the reader's own items ("You"), then one group for each of their wards ("Sam"). A parent sees at a glance what they must do themselves (sign a form, bring an item) apart from what each child must do (fill in a form, work a shift). A student with their own login gets their own infodump, where their items are "You".

## Evidence

A what-if on production, with forms and sign-ups added to one week's infodump. The counts come from a read-only run, and nothing was sent.

- The infodump went to 0 people for lack of announcements. With to-dos it would have gone to 123 of 125 users.
- There were 4 open forms. Two are required and have no deadline. Corey wants those listed every week until they're done.
- 118 of the form rows reached a guardian about a child's form. Listed flat, a parent can't tell their own signature apart from a child's unfinished form. The grouping in this item is what fixes that.
- An open snack sheet with no audience rules would have appeared for 119 people, including families already signed up. See "Sheets that still need people" below.

Code:
- `app/models/infodump.rb:46-65` (`feature/digests`): one `<h1>`, announcements, then `GatherPack::Digests.append_weekly`. The subject is always "Your <title> Announcements".
- `lib/gatherpack/digests.rb`: sections are per feature (`register(key, label:, delivery:, build:)`), with each person's choice on Email notices. There's no way to group one feature's items by person, or to combine several features' items under one person.
- `app/services/form_reminder_sender.rb:120-150` (`feature/forms`): `subject_acts?`, `guardians_needed?` and `outstanding_signers` already decide whether the subject or the guardian has to act on a form. Remind and automatic reminders use them.
- `app/helpers/forms_helper.rb:138` `forms_to_complete(person)` and `:152` `ward_form_entries(person, viewer)`: the Forms tab's own and "For their children" lists.
- `SignupsSummary` (`feature/signups-widget`) and `my_gatherpack_signup_items` (`feature/my-gatherpack-signups`): a person's upcoming sign-ups, including places that count for them but were taken by someone else.

## Change

### The seam (`feature/digests`)

1. Add `GatherPack::Digests.register_to_do(key, label:, order:, build:)`; `order` sorts the kinds (Forms 10, Sign-ups 20). A source whose key names a feature that is off is skipped. `build.call(reader)` returns `ToDo` items. `ToDo = Data.define(:person, :kind, :text, :due, :link)`, where `person` is who has to act and `kind` is the feature's label ("Forms", "Sign-ups").
2. The seam registers a section, `:to_do` with the label "To do". It is weekly by default, and each person can choose daily, weekly or off on Email notices (no "each time": nothing sends to-dos one at a time). Its `build` collects every registered feature's items for the reader and renders them:
   - One `<h3>` per person, **You** first, then each ward who has items, in first-name order. Use the ward's first name, or the full name if two wards share one.
   - Within a person, items are grouped by kind (Forms, then Sign-ups), soonest due first. Items with no due date come last and read "no deadline".
   - An item is a line of text with its link: "**Sign** Field Trip Form for Sam, due Thu Dec 10". Its wording comes from the feature.
3. Readers are the people `Infodump` already goes to. Wards come from `person.wards`, so the guardianship age limit applies.
4. Subject: "Your <title> Weekly Infodump" when the email has anything beyond announcements. With only announcements, it stays "Your <title> Announcements". This is a one-line change in `infodump.rb`, which the branch already touches.

### Forms (`feature/digests-forms`)

Every open form the reader or a ward still owes is listed every week until it's complete, deadline or not. The group decides who has to act now, using `FormReminderSender`'s rules (make `outstanding_signers`, `subject_acts?` and `guardians_needed?` public, or move them to a small `FormNextStep` used by both):

| Situation | Goes under | Wording |
|---|---|---|
| Reader's own form, reader can respond | You | "Fill in **<form>**" |
| Reader's own form, filled in, reader's signature outstanding | You | "Sign **<form>**" |
| Ward's form the ward can respond to, not yet submitted | <Ward> | "Fill in **<form>**" |
| Ward's form only guardians can respond to | You | "Fill in **<form>** for <Ward>" |
| Ward's form submitted, guardian signature outstanding | You | "Sign **<form>** for <Ward>" |
| Ward's form submitted, waiting on a leader's or paper signature | <Ward> | "<form>: waiting for <signer waiting text>" (as on the form page) |

A form moves from the ward's group to "You" as soon as the ward submits it and only the guardian's signature is left. The link goes to the same place as Remind's link: the edit page while answers are needed, the response page while a signature is needed.

### Sign-ups (`feature/digests-signups`)

Active sign-ups at events in the next 14 days, under the person **taking the place**:

- Under "You": the reader's own places. When the place is for someone else, the line ends "for <name>" ("**Bottled water** ×1, Snack sheet, Sat Dec 12, for Sam").
- Under a ward: places the ward takes. A ward's place that the reader took for them already shows under "You", so it isn't listed twice.
- Each line links to the sheet. Item positions show the quantity, and people positions show the time.

### Sheets that still need people

Sheets aren't listed unless the organizer opts in, so an open sheet doesn't nag its whole audience. Add a choice on the sheet's edit page: **Mention in the Weekly Infodump while places are open** (default off). When it's on, the sheet appears under "You" as "**<sheet>** still needs: Chips, Fruit (Sat Dec 12)" for audience members who:

- have no active sign-up on the sheet for that event, and
- have no family member with one (none of their wards, and no guardian of theirs).

Only events in the next 14 days with an unfilled, enabled slot count. A "not for us" choice on a sheet doesn't exist yet. Until it does, the opt-in and the family check keep this short.

## Tests

- Seam: two features' items for a parent and two wards render as You, then each ward in name order. Kinds are grouped, soonest first, no-deadline last. A reader with no items gets no To do section, and an email with nothing at all isn't sent. The subject switches when To do is present.
- Forms, one per row of the table: the right group and wording, and the right link. A ward's form moves from the ward to You after the ward submits with the guardian's signature outstanding. Forms with no deadline appear every week until complete, then disappear.
- A student with their own login: their infodump lists their own forms under You, and their guardian's lists them under the student.
- Sign-ups: a parent-taken place for a child appears once, under You, "for <child>". A child-taken place appears under the child. Cancelled sign-ups and sign-ups outside the 14 days are left out.
- Sheets: an opted-out sheet never appears. An opted-in sheet appears for an audience member with no family sign-up, and is skipped when a ward or guardian has signed up. A full or past event isn't listed.
- Email notices: To do appears as one choice, and turning it off removes it from that person's infodump.

## Fork notes

- Rule 2: the seam belongs to `feature/digests`, and each feature's items go on a thin connector branch (`feature/digests-forms` on `feature/digests` + `feature/forms`; `feature/digests-signups` on `feature/digests` + `feature/signups-widget`). Add both to the manifest after their dependencies.
- Upstream files: `app/models/infodump.rb` (already in `feature/digests`' FORK.md row; the subject line is added).
- Hooks: none new.
- The sheet opt-in is a new boolean column on `signup_sheets` (reversible migration, default false) on the connector branch.
- Sample data: one Northwind parent with two children. One child's form waits on the parent's signature and the other child's form isn't filled in. The parent took a snack place for one child, and one sheet has the opt-in on.
- BL-117 (one "Who is this for?" question) and BL-118 (one reminder per person per event) cut the separate emails this summary sits beside.

## Decisions made while building

- To do offers daily, weekly or off on Email notices, and a source is skipped while its feature is off.
- Forms: who acts follows the fill-in page (each question's write level, person-field levels); a parent sees a child's form only when they may read it; a hidden question is never named ("waiting for an answer from a leader"); nobody is asked to sign while an answer someone else must give is missing; re-confirmation reads "Review" until submitted.
- Sign-ups: the date shows once, as "due"; a family's place on a turned-off slot, or one already brought, counts as signed up; the sheet opt-in is ignored while Summaries is off.
