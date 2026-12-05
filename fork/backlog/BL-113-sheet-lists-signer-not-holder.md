# BL-113: A sign-up made for someone else shows the signer's name on the sheet page

| | |
|---|---|
| Kind | fork-only (bug) |
| Priority | medium |
| Status | started (`feature/signups`) |
| Added | 2026-12-03 |
| Fork base checked | `feature/signups` `e47bec00d` |
| Planned branch | `feature/signups` |
| Upstream issue / PR | none |

## Summary

When a member signs up someone else (a student signing up a teammate, a parent signing up a child), the sheet page's list of names under each position shows the member who made the sign-up, not the person the place is for. A member who signed up themselves and one other person appears twice, and the other person doesn't appear at all.

The record is right: the place belongs to the person it was made for, and the count is right. Only the sheet page's name list is wrong. The organizer roster and "My sign-ups" already show "on behalf of".

## Evidence

In production, a student signed up as a Parade attendee and then signed up a teammate for the same position. The sheet page listed the student twice.

`app/views/signup_sheets/_sheet_slot.html.erb:21` printed `signup.person.identifier_name`. `Signup#person` is whoever took the place; `Signup#on_behalf_of` is whose place it is (`app/models/signup.rb:3-4`).

## Fix

List each sign-up under `on_behalf_of` (falling back to `person`). When the two differ, add a grey "(signed up by <person>)" after the name, so organizers can still see who made it.

No flag: it corrects what an existing screen shows.

## Tests

- `signup_sheet_screens_test.rb`: a member signs up themselves and, on a sheet that allows anyone, someone else on the same position; the sheet page lists the member once and the other person once, with "(signed up by <member>)".

## Fork notes

The file is the fork's own (`feature/signups`); no upstream file is touched.
