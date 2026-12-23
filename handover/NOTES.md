# YueJi 24-hour design run
- Started 2026-12-23 22:39 (+0800), ends 2026-12-24 22:39 (+0800).
- Work branch: claude/design-work; ships to ios-money-parking.
- Baseline 1.83.0 (128) = e1cd0f1 (CI green, run 274).
- Rule for every change: must make the app easier to read/use, not only prettier.
- Pace pushes >= ~65 min apart so each batch gets its own finished build (a push cancels a running build).

## Rounds
(see below, newest last)

## Flaws seen in the 1.83.0 walkthrough (56 screens, looked at 23:25 on Dec 23)
W1 Footers and section headers are 17 pt everywhere -> pages feel wordy. Find the shared cause (font override?) and make footers footnote size.
W2 Blue names / pale blue captions in list buttons: Debt payoff debts, Net worth assets+debts, Warranties, Transfers. -> Color.primary/secondary
W3 Month pickers: three looks (Overview round buttons; card with blue chevrons in Monthly review, BUDI95, Budget savings). -> one look
W4 Car costs chart: one month = one giant orange block. -> always six months, thin bars, legend only for kinds that exist
W5 Parking without sign-in: "Sign in first", no button, white page. -> explain + button, page colour
W6 Challenges: calendar without weekday letters; "0 days in a row" as headline; bar 15 of 8
W7 Budget savings: 11 rows "No budget". -> only months with a budget, small chart
W8 Duplicate review: empty state in the middle chops the cards' corners
W9 Label gaps: "On device" badge, Net worth up/down, Money health, Investments steps, Shopping list shops, Settings "Cloud is not enabled"
W10 Investments dark card: "List" segment is black on navy (unreadable) -> force dark scheme on the card
W11 Accounts: cards narrower than rows, chevron outside, total is small, grey footnote rows look disabled
W12 Forecast: "Upcoming bills RM 0.00" red, "Expected income RM 0.00" green -> zero is neutral
W13 Settings: Account security / AI features have bare symbols, others icon tiles
W14 White pages: Scan to pay me, Parking (not signed in) -> page colour
W15 Title cut: "Import transaction scr..." -> shorter title
W16 Getting started: current page dot is white on light grey (invisible)
W17 Sheets: some close with an X, others "Cancel" text (Add account) ; Scan to pay me has Edit/Done text
W18 Receipt split / Import screenshots: the action (Scan receipt) sits under AI settings text -> action first
W19 Explanations in rows (caption text in a white card) vs footers: Notifications, Manage categories, Savings goals, Currencies, Add account
W20 Record income amount is small; should match New entry
W21 Reimbursements: empty 0% bar when nothing is outstanding

## Rounds
### Round 1 (r2d-r2j), walkthrough of 26ed215 (sheets m/v1-v11.jpg, 56 screens, all passed)
Still to fix (seen in the pictures):
- N1 New entry: an empty row under Name / description (idle AI row). -> round 2 form.
- N2 Record income: icon touches "Salary"; amount row unlike New entry's (W20). -> round 2.
- N3 Insights "Where it went": rows in app order, not largest first.
- N4 Entry details: "Not entered" rows, centred red amount. -> round 4.
- N5 Receipt split: AI settings above the action (W18).
- N6 Import screenshots, Bills & subscriptions switch, Savings goals, Notifications, AI features, Manage categories, Currencies, Backups, About, Add account: explanations sit in white rows (W19) -> footers.
- N7 Reimbursements: empty bar and zero rows (W21).
- N8 Bills & subscriptions sheet has no X.
- N9 BUDI95 fill-ups and forecast readouts use long dates.
- N10 Monthly review: "None the month before" in orange on every row -> grey.
- N11 Month switcher in its own section leaves a 50 pt gap before the first card (BUDI95, Monthly review).
- N12 Debt row "3.2% · RM 750.00 a…" cut; Warranties name and date cut.
- N13 Investments "Get started" is a pill inside a row with a chevron.
- N14 Tax relief "Add all" amount pale blue.
- N15 Friend balance: "I owe them RM 0.00" and the net repeated.
- N16 Tax relief suggestion dates "12 Dec 2026".

## Log (newest last, UTC)
- 15:24 lane build 26ed215: BUILD OK, walkthrough passed (56 screens), 662 of 663 unit tests (one test point sat on a joint of the moon's outline; test corrected).
- 15:58 lane build f456ccd (all fixes so far): BUILD OK, no warnings; pictures of Overview, Ledger, Friends, Year, Category in light, dark and accessibility size look right. Unit tests and motion sheets still running.
  Seen: "Shared expen..." cut at accessibility size; tall gap above Outstanding / Settled in Friends; "28 expenses" sits close under the headline.
- 16:01 lane build f456ccd: all unit tests pass (the moon test too).
- 16:05 cloud test run: cloning, pip, checks.sh and `gh` work; pushing is refused (403) until the owner gives the Claude GitHub App access to the repository. The owner knows.
- 16:08 lane build f456ccd: 18 motion sheets made (every tap found its target). Not looked at yet.
- 16:20 Accounts redesign (PLAN part A) written into the app: `YueJi/AccountCards.swift` (in the project), new `BankAccountsPage`, account page, balance correction, account form footers,
  `eachBankMovement` / `correctBankBalance` in IncomeBudget.swift. Syntax is clean; **not compiled yet**, unit tests for it not written yet.
