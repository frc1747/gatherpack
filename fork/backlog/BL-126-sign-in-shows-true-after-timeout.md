# BL-126: The sign-in page shows a box saying "true" after a session times out

| | |
|---|---|
| Kind | fork-only bug |
| Priority | low |
| Status | started (`feature/security-series`) |
| Added | 2026-12-12 |
| Fork base checked | `hbr/integration` `d5a28f802` (v0.0.0-hbr.62), devise 5.0.4 |
| Branch | `feature/security-series` (`e55577c46`), the branch that turned on Devise's timeoutable |
| Upstream issue / PR | none |

## Summary

When a session ends after two idle hours, the sign-in page shows two boxes: "Your session expired. Please sign in again to continue." and a second box that just says "true". It only happens after an idle timeout, never after Sign Out or a failed password, which is why it looks random.

## Evidence

- `feature/security-series` `167ab4481` ("End sessions on sign-out and after two idle hours") added `:timeoutable` to `User` (`app/models/user.rb:11`) and `config.timeout_in = 2.hours` (`config/initializers/devise.rb:192`).
- On a timeout Devise's failure app sets an internal marker alongside the message: `flash[:timedout] = true` (`devise-5.0.4/lib/devise/failure_app.rb:137`), and keeps it on the next redirect (`:89-91`). It is a flag for Devise, not a message.
- The sign-in layouts print every flash entry, whatever its value: `app/view_overrides/modern_skin/layouts/devise.html.erb:43-47` (the look HBR runs) and upstream's `app/views/layouts/devise.html.erb:34-38`. So the `true` is drawn as its own alert box. `application.html.erb:48`, `doorkeeper/application.html.erb:15` and `intake_public.html.erb:37` loop the same way and would show it if a timeout redirect ever landed there.
- Upstream doesn't use timeoutable, so upstream never sets the flag; the bug is ours.

## Change

`FlashHelper#flash` (`app/helpers/flash_helper.rb`, new) drops the marker when a page reads the flash to draw it. Every layout above reads it through that helper, so no upstream file is edited. The "Your session expired" message stays.

Rejected:

- A `before_action` that deletes the marker. A timeout redirects to the page the person asked for first, and that request redirects on to sign-in. Reading the flash there uses up the message, and Devise's failure app still needs the marker if it refuses that second request, so "Your session expired" would be lost.
- Filtering non-string values in each layout: that edits four layouts for a flag only the fork sets.

## Tests

`test/integration/session_revocation_test.rb`: with `User.timeout_in` shrunk to one second, the sign-in page after a timeout shows "Your session expired" and nothing else.

## Fork notes

No flag: it fixes a bug the branch introduced and changes nothing else. No migration. Noted in the branch's `FORK.md` row.
