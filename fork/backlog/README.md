# HBR Backlog

Work we've found and decided to do later. Each item has its own file in this folder with enough detail to pick it up cold: what's wrong, how we know, the fix we have in mind, how to test it, and how it fits the fork strategy.

Once an item has a branch, [`FORK.md`](../../FORK.md) tracks the branch and the item's file links to it. The status here says where the work stands: `started` while it's being built, `shipped` once it's in our production.

## Items

| ID | Title | Kind | Priority | Status | Added |
|---|---|---|---|---|---|
| [BL-001](BL-001-page-index-permissions.md) | Page list ignores the Viewer setting and leaks content previews | upstream bug (security) | high | shipped hbr.34 | 2026-10-03 |
| [BL-002](BL-002-period-hours-date-bounds.md) | Period hours skip meetings near the period's last day | upstream bug | low | shipped hbr.32 | 2026-10-03 |
| [BL-003](BL-003-attendance-eligibility-badge.md) | Keep a travel-eligibility badge in sync with attendance | fork-only | medium | dropped | 2026-10-03 |
| [BL-004](BL-004-version-in-sidebar.md) | Show the deployed version under "powered by GatherPack" | upstream feature | low | shipped hbr.6 | 2026-10-03 |
| [BL-005](BL-005-event-delete-with-checkins.md) | Deleting an event that has check-ins crashes | upstream bug | medium | shipped hbr.32 | 2026-10-04 |
| [BL-006](BL-006-team-less-events-hidden.md) | Events with no team are hidden from everyone but admins | upstream bug | medium | shipped hbr.54 | 2026-10-05 |
| [BL-007](BL-007-seeds-badge-before-membership.md) | First boot on a fresh database crashes in db/seeds.rb | upstream bug | medium | shipped hbr.32 | 2026-10-05 |
| [BL-008](BL-008-member-info-access.md) | Restrict Member Info: its own on/off switch, and managers only by default | upstream feature (security) | high | dropped | 2026-10-05 |
| [BL-009](BL-009-person-team-ids-return-records.md) | `Person#all_team_ids` and `#all_ancestor_team_ids` return Team records mixed with ids | upstream bug (latent) | low | shipped hbr.32 | 2026-10-06 |
| [BL-010](BL-010-long-tick-box-lists.md) | Keep long tick-box lists short on the printable list | fork-only | medium | shipped hbr.32 | 2026-10-07 |
| [BL-011](BL-011-accounting-integration.md) | Accounting: account status from QuickBooks, ledgers or a file, and billing | fork-only | medium | shipped hbr.54 | 2026-10-07 |
| [BL-012](BL-012-kiosk-period-less-punch.md) | Time kiosk crashes for anyone with a punch that has no period | upstream bug | medium | shipped hbr.32 | 2026-10-08 |
| [BL-013](BL-013-settings-cached-per-process.md) | Saved settings reach only one server process until a restart | upstream bug | medium | done (upstream merged PR #544, 2026-11-09) | 2026-10-09 |
| [BL-014](BL-014-hook-catalog-drift.md) | Hook catalog misses models that fire hooks | upstream bug | low | shipped hbr.32 | 2026-10-09 |
| [BL-015](BL-015-kiosk-button-and-unknown-card.md) | Kiosk: "Clock In" button, and an alert for an unknown card | upstream feature | medium | shipped (by hbr.32) | 2026-10-09 |
| [BL-016](BL-016-inline-code-blanked.md) | Inline code in Markdown shows up as an empty code editor | upstream bug | low | shipped hbr.27 | 2026-10-10 |
| [BL-017](BL-017-event-time-tba-all-day.md) | Events with no known time: "Time TBA" and all-day events | upstream feature | low | shipped hbr.32 | 2026-10-11 |
| [BL-018](BL-018-settings-and-hook-registries.md) | Let features register their own settings and hook events | upstream feature | medium | shipped hbr.16 | 2026-10-11 |
| [BL-019](BL-019-blocked-deletes-error-page.md) | A delete the database refuses shows an error page | upstream bug | low | shipped hbr.32 | 2026-10-11 |
| [BL-020](BL-020-profile-tabs-for-features.md) | Commitments on the person's profile (features can't add profile tabs) | upstream feature | medium | shipped hbr.18 | 2026-10-12 |
| [BL-021](BL-021-remind-recipient-count.md) | Remind opens a send screen: who it will email, and a message saved on the form | fork-only | medium | shipped (by hbr.32) | 2026-10-13 |
| [BL-022](BL-022-guardianship-grants-hint.md) | Say what guardianship grants, where it's set | upstream feature | medium | shipped hbr.32 | 2026-10-13 |
| [BL-023](BL-023-contact-relationships.md) | Emergency contacts without guardian powers | upstream feature | low | shipped hbr.32 | 2026-10-13 |
| [BL-024](BL-024-profile-hides-closed-teams.md) | Profiles hide the closed teams a person is in | upstream feature | low | shipped hbr.32 | 2026-10-13 |
| [BL-025](BL-025-drift-check-upstream-ci.md) | The drift check doesn't notice when upstream itself is broken | fork-only | medium | done | 2026-10-23 |
| [BL-026](BL-026-organizer-placements-look-like-yours.md) | Placing someone as an organizer looks like signing up yourself | upstream feature | medium | shipped hbr.32 | 2026-10-29 |
| [BL-027](BL-027-kiosk-period-clock-out-refused.md) | Kiosk "Clock Out" for one period silently does nothing for mentors | fork-only | medium | shipped hbr.34 | 2026-11-01 |
| [BL-028](BL-028-members-edit-own-punches.md) | Members can enter and change their own time clock punches by hand | upstream bug | medium | shipped hbr.34 | 2026-11-04 |
| [BL-029](BL-029-alert-flash-unstyled.md) | Error messages sent as `alert` show with no colour | upstream bug | low | shipped hbr.32 | 2026-11-04 |
| [BL-030](BL-030-refused-delete-audit-row.md) | A refused delete still writes a "destroy" audit entry | upstream bug | low | shipped hbr.32 | 2026-11-04 |
| [BL-031](BL-031-event-type-delete-checkin-fields.md) | Deleting an event type that has check-in fields crashes | upstream bug | low | shipped hbr.32 | 2026-11-04 |
| [BL-032](BL-032-event-type-change-checkin-fields.md) | Changing an event's type doesn't update its check-ins' fields | upstream bug | low | shipped hbr.32 | 2026-11-04 |
| [BL-033](BL-033-search-form-asterisks.md) | Search forms mark every field as required | upstream bug | low | shipped hbr.35 | 2026-11-08 |
| [BL-034](BL-034-table-responsive.md) | Three screens have wide tables that widen the page on a phone | upstream improvement | low | shipped hbr.35 | 2026-11-08 |
| [BL-035](BL-035-people-search-phone.md) | The People search form fills the phone screen | upstream improvement | medium | shipped hbr.35 | 2026-11-08 |
| [BL-036](BL-036-ransack-associations-allowlist.md) | Six admin list pages raise a Ransack allowlist error | upstream bug | medium | shipped hbr.23 | 2026-11-08 |
| [BL-037](BL-037-calendar-note-badge-args.md) | The calendar notes page crashes when a note links to a record | upstream bug | medium | shipped hbr.41 | 2026-11-08 |
| [BL-038](BL-038-kiosk-device-token.md) | Let a dedicated kiosk computer stay on the time clock without a user login | upstream feature | medium | shipped hbr.54 | 2026-11-09 |
| [BL-039](BL-039-kiosk-no-sign-out.md) | Take the Sign out button off the kiosk account's kiosk header | fork change | medium | shipped hbr.54 | 2026-11-09 |
| [BL-040](BL-040-kiosk-serial-scanner.md) | Read the kiosk's card scanner as a serial device instead of a keyboard | fork-only | low | waiting | 2026-11-10 |
| [BL-041](BL-041-count-done-hides-group-records.md) | A family member's credit counts toward a count item but isn't listed under Done | fork-only | medium | shipped hbr.39 | 2026-11-11 |
| [BL-042](BL-042-relationship-type-delete-breaks-count-item.md) | Deleting a relationship type that a count item pools through breaks the item | fork-only | low | shipped hbr.39 | 2026-11-11 |
| [BL-043](BL-043-checkin-answers-block-deletes.md) | Check-in fields and event types with stored answers can never be deleted | upstream bug | low | shipped hbr.32 | 2026-11-11 |
| [BL-044](BL-044-home-my-season-and-activity.md) | Home shows checklist math instead of answers; add a "My activity" page | fork-only (UX) | high | shipped hbr.41 | 2026-11-15 |
| [BL-045](BL-045-checklist-rule-wording.md) | "Finishes a checklist" reads as a reward, not a requirement; no warning for a catch-22 | fork-only (UX) | high | shipped hbr.41 | 2026-11-15 |
| [BL-046](BL-046-wrapped-checklist-exempt-people.md) | Checklists made from commitments treat an exempt badge as "not on the checklist" | fork-only (bug) | medium | shipped hbr.54 | 2026-11-15 |
| [BL-047](BL-047-orders-approval-fixes.md) | Order approval: repeated field ids, declined items say waiting, re-approval shows $0.00, plus three spec gaps | fork-only (bug) | medium | shipped hbr.42 | 2026-11-15 |
| [BL-048](BL-048-orders-inventory-polish.md) | Orders/inventory: new-request autosave refused (blocking), menu links members can't open, phone layout, import preview, notices link | fork-only (bug) | high | shipped hbr.42 | 2026-11-15 |
| [BL-049](BL-049-hbr42-docs-findings.md) | hbr.42 docs findings: activity "Counts toward" missing for sign-ups, To receive not in member menu, empty-looking ticks, filter wording, demo data | fork-only (bug) | medium | shipped hbr.43 | 2026-11-16 |
| [BL-050](BL-050-hbr45-docs-findings.md) | hbr.43-45 docs findings: settings missing from Orders/Inventory setup pages, picker wording, funding dates, search match, midnight events on Family and Home, demo kiosk setting | fork-only (bug) | high | shipped hbr.47 | 2026-11-17 |
| [BL-051](BL-051-admin-notice-flood.md) | Site admins get every team's approval, registration and join notices | fork-only | medium | shipped hbr.54 | 2026-11-17 |
| [BL-052](BL-052-email-rate-limit-retry.md) | Emails over the Resend rate limit fail and are never retried | upstream bug | medium | shipped hbr.50 | 2026-11-17 |
| [BL-053](BL-053-event-type-starts-locked.md) | Events members shouldn't check themselves in to must be locked one at a time; let an event type start its events locked | fork-only | medium | shipped hbr.50 | 2026-11-17 |
| [BL-054](BL-054-sent-email-log.md) | Sent email log: delivery, bounces and link clicks from the sending service, on an admin screen and on order requests | fork-only | medium | shipped hbr.54 | 2026-11-17 |
| [BL-055](BL-055-order-form-pinned-buttons.md) | Pinned Save/Cancel on every form (sticky button row), the standard Order Settings already uses | fork-only (UX) | medium | shipped hbr.51 | 2026-11-18 |
| [BL-056](BL-056-orders-inventory-email-choices.md) | Orders and Inventory emails: one model, a site default (each time, daily digest, Weekly Infodump, off) and each person's own choice | fork-only | high | shipped hbr.51 | 2026-11-18 |
| [BL-057](BL-057-orders-separate-roles.md) | Orders roles: requesting, approving and buying set separately by badge or team-manager grants; team managers no longer get all three (Inventory Managers too) | fork-only (security) | high | shipped hbr.51 | 2026-11-18 |
| [BL-058](BL-058-form-creator-audience-teams.md) | Form creators get an empty team picker on a form's Audience tab; let admins name other teams (e.g. Mentors) creators may ask | fork-only | medium | shipped hbr.52 | 2026-11-19 |
| [BL-059](BL-059-checklist-reminders.md) | Checklist reminders by email (and to guardians), with a "keep out of email" rule on fields and checklists so protected records only say "sign in" | fork-only | medium | shipped hbr.52 | 2026-11-21 |
| [BL-060](BL-060-one-form-results-page.md) | One page for a form's responses: status, answers and totals (hideable) together, print/CSV from it; Taking answers becomes a plain choice in the form's setup; footer cut to Edit, Remind and a More menu | fork-only | medium | shipped hbr.52 | 2026-11-21 |
| [BL-061](BL-061-screen-audit-and-standard.md) | Audit every screen (fork and upstream) by layer and audience, write one standard per screen kind (layout, button placement and words, state changes, where configuration lives), and plan the fix-up items | fork-only | high | shipped hbr.52 | 2026-11-21 |
| [BL-062](BL-062-screen-kit.md) | Screen kit: shared partials (header and state line, action row with More, inline confirm, filter bar, people table, tabs) and grey Cancel on upstream forms behind a flag; first of the screen fix-ups | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-063](BL-063-screens-home.md) | Home and My GatherPack screens to the screen standard (Hours footer into More, Activity filter, Family shifts row) | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-064](BL-064-screens-forms.md) | Forms screens to the standard after BL-060: one job button and More on a response page, reminder and edit footers, forms list | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-065](BL-065-screens-signups.md) | Sign-up sheets to the standard: Edit not "Set up", Taking sign-ups choice, setup tabs, "Cancel sign-up" for members | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-066](BL-066-screens-checklists.md) | Checklists to the standard: header buttons to an action row with More, Counting choice, setup tabs | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-067](BL-067-screens-events.md) | Event page panels (forms, sign-ups) in one shape with one row button each | fork-only (screens) | medium | shipped hbr.52 | 2026-11-21 |
| [BL-068](BL-068-screens-profiles.md) | Profile tabs (Forms, Checklists, Commitments) and intake's application rows to the standard | fork-only (screens) | medium | shipped hbr.52 | 2026-11-21 |
| [BL-069](BL-069-screens-orders.md) | Orders to the standard: one job button and More on a request, line actions in More, settings footer | fork-only (screens) | medium | shipped hbr.52 | 2026-11-21 |
| [BL-070](BL-070-screens-commitments.md) | Commitments to the standard: Edit not "Set up", action row with More, setup tabs | fork-only (screens) | medium | shipped hbr.52 | 2026-11-21 |
| [BL-071](BL-071-screens-inventory.md) | Inventory to the standard: item and place pages with Edit, one job and More; no repeated list links; setup footer | fork-only (screens) | medium | shipped hbr.52 | 2026-11-21 |
| [BL-072](BL-072-screens-intake.md) | Intake leader pages: breadcrumbs, Taking registrations choice instead of "Close now", action row | fork-only (screens) | low | shipped hbr.52 | 2026-11-21 |
| [BL-073](BL-073-screens-setup-only.md) | Setup-only fork screens (person fields, managed lists, housekeeping, widgets, merge, MCP log) to the standard | fork-only (screens) | low | shipped hbr.52 | 2026-11-21 |
| [BL-074](BL-074-form-results-review-fixes.md) | Form results: totals below the table; Status and Submitted as optional columns | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-075](BL-075-table-columns-and-apply.md) | Columns chooser on every fork table (prints as shown); More choices apply at once, with Show at the bottom | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-076](BL-076-print-style-setting.md) | Print style as a site setting on the Theme page, used by every printed page | fork-only (feature) | high | shipped hbr.52 | 2026-11-21 |
| [BL-077](BL-077-duplicate-everywhere.md) | Duplicate in More on sign-up sheets, events, commitments, order requests, inventory items; Copy renamed | fork-only (feature) | high | shipped hbr.52 | 2026-11-21 |
| [BL-078](BL-078-column-filters.md) | Sort and filter any fork table by its columns (heading sort, funnel value filters), shared kit | fork-only (screens) | high | shipped hbr.52 | 2026-11-21 |
| [BL-079](BL-079-team-move-preview.md) | Moving people to another team fails at the preview ("Form responses must redirect") | fork-only (bug) | high | shipped hbr.53 | 2026-11-22 |
| [BL-080](BL-080-signed-out-message.md) | No "Signed out successfully." after signing out (the sign-in redirect drops it) | fork-only (bug) | low | shipped hbr.53 | 2026-11-22 |
| [BL-081](BL-081-test-isolation.md) | Tests read the checkout's real settings file, and a sign-up rule test depends on row order | fork-only (tests) | medium | shipped hbr.53 | 2026-11-22 |
| [BL-082](BL-082-hbr52-polish.md) | hbr.52 polish: copy wording, shared reorder columns, CSV follows filters, print-style default label, breadcrumb, signer wording, team picker setting, Reminders tab select and Summaries option | fork-only (screens) | low | shipped hbr.53 | 2026-11-22 |
| [BL-083](BL-083-touch-friendly-menus.md) | More and other dropdown menus get phone-sized spacing (44px tap targets on touch screens), with Delete set apart | fork-only (screens) | medium | shipped hbr.53 | 2026-11-22 |
| [BL-084](BL-084-sidebar-by-job.md) | Sidebar sorted by job: Sign-ups, Forms and Checklists together, report Pages in the menu, Manage in folding parts, per-person pins | fork-only (screens) | medium | shipped hbr.53 | 2026-11-23 |
| [BL-085](BL-085-home-orders-activity-button.md) | Home: "See all your activity" looks like part of Your orders; Your orders says nothing when there are no requests | fork-only (screens) | medium | shipped hbr.53 | 2026-11-23 |
| [BL-086](BL-086-table-columns-everywhere.md) | Fork reading tables still without Columns and heading sort/filter: forms, person fields, widgets, kiosk devices, inventory unit, order purchase, authorized apps | fork-only (screens) | medium | shipped hbr.61 | 2026-11-25 |
| [BL-087](BL-087-bad-input-server-errors.md) | Malformed or racing requests give a server error instead of a refusal (calendar notes, calendar feed dates, profile photo, form answers, list filters, time clock summary, relationships) | upstream bug + fork bug (forms) | low | shipped hbr.58 (`feature/security-series`, `feature/forms`, `feature/orders`) | 2026-11-25 |
| [BL-088](BL-088-enforce-csp.md) | Turn the Content-Security-Policy from report-only to enforced | fork-only (security) | medium | shipped hbr.58 (setting `csp_enforce`, off). Ditto check of hbr.58: widget code (eval) and Page scripts (no nonce) would be blocked; fixed in hbr.59 (widget code from `/widgets/:id/code.js`; one nonce per session; dynamic Page scripts get the nonce with `pages_escape_output` on); admin screens crawled locally with the policy enforced, no violations. Order for HBR: Scan Cards `.html_safe` fix, then `pages_escape_output` on, then `csp_enforce` on after a rerun of the check (and an admin-screen check) | 2026-11-25 |
| [BL-089](BL-089-static-files-nosniff.md) | Static files skip the security headers Rails pages send (nosniff, Permissions-Policy, framing, cross-origin) | upstream bug (hardening) | low | shipped hbr.58 (`feature/security-series`) | 2026-11-25 |
| [BL-090](BL-090-trix-dompurify.md) | The rich-text editor bundles a DOMPurify with known advisories | upstream dependency (security) | medium | shipped hbr.58 (`feature/security-series`) | 2026-11-25 |
| [BL-091](BL-091-refusal-redirect-loop.md) | A refused page can redirect to itself forever | upstream bug | low | shipped hbr.58 (`feature/security-series`) | 2026-11-27 |
| [BL-092](BL-092-shortcuts-sort-error.md) | Sorting or searching the Shortcuts list shows an error page | upstream bug | medium | shipped hbr.58 (`feature/security-series`) | 2026-11-28 |
| [BL-093](BL-093-item-links-javascript.md) | Inventory item and supplier links accept `javascript:` URLs | fork bug (security, `feature/inventory`) | medium | shipped hbr.58 (`feature/inventory`) | 2026-11-28 |
| [BL-094](BL-094-upload-type-trust.md) | Uploads trust the browser's file type, and most attachments have no type or size check | fork bug (security, `feature/security-series`) + upstream gap | medium | shipped hbr.58 (`feature/security-series`, `feature/attachment-limits`) | 2026-11-28 |
| [BL-095](BL-095-locked-checkin-edits.md) | A member can change or delete their own check-in after the event is locked | upstream bug | medium | shipped hbr.58 (`feature/security-series`) | 2026-11-28 |
| [BL-096](BL-096-own-punch-edits.md) | Members can lengthen or back-date their own time clock punches | upstream bug (by design?) | medium | dropped (by design; covered by the managers-only hand punch setting) | 2026-11-28 |
| [BL-097](BL-097-mcp-person-scope.md) | Some MCP tools look up a person outside what the member can see | fork bug (security, `feature/mcp-*`) | high | shipped hbr.58 (`feature/mcp`, `feature/mcp-commitments`, `feature/mcp-checklists-intake`) | 2026-11-28 |
| [BL-098](BL-098-mcp-locked-tokens.md) | Locked accounts and "sign out everywhere" keep working MCP tokens | fork bug (security, `feature/mcp`) | high | shipped hbr.58 (by design; hardening on `feature/mcp`) | 2026-11-28 |
| [BL-099](BL-099-oauth-rate-limits.md) | OAuth endpoints have no rate limit | upstream gap + fork (MCP) | medium | shipped hbr.58 (`feature/security-series`, `feature/mcp`) | 2026-11-28 |
| [BL-100](BL-100-registration-guardian-links.md) | A registration manager can choose any guardian type and link anyone as a minor's guardian | fork bug (security, `feature/intake`) | medium | shipped hbr.58 (`feature/intake`, `feature/mcp-checklists-intake`) | 2026-11-28 |
| [BL-101](BL-101-guardianship-removal-scope.md) | A manager of only the guardian can remove a guardianship for a child on another team | upstream bug | medium | shipped hbr.58 (`feature/security-series`) | 2026-11-28 |
| [BL-102](BL-102-self-assign-power-badges.md) | Self-assignable badges can grant powers | upstream gap (configuration) | low | shipped hbr.58 (`feature/security-series`, setting off by default) | 2026-11-28 |
| [BL-103](BL-103-redecide-applications.md) | A membership application can be approved after it was denied, or approved twice | upstream bug | low | shipped hbr.58 (`feature/security-series`) | 2026-11-28 |
| [BL-104](BL-104-inventory-csv-formulas.md) | Two inventory CSV exports don't guard against spreadsheet formulas | fork bug (`feature/inventory`) | low | shipped hbr.58 (`feature/inventory`) | 2026-11-28 |
| [BL-105](BL-105-escaped-page-erb.md) | Dynamic Pages and Widgets don't escape `<%= %>` output | upstream gap (hardening) + fork (widgets) | medium | shipped hbr.58 (`feature/security-series`, `feature/widgets`, setting off by default) | 2026-11-28 |
| [BL-106](BL-106-security-checks-to-confirm.md) | Security checks to confirm on Ditto (expected fine) | security (checks) | low | done (all checks pass) | 2026-11-28 |
| [BL-107](BL-107-form-permission-recheck-under-lock.md) | Form actions don't re-check permission once they hold the response lock | upstream gap (hardening) | low | shipped hbr.60 | 2026-11-30 |
| [BL-108](BL-108-person-membership-application-500.md) | A membership application opened under a person gives a server error | upstream bug | low | shipped hbr.60 | 2026-11-30 |
| [BL-109](BL-109-login-without-password-and-form-buttons.md) | Admins can't give someone a sign-in email without a password; the button for it sits mid-form instead of with Cancel and Save | fork-only (bug) | medium | shipped hbr.61 | 2026-12-03 |
| [BL-110](BL-110-form-creators-event-optional.md) | Form creators must pick an event; forms not tied to an event should be allowed | fork-only (change) | medium | shipped hbr.61 | 2026-12-03 |
| [BL-111](BL-111-form-link-for-everyone.md) | A form's own link (/forms/:id) refuses the people it asks; make it the one link for everyone | fork-only (change) | high | shipped hbr.61 | 2026-12-03 |
| [BL-112](BL-112-orders-show-requester.md) | The To buy list and the pages after it show the team, not who asked for the item | fork-only (change) | medium | shipped hbr.61 | 2026-12-03 |
| [BL-113](BL-113-sheet-lists-signer-not-holder.md) | A sign-up made for someone else shows the signer's name on the sheet page | fork-only (bug) | medium | shipped hbr.61 | 2026-12-03 |
| [BL-114](BL-114-form-page-totals-and-other-form-filter.md) | A form's page totals every question even when its column is hidden, and the "only people who answered another form" choice is hard to find | fork-only (bug) | medium | shipped hbr.61 | 2026-12-05 |
| [BL-115](BL-115-tables-sort-by-several-columns.md) | Tables sort by one column only; let them sort by one column, then another | fork-only (change) | medium | shipped hbr.61 | 2026-12-05 |
| [BL-116](BL-116-table-sort-lost-on-reload.md) | A table's sort is lost when someone changes the page's choices, columns or print type | fork-only (bug) | medium | shipped hbr.62 | 2026-12-05 |
| [BL-117](BL-117-signup-who-is-this-for.md) | Signing up for family asks "who takes the place" and "on behalf of"; ask one question, "Who is this for?" | fork-only (change) | medium | shipped hbr.62 | 2026-12-06 |
| [BL-118](BL-118-one-reminder-per-person-per-event.md) | Sign-up reminders go out one email per sign-up; send one per person per event listing all their sign-ups | fork-only (change) | medium | shipped hbr.62 | 2026-12-06 |
| [BL-119](BL-119-infodump-to-do-by-person.md) | Weekly Infodump "To do": forms and sign-ups grouped by who has to act (you, then each child), plus opt-in "sheets that still need people" | fork-only (feature) | medium | shipped hbr.62 | 2026-12-06 |
| [BL-120](BL-120-restriction-tick-says-what-it-asks.md) | The restriction tick on Approve doesn't say what it asks: show the source's terms and that approving needs it | fork-only (change) | medium | shipped hbr.62 | 2026-12-07 |
| [BL-121](BL-121-to-buy-tick-all.md) | To buy: items grouped under each order on a store's card, with "tick all" boxes per order and per card (shared select-all controller moves to the screen kit) | fork-only (change) | medium | shipped hbr.62 | 2026-12-07 |
| [BL-122](BL-122-menu-system-tests-order.md) | My GatherPack menu system tests pass in any order and on their own branch (Edit menu state and hover assumption) | fork-only (tests) | medium | shipped hbr.62 | 2026-12-07 |
| [BL-123](BL-123-edit-price-paid-after-purchase.md) | Edit the price paid for each item on a recorded purchase (Edit order), with timeline entry and price tolerance check | fork-only (change) | medium | shipped hbr.62 | 2026-12-07 |
| [BL-124](BL-124-line-edit-price-exponent.md) | Fix an item's price: a huge exponent (1e900000000) ties up a server worker; check the text before BigDecimal | fork-only (bug) | low | shipped hbr.62 | 2026-12-08 |
| [BL-125](BL-125-settings-file-vanishes-mid-request.md) | A browser test errors when its settings file is deleted mid-request (File.exist? then File.mtime race in lib/settings.rb) | upstream bug (latent) | low | shipped hbr.63 | 2026-12-09 |
| [BL-126](BL-126-sign-in-shows-true-after-timeout.md) | The sign-in page shows a box saying "true" after a session times out (Devise timedout flag drawn as a flash) | fork-only bug | low | shipped hbr.63 | 2026-12-12 |
| [BL-127](BL-127-message-lost-to-link-preload.md) | A confirmation message can vanish when the browser preloads a link at the same moment (the preload's older session cookie wins) | upstream bug (latent) | low | shipped hbr.64 | 2026-12-12 |
| [BL-128](BL-128-phone-clock-in.md) | Clock in at the kiosk with a changing, one-time code on your phone; cards keep working | fork-only | high | shipped hbr.64 | 2026-12-12 |
| [BL-129](BL-129-phones-stay-signed-in.md) | Phones stay signed in; computers and tablets keep the idle timeout | fork-only | high | shipped hbr.64 | 2026-12-12 |
| [BL-130](BL-130-hands-free-rereads.md) | Walk by, beep, move on: the phone shows a check once scanned, and the kiosk ignores rereads | fork-only | high | shipped hbr.66 | 2026-12-14 |
| [BL-131](BL-131-one-form-several-events.md) | One form that asks Yes or No about several calendar events, with who is going on each event's page | fork-only | high | shipped hbr.67 | 2026-12-30 |
| [BL-132](BL-132-phone-form-sign-test-flake.md) | The phone form test sometimes taps Sign before the page has settled | fork-only bug | low | waiting | 2026-12-30 |

## Fields

- **Kind**: `upstream bug`, `upstream feature`, `fork-only` (HBR config, tooling, or content that upstream wouldn't want), or `ops`. Add `(security)` when it exposes data or permissions.
- **Priority**: `high` (fix next time we have capacity; real harm), `medium` (worth doing), `low` (nice to have).
- **Status**:
  - `waiting`: ready to do, deliberately parked.
  - `blocked`: can't start yet; the item says on what.
  - `started`: has a branch, not yet in production; tracked in `FORK.md`.
  - `shipped hbr.N`: in our production since release `hbr.N`.
  - `done`: finished with no release of ours — upstream merged or fixed it, or a check or ops task completed.
  - `dropped`: decided against it. Record why in the item file.
- **Writing a status**: start it with exactly one of the words above; put any detail in parentheses after it (e.g. `shipped hbr.58 (feature/security-series)`). Add a new status to the list above before using it.

Items are never deleted: when one changes, update its status here and in its file.

## Adding an item

1. Copy the layout of an existing item into `BL-NNN-<slug>.md`, using the next number. Don't reuse numbers.
2. Add a row to the table above.
3. Write it for someone who has no memory of the conversation where it came up. Include file paths with line numbers *and* the upstream commit they refer to, since line numbers drift.
4. Leave out production data (names, emails, record contents). Counts and structure are fine.

## Picking up an item

1. Re-check the evidence against current `upstream/main`. Upstream may have fixed it already.
2. Follow [`STRATEGY.md`](../STRATEGY.md): branch from `upstream/main`, add a `FORK.md` row, and confirm with Corey before opening anything upstream.
3. Set the item's status to `started` and link the branch.
4. When a release first includes it, set the status to `shipped hbr.N`, in the table and the file.
