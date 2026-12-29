# Spec: 3D Print Queue

## 1. What it does

Someone designs a part and needs it printed. They upload the file, say how many and what it's for, and send it. Everyone on the **print team** (one GatherPack team, made up of whoever has or runs a 3D printer) sees it in one queue. One of them takes it, prints it on the group's printer or their own at home, and drops it off. The person who asked is told where to pick it up.

It works like order requests ([orders-spec.md](orders-spec.md)): a request with items, a queue, a timeline, the same notice choices and to-dos on Home. It leaves out approval steps, money and vendors.

### 1.1 Use cases

| Use case | Verdict | How |
|---|---|---|
| A member needs one bracket printed | Fits | A request with one part: a file, how many, what it's for |
| A project needs six different parts | Fits | Drop six files on the form; each becomes a part (§3.1) |
| The designer doesn't know what material or infill to use | Fits | "Not sure" for material; strength is picked in plain words (§3.2) |
| The designer knows exactly what they want | Fits | More details: layer height, walls, infill, supports, which way up |
| 20 copies, shared between three people's printers | Fits | Each person takes some of the quantity (§4.2) |
| Several requests printed together on one plate | Fits | Take and update several prints at once (§5.2) |
| A print fails halfway | Fits | Record how many came out; keep the rest or give them back (§4.3) |
| The design changes after someone took it | Fits | File versions; whoever has it is told at once (§3.3) |
| It's printed but doesn't fit | Fits | Report a problem: print it again, or upload a fixed version (§4.5) |
| Someone takes a job and then goes quiet | Fits | Reminders, then the print team's managers can put it back (§4.4) |
| A part is too big for most of the printers | Fits | Each printer lists its bed size; the queue says which printers it fits (§8, step 2) |
| Knowing how much filament volunteers used | Fits | Optional grams and "whose filament" on each print; a report totals them (§5.5) |
| Taking filament off the inventory count | Not built; fits the model | A bridge branch, as `feature/order-inventory` is for orders |
| Laser-cut, routed or machined parts | Not built | Different files, materials and safety rules |
| Slicing, sending a file to a printer, watching a print | Non-goal | The person printing uses their own slicer and printer software |
| Reserving printer time | Non-goal | The printer's page shows what's on it now; that's enough for a few printers |
| Paying people for filament or printer time | Non-goal | The report gives the numbers; paying happens elsewhere |

## 2. Who does what

Two groups, each chosen once on Setup. Whether someone is an adult or a student makes no difference anywhere.

- **People who can ask**: members of the chosen teams and the teams below them.
- **The print team**: members of one chosen team and the teams below it. To let someone take prints, add them to the team. To stop, remove them. There is no badge, role or grant to set up.

| Who | Sees | Can |
|---|---|---|
| People who can ask | Every request that isn't a draft, with its files and timeline | Ask; comment; follow |
| The requester | Their own, drafts too | Edit, add file versions, cancel, say they got it, report a problem |
| Followers | As above | Say they got it, report a problem |
| Print team | Everything above, plus To print and Printers | Take, print, drop off, give back; ask for changes; add their own printers; ask for prints themselves |
| Managers of the print team (and of teams above it), and admins | The same, plus the filament report | Decline, put someone's print back in the queue, mark Do first, manage every printer |
| Everyone else, guardians included | Nothing | Nothing |

Decisions:

- **Requests are open to everyone who can ask.** It avoids per-request rules, and two people designing the same bracket can see each other's. The cost is that files aren't private inside the group. The form says so: "Everyone who can ask for prints can see this."
- **No approval step.** A print costs little, and someone has to choose to take it. That choice is the check. A manager can decline what shouldn't be printed.
- **Asking for changes is open to the whole print team; declining is for managers.** One volunteer who doesn't want a job shouldn't end it for the others.
- **People on the print team can print their own requests.**
- **A manager of a team above the print team can manage the queue but isn't treated as someone who prints.** They get no new-request notices unless they're on the team.
- **Leaving the print team** (or being deleted) puts that person's unstarted prints back in the queue and retires their printers. Prints already started or finished stay theirs to hand over.
- **Being on a team has effects elsewhere.** Teammates can read any person field set to "team", and a team counts as part of every team above it (form audiences, who sees orders). Setup says this beside the picker: "Put this team directly under your main team. Under another team, its members would also count as members of that one."

