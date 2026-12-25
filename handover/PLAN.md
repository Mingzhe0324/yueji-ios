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

## 1.92.0 (137): shipped 24 Dec (without the laptop's LocalStore change, see NOTES)
- "Paid from" and "Goes into": the accounts as logos to tap; a known shop brings the account it was paid from last time.
- Income, a friend's repayment and settling with a friend are one page each. The settle page shows the amount, the account, the date, the button and what it covers.
- A bank notice that is plainly a repayment is recorded without the extra page. The saved message offers "Split" after a meal, an outing or shopping.
- The category as tiles in bills and receipts; closer cards in the forms, so the shop field shows above the number pad; 24 more explanations in short words.

## 1.93.0 (138): in this branch, laptop is on it
- One tap on the kind of entry opens a sheet with all twelve kinds as tiles (was a menu); the amount stays.
- Every number pad has a bar: Save with the amount on the entry forms, Done everywhere else. Forms start with the amount.
- Savings goals: Add on the row. Bills: "Was this it?" answered under the bill. Headlines closer to their first card.
- Hold the app icon: add an entry, income, transfer, scan a receipt.
- A settlement's page: where the money went, what it covered, no notification wording on entries made by hand.

## 1.95.0 (140): the owner's wish of 24 Dec evening, in this branch, laptop is on it
"Make the app visual look more elegant and beautiful", "Animation have to be cool and amaze user". Name, icon, moon and layout stay.
- Look: one matched set of softer colours (`IslandTheme`, `IslandPalette`, `MoonTone`), the sky behind every page and sheet, a real photographed moon (`MoonPhotograph`, NASA, credited in About), calmer bank cards, amounts in ink.
- Motion (`MoonMotion.swift`): the opening's moon flies to its place beside the total; a gold star carries a saved entry to the total, which rolls as it lands; tap the moon, pull the page; bank cards come up with light over them;
  the phone's tilt moves that light and gives the sky depth; charts, rings and day bars draw themselves in; the friends' faces land one after another.
- Everything is off with Reduce Motion or Animations off. Notes: docs/apple-native-design.md, "Colours and type" and "The moon's motion".
- Before shipping: pictures light and dark, recordings (`testNewLook`), units, walkthrough 57, forms 7, checks.sh, templates, parity. Not before 1.94.0's full build is through (13:25 UTC).

## 1.99.0 (144): the owner's wish of 25 December, "make it like duolingo", "Visual and animation put on top"
- **The moon is alive** (`MoonFriend.swift`, `MoonDrawing.swift`): the app's own icon moon breathes, blinks, looks where something happens, is glad after an entry, sleepy at night, and says one true sentence when tapped.
- **A star for every day** (`DayNumbers.swift`, `DailyStars.swift`): a day has its star when something is written down or the owner says "Nothing today". The week on the Overview, the days in a row in its bar.
- **The star path** (`StarPath.swift`): the month as a path of days, the moon walks it to today; a missing day can be filled in or marked "nothing spent" from there.
- **Moments** (`MoonCelebration.swift`): the first entry of a day brings a card with the moon; 7, 30, 50, 100, 200 and 365 days in a row a whole page (seven stars make the Big Dipper); a paid-off debt, a full savings goal and a month within budget too.
- **Waits and empty pages** show the moon at work or asleep. **A Home Screen widget** with the moon and the days in a row (`MoonWidget.swift`).
- Settings › Appearance & language › "Star of the day" turns the cards off. With Reduce Motion or Animations off everything stands still.
- Idea for later, not promised: the daily reminder in the moon's voice, and only on days that are not written down yet (`LedgerNotifications.swift`, 7 to 14 single requests renewed whenever the ledger changes).

## Later
- The new-entry form takes about 1.6 s to appear in the simulator (transfer form 0.2 s): find out why (`profile testOpenForm 45`) and make it quick.
- Widgets and the Live Activity: the lane has no pictures of widgets, so change little.
- Never put a `LazyVGrid` holding a `GeometryReader` in a list row: the Challenges page crashed that way (NOTES, 02:06).
