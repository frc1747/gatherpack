# BL-125: A browser test errors when its settings file is deleted mid-request

| | |
|---|---|
| Kind | upstream bug (latent) |
| Priority | low |
| Status | not started |
| Added | 2026-12-09 |
| Fork base checked | `hbr/integration` `d5a28f802` (v0.0.0-hbr.62) |
| Planned branch | small branch from `upstream/main`, or a test-support fix on the branch owning `test/support/settings_test_helper.rb` |
| Upstream issue / PR | none |

## Summary

`Settings#stored_values` (`lib/settings.rb:136-138`) checks `File.exist?(path)` and then calls `File.mtime(path)`. If the file goes away between the two calls, the request raises `Errno::ENOENT`. In tests, each test points settings at its own temporary PStore and deletes it in teardown. A request the browser is still making when the test ends (a late fetch, a Turbo prefetch) can run while the file is being deleted, so a later test errors.

## Evidence

- Tag CI for v0.0.0-hbr.62 (run 48234655942): `InventoryStockTest#test_move_between_places_on_a_phone` errored with `Errno::ENOENT ... rb_file_s_mtime - tmp/test-settings-10296-c6277aef.pstore` at `lib/settings.rb:138`. The image build passed; publish was skipped.
- The same commit passed all 301 browser tests on the HBR Integration workflow an hour earlier (run 48232262183), so the failure depends on timing.

## Change

Read the mtime once and treat a missing file as "no saved values": `mtime = File.mtime(path) rescue nil` (only `Errno::ENOENT`). In production the file is never deleted, so the change has no effect there; it is upstream code, so offer it upstream only with Corey's OK. Optionally, the test helper could keep the old file until the browser session has been reset.

## Tests

A unit test that deletes the store file between the existence check and the read (stub `File.exist?` to return true) gets the defaults, not an error.
