# BL-110: Form creators must pick an event; a form not tied to an event should be allowed

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started (`feature/forms`) |
| Added | 2026-12-03 |
| Fork base checked | `feature/forms` `69b249bd2` |
| Planned branch | `feature/forms` |
| Upstream issue / PR | none |

## Summary

A member holding the form creator badge (the `forms_creator_badge` setting) can only make forms tied to an event: the Event picker on the new form has no "None" choice for them, and saving without an event is refused. Groups often need a short poll or sign-up that isn't about any one event ("Which shirt size?", "Who can help with the fundraiser?"). Today only admins and team managers can make one, which pushes groups to make student leaders managers, a much wider power than making a form.

Make the event optional for form creators. Everything else they're limited to stays the same.

## Evidence

- `app/policies/form_policy.rb:35-38`: `create?` for a non-manager is `Form.creator?(person) && record.event.present? && member_team_ids.include?(record.team_id)`.
- `app/controllers/forms_controller.rb:127-135`: `update` checks `create?` for a form run only by its creator, so removing the event later fails with "must be an event of a team you belong to".
- `app/views/forms/_details_fields.html.erb:21-22`: `include_blank` is `false` when the viewer is creator-only, so "None: not for a particular event" isn't offered.
- `app/policies/form_policy.rb:72-73` and the forms spec ("Form creators" row, rev. 5) describe creator forms as "event forms".

## Fix

1. `FormPolicy#create?`: drop `record.event.present?`. A creator may create a form for a team in `member_team_ids`, with or without an event. When an event is chosen it must still be one the picker offers (events of the owning team, or a team above or below it).
2. `forms_controller#update`: the error for a creator-only form that fails `create?` becomes "must be a team you belong to" on `:team`, as the event is no longer the reason.
3. `_details_fields.html.erb`: always offer "None: not for a particular event", and drop the `creator_only` local. Remove the "Form creators only make event forms" comment.
4. Comments on `create?` and `creator_only?` stop saying "event forms".
5. Spec: in `docs/forms-spec.md`, the "Form creators" row says they create forms (an event is optional) instead of event forms; bump its revision. The badge description in production data is Corey's to edit: note it in the release notes ("Can create forms (polls, sign-ups) for their own teams …").

Unchanged: which teams creators may own forms for and ask, managing only their own forms, no signatures or profile-linked questions, no completion badges or grants, losing the badge ends access.

No flag: this widens an existing fork permission in the direction its users already expect, inside `feature_forms`.

## Tests

In `test/controllers/form_creators_test.rb`:

- A creator creates a form for their own team with no event; it saves and they can manage it.
- A creator's new form page offers "None: not for a particular event".
- A creator removes the event from their own form; it saves.
- A creator still can't create a form for a team outside `member_team_ids` (with or without an event), and gets the team error.
- A creator still can't add a profile-linked question or a signature to a form with no event.

## Fork notes

All files are the fork's own (`feature/forms`); no upstream file is touched.
