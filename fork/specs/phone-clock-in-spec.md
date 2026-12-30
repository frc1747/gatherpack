# Spec: Clock in with your phone

People clock in at the time kiosk by holding up their phone. The phone shows a QR code that changes every 30 seconds; the kiosk's scanner reads it as it reads a card. Cards and RFID tags keep working. A second part keeps phones signed in, so the code is one tap away.

Two branches, each usable alone:

| Part | Branch | Backlog |
|---|---|---|
| The clock-in code | `feature/phone-clock-in` | [BL-128](../backlog/BL-128-phone-clock-in.md) |
| Phones stay signed in | `feature/phones-stay-signed-in` | [BL-129](../backlog/BL-129-phones-stay-signed-in.md) |

## 1. The clock-in code

**What a person does.** Opens GatherPack, taps **Clock in** (the phone tab bar, or Clock-in code in the menu), and holds the phone to the scanner. The kiosk then does what it does for a card: shows their profile, and clocks them in when one time period applies.

**The code.**
- `GPC` and 26 random base32 characters (130 bits). It names no one and carries no id or card number.
- Works for 60 seconds, once. The phone asks for a new one every 30 seconds, so a code scanned just as the screen changes still works.
- Stored only as a SHA-256 digest in `phone_clock_in_codes`. Scanning deletes the row, and the delete decides, so two kiosks can't both accept one code.
- Capital letters and digits only: a scanner that types like a keyboard can't garble them, the QR code stays small, and a kiosk with Caps Lock on still works.

**Cards.** Anything that doesn't look like a phone code goes through the card lookup unchanged (`Token.find_by_rfid`). No card is replaced or renumbered.

**The phone page** (`/clock_in_code`) loads without a code and asks for one by POST, so link previews, the Back button and the installed app's cache never hold one. The code leaves the screen while the page is in the background or when a new one can't be fetched. The QR code is always black on white, whatever the theme. A small countdown above its corner shows the seconds until the next code; it goes away whenever the code does. Where the browser allows, the screen stays on. After five minutes the page stops and offers **Show code**, so one left open on a shared computer doesn't keep showing codes or hold off the idle sign-out.

**Once it's scanned,** a large green check and "Scanned" take the code's place within about a second, so the person knows to move on and a hands-free scanner has nothing left to read. While a code shows, the page asks every second whether the kiosk has used it up (`/clock_in_code/scanned`, about the person's own codes only). The check means the kiosk read the code, not that it clocked them in; the kiosk's screen says that. There is no button: coming back to the page, or opening it again, shows a new code.

**Who sees it.** Anyone signed in can open the page for themselves; no request can name another person, and an admin viewing the site as someone else is refused. The menu item and tab show only to people who have a time period to clock in to, or are clocked in, so guardians don't get them.

**The kiosk.**
- A used or expired code says so and asks for a new one.
- A hands-free scanner reads whatever is held in front of it again and again. The kiosk drops the same card or phone code for as long as it keeps coming, so the person's screen isn't replaced by "already clocked in" or "already used". It counts again once it has been away for 5 seconds (a card) or 10 (a phone code). Only while Phone Clock-in is on.
- A code sent over GET is refused and not used up.

### Settings

| Setting | Default | Effect |
|---|---|---|
| `feature_phone_clock_in` | off | The whole feature. Off, the kiosk behaves as before. |
| `time_kiosk_managers_need_phone_code` | off | The Manager button (clocking others out) needs a phone scan. The card still clocks the manager in and out. Checked on the server: the Manager buttons carry a reference only a phone scan issues. |
| `time_kiosk_phone_only_team` | nobody | Cards stop working for that team and the teams under it. Someone with no login keeps their card. |

### What it protects against

| Attempt | Result |
|---|---|
| A screenshot used later | Refused: expired, or already used |
| A photo of someone else's printed card | Works, as a copied card always has. A scanner that reads screens makes it easier. The two settings above close it. |
| Sending a friend a live code within its minute | Works. The name and photo on the kiosk are the check. |
| Sharing a login | Works, as above |
| No phone, or no signal | Use the card |

Rejected: showing the card's own barcode on the phone (one screenshot works forever); a code the phone works out by itself (needs a secret kept on every phone, to save a connection the app needs anyway); phones scanning a code on the kiosk (one photo of it lets several people clock in from elsewhere, and cards would still need the scanner).

### Scanner

Any 2D scanner that reads QR codes from screens and types like a USB keyboard, with Enter after each code. Scan a card and a phone before relying on it. Set its same-code delay to a few seconds if it has one.

Tera HW0002, tried 2026-12-14: hands-free needs **Sensor-activated Mode**, from the online manual ([Tera 8100 / HW0002 / HW0008](https://www.manualslib.com/manual/4004888/Tera-8100.html), printed page 30; the booklet in the box is less complete). It stopped the wrong reads seen in the mode used before. It still rereads a code held in front of it, a couple of seconds apart, and no same-code delay was found in the manual; the kiosk and the phone handle that.

## 2. Phones stay signed in

Sessions end after two idle hours, remember-me lasts two weeks from sign-in and never renews, and signing out anywhere signs a login out everywhere. Each would put a sign-in between a person and their code.

- `phone_sign_in_days` ("Keep Phones Signed In", default 0 = off): signing in on a phone, by password or provider, gives that phone its own sign-in. It lasts until the phone goes unused for that many days; use renews it.
- **Ends** on signing out on that phone, changing the password (every phone), or disuse. **Doesn't end** on signing out on another device, since that is how people leave a shared computer.
- **Lost phone:** change the password.
- **Phones only.** Computers and tablets, often shared, keep the idle timeout. Kiosk accounts are never kept signed in.
- A remember-me cookie doesn't turn into a phone sign-in, so a copied one can't outlive itself. Someone already signed in gets theirs the next time they sign in.
- The cookie holds a random secret (signed, http-only); only its digest is stored, in `phone_sign_ins`.

It applies to every login, admins included.

## 3. Hooks

None. A clock-in creates a `TimeClockPunch`, which fires its own hooks. Codes and phone sign-ins are short-lived credentials, and a hook on them would hand credentials' records to hook code for no use.

## 4. Use cases

| Group | Configuration |
|---|---|
| Robotics shop: students and mentors, some without phones | Feature on, cards still on |
| A club where members shared cards | Phone-only team set to the members' team |
| A shop where mentors clock everyone out at night | Managers need a phone code |
| A 4-H club with no phones | Feature off |
