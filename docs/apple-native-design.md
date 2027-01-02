# Apple-native design

YueJi is designed to look and behave like an app Apple made. Every screen uses Apple's own
components with their default appearance and motion — grouped lists, navigation stacks,
Liquid Glass bars and buttons, sheets, menus, context menus, `Gauge`, `ProgressView`,
Swift Charts, `ContentUnavailableView` — in Apple's system colours, so the app matches
iOS 26/27 exactly in light and dark mode and picks up the system's own refinements
(iOS 27 keeps Liquid Glass and tunes its readability and opacity). The earlier custom
themes (the cartoon "Moon Island" companion and the "moonlit" summary cards) were
retired; every screen, action and ledger behaviour is unchanged.

The original native design is described in `application-native-style.md`; this page
records the current rules. The reference is Apple's "iOS and iPadOS 27 UI Kit" (Figma,
Apple Design Resources), page "Examples": Tab Bar 12740:24076, Toolbars - Top
12740:23996, List 12740:24202, Sheets (Modals) 12740:24097, Home Screen 12740:35189.

## Matching the iOS 27 UI kit

- Navigation: large titles (34 pt bold) with a subtitle line on iOS 26+ (`yuejiSubtitle`):
  Overview shows today's date, Ledger the selected month, Recurring the active count,
  Friends how many people are still to settle up. Toolbar buttons are system glass
  circles and capsules; content fades under the bar with the soft scroll-edge effect.
- Lists: inset grouped on #F2F2F7 with white sections (26 pt corners), 52 pt rows,
  inset separators, secondary detail text and grey chevrons, as the system draws them.
- Sheets: grabber, a glass ✕ for cancel/close and a checkmark for save/done/apply in
  the toolbar (prominent glass in the tint), titles in the centre. Text titles remain
  the buttons' accessibility labels ("Cancel", "Save" …), which VoiceOver reads and
  the UI tests use.
- Tab bar: the system Liquid Glass tab bar. (The kit's optional detached search tab
  is not used: search stays inside Ledger.)

## Following the iOS 27 Builder kit

The main screens also combine three frames of the community "iOS 27 Builder" kit (Figma
file `pgyaa5ChobtGlxAR3HULeq`): the native components page "1. Native Components"
(15:0), the Messages screens of "4. Free iOS Templates" (4308:2030: Inbox 6934:1496,
Swipe Actions 6934:1965, Filters 6934:2279, Contact Details 6940:2363) and the Mobile
Banking preview of "5. Free iOS UI Kits" (4226:1879, image 5185:6401). Every control is
still the system's own; only layout and emphasis follow the kit. A second pass on the
Mobile Banking preview (the same page in the copy `DDbIyPwGUmCBHv2MuiFc1g`) brought in
its lit page, bold section headings, tinted card icons and the expenses card.

- Mobile Banking's page: the tabs' root lists (Overview, Recurring, Friends, Settings) use
  `yuejiDashboardSurface`, the grouped list over `AmbientGlowBackdrop`: the system grouped
  background lit by three soft radial glows, rose at the top trailing corner, green on the
  leading side and amber lower down. They are stronger in dark mode, where the page is
  black and the cards #1C1C1E as in the kit. Reduce Transparency and Increase Contrast
  keep the plain background; deeper pages and sheets stay plain.
- Headers on the page, like Mobile Banking's balance: Overview, Ledger and Friends open
  with an uppercase caption, the amount in large type (Overview at 44 pt, scaled with
  Dynamic Type) and a line of context, on the page background rather than in a card. The
  figure is `HeroAmount`: the currency and the sen are smaller than the ringgit. Only a
  lack of width may shrink it. The eye that hides amounts (`HideAmountsButton`) is a plain
  symbol beside the caption, the same on every page that has it. Tool pages use
  `PageHeadline` for the same thing: Net worth, forecast, Tax relief, Car costs. Accounts, Monthly
  review, Upcoming bills, Fuel subsidy, Budget savings and Year in review open the same way.
- Quick actions (`QuickActionButton` in a `QuickActionBar`): round, flat, softly tinted
  buttons with a caption. Overview: Scan receipt, Automation, Budget, Savings. A friend's
  page: Settle, Remind, My QR, Statement, and only those that apply. An account's page: Transfer, Interest, Statement,
  Correct balance. At accessibility sizes each takes a line of its own.
- Section headings as Mobile Banking's "Cards" and "Other" (`DashboardSectionHeader`):
  bold Title 3 in the label colour with a quiet secondary action at the trailing edge.
  Overview: Budget › Edit (with a budget), Recent entries › View all (opens Ledger on the
  same month), Travel books › View all (with trips), Savings goals › View all (with more
  than one goal), Spending trend › Compare (Monthly comparison). Friends heads its
  tools Split tools. Settings keeps the system's small headers.
- Card rows as Mobile Banking's cards: `IslandIconTile` draws the symbol in the category's
  colour on a rounded-square tile tinted with it (stronger on dark cards and with Increase
  Contrast), then the name, a secondary line and the amount. Travel books and Savings
  goals each show one such row (the current trip, the goal being saved for).
- Ledger as the Messages inbox: plain edge-to-edge rows on the system background
  (`yuejiPlainListSurface`), tinted category icons, day headers. Filters live in a glass
  menu at the top left (category and source pickers with checkmarks, Amount & more
  filters, Clear filters), with chips for the filters in use. Swiping a payment shows
  Edit (indigo) and Delete (red), like Messages' round swipe actions.
- Contact-details pages: a friend's page and Settings centre the avatar or app icon with
  the name beneath; entry details show the category icon at 72 pt.
- Charts as the kit draws them: "Where it went" is Mobile Banking's expenses card:
  Spending, the month's dates (to today in the current month), the amount in bold Title
  type (masked with the eye) beside a donut (`SpendingDonutChart`, a thick ring with one
  rounded sector per category, nothing inside), then `CategoryShareChip`s ("45% Food",
  largest first) and one row per category with its share. The spending trend's bars carry
  a dashed average line across the months with spending.

## Colours and type

