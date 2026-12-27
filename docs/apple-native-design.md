# MoneyTrack's design

## A plain budget app (3.0.0)

Since 3.0.0 the app is called **MoneyTrack** and is a plain budget tracker. Where this section and an older one below
disagree, this one counts. The sections on the moon, the stars for each day, the year's story, the jar of stars, the sky and
the festivals describe 1.95.0 to 2.5.2 and are kept as history until their unused code is removed.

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
- A page with nothing in it yet is looked at too (the lanes' `-previewBare YES`): the moon and one sentence (`IslandEmptyState`)
  instead of an empty chart or a lonely line. Steps for the first time are record rows with their own tiles.
- A number is said once. What the chips above a list count is not repeated in a card beside them.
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
  and `.glass` buttons. In-app notification banners show the app logo with a status
  badge and are solid since 2.3.0, so nothing shines through their words. Reduce Transparency, Increased Contrast and older systems fall
  back to opaque system surfaces and bordered buttons.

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

**The second pass (2.3.0)** brought the pages people seldom see onto the same standard.
- **Account & sync** opens with what is true now in one line of large type (the last sync, "waiting", what went wrong), one
  button for what helps, and everything else as rows. Signing in, a code and a new password are the entry form's shape.
- **Refunds** start with the amount and the moon beside it, with a chip for "all of it"; the purchase and the refunds so far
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
- **Nothing there yet** is the moon with one line (`IslandEmptyState` on a clear row), in a picker and for a record that is gone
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
- **Decorations and celebrations never touch words, figures or buttons.** The sky measures the words and stays away (`SkyRoom`),
  the star flies around them (`StarWay`, tested against the measured pages), light runs through bars and cards, never through
  figures, and no text changes its colour for a celebration. A card that celebrates (`MoonCard`) has a window onto the sky
  above its words: the moon stands in it, the stars fly in it, and its edge ends their way. Until 2.3.0 the moon looked over
  the card's edge and its stars flew over the page's words. Notices are solid (`NotificationBannerSurface`): on glass the
  title and the sky behind them shone through.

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

## The moon's motion (1.95.0)

`MoonStage` owns what moves across the whole screen; `MoonFlightLayer` draws it over the tabs, takes no touches and is
hidden from VoiceOver. Its timing never depends on a drawing being finished.

- **Opening to Overview.** The opening's moon glides to its place beside the total while the page opens around it. The
  goal is read afresh for every frame. If the Overview isn't there within half a second, the moon just gives way.
- **Save.** When an entry of the month in view is saved and the tab's total can be seen, the total keeps its old figure
  (`LandingFigure`), a gold star with a comet's tail flies from the form's moon to it, and the figure rolls as the star
  lands beside it (1 s after Save) with a few sparks, and light runs once along the coloured bar below. The star keeps
  clear of every word, figure and button (`StarWay`: up from the moon, down the outer side, in from there), its glow ends
  where the digits begin, and the figure keeps its own colour throughout. The page then stays where it is instead of moving
  down to the entry. Otherwise nothing waits. The flight has a clock of its own (`StarClock`) that goes on only as its
  pictures are drawn: saving can hold the screen up, and an ordinary animation is then over before anybody saw it.
- **A transfer on Accounts** (2.2.0). When both cards can be seen, their balances wait (`CardFigure`): the star dips into the
  first card, whose balance falls, and goes on along the cards' edge, behind the balances, to the second, whose balance
  rises. Each card gives a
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
  as the phone turns, an account's own card turns with it by up to 9°, and the moon shifts
  by a few points. It is measured against the way the phone has been held for the last seconds, so everything
  rests in the middle however it is held. It runs only while the Overview or Accounts is in view, never in Low Power Mode.
- **Charts** draw themselves in the first time they are seen: lines and bars from their axis (`chartReveal`), rings from
  twelve o'clock (`ringReveal`), the days of the Ledger and of a trip like a wave (`BarWave`).
- **The Overview's rows** rise into place once per start (`Arrives`).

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
- **One way to celebrate** (`MoonCard`): the day, a savings goal and a week's challenges are all told by the same card, words
  on white under a window of the hour's sky (`MoonSky`, the sky of the moon's widget).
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

**A story for every month (2.3.0).** The same stage tells one month: `MoonStory` holds a year or a month (`span`), and
`StoryStage` chooses what the star draws first (`WrittenYear`, or `DayRing`: a ring of the month's days around the moon,
gold where something was written down) and what the town is made of (twelve towers, or one for each day).
- It starts from Monthly review, right under the month's figure, and from under the month's moon at the end of the star path:
  "Play your November", or "Play your December so far".
