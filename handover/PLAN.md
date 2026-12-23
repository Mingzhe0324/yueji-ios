# What to build

## Round 1 -> 1.84.0 (129): in progress
Done and compiled (picture lane, commit f456ccd): the month's moon and headline on Overview, the category ribbon, the Today card, the light on the
root pages, one month and year picker, short dates, footnote footers, X on every sheet, readable charts, Tools / Car costs / Challenges / Budget savings and others.
The walkthrough passed on the version before the last fixes.

Left in round 1, in this order:
### A. Accounts redesign
`draft/AccountCards.swift` is a first draft (not in the project, never compiled): `CardTone`, `BankCardLook`, `BankIdentity`, `BankMark`, `BankCardSurface`, `AccountSummary`,
`Ledger.accountSummary`, `BankHistory`, `HideAmountsButton`, `BalanceChange`, `AccountsHeader`, `AccountCard`, `AccountHeroCard`, `AccountBalanceChart`.
It becomes `YueJi/AccountCards.swift` (ids ...26 and ...27) and needs these edits:
- `IncomeBudget.swift`, at `bankBalance`:
      /// The record behind a change to an account's balance.
      enum BankRecord: Hashable { case transfer(String), expense(String), income(String), receipt(String), refund(expense: String, refund: String) }
      func eachBankMovement(_ account: BankAccount, since: Date? = nil, _ visit: (Date, Int, BankRecord) -> Void)
      func bankBalance(_ account: BankAccount) -> Int { var total = account.openingCents; eachBankMovement(account) { _, cents, _ in total += cents }; return total }
  with exactly the conditions `bankBalance` has today (start = since ?? account.openingDate). The balance itself must not change by a cent.
- `ElegantStyle.swift`: `QuickActionButton` gains `var identifier: String? = nil` between `tint` and `action`, put on the inner Button only when set.
  `MonthMoon.swift`: `HeroAmount` gains `var unit: Color = .secondary` after `size`. `DashboardViews.swift`: `eyeButton` becomes `HideAmountsButton()`.
- `BankAccountViews.swift`: remove `BankWalletCard`, `BankBreathingBackground`, `BankCardPressStyle`. Split into `BankAccountsView` (`NavigationStack { BankAccountsPage() }`)
  and `BankAccountsPage`; the pages that push it (SettingsViews.swift, TNGViews.swift) use `BankAccountsPage()`, because a NavigationStack inside a pushed page draws two bars.
  - The page: an empty state only when there are no accounts. Otherwise one big total with this month's change and a share bar, Transfer beside it (not with a single account);
    then one short card per account in the bank's own colours (`Button` + `navigationDestination(item:)`, `ElegantPressStyle`, zoom source with 22 pt corners, 5 pt row insets,
    accessibility label "name, amount", move actions and `.onMove` kept); figures from a `DerivedCache` ("accounts.summary").
  - Rows "Transfers / top-ups" (`bankAccount.transfers`) and "Review automatic entry accounts" with its count (hidden at zero). Toolbar as now (`bankAccount.tools`, `bankAccount.add`).
  - The account page: title "Account details" inline, `.underInlineTitle()`, `AccountHeroCard`, quick actions Transfer, Interest (`bankAccount.interest`), Statement
    (`bankAccount.statement`), Correct balance; a "Last 90 days" chart; "Needs review"; Activity, newest first, as `RecordRow`s with the balance after each (30, then Show all) and an
    opening-balance row at the end; a footer saying how many earlier entries are part of the opening balance; Delete account (`bankAccount.delete`); a pencil in the toolbar edits.
    Tapping an entry opens it: transfers as a sheet, the rest through `navigationDestination(item: BankRecord)` (ExpenseDetailView, RefundsView, IncomeDetailView, TNGIncomingView, TNGNoticeView).
  - Correct balance: asks for the balance now, shows the difference, adds the difference to `openingCents`; the records stay as they are.
  - Transfer form: "Add an account" opens `BankAccountEditor` as a sheet.
