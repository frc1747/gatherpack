# BL-118: Sign-up reminders go out one email per sign-up; send one per person per event

| | |
|---|---|
| Kind | fork-only (change) |
| Priority | medium |
| Status | started ([`feature/signups`](https://github.com/frc1747/gatherpack/tree/feature/signups)) |
| Added | 2026-12-06 |
| Fork base checked | `feature/signups` `66c37b3a5` |
| Planned branch | `feature/signups` |
| Upstream issue / PR | none |

## Summary

Each sign-up schedules its own reminder, and each reminder is emailed separately to that sign-up's taker, signer and the person it's on behalf of. Someone with several sign-ups at one event gets one reminder email per sign-up, all at the same moment, with the same subject pattern. A family signed up for three items on a snack sheet gets three reminders each for the parent and the student.

Send one reminder per person per event. It lists every sign-up of theirs at that event that is due for a reminder, across sheets.

## Evidence

In production, three item sign-ups by one family on a snack sheet each have a queued reminder for the same time, and each goes to the same two people. That makes six emails where two would do.

- `app/jobs/signup_reminder_job.rb:17` `schedule_for` queues one job per sign-up. `:29-47` `perform` checks that one sign-up, calls `SignupNotices#reminder(signup)` and sets that sign-up's `reminded_at`.
- `app/services/signup_notices.rb:50-55` `reminder(signup)` builds a subject and body for one sign-up ("Reminder: <position>, <event>").
- `app/services/signup_notices.rb:111-121` `deliver` sends one `SendEmailJob` per recipient for that one sign-up.
- `app/services/signup_notices.rb:124-131` `recipients` is the taker, signer and on behalf of, so the same people repeat across a family's sign-ups.
- `app/services/signup_notices.rb:141-150` `signup_summary` renders one sign-up's details block.

## Change

1. **Gather at send time.** When a `SignupReminderJob` passes its checks, collect the sign-ups to remind together: active sign-ups at the **same event** (any sheet), with `reminded_at` nil, whose own reminder is due now (sheet `reminder_days` > 0, `Time.current >= event.start_time - reminder_days.days - 1.minute`). The firing sign-up is always included. Lock them all (`Signup.where(id:).lock`) so two jobs firing together don't both send.
2. **Group by recipient.** Build `{ recipient => [sign-ups] }` from `recipients(signup)` for each gathered sign-up, keeping only people with a login email as `deliver` does today.
3. **One email per recipient.**
   - Subject: "Reminder: <event name>, <date>" when there's more than one sign-up. With one sign-up, keep today's "Reminder: <position>, <event>".
   - Body: "A reminder of your sign-ups for **<event>**:", then the event's when and location once. Under each sheet's title (linked), list one line per sign-up: who's taking it, the position, "Bringing: 2 bags" for items, the answer, and "for <name>" when it's on someone else's behalf.
   - Split `signup_summary` into the event part and a per-sign-up line, so the single-sign-up email reads as it does today.
4. **Mark them all reminded.** Set `reminded_at` on every gathered sign-up. Their own jobs then do nothing when they fire, because the existing `reminded_at.nil?` check stops them.
5. **Different reminder days.** A sign-up whose sheet reminds later isn't due yet, so it isn't gathered. It goes out on its own day, combined with whatever else is due then.
6. Confirmations, changes and cancellations stay one email per action. They follow something the person just did, so they don't stack up the same way.

## Tests

- Three item sign-ups by one family at one event, with the same reminder days: one email to the parent and one to the student, each listing the three items, and all three sign-ups marked reminded. When the other two jobs fire later, they send nothing.
- Two sheets with the same event and reminder days: one email that lists both sheets.
- Two sheets with the same event but different reminder days: two emails on two days, each listing only that day's sign-ups.
- One sign-up: the subject and body match today's reminder.
- Recipients differ across sign-ups (one on someone else's behalf, one not): each person's email lists only the sign-ups they're a recipient of.
- Two jobs for the same event performed together send one email per recipient (the lock).
- Cancelled sign-ups, sign-ups that already got a reminder, and sign-ups at another event are left out.

## Fork notes

- Fork-only (`feature/signups`), so there are no upstream files to touch.
- Hooks: none new.
- When Summaries has a Sign-ups section, it lists upcoming sign-ups weekly. This reminder stays the near-the-day nudge.
- Update `fork/specs/signups-spec.md` §3.7 Notices: reminders are per person per event.
