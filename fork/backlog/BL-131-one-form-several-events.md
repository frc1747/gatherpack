# BL-131: One form that asks about several calendar events

| | |
|---|---|
| Kind | fork-only |
| Priority | high |
| Status | shipped hbr.67 |
| Added | 2026-12-30 |
| Branch | `feature/forms`, `feature/mcp-forms` |
| Upstream issue / PR | none |

A season travel slip covers several trips with one signature. A form could be for only one event, so the trips' dates and places were typed into the form by hand, and no event page showed who had permission.

- **Add an event** on a form's Questions tab picks a calendar event. The form shows its name, time and place, with room for other details, and asks Yes or No.
- Each event's page counts and names who said Yes, No or hasn't answered. Responses there opens the form for the people going.
- A signed copy keeps the event as it was. Changing an answered event's name, time or place asks, above Save, whether people should sign again.
- Each event is a card with Yes and No buttons. A parent, or a student who is of age, signs on the form itself as they submit it.

Design: `docs/forms-spec.md` §10.4 on `feature/forms`.
