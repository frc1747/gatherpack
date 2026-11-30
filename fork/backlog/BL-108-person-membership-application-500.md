# BL-108: A membership application opened under a person gives a server error

| | |
|---|---|
| Kind | upstream bug |
| Priority | low |
| Status | started (feature/membership-application-person-show) |
| Added | 2026-11-30 |
| Upstream base checked | `3d5ce8f96` |
| Planned branch | `feature/membership-application-person-show` |
| Upstream issue / PR | none yet |

## Summary

Found by the admin-screen CSP crawl (BL-088) on the integration build with sample data, signed in as an admin: `GET /people/:person_id/membership_applications/:id` answers 500 (`ActionView::Template::Error` in `app/views/membership_applications/show.html.erb`). The same application under `/teams/:team_id/membership_applications/:id` loads. Both routes exist upstream (`config/routes.rb`: `teams` nests `index show update`, `people` nests `index show create destroy`); the show view builds team-only links (`team_membership_application_path(@team, …)` for Approve and Deny), which fail when the page is reached through the person, where `@team` isn't set.

## Fix

Confirm the exact failing line with a test (an admin and the applicant opening the application under `/people/...`), then render the team actions only when there is a team (or link them through `@membership_application.team`). Test both routes for the applicant, a team manager and an admin.
