# BL-129: Phones stay signed in

| | |
|---|---|
| Kind | fork-only |
| Priority | high |
| Status | started (`feature/phones-stay-signed-in`) |
| Added | 2026-12-12 |
| Branch | `feature/phones-stay-signed-in` |
| Upstream issue / PR | none |

Members had to sign in again on their phones after two idle hours, or two weeks with remember-me, and whenever they signed out anywhere else. A phone now gets its own sign-in that renews with use. Computers and tablets keep the idle timeout. Design: [`phone-clock-in-spec.md`](../specs/phone-clock-in-spec.md) §2.

The idle timeout and sign-out-everywhere came from `feature/security-series` and stay as they are for everything but phones.
