# BL-109: Admins can't give someone a sign-in email without a password, and the button for it sits in the middle of the profile form

| | |
|---|---|
| Kind | fork-only (bug) |
| Priority | medium |
| Status | started (`feature/security-series`) |
| Added | 2026-12-03 |
| Upstream base checked | `3d5ce8f96` |
| Planned branch | `feature/security-series` (both parts: that branch already rewrites `people/_form.html.erb`) |
| Upstream issue / PR | none |

## Summary

Two problems on the same screens, found by a super admin giving an existing person a sign-in:

1. **A password is now required.** On a person with no login, **Create Email/Password** opens `users/new`, and saving with only an email fails with "Password can't be blank". It used to work.
2. **The button is in an odd place.** On the person's Edit page the Create/Change Email/Password button sits in the middle of the fields (between Display name and Bio), away from Cancel and Save in the footer.

## Evidence

**Part 1.** `User#password_required?` (`app/models/user.rb`, upstream since `74dc7aeb1` "require password when creating new user") requires a password on any new User. Upstream's `UsersController#create` got around that for an email that already had a User without a person: it adopted that User (`existing_user.assign_attributes`), and a persisted User only needs a password when one is given. The fork's security fix `3424b0e60` ("Only let admins create a login, and never replace or adopt one", on `feature/security-series`) removed adoption, rightly (any member could take over such a login), so `create` always builds a new User and the password is always required.

Creating a brand-new person with an email still works without a password: `PeopleController#create` makes the User with a generated password (`Spicy::Proton.pair`) and shows it in a flash. The two ways of making a login now behave differently.

**Part 2.** `app/views/people/_form.html.erb` lines 41-51 render the Email/Password link inside the `simple_fields_for :user` row, so it lands mid-form. `people/edit.html.erb` puts Cancel and Save in the card footer. `checklists/_form`, `signups/_form` and `checklist_items/_form` also put `link_to ... class: "btn"` buttons inside their forms; check each against the rule below.

## Fix

**Part 1: a blank password is allowed when an admin creates a login.** In `UsersController#create`, when the password and confirmation are both blank, set a generated password the same way `PeopleController#create` does (`Spicy::Proton.pair`) and show it in the flash ("Login created, password set to …"). The person can sign in with that, use "Forgot password", or sign in with Google/Discord/GitHub on the same email. Adoption stays removed: a taken email still fails the uniqueness check. On `users/new`, hint the password field: "Leave blank to make one up; it's shown after saving." `password_required?` is unchanged, so self sign-up and password changes keep requiring one.

**Part 2: buttons stay together, as a standard.** On an edit page, a button that leaves the form (Create/Change Email/Password, Manage <things>) goes in the card footer with the form's own buttons: Cancel, then those links, then Save last. Never between fields. Move the Email/Password link out of `people/_form` into the `people/edit` footer (keeping the provider notice where it is), then fix the other three forms if they break the rule. The rule is recorded in the `fork-spec` skill under "Edit pages".

## Tests

- `UsersController`: an admin creating a login with only an email succeeds, sets a working password and shows it; with a password given, that password is used; a taken email still fails; a non-admin is still refused (existing tests from `3424b0e60` stay green).
- People edit view: the Email/Password button renders inside the card footer, before Save, for an admin; not for a member without `UserPolicy#create?`.

## Fork notes

Part 1 edits the fork's own `UsersController` change on `feature/security-series`; no new upstream file is touched. Part 2 edits upstream `people/_form.html.erb` and `people/edit.html.erb` (already listed in `FORK.md` "Upstream files touched" if the screen kit touched them; add them if not). No flag: part 1 restores behavior admins had, and part 2 is layout under the screen standard.
