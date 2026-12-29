# MoneyTrack's design

## A plain budget app (3.0.0)

Since 3.0.0 the app is called **MoneyTrack** and is a plain budget tracker. Where this section and an older one below
disagree, this one counts. The moon, the stars for each day, the year's story, the jar of stars, the sky behind the tabs and the
festivals of 1.95.0 to 2.5.2 are gone from the code, the pictures and this page.

- **No mascot and no decoration.** No face, stars, sky, festival drawings, stories or things that fly. What moves says
  something: a ring fills to its share, a meter grows, a figure counts.
- **The budget is a ring** (`MonthRing`): the share used around it and in its middle, the days left under it. Green while
  there is room, orange from 80 %, red once it is over; without a budget it shows in blue how much of the month has passed.
  One tap opens the budget; in another month it leads back to this one. Savings goals use the same ring (`GoalRing`), waiting
  is `RingSpinner`, an empty page shows one pale symbol tile (`EmptyPicture`).
- **One page, like the ledger's Entry details:** a centred tile, the name, one large amount, one line under it, a row of four
  action tiles, a few rows, Edit and Delete at the bottom. A new page starts from this order, and an old one moves to it when
  it is worked on.
- **Short notes.** A note under a group shows its first sentence and an info mark; a tap opens the rest (`FootNote`).
- **A plain page.** Every tab stands on the system's grouped background, as in Settings and Wallet. The light that
  drifted behind the large titles and its Settings switch are gone with the rest of the moon's sky.
- **One colour rule for every budget** (`BudgetTone`): green while there is room, orange from 80 %, red once it is over.
  The ring, the Overview's budget card, today's bar, the monthly review, the yearly budgets and trips all take it, so two
  pages never disagree about the same month.
- **Charts are silent.** A finger on a chart feels a light tick on each new day or slice. No sound follows a finger, and the
  opening is silent. Sound belongs to one finished moment: saved, money in, deleted, paid, a goal reached.
- **Celebrations are one card** with a tick (`CheerCard`) that leaves by itself.
- **Name and icon:** the icon is a white budget ring with three small bars on blue; Light, Dark and Green are offered in
  Settings (`scripts/generate_icon.py` draws them all). Unchanged on purpose, because people's data hangs on them: the bundle
  id, the app group, the URL schemes `yueji` and `yueji-auth`, keychain names, the storage folder `YueJi`, backup file names,
  notification and widget kinds, and the names of targets and modules.

# Apple-native design

The app is designed to look and behave like an app Apple made. Every screen uses Apple's own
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
  `yuejiDashboardSurface`, the grouped list over `AmbientGlowBackdrop`, which since 3.1 is the plain system grouped
  background, black in dark mode with cards #1C1C1E as in the kit. (Until then three soft
  glows lit it; they went with the moon's sky.)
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
  page: Settle, Remind, My QR, Split, Statement, and only those that apply. An account's page: Transfer, Interest,
  Statement, Set balance. At accessibility sizes each takes a line of its own.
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
  left, as on a bank statement. Set balance changes the opening balance only.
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
- An empty page (`EmptyPicture` in `IslandEmptyState`): one pale tile with a symbol of what the page is about, a tick
  when nothing is left to do, an exclamation mark when a record is gone.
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
- Empty pages: the symbol tile, what will appear, and the button that starts it.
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
  An amount that may be below zero uses `signedAmount(_:)`: the same number pad, and a ± key in that bar while it is typed.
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
- Holding the app's icon offers four starts (`IconShortcut`): a new entry and the first three shortcuts chosen for the
  Overview, with the same names and signs. They take the road of a tapped notification, so they wait until the app is
  ready, and never close a form that is open.
