# BL-128: Clock in at the kiosk with a code on your phone

| | |
|---|---|
| Kind | fork-only |
| Priority | high |
| Status | started (`feature/phone-clock-in`) |
| Added | 2026-12-12 |
| Branch | `feature/phone-clock-in` |
| Upstream issue / PR | none |

A signed-in person's phone shows a QR code that changes every 30 seconds and works once; the time kiosk's scanner reads it in place of a card. Cards keep working. Design, settings and limits: [`phone-clock-in-spec.md`](../specs/phone-clock-in-spec.md) §1.

## Left to do

Try it with the real scanner (Tera HW0002) at the kiosk: a printed card, an iPhone and an Android phone, with the screen dimmed, and held in front of the scanner for several seconds.

## Related

BL-040 (reading the scanner as a serial device) still applies if scans go missing; the server side is the same for both.
