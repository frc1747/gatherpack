# BL-090: The rich-text editor bundles a DOMPurify with known advisories

| | |
|---|---|
| Kind | upstream dependency |
| Priority | medium |
| Status | shipped hbr.57 (`feature/security-series`, task 523: Trix 2.1.19 rebuilt with DOMPurify 3.5.0, vendored) |
| Added | 2026-11-25 |
| Upstream base checked | `3d5ce8f96` |
| Planned branch | `feature/security-series` (vendored build until `action_text-trix` bundles DOMPurify 3.4.17+) |
| Upstream issue / PR | none yet |

## Summary

ZAP's Retire.js check flags `/assets/trix-*.js` (High, medium confidence): Trix 2.1.19 bundles DOMPurify 3.4.2, and DOMPurify 3.4.12 through 3.4.17 fixed 13 advisories (GHSA-gvmj-g25r-r7wr, GHSA-c2j3-45gr-mqc4, GHSA-r47g-fvhr-h676 and others listed in the report). Trix uses DOMPurify when HTML is pasted or loaded into the editor. Stored rich text is cleaned again on the server by Rails' sanitizer before it's shown, so the exposure is mainly inside the editor (pasting, or opening crafted content someone else saved), not on reading pages.

## Where things are (upstream `3d5ce8f96`)

- `Gemfile.lock`: `action_text-trix (2.1.19)`, pulled in by `actiontext (~> 2.1.15)`.
- `config/importmap.rb:12`: `pin "trix"` (served from the gem).
- `package.json:15`: `"trix": "^2.1.1"` (not what's served).

## Proposed fix

1. Check for an `action_text-trix` release that bundles DOMPurify 3.4.17 or later. If one exists: `bundle update action_text-trix`, regenerate `Gemfile.lock` (never hand-merge), run the Action Text system specs.
2. If none exists: open an issue on basecamp/trix asking for the DOMPurify bump (with the advisory list), and recheck at each weekly sync.

## Tests

- Existing Action Text / rich-text system specs pass.
- A ZAP passive scan of the served `trix-*.js` no longer reports Vulnerable JS Library.

## Check (2026-11-29)

- RubyGems: `action_text-trix` 2.1.19 (2026-05-09) is the latest; the fork's `Gemfile.lock` already has it.
- npm: `trix` 2.1.19 is the latest; every 2.1.x declares `dompurify ^3.2.5` and the gem's bundle carries 3.4.2. DOMPurify itself is at 3.5.0.
- So step 1 has nothing to update to. The release isn't held for it (security lead's call): an enforced CSP (BL-088) limits what the advisories allow, and stored rich text is sanitized again on the server.
- Recheck at each weekly sync (`fork-sync`).

## Issue draft for basecamp/trix (not opened: Corey decides)

> **Bundled DOMPurify 3.4.2 has known advisories; please bump to 3.4.17 or later**
>
> Trix 2.1.19 (npm and the `action_text-trix` gem) bundles DOMPurify 3.4.2. DOMPurify 3.4.12 through 3.4.17 fixed 13 advisories, including GHSA-gvmj-g25r-r7wr, GHSA-c2j3-45gr-mqc4 and GHSA-r47g-fvhr-h676. Trix runs DOMPurify on pasted and loaded HTML, so these apply inside the editor. Scanners (Retire.js, ZAP) flag the served `trix-*.js` as a vulnerable library. Could the next release rebuild with DOMPurify 3.4.17+ (3.5.0 is current) and publish matching npm and gem versions?

## Fork strategy notes

The lockfile is upstream's, so the bump belongs upstream as an issue or PR; confirm with Corey first. Lower priority than BL-088: an enforced CSP blunts most of what these advisories allow.

## Result (task 523)

The fork serves `vendor/javascript/trix.js`: Trix 2.1.19 built with its own rollup build and DOMPurify 3.5.0 (Trix allows `dompurify ^3.2.5`). `config/importmap.rb` pins it; `vendor/javascript/TRIX-BUILD.md` has the exact commands and checksums. A test fails if the served Trix bundles any DOMPurify other than 3.5.0. Drop the vendored file once `action_text-trix` ships DOMPurify 3.4.17+ (check at each sync). The issue draft above is still worth sending upstream: Corey decides.
