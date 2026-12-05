# BL-111: A form's own link (/forms/:id) refuses the people it asks

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | high |
| Status | started (`feature/forms`) |
| Added | 2026-12-03 |
| Fork base checked | `feature/forms` `69b249bd2` |
| Planned branch | `feature/forms` |
| Upstream issue / PR | none |

## Summary

Whoever runs a form naturally copies the address bar (`/forms/<id>`) and posts it in a group chat or announcement. That page is the form's results, so everyone the form asks gets "You are not authorized". The only working links are each person's own (`/forms/<id>/responses/<person id>/edit`), which nobody can share.

Make `/forms/<id>` the one link for everyone: it shows whatever the person opening it should see.

## Evidence

- `app/policies/form_policy.rb:10-12`: `show?` is `manage?` or reading responses beyond your own and your wards'. Someone only asked to answer fails it.
- `config/routes.rb`: the only page for answering is `forms/:form_id/responses/:subject_id/edit`, keyed by the person answered for.
- `Form#respondable_subjects_for(viewer)` (`app/models/form.rb:193`) already gives the people a viewer may answer for (themselves and their wards).

## Fix

`FormsController#show` decides by who's opening the page, before `authorize`:

1. **Can see results** (`FormPolicy#show?`): the results page, as today. If they're also asked, the header's action row gets **Fill in yours** (or **Fill in for <name>** per ward), going to their response.
2. **Asked, one person to answer for** (`respondable_subjects_for(viewer)` has one entry): redirect to that response's edit page, or its show page when the form isn't taking answers or the response is submitted and can't be updated.
3. **Asked, more than one** (a guardian with two students, or a member who answers for themselves and a ward): a short page, "Who are you answering for?", listing each person with their status (Not Started / In Progress / Complete) and a button to their response. Same card shape as the person Forms tab rows.
4. **Not asked**: a plain page, "This form isn't for you.", with no title, questions or answers. Also when the form is archived or not open yet, for anyone who isn't in case 1.

Signed-out visitors go to sign in and come back to `/forms/<id>` (the normal `InternalController` redirect), then land per the rules above.

Add a **Copy link** item to the form's More menu (and the Share part of its Edit page, if there is one) that copies `/forms/<id>` with the host, with the hint "Anyone the form asks can open this link."

Reminder emails keep their personal links: they go straight to the right response.

No flag: this replaces an error page with the page people were trying to reach, inside `feature_forms`.

## Tests

In `test/controllers/form_screens_test.rb` (or a new `form_link_test.rb`):

- A manager opening `/forms/<id>` sees results; if they're also asked, a Fill in yours button.
- A member only asked is redirected to their own response's edit page; after submitting (with updates off), to its show page.
- A guardian with two asked wards sees the chooser with both names and statuses, and each button opens that ward's response.
- A member not asked gets "This form isn't for you." and the page contains neither the title nor any answer.
- A creator-badge holder opening their own form sees results.
- Signed out: redirected to sign in, then back to `/forms/<id>`.

## Fork notes

All files are the fork's own (`feature/forms`); no upstream file is touched. Update the forms spec's routes section: `/forms/:id` is the shared link and decides by viewer.
