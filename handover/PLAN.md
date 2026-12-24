# What to build

## Shipped
- 1.84.0 (129): round 1 (Overview, Accounts, one row, one month picker, footers, readable charts, the N list). Full build passed.
- 1.85.0 (130): round 2, the entry form (`YueJi/EntryFormViews.swift`), entry details (N4), receipt split (N5), soft primary buttons. Full build passed.

- 1.86.0 (131): headlines on the tool pages; round 3 (Friends, settling); round 4 (Monthly review, Year in review, Savings goals, Money health, Reimbursements, Bills, the Ledger's days). Full build passed.
- 1.87.0 (132): charts let the page scroll, a friend's spending page, returning money to a friend. See the end of NOTES.md for its full build.

## Next: 1.88.0 (133)
- FIRST: look at the full build of 1.87.0; if it failed, fix that before anything else.
- Backup page: long explanations still in white rows (AutoBackup.swift; text layout only, never its logic).
- Empty states built from the month's moon. Challenges. The notice page (TNGViews.swift) still has the old "TextField(MYR)" look, and so does the net settlement of a notice (`NoticeNetSettlementView`).
- Leaving the settle sheet halfway, opened by a swipe, has not been recorded. The Ledger's day jump was made to stop higher after its recording; look at it once more (`motion testMotion`, sheet m_ledgerDay).
- Widgets and the Live Activity in the same look; the lane has no pictures of widgets, so change little.
- Malay and Chinese on the new pages (nobody has looked at pictures of them); performance. Festival card: small caps of snow. Optional: income kinds as tiles.
