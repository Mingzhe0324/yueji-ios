# What to build

## Shipped
- 1.84.0 (129): round 1 (Overview, Accounts, one row, one month picker, footers, readable charts, the N list). Full build passed.
- 1.85.0 (130): round 2, the entry form (`YueJi/EntryFormViews.swift`), entry details (N4), receipt split (N5), soft primary buttons. Full build passed.

- 1.86.0 (131): headlines on the tool pages; round 3 (Friends, settling); round 4 (Monthly review, Year in review, Savings goals, Money health, Reimbursements, Bills, the Ledger's days). Full build passed.
- 1.87.0 (132): charts let the page scroll, a friend's spending page, returning money to a friend. See the end of NOTES.md for its full build.
- 1.88.0 (133): bank notices (headline, purpose tiles, order), review list, net settlement, Backup page, Challenges, income kinds as tiles, empty states, "RM" everywhere. Full build passed.
- 1.89.0 (134): splitting in the main entry form (friend chips, shares beside names), Add account (balance on the page, bank tiles), shopping total, import screenshot fields. See the end of NOTES.md for its full build.

## Next: 1.90.0 (135)
- FIRST: look at the full build of 1.89.0; if it failed, fix that before anything else.
- "What is this transaction?" (FinancialNoticeReviewView) still has a 12-line menu: tiles for the common answers, like `IncomingPurposeGrid`.
- Automatic recording and Notifications pages are wordy; warranties say "611 days left"; the footer under a split ("Shares and repayments use MYR...") is hard to read.
- Leaving the settle sheet halfway and the Ledger's day jump have not been recorded again. The new tiles and chips have not been recorded in motion.
- Widgets and the Live Activity: the lane has no pictures of widgets, so change little. Festival card: small caps of snow.
- Never put a `LazyVGrid` holding a `GeometryReader` in a list row: the Challenges page crashed that way (NOTES, 02:06).
