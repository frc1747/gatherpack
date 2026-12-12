# BL-125: A browser test errors when its settings file is deleted mid-request

| | |
|---|---|
| Kind | upstream bug (latent) |
| Priority | low |
| Status | started (`feature/test-hosts`) |
| Added | 2026-12-09 |
| Fork base checked | `hbr/integration` `d5a28f802` (v0.0.0-hbr.62) |
| Branch | `feature/test-hosts` (`e5038fadc`) |
| Upstream issue / PR | none |

## Summary

`Settings#stored_values` (`lib/settings.rb:136-138`) checks `File.exist?(path)` and then calls `File.mtime(path)`. If the file goes away between the two calls, the request raises `Errno::ENOENT`. In tests, each test points settings at its own temporary PStore and deletes it in teardown. A request the browser is still making when the test ends (a late fetch, a Turbo prefetch) can run while the file is being deleted, so a later test errors.

## Evidence

- Tag CI for v0.0.0-hbr.62 (run 48234655942): `InventoryStockTest#test_move_between_places_on_a_phone` errored with `Errno::ENOENT ... rb_file_s_mtime - tmp/test-settings-10296-c6277aef.pstore` at `lib/settings.rb:138`. The image build passed; publish was skipped.
- The same commit passed all 301 browser tests on the HBR Integration workflow an hour earlier (run 48232262183), so the failure depends on timing.

## Change

`Settings#stored_values` reads the file's time once (`file_mtime`) and treats a missing file as "no saved values". In production the file is never deleted, so nothing changes there. Built on `feature/test-hosts`, the branch that keeps browser tests steady; it is upstream code, so offer it upstream only with Corey's OK.

## Tests

A unit test that deletes the store file between the existence check and the read (stub `File.exist?` to return true) gets the defaults, not an error.
