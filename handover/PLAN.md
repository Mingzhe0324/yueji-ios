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
  exchange rates page, "What's new", one-tap answers to bank notices. Full build passed.
- 1.91.0 (136): the waiting entry on the Overview, round buttons on a payment, Split as a page of its own, faces under receipt items, friends as faces in the forms,
  a guide in pictures, messages that say what happened, 28 shorter explanations. Shipped 24 Dec 07:06 UTC (4db7482); its full build ends about 08:05.

## 1.92.0 (137): on the laptop (branch laptop/next), comes here after its next test round
- "Paid from" and "Goes into": the accounts as logos to tap; a known shop brings the account it was paid from last time.
- Income, a friend's repayment and settling with a friend are one page each. The settle page shows the amount, the account, the date, the button and what it covers.
- A bank notice that is plainly a repayment is recorded without the extra page. The saved message offers "Split" after a meal, an outing or shopping.
- The category as tiles in bills and receipts; closer cards in the forms, so the shop field shows above the number pad; 24 more explanations in short words.
- Left: does the menu with the kinds of entry open every time (`motion testTypeMenu`, claude/design-preview 03794c7)? Then pictures, walkthrough, forms and unit tests on the final files.

## Later
- The new-entry form takes about 1.6 s to appear in the simulator (transfer form 0.2 s): find out why (`profile testOpenForm 45`) and make it quick.
- Widgets and the Live Activity: the lane has no pictures of widgets, so change little.
- Never put a `LazyVGrid` holding a `GeometryReader` in a list row: the Challenges page crashed that way (NOTES, 02:06).