- Unit tests in `YueJiTests/DesignTests.swift`: text on every card colour at least 4.5:1 at both ends, chart line at least 3:1, balance == summary == end of history, running balances, earlier entries, daily balances.
- Compile in a lane with `units`, pictures of Accounts and one account (light, dark, accessibility size, amounts hidden), and `forms` plus `walk`.

### B. Quick flaws seen in the pictures (N numbers refer to NOTES.md)
N3 Insights "Where it went" rows largest first. N6 explanations in white rows become footers. N7 Reimbursements empty bar and zero rows. N8 Bills & subscriptions sheet needs an X.
N9 long dates in BUDI95 fill-ups and the forecast. N10 "None the month before" grey, not orange. N11 the 50 pt gap under the month picker (BUDI95, Monthly review). N12 cut text in Debt payoff
and Warranties rows. N13 Investments "Get started" pill inside a row. N14 Tax relief "Add all" amount pale blue. N15 Friend balance repeats rows. N16 Tax relief suggestion dates.
Also: at accessibility sizes the title "Shared expenses" is cut ("Shared expen..."), and Friends has a tall empty space above the Outstanding / Settled switch.

### C. Ship 1.84.0 (README part 4). Tell the owner that snow now falls behind the figures.

## Round 2 -> 1.85.0 (130): the New entry form
Goal: adding an expense takes fewer taps and the amount is the hero. New file `YueJi/EntryFormViews.swift` (ids 28, 29).
- `EntryTypeMenu(selection:)`: a capsule opening a Menu in three groups; `ManualEntryTypeSection` (SettlementViews.swift, used by 6 forms) becomes a page row that holds it.
- `EntryAmountRow`: small grey unit and the caller's own `TextField` (keep id `transaction.amount`), base size 52 (at most 68), size `min(base, 300 / (0.6 x characters))`.
  `EntryCurrencyMenu`: a clear Menu over the unit; disabled for screenshot imports and refunded entries.
- `ChoiceTiles(label:choices:selection:identifier:pick:)`, also for income kinds: 46 pt `IslandIconTile`s, one row when all fit, otherwise scrolling. `CategoryChoices.ordered(names, uses:, others:, room: 6)`.
  Tiles replace the category row except at accessibility sizes; then `TransactionFormTests.verifyFirstAddItem` taps id `transaction.category.tile` with label "Food" (use `reveal(..., above: true)`).
- `MerchantSuggestions` (cached): up to three chips while typing. The category is suggested at once in a blank new entry until one is picked by hand; `restoreDraft` sets `manualCategory = category != suggestion`.
- `AIClassificationRow` only when AI categories are on, with no height when idle (it is the empty row in New entry). AI's "其他" never replaces a known category.
  The remember switch only when it is useful, worded "Use Food for Sushi King next time".
- The keyboard bar keeps "Done" on the right and gains "Save RM 12.50" on the left. A checkmark with an empty amount shakes and focuses the amount. The amount takes the focus after about 350 ms in a blank new
  entry (not for drafts, the guide or VoiceOver). Usual payments as chips under the tiles. Merchant and note with icons. A second card for account, date, remember, exclude.
- The same header in Record income, Lend money, receipts and transfers. Refunded and settled entries keep their locks. Run `forms` in a lane before anything else.

## Round 3: Friends. Who owes what at a glance, settling in one tap, clearer split screens (N15).
## Round 4: Insights, year in review, entry details (N4: no "Not entered" rows, amount in ink), tool pages, receipt split (N5: the action first).
## Round 5: Savings, Challenges, Money health, Settings, empty states built from the month's moon. `LedgerPrimaryActionStyle` (blue fill, ElegantStyle.swift) becomes the soft wash.
## Round 6: widgets and the Live Activity in the same look (the moon, thin meters). ## Round 7: accessibility sizes, Malay and Chinese, performance, a tappable day strip in the Ledger.
Idea for the festival card: small caps of snow.

Docs to bring up to date with the first ship: `docs/apple-native-design.md` (still says glass month arrows, `GlassIconButton`, glass eye button, donut on Overview, zoom transitions off, three glows on the page).
