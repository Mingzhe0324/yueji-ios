# What to build

## Shipped
- 1.84.0 (129): round 1 (Overview, Accounts, one row, one month picker, footers, readable charts, the N list). Full build passed.
- 1.85.0 (130): round 2, the entry form (`YueJi/EntryFormViews.swift`), entry details (N4), receipt split (N5), soft primary buttons. Full build passed.

- 1.86.0 (131): headlines on the tool pages; round 3 (Friends, settling); round 4 (Monthly review, Year in review, Savings goals, Money health, Reimbursements, Bills, the Ledger's days). Full build passed.
- 1.87.0 (132): charts let the page scroll, a friend's spending page, returning money to a friend. See the end of NOTES.md for its full build.
- 1.88.0 (133): bank notices (headline, purpose tiles, order), review list, net settlement, Backup page, Challenges, income kinds as tiles, empty states, "RM" everywhere. Full build passed.
- 1.89.0 (134): splitting in the main entry form (friend chips, shares beside names), Add account (balance on the page, bank tiles), shopping total, import screenshot fields. See the end of NOTES.md for its full build.

The owner's newest wish, above everything else: **keep the look and the name; make the screens there are easier, quicker and more satisfying to use.**
A change goes in only if it saves a tap, makes something easier to read, or shows clearly what just happened.

## 1.90.0 (135): this branch, being tested in the laptop's lane
Contents: Ledger summary with a day strip that follows the finger; accounts page with the latest movements; transfers that fill themselves in and can be turned round;
Settle beside every open friend; warranties in months and years; exchange rates page; About page with "What's new"; one-tap answers to bank notices and a ranked refund
list; + is a plain button again (iOS 26 ignored the tap on a menu with a primary action); a failed full build now names its reason.
Unit tests and forms pass; tapping Settle was fixed after them (93095d1) and checked by a recording. Left: the walkthrough on these exact files, then ship.
The full build of 1.89.0 FAILED at "Build and test" without a failing test or a compiler error; its walkthrough had finished. The likely cause is the build machine. Not proven.
Watch the full build of 1.90.0; if it fails too, read the annotation "No test case named" on the run before doing anything else.

## 1.91.0 (136): comes into this branch once 1.90.0 has shipped
- The entry that waits for an answer is on the Overview itself, one tap from its question.
- A payment's page: Split, Refund, Claim back and Repeat as round buttons; the same in the menu of a long press. "Split" opens a page of its own.
- Faces under each receipt item; tap to give an item to somebody.
- The guide is a list of things you may want to do, each a few steps with a picture (`GuideViews.swift`, `GuideScenes.swift`).
- A full moon with a tick when nothing is left to do; long explanations in short words; shops offered for the amount typed.
- Still to do: `WhatsNew.latest`, language templates, parity list, docs, version numbers, all tests, pictures in light, dark and large text.
- The new-entry form takes about 1.6 s to appear in the simulator (transfer form 0.2 s): find out why (`profile testOpenForm 45`) and make it quick.

## Later
- Quiet grey arrows on rows that open and close; friends as faces on the repayment page; bank notification setup and Bills in shorter words; record the settle sheet's motion.
- Widgets and the Live Activity: the lane has no pictures of widgets, so change little.
- Never put a `LazyVGrid` holding a `GeometryReader` in a list row: the Challenges page crashed that way (NOTES, 02:06).