## 3. Asking for a print

### 3.1 The form

Test: someone with a finished file can send a request in under a minute, from a laptop or a phone.

1. **Files.** "Drop your files here, or choose them." Each file becomes a part, named after the file. Files upload one at a time with a progress bar, into the draft. **Add a part with a link instead** covers a design kept online; the hint reads "Upload the file if you can. A link only works if it opens for people without your account."
2. For each part: **Name**, **How many?** (1), **Material** (Not sure), **Color** (Any), **How strong?** and **Nozzle** (Printer's default) (§3.2).
3. **What's it for?** One line, required. It's the most useful thing for the person printing: "Holds the camera on the robot; takes hits" settles most slicer choices.
4. **Due by**, a date, and **ASAP**, a tick box. The date starts empty and can't be in the past. ASAP is only a flag, so the date is needed either way. A copy (Duplicate) starts with neither.
5. **More details**, closed, per part: which way up, supports, layer height, walls, infill, "Holes or edges that must fit exactly", finishing ("Press in the brass inserts"), file units, extra files (a drawing or photo) and a note.
6. **Send request.** The draft saves itself, as the orders form does.

The form also says once, above the parts: "Need a left and a right? Upload both, or say so in the note."

Required to send: at least one part, a file or link on each part, what it's for, and the due date. A draft can be saved without them.

### 3.2 What the person printing needs to know

| They ask | Where it comes from |
|---|---|
| Which file, and is it the latest? | Current version on each part (§3.3) |
| What units? | STL files carry none. Blank means millimeters; "Inches" can be picked. |
| How many? | Quantity |
| What material and color? | **Materials** and **Colors**, lists the group manages. "Not sure" and "Any" leave it to the person printing. |
| How strong? | **Strengths**, a list the group manages. The requester sees a plain name; the person printing sees the numbers behind it. |
| Which way up? Supports? | More details; blank means "Whatever prints best" |
| What must be exact? | More details |
| Which nozzle? | Printer's default, or a size the requester needs (below) |
| By when? | Due by, and whether it's ASAP |
| Does it fit my printer? | The part's size and the printer's bed (§8, step 2) |

Starting rows for **Strengths**, all editable:

| Name | Shown under it | Suggested settings |
|---|---|---|
| Just for looks | Models, mockups, test fits | 0.2 mm layers, 2 walls, 10% infill |
| Normal | Most parts | 0.2 mm layers, 3 walls, 20% infill |
| Strong | Takes load or hits | 0.2 mm layers, 5 walls, 40% infill |

**Nozzle.** The requester doesn't know who will print it, so **Printer's default** means the default nozzle of whichever printer takes it. Someone who needs a certain size picks it. The sizes offered are those on printers that are taking prints now (the group's, and the print team's own); with none, the field isn't shown. A picked size is a requirement: it shows as a badge ("Needs 0.2 mm nozzle") on the request, in the queue and on To print, and only a printer with that size can be chosen for it (§4.2). It can't be changed while someone has a print of that part. If the last printer with that size goes away, a sent request keeps its badge, and a draft can't be sent until another is picked.

Anything typed in More details wins over the suggestion. Starting **Materials**: PLA, PETG, ABS, ASA, TPU (flexible), Nylon. Starting **Colors**: Black, White, Gray, Red, Blue.

### 3.3 Files

**Allowed.** STL, 3MF and STEP as part files; PNG, JPEG, WebP and PDF as extra files. Up to 50 MB a file, 5 files a part, 30 parts a request.

**Refused, with a reason on screen:**
- Sliced files (`.gcode`, `.bgcode`, `.gcode.3mf`): "This file is already sliced for one printer. Upload the 3MF, STL or STEP instead." Running someone else's G-code can also damage a printer.
- CAD program files (`.sldprt`, `.f3d`, `.ipt` and the like): "Export this as STEP, then upload that."

**Checking.** `AttachmentValidator` can't check these files: STEP and most STL files are recognized only as `application/octet-stream`, and 3MF only as a zip. So `PrintQueue::FileCheck` checks each type's own structure, on the server, before the file is kept:
- STL: a binary file's length must match its triangle count (84 + 50 × count). Test this before looking for text, as many binary files also start with the word "solid". Otherwise it must read as text STL.
- STEP: starts with `ISO-10303-21;`.
- 3MF: a zip whose listing holds a 3D model part and no G-code. Only the listing is read; nothing is unpacked.

**Uploading.** Ordinary form uploads, one request per file. The direct-upload endpoint keeps its 10 MB image-and-PDF limits. A server or proxy in front of the site must allow requests a little over 50 MB.

**Downloading.** Through the app (`PrintFilesController#show`), which checks on every download that the person may see the request. Always sent as an attachment with `application/octet-stream` and `nosniff`, never opened in the browser, never by a public storage link. The name says what it is: `camera-bracket-v2-x4-PETG.stl`. **Download all** on a request gives one zip.

**Versions.** Replacing a part's file adds version 2; version 1 stays in the list, marked "Old". What happens next depends on where the part is:

| The part is | Then |
|---|---|
| Not taken | Nothing else |
| Taken, not started | Whoever took it is told right away |
| Printing or printed | The form asks above Save: "Some are already printed from version 1. Print those again?" No (default) / Yes. They're told either way. |

Each print records the version it was started from. One made from an old version says so.

**Clearing old files.** 3D files are large, and backups carry them. A nightly job deletes the files of requests finished longer ago than **Keep files for** (12 months by default; blank keeps them). The request, its timeline and its file names stay. **Keep these files** on a request exempts it. Drafts untouched for 30 days are deleted, files included.

## 4. From queue to pickup

### 4.1 States

A **request** stores: `draft`, `open`, `changes_requested`, `done`, `declined`, `cancelled`. While it's open, what people see comes from its parts.

A **print** is one person's promise to print some number of one part:

```mermaid
stateDiagram-v2
  [*] --> taken: Take
  taken --> printing: Start
  printing --> printed: Printed
  taken --> printed: Printed
  printed --> ready: Dropped off
  printed --> collected: Handed over
  ready --> collected: Got it
  taken --> given_back: Give back
  printing --> given_back: Give back
  ready --> rejected: Problem
  collected --> rejected: Problem
```

**Still to print** = the part's quantity minus every print of it that isn't given back or rejected. Always computed, never stored. When nothing is left to print and every print is collected, the request is `done`.

| On screen | When |
|---|---|
| Waiting for someone to print it | Nothing taken |
| Being printed ("3 of 5 taken") | Something taken, not everything ready |
| Ready to pick up ("2 of 3") | At least one print waiting for pickup |
| Waiting for a new file | A part's design is being fixed (§4.5), and nothing else is left to take |
| Needs changes | Sent back to the requester |
| Done / Declined / Cancelled | |

Each request gets a short number ("#142") to write on the bag or a piece of tape, so parts on a shelf can be matched to their owner.

### 4.2 Taking

- **Take** on a request takes everything still to print. **Take some** lists the parts with a quantity each.
- It asks two things: **When will it be ready?** (Tonight, Tomorrow, This weekend, Pick a date), which the requester sees, and **Which printer?**, filled in with the person's own if they have one, and optional.
- When a part needs a certain nozzle, a printer must be chosen, and only printers with that size can be. Someone with no such printer to choose can't take that part, and is told why; they can still take the others. The rule is checked when it's saved, not only on the page.
- Taking locks the request, so two people can't take the same parts. The second is told "Someone just took this" and shown what's left.
- If the chosen printer already has a print going, the page says whose and when it's due. It doesn't block.

### 4.3 Printing

Each print shows one button, its next step: **Start**, then **Printed**, then **Dropped off**. Start can be skipped.

**Printed** asks **How many came out?** (all, by default). If fewer, the rest are either **I'll print them again** (they stay with this person) or **Put them back in the queue**. Under More details: grams used, and whose filament (The group's / My own).