- A photo to read closely stands on the page's own paper as a card (`ZoomPhoto` with `ZoomPhotoHint` under it).
- A page with nothing in it yet is looked at too (the lanes' `-previewBare YES`): the symbol tile and one sentence (`IslandEmptyState`)
  instead of an empty chart or a lonely line. Steps for the first time are record rows with their own tiles.
- A number is said once. What the chips above a list count is not repeated in a card beside them.
- Bills & subscriptions opens with what is still to pay this month; Reimbursements with what is
  still owed to you; Money health lists its parts weakest first, unscored ones last; Year in
  review draws only the months from the first with spending.
- Navigation rows: `SimpleSettingsRow` and `IslandRowLabel` with Settings-style solid
  rounded-square icons; categories and transactions use tinted rounded-square tiles
  (`IslandIconTile`); people use monogram avatars.
- Overview: month picker; the spending header with the budget ring (`MonthRing`) and the days left; the category ribbon (`CategoryRibbon`), which opens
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
  and `.glass` buttons. In-app notification banners show the app logo with a status
  badge and are solid since 2.3.0, so nothing shines through their words. Reduce Transparency, Increased Contrast and older systems fall
  back to opaque system surfaces and bordered buttons.

## Every page on the entry form's standard (2.2.0)

The owner asked for the whole app to follow the page where an expense is written down. That page is the measure and stays
as it is. Where an older paragraph above says something else, this section holds.

- **One page.** Every pushed page and every sheet is as plain as the form: grey page, white cards with the one corner
  (`YueJiShape.card`, 26 pt), a small centred title, 10 pt above the first card and 20 pt between cards
  (`yuejiListSurface()`, `yuejiPageSurface()`, `yuejiSheetSurface()`). The large title belongs to
  the five tabs.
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

**The second pass (2.3.0)** brought the pages people seldom see onto the same standard.
- **Account & sync** opens with what is true now in one line of large type (the last sync, "waiting", what went wrong), one
  button for what helps, and everything else as rows. Signing in, a code and a new password are the entry form's shape.
- **Refunds** start with the amount, with a chip for "all of it"; the purchase and the refunds so far
  stand below. A form's button is always `LedgerPrimaryActionStyle`, never a row of text.
- An explanation that stands above an empty list belongs into the section's footer: with it inside, the card is cut off flat.
- **A row that does something at once looks like every other row**: a 34 pt tile and dark words (`ActionRow`), faint while it
  can't be used (`.faintWhenDisabled()` for rows that share or pick a photo). Blue words are left for something small beside
  something else ("See all", "Show more"). Deleting stays plain red words without an icon.
- **A form's main button** (`LedgerPrimaryActionStyle`) has a section of its own at the end, as wide as the cards; a step inside
  a card has the same button in it.
- **Notes stand under a card**, as its footer, never as a small grey row in it. Only what concerns one field, such as a date that
  couldn't be read, stands beside that field.
- **Edit and Delete at the foot of a page** (`.footBar`): what scrolls beneath them dissolves (iOS 26 `safeAreaBar`), so no words
  show through.
- **Nothing there yet** is the symbol tile with one line (`IslandEmptyState` on a clear row), in a picker and for a record that is gone
  as well, never a grey sentence in a card.
- **The greeting** is a `.largeSubtitle` toolbar item in the app's own lettering, since iOS sets a `navigationSubtitle` in another
  font and cuts it off. It leaves with the large title; the small one stands alone, as on the other tabs.
- **The date under a chart** stands inside its ends (`DayAxisMarks`), so the last one is never cut off.
- **Every list of records is `RecordRow`**, also prices from shops and open data (`ShopPriceRow`, `MarketItemRow`), people an item
  belongs to and the checks of a company. Days are said as everywhere else (`recordDay(text:)`, `dateLabel(text:)`), never as
  "2026-12-01"; names tills print in capitals are eased (`OpenPriceRow.eased`).
- **What is picked from a few things is a tile or a circle, not a menu**: an asset's or a debt's kind, a category's sign and
  colour, a car's paint. Several picks in a list end in `ChoiceTick`.
- **A photo of a receipt** opens in `ZoomPhoto`: pinch, or tap twice. **A place from Google Maps** is shown on the map before it is
  used.
- **On paper** (`ReportPaper`) a category's sign stands on a flat tint (`ReportTile`: a gradient loses its transparency in a PDF),
  and a line shrinks only when it is too long for its place (`ReportLine`).
- **Celebrations never touch words, figures or buttons.** A celebration is one card with a tick (`CheerCard`), and no text
  changes its colour for it. Notices are solid (`NotificationBannerSurface`): on glass the page behind them shone through.

**The third pass (2.5.0)** is about the finger: every page is measured on a simulator for what is too small to hit, cut off or
hard to read.
- **A small action at a row's end is a pill** (`RowPillButton`): Settle, Split, Repay, Undo, Restore, Look up, Stop. They look,
  press and reach alike; red where something is taken back, grey while it can't be used.
- **What the app suggests is one row everywhere** (`SuggestionRow`): what it is, a pill that takes it, a cross that puts it away
  (`RowCross`): a bill to split, a payment for tax relief, a warranty.
- **Nothing is only behind a swipe.** What a swipe does can also be done with something that can be seen: "It's fine" and "Seen" in
  the row (`rowAction`), a page or a sheet the row opens. The swipe stays for those who know it.
- **Words that do something** in a heading or on a line of their own ("Select all", "Go to month") are `RowWordStyle`: the
  colour of commands, no shape.
- **Nothing is smaller than a finger.** What looks small reaches further than it looks (`fingerRoom`): 44 pt at least, without
  moving anything around it. `.borderless` is only for a whole row that is a button. Two small things side by side share the
  gap between them by halves. A row reacts across its whole width (`contentShape`), not only on its words.
- **Everything answers a press:** chips, tiles and pills with `TilePressStyle`, rows, cards and photos with
  `ElegantPressStyle`. `.plain` is left on the entry form and nowhere else. Pills and crosses also give the light touch of a
  choice (`FeedbackHaptics.selection()`), in the button itself, so no action has to think of it.
- **An explanation is two lines, three at most.** What is sent to whom, and what is not, always stays in it.
- **A question opens where it was raised.** The `confirmationDialog` hangs on the row or the button that was tapped, never on the
  page, so its arrow points there; in a list the page keeps which row it is about (`$asked.asks(about: id)`), and a menu's
  question hangs on the menu. The title is the short question, what follows from it stands in `message:`, and the title is
  always shown. What nobody tapped for (an error, a warning) is an `.alert` with a Cancel of its own.
- **The last row of a form says what it deletes** ("Delete this warranty"), in red words without a shape. Inside the question a
  plain "Delete" is enough. A bin in a page's corner is red too.
- **A row with a date and a time leaves room for one short label** ("Received", "Start date"): the two take about 220 pt, and a
  longer label breaks them onto a second line.
- **Suggestions for a field are one row of chips right under it** (`FieldChips`, each a `FieldChipShape`): friends, shops, sources,
  usual amounts, places. The row slides sideways and its chips reach 6 pt above and below themselves, without taking room.
- **A friend inside a payment or a trip is `FriendLineRow`:** their picture, their name, what is still open in words, the amount. It
  leads to their page.
- **Every bank is one tile** (`BankMark`): the mark on its own ground, filled to the edge, with a corner of 0.28 of its side, so all of
  them weigh the same in a list. On a card in the bank's colour a hairline of white holds its edge (`onCard`). Where each mark
  comes from is in `docs/bank-logo-sources.md`; a bank without one keeps its symbol.

**Shortcuts of your own (2.3.0, `HomeShortcuts.swift`).** The four tiles under the Overview's figure can be any of the ways to
write something down or any tool.
- Three ways lead there: hold a tile › Change shortcuts, Settings › Overview shortcuts, or hold a tool in Tools ›
  Put on the Overview, where it says which tile makes way.
- The four stand on top of the page as they stand on the Overview. A ring marks the one that changes next and moves on after
  each tap; what is on the Overview is filled. Choosing something that is already there swaps the two, so nothing is ever
  there twice and no tile is ever empty.
- Stored in `home.shortcuts.v1` as a list of names; the usual four are stored as nothing, so a later change of the usual
  four reaches everybody who never chose. Transfer needs two accounts and shows Automation until then.
- `ToolRoute.page(month:hidden:)` is the only place that knows which page belongs to a tool.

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

## On paper and on the Lock Screen (2.3.0)

- What the app makes as a PDF shares one kit, `ReportPaper.swift`: `ReportBook` writes the pages, `ReportHeader` puts the
  icon beside the title, `ReportHero` is the page's figure (the small grey RM of `HeroAmount`), `ReportCard` has its
  heading above it, and categories keep their tile and colour with a `ReportBar`. The accent is the app's blue.
- The monthly report is always two pages; its lists are capped so that they fit. The tax report grows with the year:
  `TaxReportLayout.pages` spreads the claims from fixed row heights, never leaves a card with only its name at the foot of
  a page, and repeats the name with "(continued)" on the next. Receipts follow, one page each, laid in as the JPEG they are.
- The parking timer's card reads like a record in the app: `ParkingTile`, the place with the clock at its end, and under them
  the plate and the bay, which reach as far as the clock's meaning. In the opened island the tile and the clock stand beside
  the camera and the place has the whole width below; its words keep 8 points clear of the round corners, which cut them before. Only time that has run out is orange, and it
  counts up ("+0:05"), so a glance says how long it has been over. In the island's small form the running clock is green.

## Opening

The icon and the name come up together on the launch background, and the app follows in about half a second once the
ledger is read (`BrandOpeningView`). Silent. With Animations off or Reduce Motion the picture only shows, briefly. The
opening layer never takes touches, which `testFirstAddItemImmediatelyAfterLaunchWithOpening` relies on.

## Icon and notifications

`scripts/generate_icon.py` draws every icon: the default one, three more to choose from in Settings (Appearance &
language), each in Apple's three Home Screen appearances (default, dark and tinted), the same drawings in layers for iOS 26
and later (`YueJi/Icons/*.icon`, Icon Composer's format), the in-app picture `YueJiLogo`, the small pictures of the choices
and the `YueJiIcon@2x/@3x` fallbacks that AltStore reads. Change the drawing in the script, never in Icon Composer: the next
run writes everything anew. The icon sets keep their old names (`AppIconHello`, `AppIconNight`, `AppIconClassic`), so an
icon somebody chose turns into its successor by itself; `check_project.py` and `testEveryAppIconIsBuiltIn` check that each
is built in and declared. iOS puts the icon that is worn on every notification; there is no separate notification icon,
and nothing attaches pictures to notifications. A new default icon needs a new version, because AltStore and iOS keep the
icon they cached for an installed version.

The daily reminder (`DailyReminder`, `ReminderKeeper`): a repeating request can't know the ledger, so each of the next two
weeks has its own (`yueji.daily-reminder.<day>`), and none for a day that is written down. They are planned again after
every change to the ledger and whenever the app comes to the front.

## Validation

Windows project checks and tree-sitter Swift syntax parsing are available locally;
they do not type-check SwiftUI. Before release, run native unit and UI tests and check,
on iOS 26/27: light/dark modes and the app's appearance override, Reduce Transparency
and Increased Contrast, large text, Reduce Motion, the eye button, tapping trend bars,
long-press on recent entries, and first-launch hit targets with the opening on and off.
