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

- 1.90.0 (135): Ledger summary with a day strip, accounts page with the latest movements, transfers that fill themselves in, Settle beside every open friend,
  exchange rates page, "What's new", one-tap answers to bank notices. Shipped 24 Dec 05:58 UTC (a656fca); full build run 51522311623: read its result (it re-tests the failure of 1.89.0;
  if it fails too, read the annotation "No test case named" on the run before doing anything else).

## 1.91.0 (136): this branch, being tested in the laptop's lanes
- The entry that waits for an answer is on the Overview itself, one tap from its question.
- A payment's page: Split, Refund, Claim back and Repeat as round buttons; the same in the menu of a long press. "Split" opens a page of its own.
- Faces under each receipt item; friends as faces in the repayment, settling and lending forms; tap one instead of typing a name.
- The guide is a list of things you may want to do, each a few steps with a picture (`GuideViews.swift`, `GuideScenes.swift`).
- After saving, the message says what happened ("All settled with Amy"); a settlement entered by hand is no longer announced as "1 new record".
- 28 long explanations in short words; bill form in the look of the entry form; letters no longer cut off at the corner of a list section.
- Compiled, pictures good, recordings of the guide and of settling good. Left: walkthrough, forms and unit tests on the final files, then ship (not before 07:05 UTC).

## 1.92.0 (137): on the laptop only (branch laptop/next), comes here once 1.91.0 has shipped
- "Paid from" and "Goes into": the accounts as logos to tap; a known shop brings the account it was paid from last time.
- Income from + is one page; the category as tiles in bills and receipts; the saved message offers "Split" after a meal, an outing or shopping.
- Settle and Split look the same; 24 more explanations in short words; quiet grey arrows on rows that open.

## Later
- The new-entry form takes about 1.6 s to appear in the simulator (transfer form 0.2 s): find out why (`profile testOpenForm 45`) and make it quick.
- Widgets and the Live Activity: the lane has no pictures of widgets, so change little.
- Never put a `LazyVGrid` holding a `GeometryReader` in a list row: the Challenges page crashed that way (NOTES, 02:06).