**Dropped off** asks **Where?**, from **Pickup places**, a list the group manages. It starts with "Print shelf" and "Handed to them". The second carries a `handed_over` flag, so the print counts as collected and no pickup notice is sent.

"Printed" and "Dropped off" are separate because a part printed at someone's home isn't ready until it reaches the group. The requester is told it's ready only when they can pick it up. Pickups happen at the group's places; the app never asks for or shows anyone's home address, and a printer's owner is shown only to the print team.

### 4.4 When nothing happens

A daily job sends each of these once:

| What | Who hears |
|---|---|
| Due within 3 days and not fully taken | Print team |
| A print is a day past the date its taker gave | The person who took it: Printed, new date, or give it back |
| A print is 4 days past it | The print team's managers |
| Ready for 5 days, not picked up | Requester and followers |

A manager can **Put back in the queue** any print that hasn't been dropped off, and can drop off one that's printed. The person who had it is told. Prints ready for 14 days count as collected, so requests don't stay open forever.

### 4.5 Changes and problems

- **Ask for changes** (print team, comment required): "This wall is too thin to print." The request leaves the queue until the requester sends it again. Prints already taken carry on.
- **Editing** stays open to the requester until the request is done. Anyone holding a print of a changed part is told what changed. A quantity can't go below what's already taken.
- **Cancel** is open to the requester until everything is ready. Anyone with a print is told to stop.
- **Problem** (on a ready or collected print): how many, what's wrong, then **Print it again** or **I'll fix the design**. The first puts that many back in the queue with the note. The second does the same once a new file version is uploaded.

