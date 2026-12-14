# BL-130: Walk by, beep, move on: hands-free scanning without rereads

| | |
|---|---|
| Kind | fork-only |
| Priority | high |
| Status | started (`feature/phone-clock-in`) |
| Added | 2026-12-14 |
| Branch | `feature/phone-clock-in` |
| Upstream issue / PR | none |

With the scanner in a stand, someone who hesitates is read again every couple of seconds. The scanner beeps each time, a card's second read changes "You're clocked in" to "You're already clocked in", and a phone held there past 10 seconds gets "already used".

- The phone swaps its code for a green check once the kiosk has used it.
- A countdown beside the code shows when the next one comes.
- The kiosk ignores the same card or phone code for as long as it keeps being read.

Design and the scanner's setting: [`phone-clock-in-spec.md`](../specs/phone-clock-in-spec.md) §1.

## Left to do

Try both at the kiosk with the real scanner: an iPhone, an Android phone and a printed card, each held there for several seconds.

## Not included

Clocking out by scanning a second time. Decided against (2026-12-14): clocking out takes a deliberate tap on **Clock Out** after the scan.