- A month known for a festival has its snow or its lanterns in the sky for the whole story (`Festival.of(month:year:)`), if
  festival themes are on.
- In the first week of a month the moon offers the one before it, once (`monthStory.offered.v1` holds the month), if it has ten
  payments or more. From 15 December to the end of January the year is on offer and the month waits in its review.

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

## The sky on ordinary days (2.3.0)

**The stars stand still (2.5.2).** Asked why the stars moved down during a swipe, the sky lost everything that moved them against the title: it no longer leans with the phone, and no star falls at night. Only the page carries it. **Calm by default since 2.5.1.** After Christmas the owner missed the decorations, so 2.3.0 gave each day of the week a scene of its
own. On the first Sunday the kites were too much: "I want clean neat design and elegant style not this kind". So an ordinary day has
soft clouds and four small gold stars (`SkyScene.calm`), nothing comes out by itself except at a festival, and the kites are gone. The livelier
skies below are a choice in Settings: one for every day, or "Changes every day" (`SkyScene.weekly`). `SkyScenes.swift` draws, `SkyViews.swift` keeps the time.

| Day of the chosen week | Its scene | In dark mode |
| --- | --- | --- |
| Monday | paper planes | they draw a trail of light |
| Tuesday | dandelion seeds | silver threads |
| Wednesday | soap bubbles | the colours of the night in them |
| Thursday | butterflies | fireflies |
| Friday | cherry blossom | deeper pink |
| Saturday | hot-air balloons | lit from inside |
| Sunday | clouds and stars | the stars of the night |
| 15th of the lunar month | sky lanterns, whatever day it is | more light around them |