- `IslandTheme` (the "Island" names are historical): `accent` = system blue, the
  accent of Apple's iOS 27 UI kit (#0088FF), `paper` = `systemGroupedBackground`
  (#F2F2F7), `card` = `secondarySystemGroupedBackground`, `line` = `separator`.
- `IslandPalette`: system colours for icons and categories (green, teal, blue, purple,
  pink, red, orange, gray). Income green and spending red keep their financial meaning.
- `MerchantPalette`: the merchant donut's five slots, in a fixed order, largest merchant
  first: teal, orange, indigo, pink, purple (system colours, #00C3D0 #FF8D28 #6155F5
  #FF2D55 #CB30E0), with no red or green, which keep their money meaning. In dark mode
  teal and orange step down, hue held, to #03A6B1 and #D87403 so all five sit in the dark
  lightness band; indigo, pink and purple use the system's dark values (#6D7CFF #FF375F
  #DB34F2). "Other" is #8E8E93, or #48484A in dark mode. The order was chosen by
  enumerating orderings with the dataviz palette validator: every pair of sectors that can
  touch, including the wrap-around to the first, clears colour-blind separation ΔE 10.7
  and normal-vision ΔE 19.1 in both modes, and "Other" stays apart from all five. Teal
  and orange sit below 3:1 on the white card, so each sector also has a labelled row with
  its amount and share. Re-validate before changing a slot.
- Type: the system font (SF Pro) at the standard text styles; summary amounts use
  `largeTitle` bold with monospaced digits.
- `LaunchBackground` equals `systemGroupedBackground`, so the launch screen, the opening
  and the app share one background.
- 1.95.0 and 1.96.0 tried a softer matched set, a sky on every page and lighter figures. The app's owner prefers these
  colours and this type, so 1.97.0 went back to them and kept what was new in motion. Don't restyle them again.
- Bank cards (`BankCardLook`): each bank's own colours, and a test keeps the words on them at 4.5:1 or better. Their fine
  edge is brighter at the corner the light comes from.
- The moon (`MoonPhotograph`): 32 photographs of the real one from new to full (NASA's Scientific Visualization Studio),
  turned to the icon's light and toned in its gold by `scripts/moonbake.py`; two sets, for day and night, in
  `Assets.xcassets/Moon`. Between two photographs one fades into the next.

## Components

- Lists: `insetGrouped` with the system section spacing on every tab except Ledger,
  which uses plain rows like Messages; the tabs' root lists, Ledger's included, sit on
  the lit page (Ledger's rows are clear so the page shows through them). Summary
  headers sit on the page: an uppercase caption, the amount in large type and secondary
  detail text.
- Records: one row everywhere (`RecordRow`): a 44 pt tinted tile, the name with its amount
  on the same line, then quieter lines. Dates read Today, Yesterday, then "Tue, 22 Dec";
  the year only when it is another one.
- Months and years: one picker (`MonthPicker`, `YearPicker`): the period's name between two
  flat round arrows, on the page itself. Glass is kept for the bars.
- Explanations sit under a card as its footer, in footnote size, never in a row of it.
- Accounts: `AccountsHeader` (the total, this month's change and a bar of who holds how
  much), then an `AccountCard` for each in its bank's own colours (`BankCardLook`); words on
  every card reach 4.5:1 at both ends of the gradient. An account's page is its card, the
  quick actions, the balance of the last 90 days, and every movement with the balance it
  left, as on a bank statement. Correct balance changes the opening balance only.
- Bank notices: every page about a notice starts with `NoticeHeadline` (with whom, how much, which app and
  when, and its state), then the question what the money was for, then the account, then the button.
  What the money was for is one tap on a tile (`PurposeTiles`), the usual answers first and the rest
  behind "Other answers"; the button then says what it will do ("Record refund"). An answer that belongs
  to an earlier entry lists the likeliest ones first (`LinkedEntryRows`): the same amount, then the same
  shop, then the newest. Only answers that touch a friend's debt or a reimbursement ask once more.
  Rarer ways to record it wait below. A filled-in value keeps its name beside it (`NamedField`).
- Splitting: friends split with before are chips, each person's share stands beside their name, and own
  amounts start from the equal ones. Adding an account: the balance on the page, common banks as tiles.
- Transfers (`BankTransferForm`): the amount first, then one card with both accounts and the balance each
  is left with. The last pair of accounts is filled in, usual amounts are chips, and one button swaps the
  sides: the two accounts change places on screen, so nobody has to read them again.
- The Ledger's days (`LedgerDayStrip`): one thin bar a day. A finger along them reads each day in the
  headline, whose digits then change at once instead of rolling; a tap goes to that day in the list.
- The bar at the top: pages end at a clean edge under it, so a coloured card never shows through the
  title. The + of a page is a plain button (`NewEntryButton`). A `Menu` with a primary action ignores the
  tap on iOS 26, so nothing important may hang on one.
- Dates under a chart of days: `DayAxisMarks.marks`, with the first and the last date inside the ends.
- News: Settings > About lists what the newest versions brought (`WhatsNew.latest`); write it with each release.
- A payment's page (`PaymentActions`): what people do with a payment are round buttons under the amount: Split, Refund,
  Claim back, Repeat. The menu of a long press in a list holds the same. Split opens the form's split part as
  a page of its own, titled "Split", with nothing else to scroll past.
- A receipt's items (`ItemFaces`): the friends' round initials stand under each item; a tap gives it to somebody or
  takes it back, and "Share the rest" divides what nobody took.
- What waits for an answer (`PendingBookkeepingCard`): the newest entry itself is on the Overview, one tap from its
  question; the others are behind one line.
- An empty page (`EmptyMoon`): the living moon wonders what will come here, thinks when something has to be found, is sad
  when a record is gone, and jumps beside a tick when nothing is left to do.
- A small button in a list row never sits inside the row's link: iOS 26 gives its tap to the link. The row is a
  button, the small one lies on it (`rowActionSpot`, `rowAction`).
- The guide (`UsageGuideView`): a list of things people want to do, each two to seven steps (`GuideTopic`). A step is a
  picture (`GuidePicture`), one sentence, and at most one more. The pictures are drawn with the app's own pieces and the
  reader's language, size and colours; the hand finds the control itself (`guideSpot`), so it is never beside it. Tapping the picture
  goes on. With Reduce Motion a still ring marks the spot. A finished topic gets a tick. When a page changes, change its picture.
- Backups: the state of the last copy is the first row; how backups work is one tap away
  (`BackupDetailsView`), and the footer keeps only what can cost somebody their data.
- Challenges: the month's no-spend days against the goal are the headline; days in a row join into one
  band in the calendar; a weekly limit shows a meter and what is left of it.
- Ringgit reads "RM" on every page (`Currency.shown`); other currencies keep their code.
- Empty pages: a thin crescent (`EmptyMoon`), what will appear, and the button that starts it.
- Entry forms (`EntryFormViews.swift`): the kind of entry is a capsule (`EntryKindButton`) and the amount
  is typed on the page itself at 52 pt (`EntryAmountRow`); its unit opens the currencies. A
  blank new expense starts with the keyboard on the amount, its category is one tap on a
  tile (`CategoryTileGrid`: seven categories, then All), and Save sits above the keyboard.
  Shops paid before are offered while typing and bring their category. Saving without an
  amount shakes the amount instead of showing an alert.
- The account in a form (`BankAccountPicker`): the row asks what people know, "Paid from" or "Goes into", and shows every
  account as its bank's logo and name (`AccountChip`), one tap each; a second tap leaves the entry without one. At the
  accessibility sizes it is a menu. A shop paid before brings the account of the last time.
- One page where the answer is plain: income, and a friend's repayment that can only mean one thing
  (`Ledger.clearRepayment`: the friend is owed nothing and the open debts take all of the money), list what they do and are
  saved with the tick. Anything doubtful still goes on to the page with the questions. The same rule lets a bank notice be
  recorded with one button.
- The capsule opens every kind at once (`EntryKindSheet`): twelve tiles with full names, in three groups (money out, money
  in, between accounts and friends), each with the symbol and colour it has as the answer to a bank notice. The tapped tile
  fills, the form changes behind the sheet, the sheet leaves. The add screen holds the sheet (`\.chooseEntryKind`). Its
  background is solid: through glass the form's own tiles smudge the title.
- When the kind of entry changes, the amount already typed goes along (`carriesAmount`).
- Typing: a new income, loan or transfer starts with the number pad up, like an expense (`startsTyping`); a friend's
  repayment doesn't, because a tap on the face brings the amount. Every page with a number pad has `numberPadBar`: Done
  puts the pad away, and in a form "Save RM 50.00" stands beside it as soon as nothing is missing.
- Cards of a form stand 20 pt apart (`entryFormSpacing`), so the shop's field shows above the number pad.
- The category of a form without tiles is one row (`CategoryField`): its name beside its symbol in its own colour, and
  the others in a menu.
- Bills (`RecurringEditor`): the amount first, then common names as chips (Spotify, Unifi, rent); a name brings its
  category and how often it is usually paid.
- Money between friends starts with a face (`FriendFaces`, `FriendBalanceRow`), never with typing a name: the face says how
  much is open and fills the amount in, and an amount already typed is left alone.
- After saving, the message says what happened and what it means now (`SavedWords`): what is left to spend today, or
  "All settled with Amy". A record made by hand is never announced as "1 new record" (`TNGReviewTracker.arrivals`):
  that is for money that arrived by itself, and it would hide the message about what was just done.
  After a meal, an outing or shopping from RM 30 it offers Split (`FriendTools.worthSplitting`), and only to people who
  split with friends.
- A quick entry, an amount and a category, is a complete record: it is called by its category ("Food"), never "Untitled",
  and the category isn't repeated under it. In lists of shops such entries stand together as "No shop noted".
- Room at the corners: iOS 26 rounds the corners (26 pt) of every section of a list and trims what touches them, also
  where the background is clear. Words that start or end a section on the page need 12 pt above or below them.
- Entry details: the amount in ink on the page; fields left empty are not listed.
- Friends: the largest balance first, "Owes you" or "You owe" under each name, a swipe right
  to settle and left to remind. `FriendDebtRow` shows one shared expense everywhere: what is
  open on it, who owes it and who paid. A finished settlement's page (`SettlementDetailView`) says where the money
  went and what it covered (`SettlementLineRow`); the full calculation is folded away. A record made by hand
  (`TNGNotice.byHand`) never shows notification wording. Settling (`SettlementSelectionView`) is one page: the
  amount, the account (the one the last settlement with that friend used is chosen,
  `FriendTools.settlementAccount`), the date and the button, whose words say who paid
  ("Confirm I was paid"). Below it is everything open, ticked. A smaller amount says what stays
  open, under the amount and on each entry; when both owe each other, both sums stand under
  the amount. While it saves only the button changes: a spinner, then a green tick and "Done";
  then the page leaves by itself and the message says what is settled.
- Charts that can be tapped let the page scroll: a tap picks a bar, a sideways drag scrubs once it is under
  way (15 pt). A gesture that begins at the first touch holds the list still.
- Ledger days (`LedgerDayStrip`): the month as thin bars, one a day, today in full colour. A
  tap goes to the nearest day with records.
- A question is answered where it is asked: a payment that may be a bill's stands under the bill with both answers
  (`RenewalQuestionRow`), and an unfinished savings goal has Add on its row (`SavingsMoney` saves for the list and the page).
- A savings goal's row has its small jar of stars (`MiniJar`), then "RM 1,800.00 of RM 6,000.00", the bar, what is still
  missing and by when.
- A savings goal's form (`SavingsGoalEditor`) starts with the amount, then what it is for, with common goals as chips; the
  plan says what a month comes to. Describing it in a sentence (on-device AI or local rules) is folded away below.
- Trips (`TravelViews.swift`): the list has the trip that is on now, the ones coming up and the ones that are over
  (`TripShelf`). A trip's page opens with my spending, which day it is and what the budget leaves for each day (`TripMath`),
  then what to do (add, choose entries, map), the days as bars, where the money went, who still has to settle (one tap to
  the friend) and the entries by day. The form asks for a name first; friends are tapped, not typed. Choosing entries
  shows the ones made during the trip first, with Select all. A tap on a day's bar
  takes the list to that day, as in the Ledger. In an entry's form a trip of that day is a switch beside the
  date; it is on already when the last payment was put on that trip (`TripMath.continuing`), and after saving the message
  says what the trip's budget has left.
- The medium Home Screen widget: what is left on one side, four soft tiles on the other (add, scan, income, transfer),
  the same four as a long press on the icon. No filled button.
- Monthly comparison: both months as two bars on one scale, the category that changed most first; a tap opens its payments.
- Dates under a chart are three (`DayAxisMarks`): four ran into each other in Chinese on a short stretch of days.
- A headline on the page and the first card stand close: its section has `.listSectionSpacing(8)`.
- Amounts never break across lines: `unbrokenAmounts` keeps "RM" and its number together in a sentence that may wrap.
- Holding the app's icon offers four starts (`IconShortcut`): new entry, income, transfer, scan a receipt. They take the
  road of a tapped notification, so they wait until the app is ready, and never close a form that is open.
- Bills & subscriptions opens with what is still to pay this month; Reimbursements with what is
  still owed to you; Money health lists its parts weakest first, unscored ones last; Year in
  review draws only the months from the first with spending.
- Navigation rows: `SimpleSettingsRow` and `IslandRowLabel` with Settings-style solid
  rounded-square icons; categories and transactions use tinted rounded-square tiles
  (`IslandIconTile`); people use monogram avatars.
- Overview: month picker; the spending header with the living moon (`MonthMoonColumn`) and the days left; the category ribbon (`CategoryRibbon`), which opens
  Insights; Spent today; quick actions; the budget card with a native
  linear-capacity `Gauge`; recent entries; travel books (the current trip against its own
  budget; trips moved here from Ledger); where it went (the expenses card and category
  rows); the six-month spending trend (Swift Charts bars in the tint, the selected month
  solid, a dashed average, tap a bar to select it); savings; payment details. Needs
  attention is no longer on the Overview: pending bank / TNG notices are under Automatic
  recording › Recent automatic entries. More tools is the toolbar's ellipsis.
- Category pages (a category row under where it went): the category's own expenses card,
  its month total beside `MerchantDonutChart`, the month split by merchant (my share in
  the category, so it adds up to the total; the top five merchants, then "Other"). Below
  it, By merchant lists one row per sector, largest first, and serves as the legend and
  the figures: the colour, the name, payments and share, and the amount. Tapping a sector
  or its row selects that merchant: the other sectors fade, its share shows in the middle,
  and Payments narrows to its payments. Tap it again, or the middle of the donut, to show
  them all.
- Recurring (see `subscription-detection.md`): a compact Possible subscriptions section,
  hidden when empty, of `SubscriptionSuggestionRow`s with a glass Add (opens the editor to
  review) and Not a subscription (with Undo, and Hidden suggestions to restore). Schedules
  open `RecurringDetailView`, which renewal reminders also open: next expected payment,
  possible payment or no-recent-payment prompts, the reminder, change next payment date,
  pause, and mark cancelled (YueJi only).
- Progress: `ThinMeter`, a 6 pt bar whose track is a lighter step of its fill. The older
  `SpendingMeter` (the system `ProgressView`) remains where it has not been replaced yet.
- Empty states: `IslandEmptyState`, in the measures of `ContentUnavailableView`. The system's own view, inside a list,
  sometimes left the picture out and cut the title off at the largest text sizes, so the layout is the app's own.
- Liquid Glass on iOS 26+: system glass navigation and tab bars (MainView also applies
  the app's light/dark choice to the window so UIKit chrome follows it), `.glassProminent`
  and `.glass` buttons, and glass in-app notification banners that show the app logo
  with a status badge. Reduce Transparency, Increased Contrast and older systems fall
  back to opaque system surfaces and bordered buttons.

## Signature and search (3.12.0)

- **The app says when it stops opening** (`AppSigning`, `SigningTerm`). The end date comes from the provisioning profile inside the app.
  AltStore's Refresh installs a new profile without touching the app's files, so that date never moves by itself: the user says
  "I refreshed it today", counted from the start of that day so a reminder comes early rather than late. Once the date has passed and
  the app still opens, it asks instead of guessing. Without a profile (App Store, TestFlight, simulator) none of it shows.
- **Search on Tools** finds tools and Settings pages by any name in any of the three languages (`ToolSearch`). `SettingsPage` names each
  page once for both the Settings list and the search.

## Body health (3.11.0)

- **The report's own range decides** (`HealthReader`, `HealthResult.level`). Only where none is printed does the usual adult range
  stand in, marked as such, and never where men and women differ. A line that isn't clearly name, value and range is left out.
- **The score is arithmetic, not an opinion** (`HealthScore`): 100, 70, 40 or 10 a result, averaged within a part of the body and then
  across the parts, with a cap so an average can't hide a bad result. The page says how it is worked out.
- **The AI explains, it never judges** (`HealthAI`): it gets test names and figures, no name or identity card number, runs on the iPhone
  only, and what it writes is dropped when it holds a figure that isn't in the results. Without it the built-in advice stands.
- **Nobody is frightened by a page**: no illness is named, tumour markers get a calm text of their own, and only a result far outside
  asks to contact a doctor today.
- **Health stays out of cloud sync** (`BodyHealthStore`, a file beside the ledger). Backups carry it. The tool's tile shows only that a
  check is due, never the score.
- **The next check is counted from the last one** (`HealthPlan`, `HealthReminders`): every 6 months to 3 years, or a day the doctor gave.

## One question, one place (3.10.0)

- **Every list opens a notice through `NoticePage`.** It shows the answers while the notice waits for one and what became
  of it afterwards, and it keeps the page it opened with: an answer changes the notice, not the page under the finger.
- **An answer is on a page once.** Money that came in: `IncomingPurposeGrid`. Money that went out, or an unclear notice:
  `NoticePurposeGrid`. A recorded payment: the tiles under "Was it something else?" (`NoticeOtherUses`). No link below a
  grid repeats one of its tiles. Chosen on the page before, the answer shows as one row with Change.
- **The other half of a transfer is offered first** (`TransferMatchSection`, `Ledger.transferMatch`): same amount, another
  account, and only when there is exactly one it can be. Half an hour comes first, then up to three days if the money left
  before it arrived and the names don't speak against it. A half already recorded as spending counts too: joining removes it.
- **Halves join by themselves only when nothing is left to ask**: a notice whose transfer is recorded already
  (`linkWaitingTransfer`, `joinWaitingNotices`), or two clear notices in one name confirmed as the person's own before
  (`joinOwnTransfer`). Words no rule reads may say which way money went (`transferDirection`), never what it was for.
- **Cash is a choice wherever an account is chosen**, before it has an account of its own (`Ledger.addCash`, `newCashID`). Only
  the cash machine forms leave it out: there the other side is always a bank.
- **Assets and liabilities stand on the Accounts tab** (`WorthCard`, `WorthSections`), with the same two figures and the same
  lists as the Net worth page. A fixed deposit counts at the amount placed; an insurance policy only at its cash value, its
  sum insured is shown and never counted. Both remind a week and a day before their date (`RenewalReminders.worthPlan`).
- **A settlement waiting for its payment** is listed only when one of exactly this amount exists.
- **Everyone on the People tab has the same buttons**: Settle, Remind, My QR and Statement, always in that order. One
  with nothing to do is grey, never gone.

## Every payment has an answer (3.9.0)

- **Cash is an account** (`Ledger.isCash`, `openCash`): drawing or paying in cash at a machine is a transfer between the bank and Cash
  (`recordCashMove`), never spending or income. Cash is added the first time it is needed and never stands below zero.
- **Somebody else's money is held, not earned** (`HeldMoney`, receipt purpose `credit`). It raises the balance, counts as a liability in
  the net worth, and leaves again with `passOn`, or pays for something bought for them (`recordPaidFor(usesHeld:)`).
- **A receipt for several things needs one amount fewer than it has parts** (`IncomingSplit`): the last part is always the rest, so the
  parts can't miss the total. `ReceiptSplitSections` is the same on a notice and on the add screen.
- **An answer looks the same everywhere** (`PurposeAnswer`): on a notice, on the add screen's tiles and inside a split.
- **The other person is anyone**, not only a friend: family, a colleague, a customer. Texts say "someone", "they", "others" or the name, and
  the tab is called People (分账, Orang). The word "friend" stays in the code's own names only.
- **A bank's wording is only trusted when it was seen.** Words about cash machines offer an answer (`cashMachineMove`) and never record
  by themselves. Notices an older version couldn't read are read again at launch (`readUnclearNotices`) and still wait for the person.

## Plain lists get a face (3.8.0)

- **A row that stands for an account shows its bank's logo**, anything else its own icon tile (`PlanningAmountRow(bank:symbol:note:)`). What
  explains a figure, such as its day or how it was worked out, is a small second line and never part of the title.
- **A running month is compared with the same days of the month before** (`MonthlyReview.running`, `OverviewSnapshot.spending(firstDays:of:)`).
  One day of January beside the whole of December always looked like saving.
- **A date has its year only when it could be taken for another one** (`dateLabel`): not for the four months around New Year.
- **Few choices are laid out, not put in a menu**: the colours and icons of a category are tapped directly, with the result above them.
- A full-width bar never ends a `pageRow`: the row's round corners cut its ends. Its figures go under it.

## Typed once, changed together (3.7.0)

- **A budget goes on into the next month** (`Ledger.carryBudget`, with the bills in `postDue`). It is written down for the new month, so
  changing it later leaves the months before alone. Taking it away stops it (`budgetStopped`); one unused for more than three months
  doesn't come back. In the first week the Overview says which month it came from. Always set it through `setBudget`.
- **Figures add up where they are typed.** + − × stand in the bar above the number pad (`SumKeys`) while the amount is being typed in.
  `AmountField` shows the figures, the form's own `amount` is the result all along, so nothing else has to know. Leaving the box
  leaves the total. The box must keep its place in the view while the line with the total comes and goes, or the keyboard closes.
- **Several entries are changed together** (`LedgerSelectionView`, from the Ledger's ··· menu). It lists what the Ledger shows, so search
  and filters do the choosing first. What can be done stands at the foot; what can't be changed stays and is counted in the notice.
  One Undo brings back everything that was deleted.

## Nothing to choose twice, nothing left out (3.6.0)

- **A form starts with the usual account** (`UsualAccount`): the one the shop was last paid from, or else the one most of the
  newest payments of the category, then of all, came from. Money received starts where it last came in; interest is always asked.
  "Your usual" stands beside the row's title while the app has chosen. Once somebody taps an account it stays theirs
  (`accountByHand`), and the first tap on the account the app chose keeps it, because people tap their account out of habit.
  Payments from a notification or a screenshot are never guessed.
- **A payment no balance counts is shown, not hidden.** `Expense.lacksAccount` is one typed in, or added for a bill, without an
  account. The Accounts page lists them (`EntriesWithoutAccountView`) and the entry's own page asks with the same row of
  accounts. The balance before and after is said before saving; one that was already put right by hand can be kept.
- **A bill says where it is paid from** (`RecurringExpense.bankAccountID`, asked only when it adds its own entries), so those
  entries lower a balance like any other. Deleting the account clears it.
- **"Saved" can be put right at once**: its button is Split when the payment looks shared, and Edit otherwise.
- **The Ledger filters by account**, or by none; a transfer belongs to both its accounts.

## Clear at a glance, easy to operate (3.5.0)

- **One grey for small words.** `IslandTheme.quiet` is a step darker than the system's secondary label: at least 4.5 to 1 on a
  card and on the page, in both looks (`testSmallWordsAreDarkEnoughToRead`). Write
  `IslandTheme.quiet`, never `.secondary`, for words. `Section("title")` and `LabeledContent("name", value:)` with plain texts
  take it by themselves; a hand-written header or footer needs it on its text.
- **The name of a function is in the main ink**: tiles on Tools and in the rows of actions. A category in the entry form keeps
  the grey until it is chosen.
- **Nothing is read through the foot of a page.** `FootFade` fades the rows out before the tab bar or a page's own buttons.
  A very dark card also has to end there itself (`AboveTheBar`): the bar's glass takes its colour from the list, faded or not.
- **The chosen tab is in the accent colour.** The tab bar must not be given a `toolbarColorScheme`: that takes its tint away.
- **What, then how much.** On the four cards of Tools the name stands above the figure, as everywhere else.
- **Nothing only behind a swipe.** What a row can do has a `RowPillButton` or a `RowCross` in the row, or stands on the page it
  opens; the swipe stays as the quick way. At a row that opens something, `rowActionSpot()` keeps the room and `rowAction` lays the
  button on it.
- **A box keeps its name once it is filled.** A number or a detail is typed in a `NamedField` (`NamedTextField` for plain text): the name on the left, what is typed
  on the right. A name that is only the grey hint is gone with the first digit.
- **A question grows out of what raised it.** A confirmation hangs on its row or button (`asks(about:)`), never on the page.
- **The largest account comes first** wherever one is chosen (`largestAccountsFirst`), as on the Accounts page.

## What a list shows is what its total counts (3.4.0)

- **A category in the Ledger shows only its spending.** Transfers, repayments, settlements and income have no category, so
  choosing one hides them. The source and amount filters apply to every kind of record.
- **A mixed receipt counts only its part.** Narrowed to a category, the month's total, each day and the strip of days add up
  that category's share, the figure the Overview shows; the row says how much of the receipt it is (`LedgerExpenseRow`).
- **Search** also finds an amount ("12" is RM12.00 to RM12.99, "12.50" exactly that) and friends, and ignores spaces around it.
- **No praise for weeks before the first entry** in the weekly challenges, no "312.4 months" of cash (two years at most), no
  fuel forecast from nothing, and both Hari Raya on Malaysia's dates.

## Nothing over the words (3.3.0)

Made from 2.2.0. Where an older paragraph says something else, this section holds.

- **A celebration keeps to its own window** (`MoonCard`): moon and stars stay inside a piece of sky at the top of the card,
  the words stand below it on plain card.
- **The star flies around the words** (`StarWay`, `MoonStage.beside`): it lands beside a figure, and from card to card it goes
  along their edge. The light of its landing runs through the coloured bar (`RibbonLight`), never through a figure.
- **A notice is solid** (`NotificationBannerSurface`).
- **Bank cards are equally high** (`AccountCard.words`): a long name gets smaller, a very long one takes the note's line.
- **Charts are felt and never heard.** The parking card gives the place the whole width.
- **One word for one thing:** the month's total is "My spending" on every page. A month that more than doubled is compared by
  its amount, not by a percentage (`MonthComparison`).

## Every page on the entry form's standard (2.2.0)

The owner asked for the whole app to follow the page where an expense is written down. That page is the measure and stays
as it is. Where an older paragraph above says something else, this section holds.

- **One page.** Every pushed page and every sheet is as plain as the form: grey page, white cards with the one corner
  (`YueJiShape.card`, 26 pt), a small centred title, 10 pt above the first card and 20 pt between cards
  (`yuejiListSurface()`, `yuejiPageSurface()`, `yuejiSheetSurface()`). The coloured light and the large title belong to
  the five tabs and the star path.
- **One place for the figure.** A page's main amount stands on the page itself in large type (`HeroAmount`, `PageHeadline`),
  with one line under it. No card around it, no heading over it.
- **What can be done is a tile.** Under the figure stands one white card of tinted tiles with a word each, exactly like the
  form's categories (`QuickActionBar`, `QuickActionButton`): Overview (scan, income, transfer, savings), Accounts
  (Transfer, Add account, Investments, Parking), a friend, an account, a goal, a trip, a parked car. A tile is 46 pt where
  something is chosen or done, 44 pt for a record or a row with a second line, 34 pt for a row that only leads on
  (`IslandRowLabel`). A filled tile means "chosen", nothing else.
- **The + writes an entry** at the top right of all five tabs, and adds an item on a page that is a list.
- **The month is a capsule** (`MonthPicker`), like the kind of entry on the form: swipe or arrows for the next one, a tap for
  the whole year with every month's total. `YearPicker` is the same for years.
- **Which part of a list** is chosen with chips (`ChipPicker`, `ChipShape`: 0.16 of the accent and a 1.5 pt outline when
  chosen), or the finished part is folded into one last row with its count. A segmented control is only left for a
  property inside a form.
- **Values stand at the row's end**, in grey, and in orange when they need something done. A count of 0 is not written.
- **No heading and no sentence where the row is clear by itself.** Headings that stay are `DashboardSectionHeader`; a
  longer explanation is a footer or a fold.
- **Words** are one or two to a tile and never broken inside a word (`TileCaption`).
- **iOS questions** (location, motion, notifications) come only from the switch that needs them. Even
  `stopActivityUpdates()` makes iOS ask about Motion & Fitness, so `AutomaticParking` calls it only where updates run.

## Motion

The system owns all motion: navigation push/pop, sheets, menus, context-menu previews,
glass press and morphing, list insertions and removals, tab selection and scroll edges.
Content appears immediately. The app animates only content changes, with short
bounce-free springs (`YueJiMotion`): months sliding, amounts rolling (`numericText`),
gauges, bars and charts filling, and banners dropping in from the top like system
notifications. A tile, card or row that opens a page zooms into it on iOS 18 and later
(`yuejiZoom`). Continuous motion (snow, lanterns, stars, the light on the page) runs only on
the tab in front while the app is active, and never with Reduce Motion, Animations off or
Low Power Mode, so XCUITest's idle waits are never held up.

Settings › Appearance & language › Motion & feedback › Animations (stored as
`playfulAnimations`) turns these content animations off; Reduce Motion does the same.
UI tests launch with `-playfulAnimations NO`.

## The moon's motion (1.95.0)

`MoonStage` owns what moves across the whole screen; `MoonFlightLayer` draws it over the tabs, takes no touches and is
hidden from VoiceOver. Its timing never depends on a drawing being finished.

- **Opening to Overview.** The opening's moon glides to its place beside the total while the page opens around it. The
  goal is read afresh for every frame. If the Overview isn't there within half a second, the moon just gives way.
- **Save.** When an entry of the month in view is saved and the tab's total can be seen, the total keeps its old figure
  (`LandingFigure`), a gold star with a comet's tail flies from the form's moon to it, and the figure rolls as the star
  lands (1 s after Save) with a few sparks and a run of gold light. The page then stays where it is instead of moving
  down to the entry. Otherwise nothing waits. The flight has a clock of its own (`StarClock`) that goes on only as its
  pictures are drawn: saving can hold the screen up, and an ordinary animation is then over before anybody saw it.
- **The cards on Accounts run from the largest balance to the smallest** (3.2.0, made from 2.2.0; `AccountOrder`). Only the
  page is sorted, the ledger keeps its own order, and cards are no longer dragged by hand. While a star carries a transfer
  the cards stay where they are; they take their new places once it has landed.
- **A transfer on Accounts** (2.2.0). When both cards can be seen, their balances wait (`CardFigure`): the star dips into the
  first card, whose balance falls, swings out over the names and lands on the second, whose balance rises. Each card gives a
  little under it and light crosses it once more (`CardTouched`). The form tells the stage before it saves
  (`MoonStage.expectMove`), so no new balance is seen ahead of the star. If a card is out of sight nothing waits.
- **The moon.** A tap makes it hop and say one true thing (`MoonFact`); pulling the page down brings it nearer.
- **Bank cards** stand up as one movement the first time their page is opened (`DealtCard`), each 0.04 s after the one above
  it, light crosses them all once, and a card tilts under the finger. They turn around their lower edge, inside their own
  rows: a list cuts off whatever leaves a row, so a card that slides in from below rises with a straight cut edge. The
  light lies on the card's surface, under the words, and is stronger on a pale card (Wise, Maybank), so it shows alike on
  every bank's.
- **One clock** (`Entrance`) for everything that comes in together: the Overview's rows, the bank cards, the tools' icons
  and the friends' faces. A list makes its rows at different moments, some only when it is scrolled, so each asks how
  long it still has to wait; what is first seen later is simply there. A row counting for itself pops up alone.
- **The phone in the hand** (`PhoneTilt`, Core Motion's gravity, no permission needed): light slides over the bank cards
  as the phone turns, an account's own card turns with it by up to 9°, and the moon and the stars shift against each
  other by a few points. It is measured against the way the phone has been held for the last seconds, so everything
  rests in the middle however it is held. It runs only while the Overview or Accounts is in view, never in Low Power Mode.
- **Charts** draw themselves in the first time they are seen: lines and bars from their axis (`chartReveal`), rings from
  twelve o'clock (`ringReveal`), the days of the Ledger and of a trip like a wave (`BarWave`).
- **The Overview's rows** rise into place once per start (`Arrives`).
- At night a star falls now and then behind the tabs (`FallingStar`).

With Reduce Motion or Animations off none of this is drawn, and nothing waits for it.

## The living moon and a star for each day (1.99.0)

The owner asked for what makes Duolingo a joy to open. It comes from the app's own smiling moon and from the days, not from
another app's look: colours, type, cards and pages stay as they were.

**The moon** (`MoonFriend`). Its body is a picture (three sizes in `Assets.xcassets/MoonFriend`) and its face is drawn from
ten numbers (`MoonPose`), so a spring takes one expression into the next. It breathes, blinks and looks about while it is
in view; asleep it breathes slower.

- It never says anything untrue. Its look comes from the ledger (`MoonMood.resting`): worried when the budget is nearly
  gone, proud of a month that kept to it, curious in the evening while today is still open, asleep at night.
- It reacts to what the person does: cheers as a saved entry lands, follows the star with its eyes, reads a receipt line by
  line (`ReadingMoon`), closes its eyes while a password is typed. `MoonHeart` holds a passing feeling and brings the moon
  back to its own by itself.
- It speaks only when tapped, in one line over the page (`MoonWordsLayer`), with no amount while amounts are hidden. Once,
  the first time the Overview is quietly in view, it says by itself that it can be tapped (`moon.greeted.v1`).
- A wait shows it at work: in a row (`ReadingRow`), in an empty space (`ReadingStack`) or, while a whole page is saving, in
  front of that page, which steps back behind a veil (`.moonAtWork(saving, "Saving")`). What usually takes a moment stays
  silent for the first third of a second, so nothing flashes.
  Only the small spinner inside a button stays a spinner.
- Every empty page is an `IslandEmptyState`, so the moon stands there too.
- A small moon has a larger face (`MoonFace.scale`), or nobody could read it.
- It takes no touches itself (`moonTap`), makes no list row taller, and stands still with Reduce Motion, Animations off or
  Low Power Mode, with the same face.
- The photographs of the real moon remain where the month itself is meant: at the end of the star path.

**A star for each day.** A day is written down once it has an entry, or once the person says that nothing was spent
(`Ledger.quietDays`, texts like "2026-12-25"). What a schedule posts by itself doesn't count. Days in a row are worked out
from the ledger each time (`WrittenDays`), so they are there from the first day of using it, and a missing day can still be
filled in: nobody loses a run because of one busy day, and nothing is ever for sale or lost for good.

- **One question** (`TodaySpendingRow`): "Did you spend anything today?" with its two answers, until the day has its star.
  Then the same card shows today's figures as before, with the week's stars under them (`WeekStars`).
- **The day's card** (`DayCard`), once a day: the week's stars are plucked one after another, today's lands, the days in a
  row go up by one, the moon jumps. 2.7 s after that it goes by itself; a tap sends it away at once. It waits for the
  entry's own star and chime, and never opens over a page. What was recorded while the app was away is only seen to land.
- **Runs worth stopping for** (`DailyStars.milestones`): 7, 30, 50, 100, 200 and 365 days in a row draw their figure in a
  night sky, one star for each day (`StarFigure`): the Big Dipper, a crescent, a star, a full moon. Each once for a run.
  The sheet with all of them (`StarMomentsView`) is a piece of the same sky and solid: on glass, the path's stars and the
  tab bar shone through its figures. Every ring is drawn at the same moment, once the sheet is up.
- **The months' moons** (`MoonShelf`, 2.2.0) stand under those figures and peek over the sheet's lower edge until it is
  pulled up: twelve places from the first month written down, each moon as full as its month, a full one ringed in gold.
  They wax together once they are seen. A tap goes to that month's path, where a missing day can still be filled in.
- **The star path** (`StarPathView`), behind the star at the top of the Overview: the month as a winding path, a gold
  thread through days that follow one another, the moon hopping along the last few to today. At its end hangs the month's
  own moon, as full as the month is written down. The moon rests where nothing stands (`StarPathPlan.rest`): never on a
  star, a day's words or a week's title, on any day, width or text size.
- **One way to celebrate** (`MoonCard`): the day, a savings goal and a week's challenges are all told by the same card.
- **Off** in Settings, under Appearance & language: no question, no stars, no card.
- Gold (`StarGold`) means a day or an entry kept, and nothing else.

**The moon on the Home Screen** (`MoonWidget`, the first of the app's widgets). The same moon under a sky that follows the
hour (`MoonSky`: dawn, day, dusk, night; always night with the phone's dark appearance), with the days in a row.

- It is awake by day, curious in the evening while today is open, proud once it has its star, asleep from eleven to five.
  `MoonMoment` works that out for any hour from what the app wrote last (`BudgetSnapshot.stars`), so it stays true for days
  without the app: a day nobody wrote down ends the run by itself.
- The medium size asks the day's question from eleven in the morning. Its two answers open the app (`yueji://add`,
  `yueji://quiet`), where the star is seen to land: the answer is worth more than saving one tap. Answered, it shows the week.
- A widget can't move, so everything is in the pose, the face and the sky. On a tinted or clear Home Screen the moon is a
  picture of itself and keeps its colours; the Lock Screen has the star, the number and the week in one colour. Where iOS
  takes the sky away (StandBy, a tinted Home Screen) the words turn white (`showsWidgetContainerBackground`).
- With the daily star off it shows the day and a greeting.
- Drawing and day counting are compiled into both targets (`MoonDrawing.swift`, `DayNumbers.swift`), so the two moons can't
  drift apart. The widget has one picture of its own (`YueJiWidgets/Assets.xcassets/Moon`).

Functional UI tests launch with `-dailyStar NO`, because the day's card lies over the page after the first save of a day.

## The year's story (2.0.0)

The moon tells the year in nine short scenes over a night sky (`YearStoryViews`, drawn by `YearStoryStage`): its star writes the
year, the months rise as lit towers, spending turns into planets, the days written down become a constellation, and it ends with
fireworks. Tap for the next, hold to pause, pull down to close; it grows out of what was tapped and goes back into it.
- Only what the ledger can say is told; a scene without anything to tell is left out. No amounts while they are hidden, and the
  picture to share at the end never has any.
- The moon offers it once (`StorySeason`, from 15 December to the end of January, `yearStory.offered.v1`), with a gold Play in its
  bubble. A card stands on the Overview below the budget until it is closed; a dark card never rests behind the tab bar, whose
  labels stay dark in light mode. At any other time the story starts from Year in review.
- With Reduce Motion or Animations off every scene is a finished picture.

## The moon beside an amount, and the jar of stars (2.1.0)

**The moon beside an amount** (`AmountMoon`, put there with `.amountMoon(...)`). Every form that starts with a large amount has
the living moon at the end of that row. It rises once the page has, looks at the digits as they are typed, down at the category
that was picked, and shows what the amount means: glad about money coming in, worried when an expense is more than the month
has left (`AmountMeaning`). Tapped, it says one true thing: what is left for today after this, by how much it goes over today's
share or the month, or simply that it is writing it down. No figures while amounts are hidden.
- The amount gives it room (`amountRoom`) and shrinks before it reaches the moon. With accessibility text the moon stays away.
- When the entry is saved the moon lets go of its star, and that star is the one that flies to the total (`MoonStage.lend`).
- Its words hang under it, over the form, and go as soon as anything is typed or scrolled.

**The jar of stars** (`StarJar`). A savings goal is a glass jar with forty stars for the whole amount; the last one is smaller, so
that together they are exactly the share that is saved. The moon sits on its rim. Money put in falls from it one star after
another, money taken out leaves through the neck, a tap makes everything jump, and the stars lie where the phone leans. The
physics (`JarPhysics`) knows no screen and no clock, so tests hold it in every direction: no star outside the glass, none
inside another, all at rest within four seconds. Then nothing is drawn any more until something moves.
- Each star that lands is felt, softly while the page opens. Lying flat the phone pulls nothing along the screen, so the pile
  stays where it last fell.
- Reached: the last star lands, everything jumps, the glass lights up, and only then comes the moon's card.
- With Reduce Motion or Animations off the stars simply lie there. In a list the jar is a small drawing with its own count of
  stars, at least one as soon as anything is saved and full only when the goal is.

**The jar on the Home Screen** (`JarWidget`, 2.2.0). The same jar with the moon on its rim, under the sky of the moon's widget
(`MoonSky`): glass and words turn light when the sky is dark. Small holds one goal; medium up to three side by side, each a link
of its own, or one goal with its figures. A tap opens the goal (`yueji://goal?id=…`), where more stars can be dropped in.
- Which goal can be chosen in the widget's settings. Without a choice it shows the one that money was put in last. A chosen goal
  that has been deleted makes room for the next.
- The app writes only a goal's name, what is saved and the target into the shared file, twelve goals at most.
- The stars have come to rest before the widget is drawn (`JarPhysics.settled`, worked out once per share). On a tinted or clear
  Home Screen the jar is a picture of itself and keeps its gold.
- `JarDrawing.swift` is compiled into both targets, so the two jars can't drift apart.

## Sound and touch (1.98.0)

`Feedback.swift` holds everything the app says to the ear and to the hand; `scripts/generate_sounds.py` makes the sounds.
A screen names the moment (`Feedback.play(.received)`) and never a sound or a vibration.

- **One language.** Something kept is two notes going up, something taken away the same two going down on wood, money
  coming in three small bells, a goal the whole scale. All are struck on the same few bells in one key (D major
  pentatonic), so two that meet never clash.
- **Sound and touch are one score.** The beats a hand feels (`Feel.beats`) fall on the notes of the sound
  (`generate_sounds.py`). Change one, change the other.
- **More money is deeper.** `Moment.weight(cents:)` goes from RM 5 (0) to RM 1,000 (1), evenly by how many times larger the
  amount is. It picks one of three save chimes and, without steps, how strong and how long the touch is.
- **Told where it is seen.** After Save the chime waits for the star and sounds as it lands (`ArrivalCue`); if no star
  flies it sounds at once. What follows from a save (a goal reached, a budget nearly used) is told 0.55 s after it, never
  over it.
- **On a festival** a handful of small bells ring once the opening's moon has landed (`Festival.now`).
- **Values under a finger** (the charts, the Ledger's days, the shopping list) tick in the hand, heavier for a
  taller bar, and are never heard: no sound follows a finger (3.3.0).
- **The system's own patterns** for "mind this" and "not possible" (`UINotificationFeedbackGenerator`), because people know
  them from every other app.
- **Manners.** The audio session is ambient: silent mode keeps the app quiet, and music plays on. Sound effects and haptics
  each have their own switch. Nothing is ever told by sound or touch alone. Reduce Motion doesn't
  silence anything, it only takes away what waits for a movement.
- **Loudness** is weighted for the ear (ITU-R BS.1770) over the loudest tenth of a second and set per sound in the script:
  events around −23 dB, the opening −19.5, things under a finger −30. Nothing peaks above half of full scale.
- **Off the main thread.** `HapticHand` and `SoundVoice` are actors. Waking the audio session on the main thread once held
  up the opening and Save (see `simulator-ui-failures.md`).
- **Late is worse than silent.** Waking the audio takes a moment. A sound that can't start within half a second is left out
  (the opening's chime may take 1.2 s), and notes that queued up behind a sliding finger never ring all at once
  (`Cue.fits`).

The simulator has no haptics and says nothing about how a sound feels at a till: listen on a phone, in a pocket and in a
shop, before changing levels.

`generate_notification_sound.py` and `generate_direction_sounds.py` still make the notification sounds from before
1.98.0, for going back.

## Opening

The moon wakes up, about 1.3 s to the reveal the first time each day and 0.9 s after that. The page lights up, this month's
days appear around the centre with a gold thread from the 1st to today, which is a small gold star, and the moon rises,
asleep the first time. It opens its eyes, its star comes out, the name settles in beneath, and it cheers. All of it is at rest before the app is built behind it, because the screen can stand still for a moment
then. Once the ledger has loaded the words go out, the app opens through the moon like an iris, and the moon
goes on to the Overview. Tapping skips it. With Animations off or Reduce Motion the finished picture shows, briefly. The opening layer
never takes touches, and it leaves the accessibility tree as soon as the reveal starts (or on skip), which
`testFirstAddItemImmediatelyAfterLaunchWithOpening` relies on.

## Icon and notifications

The icon is the app's own smiling moon with its gold star (2.1.0). `scripts/generate_icon.py` draws it from the
artwork that lives in the app: the body is `MoonFriend/large`, the face and the star use the curves of
`MoonDrawing.swift`, the face a third larger than in the app, because an icon is often only a few millimetres
wide. One idea on a full-bleed 1024 px square that the system masks: no corners and no outer shadow baked in.
By day it stands on the app's blue, lighter at the top; the dark appearance is the same moon in a night sky with
a few far stars and a glow; the tinted one is grayscale on black, which iOS recolours with the user's tint.

There are four to choose from in Settings, under Appearance & language: Moon, Hello (close up, laughing), Night
(the night sky at all hours) and Classic (the icon before 2.1.0, a glass moon with three entries, kept as it was).
`AppIconChoice` in `AppIconViews.swift` names their icon sets, `AppIconHello`, `AppIconNight` and `AppIconClassic`,
which must also stand in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` and under `CFBundleAlternateIcons` in
`Info.plist`; `check_project.py` and `testEveryAppIconIsBuiltIn` compare the three. A tap makes the icon hop as the
moon does and the ring glides to it; iOS then says by itself that the icon has changed, so that message comes
0.6 seconds later and doesn't cover the hop.

Inside the app `AppIconPicture` always shows the icon that is worn: in the banners and on the About page. For the
first icon that is `YueJiLogo`, byte-identical to the app icon, with the dark icon as its dark appearance; the others
have small pictures of their own. The script also writes the `YueJiIcon@2x/@3x` fallbacks that AltStore and other
sideloading tools read from `CFBundleIconFiles`. iOS puts the icon that is worn on every notification: there is no
separate notification icon. A new default icon needs a new version: AltStore and iOS keep showing the icon they
cached for an already-installed version.

**The same icons in layers**, for iOS 26 and later: `YueJi/Icons/AppIcon.icon`, `AppIconHello.icon` and
`AppIconNight.icon`, in Icon Composer's format. The script takes each drawing apart into the star, the face, the moon
and the light behind them; the sky is a gradient in `icon.json`. The star and the moon are glass, the face lies on the
moon and never is, so the smile stays clear in the clear and tinted looks too. iOS draws the edge light, the depth and
every look of the Home Screen itself. Without glass the layers give the flat icon back, pixel for pixel but for
rounding, so both always show the same moon. The build also makes the icons of iOS 17 and 18 from the layers. The flat
sets of the same names stay for Xcode before 26, which doesn't know the format; `YueJiLogo`, the small pictures of the
choices and the `YueJiIcon` fallbacks are the flat drawing. Classic has no layers, because it is kept as it was. Change
the drawing in the script, never in Icon Composer: the next run writes the three bundles anew.

`YueJiNoticeRecorded`, `YueJiNoticeReview`, `YueJiNoticeReminder` and `YueJiNoticeBudget` are thumbnails that
notifications carried in earlier versions. Nothing attaches them any more, and `check_project.py` keeps it that way.

**The daily reminder is the moon's** (`MoonReminder`, 2.2.0). A repeating request can't know the ledger, so each of the next
two weeks has its own (`yueji.daily-reminder.2026-12-26`), and none for a day that is written down. `MoonReminderKeeper`
plans them again after every change to the ledger, after automatic entries and whenever the app comes to the front, and
replaces only what is different: another language, another time. Only the first open day names the days in a row, because
nobody knows yet whether the ones after it will hold. The last of the fourteen says goodbye: who has stopped is left in
peace until they open the app again. "Nothing spent" on the notification gives the day its star without opening the app;
"Add it" opens a new entry. Settings show the next one as it will look (`ReminderPreview`), with the icon that is worn.

**Every details page is built like an account's** (3.13.0). `DetailCard` in `DetailCard.swift` opens it: the thing's own
symbol on a white tile, its name and a line about it, then one figure in large type and what belongs to that figure, all
in the ink of a card made from the colour of its row (`BankCardLook.tinted`; `testEveryDetailsCardIsEasyToRead` keeps the
contrast). Under it come the round buttons, then sections titled with `Section(titled:)` or `DashboardSectionHeader`, and
Delete as the last row; Edit is the pencil in the top corner. Nothing floats over the foot of a page. Sections inside a
`Picker` or a `Menu` keep `Section("…")`, because a menu shows only plain text.

**The Accounts tab** shows, from top to bottom: the total, four buttons, chips (All, Accounts, Assets, Liabilities,
Activity), assets against liabilities, the cards, the latest movements, other assets and liabilities. A chip only hides;
All leaves nothing out. An asset or a liability is added in the order of an expense: side, amount, kind, name, terms.

**A health result is never called high or low on a guess** (3.13.0). `HealthReader` works the healthy range out from every
range printed beside a result: bands by their words (desirable, borderline, deficient), ranges for men and women by the
sex on the report, lines that go on with a range above or below. What can't be settled gets `doubt`: it isn't judged or
scored, and the person is shown the printed line and asked. In a report read from a file everything outside its range is
asked about, unless the lab marked it with its own H or L. Photos are straightened and read twice at two sizes.

**A notice is read in three steps, each more careful than the last** (3.13.1). An exact template, then `PaymentWords`, which
reads any bank's sentence, then the iPhone's own AI for words nobody has seen. What the AI gives is kept only where the notice
itself prints it (`BankNotificationAnalysis.seen`), and such a notice comes filled in and waits. A card has its own digits:
`BankAccount.cardSuffixes` holds them, typed in or learned from one choice (`rememberCard`). A bank that never names itself is
known by the heading of its notices (`bankHeadings`). Foreign amounts are shown as printed with an estimate in ringgit beside them
and are never recorded without the person.

**A deposit has a term** (3.13.1): 1, 3, 6, 9 or 12 months, or a day of its own. `renewed` places it again for the same term.
One the bank renews by itself (`autoRenews`, 3.13.2) goes on in `postDue`, once per term, until the person ends it. Its
interest joins it only when the person said so, and the amount typed for an older deposit is the one that lies there now.

**EPF grows in two ways** (3.13.2). Contributions are known, so they join the balance on the 15th. The yearly dividend is
not: it is shown as an estimate and a reminder comes in early March, but it is never added.

## Validation

Windows project checks and tree-sitter Swift syntax parsing are available locally;
they do not type-check SwiftUI. Before release, run native unit and UI tests and check,
on iOS 26/27: light/dark modes and the app's appearance override, Reduce Transparency
and Increased Contrast, large text, Reduce Motion, the eye button, tapping trend bars,
long-press on recent entries, and first-launch hit targets with the opening on and off.
