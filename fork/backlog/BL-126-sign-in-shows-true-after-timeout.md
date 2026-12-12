# BL-126: The sign-in page shows a box saying "true" after a session times out

| | |
|---|---|
| Kind | fork-only bug |
| Priority | low |
| Status | not started |
| Added | 2026-12-12 |
| Fork base checked | `hbr/integration` `d5a28f802` (v0.0.0-hbr.62), devise 5.0.4 |
| Planned branch | `feature/security-series` (the branch that turned on Devise's timeoutable) |
| Upstream issue / PR | none |

## Summary

When a session ends after two idle hours, the sign-in page shows two boxes: "Your session expired. Please sign in again to continue." and a second box that just says "true". It only happens after an idle timeout, never after Sign Out or a failed password, which is why it looks random.

## Evidence

- `feature/security-series` `167ab4481` ("End sessions on sign-out and after two idle hours") added `:timeoutable` to `User` (`app/models/user.rb:11`) and `config.timeout_in = 2.hours` (`config/initializers/devise.rb:192`).
- On a timeout Devise's failure app sets an internal marker alongside the message: `flash[:timedout] = true` (`devise-5.0.4/lib/devise/failure_app.rb:137`), and keeps it on the next redirect (`:89-91`). It is a flag for Devise, not a message.
- The sign-in layouts print every flash entry, whatever its value: `app/view_overrides/modern_skin/layouts/devise.html.erb:43-47` (the look HBR runs) and upstream's `app/views/layouts/devise.html.erb:34-38`. So the `true` is drawn as its own alert box. `application.html.erb:48`, `doorkeeper/application.html.erb:15` and `intake_public.html.erb:37` loop the same way and would show it if a timeout redirect ever landed there.
- Upstream doesn't use timeoutable, so upstream never sets the flag; the bug is ours.

## Change

On `feature/security-series`, drop the marker before any page draws its flash: a concern included into `ApplicationController` from an initializer (`to_prepare`, no upstream file edited) with `before_action { flash.delete(:timedout) }`. Devise's own controllers inherit from `ApplicationController`, so this covers the sign-in page and every layout above. Nothing reads the flag after the redirect: the failure app sets and keeps it within the timed-out request itself, before any controller action runs, and Devise's sessions controller never reads it. The "Your session expired" message (`flash[:alert]`) stays.

Rejected: filtering non-string values in each layout. That edits upstream's `devise.html.erb`, `application.html.erb` and two more layouts for a flag only the fork sets.

## Tests

Integration test on the branch, with the timeout shrunk for the test so it doesn't depend on the two-hour setting: set `User.timeout_in = 1.second` (Devise's class-level setting, which `User#timeout_in` falls back to for non-kiosk logins) and put the old value back in `ensure`. Sign in, `travel 2.seconds`, `get root_path`, follow the redirect to the sign-in page; it shows "Your session expired" and has no `.alert` whose text is `true`. A second test that a normal Sign Out still shows "Signed out successfully." and nothing else.

## Fork notes

No flag: it fixes a bug the branch introduced and changes nothing else. No migration. Add the concern to the branch's `FORK.md` row.