### 4.6 Timeline

As orders §3.10: `print_request_events`, written in the same transaction as each change, never edited or deleted, holding who, what, before and after, and any comment. Comments are part of it, and anyone who sees the request can add one. It's where the requester and the person printing talk.

## 5. Screens

All follow the screen standard and use its kit. Everything on screen says "3D" where a bare "Print" could be read as printing the page. Every button in §4 works one-handed on a phone.

Menu heading **3D Printing**: **3D print requests** (people who can ask), **To print** and **Printers** (print team). Filament report is a More item on Printers.

### 5.1 3D print requests (list)
Filter card: Search, Show (My requests / Open / Done / All; opens on My requests if the person has any, else Open), New request. Columns: number, name, requester, parts, due by, state.

### 5.2 To print
The print team's one screen, in two parts (three for managers).

- **Yours**: their prints with the next-step button, soonest date first. Tick several to move them on together (one plate, several requests).
- **With others** (managers only): everyone else's prints, so a manager can put one back or drop it off.
- **Waiting for someone**: requests with parts still to print. Do first at the top, then ASAP, then due date, then oldest. Each row shows name, what it's for, parts and quantities, material, color, and **Take**. Filters: material, and "Fits my printers" once sizes are read.

### 5.3 Request page
Header: name and number, who asked, the state in words, and who has it and when it's expected. Then what it's for; the parts, each with download, settings and progress; then the timeline and comment box. Job button for the viewer: Take (print team), Send again or Got it (requester). More: Edit, Duplicate, Follow, Do first, Ask for changes, Decline, Cancel request.

Duplicate makes a draft with the same parts and the current file versions. If the files have been cleared, it says to upload them again.

### 5.4 Printers
A person on the print team adds their own; managers add the group's. Name, whose it is (The group's, or a person), model, bed size (width, depth, height), nozzles, materials it can print, note, and **Taking prints: Yes / Not now**. Only the name is required. A printer has any number of **nozzles**, each with a size (mm) and a **type** (Stainless, Hardened, Brass: a list the group manages; may be blank). One is the **default**: the first added, until another is picked. Its page shows what's on it now and what it has printed.

