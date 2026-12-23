# What to build

## Shipped
- 1.84.0 (129): round 1 (Overview, Accounts, one row, one month picker, footers, readable charts, the N list). Full build passed.
- 1.85.0 (130): round 2, the entry form (`YueJi/EntryFormViews.swift`), entry details (N4), receipt split (N5), soft primary buttons. Full build passed.

## Candidate: 1.86.0 (131), this branch. See the end of NOTES.md for what has passed.
- Headline on the page for Net worth, Month-end forecast, Tax relief, Car costs, Debt payoff, Upcoming bills.
- Round 3: Friends (largest first, "Owes you / You owe", swipe to settle), a friend's page, settling with everything ticked and the amount first, review, settlement details, split history.
- Round 4: Monthly review, Year in review (only months that say something), Savings goals, Money health, Reimbursements, Bills & subscriptions, the AI engine rows, a tappable day strip in the Ledger.

## Next: 1.87.0 (132)
- Settings and the backup page: long explanations still in white rows (AutoBackup.swift; text layout only, never its logic).
- Empty states built from the month's moon. Challenges. A friend's spending overview (`FriendSpendingView`) and `RefundFriendPaymentView` still have the old form look; so does "TextField(MYR)" on the notice page.
- Record in `motion`: settling in a REAL ledger to the end (the sample is read-only), and leaving the settle sheet opened by a swipe.
- Widgets and the Live Activity in the same look; the lane has no pictures of widgets, so change little.
- Accessibility sizes, Malay and Chinese on the new pages; performance. Festival card: small caps of snow. Optional: income kinds as tiles.