- **Never on a word (the owner's rule, 26 December 2026).** Nothing that decorates, on an ordinary day or at a festival, may
  touch a word, a figure or a button, change the lettering or its colours, or move anything on the page. `SkyRoom` works out
  what is free: beside the title and the line under it, and on the Overview around the moon down to its label. Large things are
  moved clear of the words beside them and shrink where the head is low; small drifting ones fade before they reach one;
  nothing is drawn below the head or over the clock and the buttons, and with very large lettering there is no scene at all.
  `testNothingInTheSkyTouchesAWord` paints every sky and every flourish on eight kinds of heads and looks at each point.
- **Each thing has a place of its own** (`SkyMoment.row`): the main one, a small one beside the title and a small one at the
  right, never over each other. Where a long greeting leaves too little room the smallest stays away.
- **Celebrations keep to the rule as well.** The gold star of a saved entry lands behind the last digit of the total or of a
  card's balance and its sparks fly away from it (`MoonStage.beside`); a day's star throws its sparks along the week, between
  the letters and the words, and on the star path to the side without words (`SparkWay`); the stars of a card stay in its
  window and those of a milestone go out above its words (`StarFountain.Way`), and no far star stands behind them.
- **It belongs to the head of the page** and scrolls away with it (`SkyAnchor`), so words never pass over it. Before iOS 18 a page
  can't say how far it is scrolled; there the five tabs keep their light only.
- **Three things that move.** It drifts all the time, slowly; it comes out from behind the moon over two seconds when the app
  opens (or comes back after ten minutes); and a touch of the moon stirs it: everything sways, and for 2.75 s more of the day's
  things fly up from behind the moon through the same free sky. Once a day this flourish comes by itself, 1.9 s after the moon
  has landed. On a festival it is made of the festival's own things.
- **A festival has the sky first.** Its greeting takes the place of "Good evening" in the line under the title, so the page
  stands as on any other day (the card it used to have pushed the figures down by 85 points). New Year has fireworks whose
  outer sparks end in the app's gold stars, and falling foil, from 31 December to 3 January. Every other festival brings three
  things of its own, see below.
- **A long greeting takes a shorter date** (`SkyHead.fitting`): "Sat, 26 December", then "Sat, 26 Dec", then "Sat 26", and
  last without the name. The month stands right below it anyway, and the sky keeps its full size beside it.
- **Its colours behind the page** are paler than in a picture by day and fainter by night (`Festival.light`), so grey words
  stand out as well as on any other day; `testAFestivalsLightLeavesWordsReadable` holds them to it.
- **The stories keep to it too.** Fireworks open between the title and the words, in a month's story in the corners its days
  leave free (`StoryFireworks.place`), and a festival's snow is gone before it reaches a line.
- **Its sound and touch** are one breath of wind with a few small bells (`BreezeCue`, −32 dB, the longest sound but the
  opening's) and one soft swell in the hand (`Feel.breeze`).
- **Drawn, not pictures.** Everything is a `Canvas` with paths and gradients in the app's own colours (`SkyInk`), at 30 frames a
  second, 15 once nothing has happened for a minute, 60 during a flourish. The same time gives the same sky on all five tabs, so
  changing the tab doesn't start it anew.
- **Still** with Reduce Motion, Animations off or Low Power Mode: one finished picture, no flourish. Gone with Increase Contrast
  and Reduce Transparency.
- **Settings › Appearance & language › Sky & festivals** (`SkyPageView`) shows the sky as large as it is and lets one choose:
  one for each day, or always the same (`skyScene`). Two switches turn the everyday sky (`skyScenes`) and the festivals
  (`festivalThemes`) off. The moon mentions the day's scene and the next festival among its facts.

## The festivals, drawn (2.4.0)

Until 2.3.0 a festival hung emoji in the sky. They were the phone's pictures, not the app's: other light, other outlines, other
yellow. Now everything a festival brings is drawn in the same hand as the moon and the balloons (`FestivalArt.swift`), in soft
gradients with a light from the upper left, no outlines, and the app's gold for whatever is gold.

| Festival | The large one | Beside it | What drifts |
| --- | --- | --- | --- |
| Thaipusam | peacock feather | two garlands of marigolds | marigold petals |
| Chinese New Year | red lantern | red packet, amber lantern | plum blossoms, gold foil |
| Hari Raya | crescent with a star | ketupat, glass lantern | sparkles |
| Hari Raya Haji | glass lantern | crescent, a second lantern | sparkles |
| Wesak | pink lotus | a white and a gold lotus | lotus petals |
| Kaamatan, Gawai | rice, gong | gong and rice | grains and leaves |
| Merdeka, Malaysia Day | the flag, the hibiscus | hibiscus or flag, a wau | foil in the flag's colours |
| Mid-Autumn | amber lantern | a red and a jade lantern | small lanterns that rise |
| Deepavali | oil lamp | a small lamp, marigolds | sparkles that rise |
| Christmas | fir tree | a red and a gold ball | snow |

- **Three ways to be there** (`FestivalSky.Thing.way`): what hangs is let down on a thin thread and swings, with its loose parts
  a moment behind it; what floats does so like a balloon; what stands has a little cloud under it.
- **The flourish** is made of the same things: thirteen of them fly out from behind the moon, with petals, foil or grains around.
- **On the star path** a festival still ahead waits in its circle, with its name beside it, and once the day has come it is a
  small sticker at the star, on the side without words (`FestivalMark`). Switched off together with the festivals' looks.
- **Its tile** on the page "Sky & festivals" shows the same three things (`FestivalSky.picture`).

Nothing flies in front of the national flag: a flourish passes behind its cloth (`FestivalSky.cloth`), and on Malaysia Day the flag
stands beside the title and is never the one that gives way in a narrow head.

## On paper and on the Lock Screen (2.3.0)

- What the app makes as a PDF shares one kit, `ReportPaper.swift`: `ReportBook` writes the pages, `ReportHeader` puts the
  smiling moon beside the title, `ReportHero` is the page's figure (the small grey RM of `HeroAmount`), `ReportCard` has its
  heading above it, and categories keep their tile and colour with a `ReportBar`. The accent is the app's blue.
- The monthly report is always two pages; its lists are capped so that they fit. The tax report grows with the year:
  `TaxReportLayout.pages` spreads the claims from fixed row heights, never leaves a card with only its name at the foot of
  a page, and repeats the name with "(continued)" on the next. Receipts follow, one page each, laid in as the JPEG they are.
- The parking timer's card reads like a record in the app: `ParkingTile`, the place with the clock at its end, and under them
  the plate and the bay, which reach as far as the clock's meaning. In the opened island the tile and the clock stand beside
  the camera and the place has the whole width below; its words keep 8 points clear of the round corners, which cut them before. Only time that has run out is orange, and it
  counts up ("+0:05"), so a glance says how long it has been over. In the island's small form the running clock is green.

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
- **Values under a finger** (the charts, the Ledger's days, the shopping list) tick and pluck: a taller bar is higher in
  pitch and heavier. A day without spending is felt but not heard.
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

## Validation

Windows project checks and tree-sitter Swift syntax parsing are available locally;
they do not type-check SwiftUI. Before release, run native unit and UI tests and check,
on iOS 26/27: light/dark modes and the app's appearance override, Reduce Transparency
and Increased Contrast, large text, Reduce Motion, the eye button, tapping trend bars,
long-press on recent entries, and first-launch hit targets with the opening on and off.