### 5.5 Filament report
Managers and admins. Grams and number of prints by person, material and whose filament, between two dates. Prints and downloads as CSV. Prints with no grams entered are counted separately ("12 prints without a weight"), so the total isn't taken as complete.

### 5.6 Home
`PrintQueue::WaitingOn.new(person)` answers who is waiting on what, for To print, Home and the classic dashboard card alike.

| Who | To-do row | Button |
|---|---|---|
| Requester, sent back | One per request, with the comment | Update |
| Requester or follower, ready | One per request: "Ready: Print shelf" | Got it |
| Person with prints past their date | One summary row | Open To print |

Requests waiting for a taker are not a to-do for the whole print team: a job for everyone would sit on everyone's list. The print team gets a side block instead ("4 waiting for someone", **Open To print**). Everyone who can ask gets **Your 3D prints**, with their open requests and **New request**.

## 6. Notices

Email, the daily digest and phone push, through the seams orders uses. The site's choice (`prints_notices`) defaults to the daily digest, and each person can change theirs on the Notifications page. Nobody is told about their own action.

| When | Who | Right away for |
|---|---|---|
| New request, or sent again with parts left to take | Print team | People who chose "each time"; if needed within 3 days, everyone but Off |
| Taken, with the expected date | Requester, followers | "Each time" |
| Expected date changed, or given back | Requester, followers | "Each time" |
| **Ready to pick up**, and where | Requester, followers | Everyone but Off |
| Needs changes, declined | Requester, followers | Everyone but Off |
| New file version, edited, cancelled or declined | Whoever holds a print of it | Everyone but Off |
| An edit makes it needed within 3 days, with parts left to take | Print team | Everyone but Off |
| Problem reported | Whoever printed it | Everyone but Off |
| Comment | Requester, followers, whoever holds a print | "Each time" |
| The four reminders in §4.4 | As listed there | Everyone but Off |

"Start" and "Printed" send nothing: they show on the request, and Ready is the one that matters. Several parts dropped off together send one notice.

When the Slack feature is built ([slack-spec.md](slack-spec.md)), "New 3D print request" registers as a kind of post, so a group can send new requests to a channel.

## 7. Setup and data

### 7.1 Setup
A **3D Printing** button on the main Setup page, admins only.

| Setting | On screen | Default |
|---|---|---|
| `feature_print_queue` | The feature switch | off |
| `prints_team` | Who prints: one team, its members and those below | none |
| `prints_requesters` | Who can ask: teams and those below. Blank: everyone signed in, guardians too | blank |
| `prints_notices` | How people hear, unless they choose for themselves | daily digest |
| `prints_keep_files_months` | Keep files for | 12 |

Teams are stored by id, so renaming one doesn't cut people off. Until a print team is chosen only admins see the menu, and the pages say "Choose who prints first", with a link to Setup.

Managed lists, under the same Setup heading: Materials, Colors, Strengths (with layer height, walls, infill), Nozzle types, Pickup places (with `handed_over`).

The reminder days, 14-day close and file limits are constants. They become settings if a group turns out to need different ones.

### 7.2 Tables

