# BL-132: The phone form test sometimes taps Sign too early

| | |
|---|---|
| Kind | fork-only bug |
| Priority | low |
| Status | waiting |
| Added | 2026-12-30 |
| Branch | none |
| Upstream issue / PR | none |

`test/system/my_gatherpack_phone_form_test.rb:35` (`feature/my-gatherpack-forms`) failed 2 of 15 runs on the hbr.67 build: "expected not to find `#sign_consent`". The name is typed in and Sign is on screen, but `log/test.log` has no `POST …/sign`, so the tap never submitted anything. Both failures came on the first run after a rebuild, with cold caches.

Likely cause (not proven): the response page moves while its fonts load, so the click lands beside the button.

**Fix:** after `assert_no_selector FORM`, wait for `document.fonts.ready` (an `evaluate_async_script`) before filling in the name. Confirm by running it with `tmp/cache` cleared each time, before and after.
