# What to build

## Shipped
- 1.84.0 (129): round 1 (Overview, Accounts, one row, one month picker, footers, readable charts, the N list). Full build passed.
- 1.85.0 (130): round 2, the entry form (`YueJi/EntryFormViews.swift`), entry details (N4), receipt split (N5), soft primary buttons. See NOTES.md for its full build.

## Next: 1.86.0 (131), in this branch, version already set
Done: headline on the page for Net worth, Month-end forecast, Tax relief, Car costs, Debt payoff, Upcoming bills (`PageHeadline`, MonthMoon.swift); whole amounts, taller charts
(`ChartHeight`) and stacked readouts at accessibility sizes. Add a round below, then check and ship. Left over from round 2, all optional: income kinds as tiles; the shake and the keyboard on a
real phone were compiled and tested by the UI tests, but nobody has looked at them in a recording (make a `motion` step for New entry);
`TextField("MYR")` in Settle, Repayment, Import screenshot and the notice page still look like the old form.

## Round 3: Friends. Who owes what at a glance, settling in one tap, clearer split screens (N15).
## Round 4: Insights, year in review, the other tool pages.
## Round 5: Savings, Challenges, Money health, Settings, empty states built from the month's moon.
## Round 6: widgets and the Live Activity in the same look (the moon, thin meters). ## Round 7: accessibility sizes, Malay and Chinese, performance, a tappable day strip in the Ledger.
Idea for the festival card: small caps of snow.

Docs: `docs/apple-native-design.md` is up to date with 1.85.0; keep it so.