| Table | Columns |
|---|---|
| `print_requests` | `number` (unique, from a sequence), `requested_by_id`, `title` (blank takes the first part's name), `purpose`, `needed_by`, `asap`, `status`, `do_first`, `keep_files`, `submitted_at`, `finished_at`, `files_cleared_at` |
| `print_request_followers` | `print_request_id`, `person_id` |
| `print_parts` | `print_request_id`, `position`, `name`, `quantity`, `url`, `print_material_id`, `print_color_id`, `print_strength_id`, `nozzle_size` (mm; blank: the printer's default), `units`, `orientation`, `supports`, `layer_height`, `walls`, `infill_percent`, `must_fit`, `finishing`, `note` |
| `print_files` | `print_part_id`, `kind` (`model`, `extra`), `version`, `filename`, `byte_size`, `uploaded_by_id`, `size_x`, `size_y`, `size_z` (mm; blank until read); one attached file |
| `print_jobs` (a "print" on screen) | `print_part_id`, `person_id`, `printer_id`, `print_file_id` (set at Start), `quantity`, `status`, `expected_on`, `pickup_place_id`, `grams`, `filament_owner`, `note`, and a time for each step |
| `printers` | `name`, `owner_id` (blank: the group's), `model`, `bed_x`, `bed_y`, `bed_z`, `taking_prints`, `active`, `note` |
| `printer_nozzles` | `printer_id`, `size`, `print_nozzle_type_id`, `default` (one per printer) |
| `printer_materials` | `printer_id`, `print_material_id` |
| `print_materials`, `print_colors`, `print_strengths`, `print_nozzle_types`, `print_pickup_places` | Managed-list columns, plus those named above |
| `print_request_events` | As `order_request_events`, with `print_part_id` and `print_job_id` |

Classes live under `PrintQueue::` (`Access`, `WaitingOn`, `Config`, `FileCheck`, `Digest`) with `PrintNotices` beside `OrderNotices`. The code follows the shape of orders but doesn't call it, so either works without the other. All models use `has_paper_trail` with `AuditLog`. People columns register with `GatherPack::PersonMerge`.

### 7.3 Hooks

- Targets: `print_requests`, `print_jobs`, `printers`.
- Events: `print_requests - submitted`, `print_requests - done`, `print_requests - declined`, `print_jobs - taken`, `print_jobs - ready`, `print_jobs - problem`.
- Not hooked: parts and files (they change with their request), events (they repeat the above), followers, and the managed lists.

## 8. Build order

1. **The queue.** `feature/print-queue`: everything above except part sizes. Depends on `feature/extension-registries`, `feature/recurring-routes-seams`, `feature/settings-inputs`, `feature/screen-kit` and `feature/managed-lists`; uses digests and person merge when present. `feature/my-gatherpack-print-queue` adds Home, and the phone topic goes in `feature/phone-notifications-connectors`.
2. **Part sizes.** A background job reads each STL and 3MF file's outer size, within limits on time, memory and unpacked size. The part then shows "142 × 88 × 30 mm", the queue shows "Fits: …", and a part whose longest side is under 5 mm asks the requester "Is this file in inches?". STEP files show "Size not read". A failed read never blocks a request.
3. **3D preview.** A viewer on the request page for STL and 3MF, from a library kept in the app and loaded only when asked for.
4. **Connected apps.** `feature/mcp-print-queue`: list, read and create requests, take a print, move it on. Same rules as the pages. Files are added on the site, so a request made this way stays a draft until each part has a file or link.

Each step is usable without the ones after it. Upstream files touched: the classic dashboard view (one `render`), `db/schema.rb`, and `Gemfile`, where `rubyzip` becomes a direct dependency (today it comes only with the test browser driver).

## 9. Sample data and tests

**Sample data** (`fork/sample_data/features/print_queue.rb`, Northwind): a print team with adults and students; the group's printer and three personal ones, one not taking prints; requests in every state, including one shared by two people, one with a second file version after printing started, one with a failed print, one overdue, one waiting for pickup, one sent back and one with a problem. Small real STL, 3MF and STEP files.

**Tests**
- Access: each row of §2 for pages, downloads and Download all; a guardian gets nothing; no print team chosen; someone who leaves the team loses access and their unstarted prints return.
- Taking: two people at once can't take more than is left; part quantities; giving back; put back by a manager.
- States: each move and each refusal; still-to-print after failures, problems and quantity edits; done only when everything is collected; 14-day close.
- Files: each allowed type; a binary STL starting with "solid"; a renamed file of another type; a zip that isn't 3MF; a sliced 3MF; too large; headers and name on download; an old version is marked; clearing keeps the record and respects Keep these files.
- Notices: each row of §6 reaches the right people under each choice, once, and never the person who acted.
- Home: each row for the right person only; the number of queries doesn't grow with the number of requests.
- System, phone-sized: ask with two files; take, print, drop off, got it; report a problem and reprint.
