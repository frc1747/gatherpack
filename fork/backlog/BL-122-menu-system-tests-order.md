# BL-122: My GatherPack menu system tests pass in any order and on their own branch

| | |
|---|---|
| Kind | fork-only (tests) |
| Priority | medium |
| Status | started ([`feature/my-gatherpack`](https://github.com/frc1747/gatherpack/tree/feature/my-gatherpack), [`feature/test-hosts`](https://github.com/frc1747/gatherpack/tree/feature/test-hosts)) |
| Added | 2026-12-07 |
| Fork base checked | `feature/my-gatherpack` `cedf322c6`, `hbr/integration` `526c8a333` |
| Planned branch | `feature/my-gatherpack` |
| Upstream issue / PR | none |

## Summary

Two tests in `test/system/my_gatherpack_menu_test.rb` fail depending on order and on where they run:

- "Edit menu shows the pins…" (line 67): a pin button is already showing when the page opens.
- "pinning keeps a half-filled form and the menu's scroll" (line 85): it can't find the Shortcuts pin, or the menu's scroll position moves after the pin.

The tests are not flaky. Rerunning them gives the same result for the same order and place.

## Evidence

- The HBR Integration CI for the hbr.62 build failed on the pinning test once. The 11 runs before it passed.
- On the local hbr.62 build, the test file failed in 5 of 5 runs, with one of the two tests failing each time. The whole system suite passed in one full run.
- On `feature/my-gatherpack` alone, both tests fail in every order tried (seeds 29434, 4 and 4 random seeds).

The Edit menu state lives in sessionStorage (`mg-menu-editing`, `menu_pin_controller.js`). Capybara's reset doesn't clear it. Clearing it in teardown didn't fix the branch-alone failures, so leftover state isn't the only cause. The pins showing on arrival may come from the hover media query in newer headless Chrome; the test assumes "Headless Chrome reports no hover".

## Done when

- The menu test file passes 10 times in a row on `feature/my-gatherpack` alone and on the integration build, with random seeds.
- Each test starts from a known Edit menu state and doesn't depend on Chrome's hover support.
- The tests still check the same things, including the half-filled form and the scroll position.

## Decisions made while building

- The menu tests emulate a touch screen, so they don't depend on Chrome's hover support, and clear the Edit menu state before each test and before the session reset.
- The shared browser-test cleanup on `feature/test-hosts` (service workers, session and local storage) now runs before Capybara's reset; before, the page was already blank and it did nothing.
