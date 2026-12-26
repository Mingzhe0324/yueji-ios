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
- 16:14 Unit tests for the accounts added to `YueJiTests/DesignTests.swift` (balances, history, day by day, correction, chart range, card contrast, bank colours). `BankHistory.Day` renamed `DayBalance`.
- 16:15 **Accounts build started in the LAPTOP's lane**: commit 3e78e66 on branch `design-preview`, plan = `handover/preview/plan_accounts.sh` (18 pictures, then `units`). Its pictures arrive on branch
  `design-preview-shots` as soon as its head is no longer d8aac5f (about 16:28, unit tests a few minutes later). Read them with:
      git fetch origin design-preview-shots && rm -rf /tmp/acc && mkdir /tmp/acc && git archive FETCH_HEAD shots | tar -x -C /tmp/acc && cat /tmp/acc/shots/status.txt /tmp/acc/shots/errors.txt
  **First job for whoever works next:** read them, fix compile errors if any, look at every picture, read units.txt.
- 16:18 **The cloud can save**: a real push of code and of a file under .github/workflows/ to `claude/cloud-check` was accepted. A push to `ios-money-parking` from the cloud is not tested; if refused use `claude/design-ready`
  (the full build runs there too, and its IPA can be installed). Leave `claude/cloud-check` alone; the laptop deletes it at the end.

## Seen in the motion recordings of f456ccd (all 18 sheets looked at, 16:17)
Good: tile-to-page zoom, digits rolling between months, hiding amounts, the category ribbon.
- **M1 Bug, important.** Insights & plans does not follow a month tapped on its own chart: the bar moves, but "Where it went" and "Payment details" stay on the old month until you go back. Cause: the three
  loading tasks (`summaryQuery` twice, `trendQuery`) hang on the List inside DashboardView's NavigationStack, which is off screen while Insights is on top, so they do not run. Fix: put them on the NavigationStack
  itself (own ViewModifier or function, the body is already long), and give the page the usual `MonthPicker(month: monthBinding)` on top so it says which month it shows and can be stepped.
- **M2 Year in review freezes while it opens** (about a second in the simulator), first says "RM 0.00", and a blue dot sits on the next-year arrow.
  Freeze: `calendar` in YearReviewView is a computed property that builds a new Calendar each time, and `miniMonthLabel` uses it inside a filter over every day, for 12 months (over 4,000 calendars per draw).
  Fix: build one calendar per draw (or cache it by language + first weekday + time zone), count the spending days per month in one pass, format each day's name once.
  RM 0.00: keep the figure invisible (same space) until the year is loaded, never a wrong amount. Same check for CategoryPaymentsView (`summary.categoryTotals[category] ?? 0` before loading).
  Dot: it is `yuejiUpdating`'s small moon (Views.swift:329). Show it only when loading takes longer than about 0.45 s, and at the top centre where nothing is underneath.
- **M3** Month title: old and new name overlap while they cross-fade ("Nov/December 2026"). Use the text's own `.contentTransition(.numericText())`: only the changed letters roll.
- **M4** Trend chart: the picked bar's amount is cut ("RM 128....") for two frames: `.fixedSize()` on the annotation text (also in YearMonthsChart).
- **M5** The first visit to each tab takes about a second in the simulator (unoptimised build on a small shared Mac, so no proof for the phone). Worth measuring with an optimised build before changing anything.
- **M6** The moon's caption: "9 days left" and the "This month" pill overlap for three frames; let the old one go at once.
- The recording helper now answers the system's notification question; before, it swallowed the first tap (launch and previousMonth were useless).
Order from here: Accounts pictures and unit tests -> M1, M2, M3, M4, M6 -> the N list (PLAN B) -> all checks -> ship 1.84.0 -> round 2.
- 18:32 Accounts pictures looked at and small flaws fixed; motion fixes M1-M4, M6 compile (653d4a1). N list written: all but the forms (N1, N2, N4, N5). Lane b builds it with plan_flaws.sh.
- 18:33 Version set to 1.84.0 (129), docs, templates and the parity file brought up to date (three views replaced in this batch taken out of it: BankWalletCard, BankBreathingBackground, GlassIconButton). Not shipped yet.
- 18:45 Lane build 653d4a1: all unit tests pass; motion M1, M3, M6 confirmed in the recordings. Year in review still rolled up from RM 0.00: fixed after that build (.id on the figure).
- 18:49 Flaw-list pictures (68dfecc) looked at in light, dark and accessibility size: good. First-launch Overview showed RM 0.00 rolling up: fixed. The 1.84.0 candidate is in both lanes (a: units + walk, b: forms). Round 2 (entry form) is written, not compiled: `handover/drafts/round2.patch` (git apply after 1.84.0 has shipped).
- 18:58 Candidate compiles without warnings; first launch shows the real total at once. Waiting for units, walk (lane a) and forms (lane b). The draft patch now also has entry details, receipts and the launch colour.
- 19:11 Candidate 1.84.0 (6049257): BUILD OK, no warnings, all unit tests pass, walkthrough 56 of 56; pictures looked at. Only `forms` (lane b) still running. Lane a now builds round 2.
- 19:23 Round 2 compiles (abcf7ae, no warnings); pictures good, five small flaws fixed after them. Waiting: forms of the 1.84.0 candidate (lane b), units of round 2 (lane a).
- 19:28 Round 2: all unit tests pass on abcf7ae; its forms are running in lane a. Draft patch now also has soft primary buttons, the friend row at large text, and version 1.85.0 (130).
- 19:30 **1.84.0 (129) shipped** to ios-money-parking (bd62783); all checks, units, walkthrough and forms passed first. Its full build runs until about 20:30; do not push there before 20:36.
- 19:30 Round 2 (1.85.0, 130) is in this branch now; lane b: pictures and forms on exactly these files.
- 19:43 1.85.0 candidate (e37912e) compiles; pictures in.
- 19:43 The "Build Android preview" job fails on 1.84.0 as it did on 1.83.0 and 1.82.0 (one device test, `nativeRecordingActionStaysUniqueAndWorksWithoutAnimations`): not from this run, android/ is hands off.
- 19:57 Forms pass on round 2 (abcf7ae, 7 of 7). Lane a: units and walk of the 1.85.0 candidate; lane b: forms on the same files.
- 20:10 Forms pass on the 1.85.0 candidate (e37912e). Lane b now builds `handover/drafts/tools.patch` (headline on the page for Net worth, Forecast, Tax relief, Car costs, Debt payoff), meant for 1.86.0.
- 20:22 Tool pages compile (7437c70). Seen: a first row's text is clipped by the section's corner unless its top inset is 12; fixed in the draft patch, with amounts and charts at accessibility sizes.
- 20:23 **1.85.0 candidate passed everything**: units, walkthrough 56 of 56, forms 7 of 7. App files of this branch = that candidate. Ship it (ship.py) once the full build of 1.84.0 (run 51419472526) has ended.
- 20:29 Full build of **1.84.0 (129) passed** (run 51419472526): it can be installed.
- 20:29 **1.85.0 (130) shipped** to ios-money-parking; its full build runs until about 21:30. No push there before 21:36.
- 20:34 Tool page headlines (4ef5616) looked at in light, dark and accessibility size: good. Lane a: units plus a recording of the entry form with the keyboard (`testEntry` in motion.swift).
- 20:57 Entry form recorded: keyboard opens by itself, tiles stay above it, Save sits on it, suggestions work. The shake was outside the cut; recorded again in lane a. Fixed: no "Use Other for su next time" while a name is half typed. Lane b: units and walk on the 1.86.0 files; **forms still to run** before shipping it.
- 21:19 The shake is confirmed in the recording (8694a04); both test entries were saved from the keyboard bar. Lane a now runs `forms` on the 1.86.0 files (plan_forms.sh); result arrives on claude/design-preview-shots in forms.txt about 22:10.
- 21:33 Full build of **1.85.0 (130) passed** (run 51431153546): the version to install. The Android preview job failed again as before this run.
- 21:34 1.86.0 (131) candidate = this branch: BUILD OK, no warnings, units pass, walkthrough 55 of 56 without a stop: "Budget savings: not found" on Insights & plans.
  That page has not changed since 1.85.0, whose walkthrough did find it, so a missed swipe is likely but not proven.
  **Before shipping 1.86.0:** (1) run `walk` again (plan_ship_a.sh) and see that all 56 are there; if it is missing again, look at the end of Insights & plans; (2) read forms.txt of lane a
  (8af4b88, due about 22:10); (3) ship. ios-money-parking is free for a push now.

- 22:27 Took over. Forms pass on the 1.86.0 files (8af4b88, 7 of 7). Lane a runs the walkthrough of 1.86.0 again. Round 3 (Friends, settling) is written as `handover/drafts/friends.patch`
  (git apply after 1.86.0 has shipped), for 1.87.0; lane b builds it with plan_friends.sh.
- 22:48 Friends compiles, pictures good in light, dark and accessibility size. Lane b builds rounds 3 and 4 with the Ledger's day strip; the draft patch holds all of it. Lane a: the walkthrough of 1.86.0 is still running.
- 22:57 Rounds 3 and 4 compile (01ac70f), pictures looked at, flaws fixed after them (ring cut at the left, RM 0.00 above a missed bill, day marks at large text). The 1.86.0 walkthrough missed "Budget savings" again (55 of 56, no stop; units pass): lane a counts the swipes to the end of Insights & plans.
- 23:12 Decision: rounds 3 and 4 go into 1.86.0 (131) together, one full build. Lane b: units and forms on that candidate; lane a: recordings, then the walkthrough.
- 23:13 Recordings (760ebfb): the end of Insights & plans can be reached and its last row tapped, so the walkthrough's "not found" is the test helper's, cause not found. Settling runs through to the review;
  confirming shows "Unable to save" ONLY because the sample ledger is read-only (`mutate` throws for isPreview); confirming in a real ledger was not tapped through, its saving code is unchanged and unit-tested.
  Fixed after it: the confirm label slid while saving; the Ledger's day jump stopped a little short. The 1.86.0 candidate (all rounds) is now this branch's app files: lane a units + walk, lane b forms.
- 23:32 Waiting for units + walk (lane a, 88be598) and forms (lane b, a46fd63) of the 1.86.0 candidate.
- 23:49 Candidate 1.86.0: 681 unit tests pass; walkthrough without a stop, 55 screens, "Budget savings" missed a third time. My earlier recording had November selected (a shorter page), so its cause is still open:
  lane a (a415986, plan_settle.sh) settles in a real ledger and tries whether a drag that begins on the trend chart scrolls the page. Lane b: forms still running.
- 23:59 Forms pass (7 of 7). Settling in a REAL ledger recorded from swipe to end (a415986): one swipe, Next, Confirm; the account rose by the amount, the sheet closed by itself, no alert. All checks of 1.86.0 passed; shipping.
- **Chart bug found** (older than this run): a slow drag that begins on the trend chart in Insights & plans does not scroll the page (moved 0 points); a quick swipe does, sometimes. Most likely why the walkthrough misses the last row.
  Fix for 1.87.0: `DragGesture(minimumDistance: 0)` in SpendingTrendChart and YearMonthsChart -> a tap plus a sideways drag; check with `motion testInsightsEnd` (plan_settle.sh).
  Also for 1.87.0: settlement details say "Linked: 手动" in every language (use sourceLabel).
- 00:00 1.86.0 (131) shipped to ios-money-parking (4d9ee23); no push there before 01:05. 1.87.0 (132) started in this branch: charts no longer hold the page, a friend's spending page, "Linked: Manual". Lane a: pictures, testInsightsEnd, units; lane b: walk.
- 00:13 1.87.0 so far compiles without warnings; pictures of a friend's spending page good. Waiting for the chart check, units, walk.
- 00:22 Chart fix confirmed: a drag from the chart scrolls (491 -> 30), tap and sideways drag still pick; units 681 pass; walkthrough finds **56 of 56, nothing to check**. Final 1.87.0 files (refund form, wording) now in both lanes: a pictures, units, forms; b walk.
- 00:40 1.87.0 candidate: units done, forms and walk running; the full build of 1.86.0 too.
- 00:55 1.87.0 candidate: walkthrough 56 of 56, nothing to check; 681 units pass; pictures good. Only forms (lane a, 22cfa09) and the 1.86.0 full build (run 51468684638) still running; then ship 1.87.0, not before 01:05.
- 01:04 Full build of **1.86.0 (131) passed** (run 51468684638): it can be installed.
- 01:05 Forms pass on the 1.87.0 files (7 of 7). **1.87.0 (132) shipped** to ios-money-parking; its full build runs until about 02:10, nobody has read the result yet. No push there before 02:12.
- Tools added: `preview/wait_for.sh` (waits for a lane's own build, use it instead of wait_shots.sh), `motion testSettle` / `testInsightsEnd` / `testEntry` / `testMotion` in a plan, driver argument `-previewSeed YES` (a small real ledger).
- Cloud session ends.

## Third cloud session (24 Dec, from 01:20)
- 01:37 Survey of pages not looked at (lane a, f6aaa87): Malay pages look good. Bank notices, review list, net settlement, Backup page and Challenges redesigned for 1.88.0 (133); lane b (b943f50) builds the first half. "RM" instead of "MYR" on pages (`Currency.shown`).
- 01:59 Notices build (b943f50): pictures good, all unit tests pass. Since then: Challenges, empty states, income kinds and purposes as tiles, version 1.88.0 (133). Lane a (5fd1a80): challenges and empty states; lane b: income, purposes, forms.
- 02:06 The new Challenges page CRASHED in lane a (5fd1a80): its list row never settled in height (UICollectionView layout loop; `LazyVGrid` with a GeometryReader in it, or `.fixedSize` around the whole headline). Rebuilt with plain rows and a Shape; lane a checks it. **Do not ship 1.88.0 before a_challenges shows the page.**
- 02:10 Full build of **1.87.0 (132) passed** (run 51479171073): it can be installed.
- 02:17 Challenges fixed: its pictures are good at every size, light and dark. Final files of the 1.88.0 (133) candidate = this branch: lane a pictures, units, walk; lane b forms.
- 02:17 Draft for 1.89.0 (134) in `handover/drafts/next.patch` (git apply after 1.88.0 has shipped; not compiled): Add account with bank tiles, splitting with friend chips and shares beside the names, shopping total on the page, import screenshot fields with names.
- 02:38 Candidate 1.88.0 (4796c60): BUILD OK, no warnings, all unit tests pass, pictures good. Walkthrough (lane a) and forms (lane b, ff5d50b) running; when both pass: ship 1.88.0 with ship.py (ios-money-parking is free). `drafts/next.patch` now brings version 1.89.0 (134) with it.
- 02:42 Walkthrough of the 1.88.0 candidate: 56 of 56, nothing to check. Only forms (lane b) left. Lane a builds the 1.89.0 draft.
- 02:50 Forms pass on the 1.88.0 files (7 of 7). Shipping 1.88.0 (133).
- 02:51 **1.88.0 (133) shipped** to ios-money-parking (f482f22); its full build runs until about 03:50. No push there before 03:56. 1.89.0 (134) is in this branch now (compile not confirmed): lane a (9c2e834) builds it.
- 02:58 First pictures of 1.89.0 (9c2e834): compiles without warnings; Add account and shopping good. The split sat six sections deep under More entry options; moved into the main form. Lane a: pictures, units, walk; lane b: forms on the same files.
- 03:10 1.89.0 (43c7133): BUILD OK, no warnings; main entry form, Add account, shopping good. Not seen yet: the switched-on split (plan_split.sh, driver ready), to run in lane a once its walkthrough has ended.
- 03:28 1.89.0 (43c7133): unit tests and walkthrough done, see next line; lane a (b22557e) takes the split pictures.
- 03:38 Split pictures good; two small flaws fixed. Final files of the 1.89.0 (134) candidate = this branch: lane a and b (005daa6 3b228cf ): pictures, units, walk; forms. Ship when all pass and the full build of 1.88.0 has ended (not before 03:56).
- 04:00 1.89.0 candidate still in both lanes; 1.88.0 full build checked, see below.
- 04:00 Full build of **1.88.0 (133) passed** (run 51495039534): it can be installed. The Android preview job failed as before. 1.89.0 (005daa6): pictures good, unit tests pass.
- 04:05 1.89.0 (005daa6): walkthrough result in lane a: 56 of 56 expected line `summary`; only forms (3b228cf, lane b) left before shipping.
- 04:15 Forms pass on the 1.89.0 files (7 of 7); walkthrough 56 of 56, unit tests pass. Shipping 1.89.0 (134).
- 04:15 **1.89.0 (134) shipped** to ios-money-parking; its full build runs until about 05:15, nobody has read the result yet. No push there before 05:21.
- Tools added: plan_survey.sh, plan_notices.sh, plan_split.sh, plan_final_a.sh; driver screens for notices, backups, challenges, split, addaccount; bank notices in the picture ledger.
- Cloud session ends.

## Laptop session (24 Dec, from 04:18)
- 05:05 Full build of **1.89.0 (134) FAILED** (run 51507415585) without naming a test or a compiler error. The version to install is still 1.88.0 (133). The build now says why it failed.
- 05:22 1.90.0: unit tests pass (fa04166). A recording showed that tapping Settle in the Friends list opened the friend's page: a button inside a link's row loses its tap on iOS 26.
  The row and the pill are two buttons now (93095d1); the recording 1f5e3d1 confirms: Settle opens the settle form, the row the friend, and back works.
- 05:32 Forms pass (7 of 7) on fa04166. The walkthrough with its new step "Settle with Amy" runs in the laptop's lane (939440c, branch design-preview, results on design-preview-shots).
- 05:39 1.91.0 is being compiled for the first time in the laptop's second lane (9cd2187).
- 05:58 **1.90.0 (135) shipped** to ios-money-parking (a656fca); full build run 51522311623, expected to end about 07:00. No push there before 07:05.
- 06:12 1.91.0 (12e9c3b): compiles without warnings; pictures good in light, dark and the largest text. Cut letters at the start of a line explained: iOS 26 rounds the corners (26 pt) of every
  section of a list, also of sections with a clear background. A text that starts or ends a section needs 12 pt of room (README, section 8).
- 06:22 A recording showed "1 new record - Bank - TNG" after settling with a friend; fixed, with a unit test (b47f407). 1.92.0 compiles (22475c4), account logos look right; `testAccountRow` passes.
- 06:50 1.91.0 (b47f407) in the lanes: forms in design-preview-b (4cd94b5), profile + walkthrough + units in design-preview (3b47ef3). Not shipped yet: the menu with the kinds of entry was never
  opened by a test, because the row reports its whole width as the capsule's frame and the test tapped beside it; a corrected test (taps 50 pt from the left) runs with 1.92.0 in claude/design-preview-b (6d04016).
- 06:50 1.92.0 (988fe12) pictures good: income on one page, account logos in every form, one Save tick. Profile of tapping +: ~1.4 s of ordinary form building per opening in a debug build; to be measured in an optimised build.
- 06:54 Full build of **1.90.0 (135) passed** (run 51522311623): it can be installed. 1.89.0's failure was probably the build machine. The Android preview job failed as before.
- 07:06 Walkthrough (57 screens, nothing to check), forms (7 of 7) and unit tests pass on the 1.91.0 files. **1.91.0 (136) shipped** to ios-money-parking (4db7482). No push there before 08:12.
- 07:06 The menu with the kinds of entry opens with a tap on the capsule while the number pad is up. After closing it and hiding the pad, a second tap did nothing in one recording;
  a sharper test (six openings in a row, 03794c7 in claude/design-preview) says whether that is real.

## Fourth cloud session (24 Dec, from 09:20)
- 09:22 Full build of **1.91.0 (136) passed** (run 51532727504): it can be installed.
- 09:22 The laptop's 1.92.0 (137) was only in the lanes: d0a7513 walkthrough 57 of 57, b9b0cfb forms 7 of 7, 30b85ee unit tests, menu opens at the first tap in 4 of 4. Taken from there into this branch; proven the same files by building the lane's tree again.
- **Held back: the laptop's change to `YueJi/LocalStore.swift`** (a remembered read, and the safety copy before a change made from the ledger in memory). It is faster, but it touches what protects saved data, which this run may not change.
  It is in `handover/drafts/localstore_held_back.patch`; its two new tests stay, they describe the store as it is too. **Laptop: don't bring it in with the next batch; the owner decides.**
- `push_preview.py` run from the repository itself now uses the cloud's lanes by itself (none -> claude/design-preview, --b -> claude/design-preview-b).
- 09:23 The files that ship are in both cloud lanes: units and walk, and forms. If all pass: ship 1.92.0; ios-money-parking is free.
- 09:26 Draft for 1.93.0 (138) in `handover/drafts/v193.patch` (git apply after 1.92.0 has shipped; not compiled): Add on a savings goal's row, a bill's possible payment answered under the bill,
  headlines closer to their first card. Looked at with plan_93a.sh, which needs a free lane.
- The 4.8 s of the first visit to Tools in the laptop's stopwatch run ("festival") is a stall of the build machine: the other two runs of the same build don't have it.
- 09:44 1.92.0 as shipped (abac37b): BUILD OK, no warnings, unit tests pass, walkthrough 57 of 57. Forms still running (fed5104, lane b). Lane a builds 1.93.0 (9e2c221).
- 09:58 Forms pass (7 of 7). **1.92.0 (137) shipped** (see the newest commit of ios-money-parking); its full build runs until about 11:00. No push there before 65 minutes after 09:58.

## Laptop session (24 Dec, from 10:00)
- 10:01 Laptop has taken over again right after 1.92.0 (137) shipped (810f903, full build run 51560753384, ends about 10:55). **No push to ios-money-parking before 11:05.**
- 1.93.0 (138) is in this branch now, compile not confirmed: the draft v193.patch (goals, bills, headlines) plus a sheet of tiles for the kind of entry, a bar with Save and Done above every number pad,
  shortcuts on the app icon (add, income, transfer, scan), a tidier settlement page. Builds: 523861a (design-preview), d66a4af (design-preview-b); the draft alone 9e2c221 (claude/design-preview).
- The held-back LocalStore change stays out.
- 10:22 The files of 1.93.0 are final in this branch (187e6af plus this note): BUILD OK without warnings, pictures of the changed pages good in light and dark. Running: units, icon shortcuts, walkthrough (7932c49, claude/design-preview),
  forms (a1ad50f, claude/design-preview-b), the sheet of kinds recorded (c174581, design-preview), every page dark and in Chinese (2f8d98b, design-preview-b). To ship at 11:05 or later if all pass.
- 1.94.0 (139) is only on the laptop so far: the trip pages and the savings goal form.
- 10:48 1.93.0: units pass; kinds sheet, quick income, goal and bill in one tap and the settlement page recorded and good. **Open:** a shortcut from the icon opens its form while the app runs, but in the recording
  nothing opened with the app closed (menu still open 20 s after the tap). `testIconCold` (e8924ae, design-preview-b) looks at that second by second. If it is the app: fix it or take the shortcuts out before 1.93.0 ships.
- 1.94.0 (139), still only on the laptop: also the month comparison (biggest changes first), soft tiles in the medium widget (links checked, open and closed), a trip switch in the entry form.
- 11:01 Full build of **1.92.0 (137) passed** (run 51560753384): IPA `YueJi-1.92.0-build137-run283`, kept until 31 December.
- 11:14 1.93.0: walkthrough 57 of 57, forms 7 of 7, units pass. Found while reading: a window that iOS remembers (the app was closed in the background) connects again without `configurationForConnecting`,
  so the icon's shortcut was lost there. `IconShortcutScene` now listens in `willConnectTo` as well (9b6f50c). Test with the app closed four ways: de0013b, claude/design-preview. Ship after that.
- 1.94.0 (139), laptop only: walkthrough of the second build 57 of 57, nothing to check; pictures light, dark, largest text, Malay, Chinese good. Running: units and a whole trip (ea794ec, design-preview-b),
  pictures for the before-and-after page (0c293b8, design-preview), walkthrough again (c470cf7, claude/design-preview-b).
- 11:30 **1.93.0 (138) shipped** (365933b). The icon's shortcut with the app closed works: tapped by its place, "New entry" starts the app and opens the form in 2 s (de0013b). XCUITest's own `tap()` on something of the Home Screen
  does nothing after `app.terminate()`, not even on the icon itself: tap by coordinates there. No push to ios-money-parking before 12:35.
- 1.94.0 (139): found in the recording of a whole trip: "Add expense" on a trip's page opened with "0.00" typed in, so 45 became 0.0045. It starts empty now, with the number pad up and the trip on (`startingTrip`). Forms: 3e90551, claude/design-preview-b.
- 11:40 1.94.0 (139), laptop only: the new entry of a trip is right now (keyboard by itself, amount empty, trip on; f28ab83), units pass (exit 0). A tap on a day's bar of a trip takes the list to that day.
  The files that ship are in two lanes: a whole trip, the bars and units (948b35b, design-preview), walkthrough (b3da65e, claude/design-preview). Forms of the build before: 3e90551, claude/design-preview-b.
  Ship at 12:35 or later if all pass. It is the last version of this run: its full build has to finish before 14:39.
- 11:56 948b35b: compiles without warnings; a whole trip (new, friend, entry, choose, delete) right from start to end; a tap on a day's bar brings that day to the middle of the page
  (a List maps every anchor that is not top or bottom to the centre). Its heading is tinted for 2.5 s now (not built yet).
- 11:56 Being tested: the icon's shortcuts after an UPDATE (plan_94u.sh, 5035b51, design-preview-b): 1.92.0 opened, 1.94.0 installed over it. iOS may keep the old window and never ask for a scene
  configuration; then nobody registers the shortcuts until the app is closed in the app switcher once.
- 12:20 **1.94.0 (139) shipped** (9bec0cd). 1.93.0's full build passed at 12:12 (run 51575774387, 42 min). The icon after an update, tested with 1.92.0 → 1.94.0: the app opens normally, and all four
  shortcuts are there after the first start; "Transfer" with the app closed opens the form (5035b51). No push to ios-money-parking before 13:25.
- 12:20 The owner's NEW wish (24 Dec, 20:05 and 20:10 local): "make the app visual look more elegant and beautiful, fulfil user satisfaction" and "Animation have to be cool and amaze user, give user the best ever
  experience". That is **1.95.0 (140)**, done by the laptop in another folder (branch laptop/moon, not pushed yet): one matched set of softer colours, the sky on every page, a real photographed moon (NASA) that waxes,
  calmer bank cards; motion: the opening's moon flies to its place, a gold star from Save to the total, light over the cards. Name, icon, layout stay. Cloud: don't start a second look.
- 13:08 1.95.0 (140) is in this branch now (laptop/moon merged). Built twice: compiles without errors or warnings, 709 unit tests pass (5b4678e), pictures light, dark and Christmas good; recordings good: the opening's moon to the total,
  the star from Save and the total rolling, a tap on the moon, cards rising with light over them, the ring. Changed since and being built (all four lanes, final files): the opening's name is whole before the app appears
  (it froze half drawn while the page was built), the chosen tab in the app's colour (no `toolbarColorScheme` for `.tabBar` on iOS 26), faces landing, the landing's sparks. Pictures ac6d17a design-preview, units and recordings
  bd09b13 design-preview-b, walkthrough 32e6fef claude/design-preview, forms 474f9dd claude/design-preview-b. Ships when 1.94.0's full build (51583389753) is through and these pass; nobody pushes to ios-money-parking before that.
- 13:15 Full build of **1.94.0 (139) passed** (run 51583389753, 54 min): IPA `YueJi-1.94.0-build139-run285`, kept until 31 December; the owner has the link. ios-money-parking is free for 1.95.0.
- 13:22 **1.95.0 (140) shipped** (952f2b3), full build running. On exactly these files: compiles without errors or warnings (ac6d17a), 715 unit tests pass (b500c86), pictures of 22 pages in the light look good. Still running beside it: pictures by night,
  in Chinese and Malay and with large text (ac6d17a, design-preview), recordings (b500c86, design-preview-b), walkthrough (32e6fef, claude/design-preview), forms (474f9dd, claude/design-preview-b). **No push to ios-money-parking before 14:27**
  unless one of these finds a fault worth cancelling the build for.
- 13:27 **1.95.0 (140) shipped again** (c86f964), same version: the dark sky by day, dawn and dusk had a brown corner; it has its own colours now, blue to violet and rose, and a test that says so (`testDarkSkyIsNeverBrown`).
  That push cancelled the build of 952f2b3; the new full build is **51594625261**. The night pictures, Chinese, Malay and large text are good (ac6d17a). Dark pictures by day and unit tests of the final files: 7ea3405, design-preview.
  **No push to ios-money-parking before 14:32** unless something real is found.
- 13:34 **1.95.0 (140) shipped a third time** (3e3541e), same version. The recording of the final files showed no star after Save: a total is made anew (`.id`) once the figures are read, and the old one's `onDisappear`
  came after the new one's `onGeometryChange` and wiped out its place; on the Ledger always, on the Overview by chance, and after a change of tab too. Each total has its own `StagePlace` now (`StageMark`), with a test.
  Also: the Ledger's "Loading" row lets the sky through. Walkthrough 32e6fef: 57 screens, never stopped, nothing to check. Being recorded with three saves: dc4aa6f, design-preview-b.
  That push cancelled the build of c86f964. **No push to ios-money-parking before 14:40** unless something real is found.
- 13:55 **1.95.0 (140) shipped a fourth time** (651c281), same version. dc4aa6f proved: the star flies from the Overview and from the Ledger, but not after a change of tab: a list row gets `onDisappear` with its tab and no `onAppear`
  when the tab comes back. A total now keeps its place for as long as its view lives (`StageMark` only listens to the geometry; the stage holds it weakly). Forms 474f9dd: 7 of 7; units 7ea3405: 716 pass; dark sky good at 7, 13, 18 and 21 h.
  Being recorded with four saves (Overview, Ledger, Overview again, Overview scrolled down): 0d5da71, design-preview-b. That push cancelled the build of 3e3541e. **No push to ios-money-parking before 15:05.**
- 13:58 **1.95.0 (140) shipped a fifth time** (f48cb17), same version: the moon answers each tap once (scrolled back into view after a tap it went dark and filled again). Full build **51599612527**, began 13:58, expected 14:40 to 15:00.
- 14:25 Correction to 13:55: the third save had no star because the total was out of sight, not because of the tab. After a save on the Ledger the Overview scrolls down to that entry when it is opened within 15 seconds (`savedFocusTarget`).
  Final files (d48a1cd, 0d5da71): 717 unit tests pass; stars from the Overview and the Ledger; none when the total is scrolled away, as meant; the moon stays lit. Next version: the Overview keeps its place after a save made on another tab.
- 14:55 **1.95.0 (140) passed**: run 51599612527, 57 minutes, all unit and UI tests, walkthrough 57 screens, never stopped. IPA `YueJi-1.95.0-build140-run290`, kept until 31 December. The owner has the link.
- 14:39 The 24 hours are over. The cloud design task and the laptop's hourly job are switched off; the three-hourly build check stays.
- 14:58 **1.96.0 (141) shipped** (9e30992): the Home Screen widgets lie on the app's sky with its colours (`WidgetSky`, `WidgetLook` in `WidgetSnapshot.swift`, shared by app, extension and the guide's picture), small words at 4.5:1 or
  better on it, tiles on a white veil; after a save on another tab the Overview keeps its place with the total in view. Lanes: 188fa99 (recording: total in view, third star flies), 7456a2e (pictures light, dark, zh, ms, guide; 719 unit tests, 0 failures).
- 15:49 The owner: "I prefer the previous app colour and its font", Wise's card "isnt the same as the other bank simultaneously pop up", "focus on haptics and sound to enhance user experience", "I want that design elegant
  and beautiful interesting". **Colours and font are 1.94.0's and stay so.** Elegance and interest come through the moon, light, motion, sound and touch.
- 15:49 **1.97.0 (142) shipped** (7548d52, run 51618374330): 1.94.0's colours and font; one clock for everything that comes in together (`Entrance`); light on the cards with its own clock (`PassingLight`); official marks for Wise,
  GrabPay, ShopeePay and Bank Rakyat. Lanes: 718 unit tests, 0 failures (d791edb); film of the cards (0f1cb1e): 45, 85, 125, 165, 205, 246, 290 ms, light over all of them after they stand. It cancelled 1.96.0's build.
- 16:45 **1.98.0 (143) shipped** (09ae9c0): `Feedback.swift`, one voice for ear and hand; 23 sounds and 3 notices of one family (`scripts/generate_sounds.py`); Settings › Appearance & language › Sound & touch with four samples.
  The bank cards now stand up inside their rows (before, each rose with its lower edge cut straight). The owner said "nope" to a melody of the month: not in the app.
  A private page to listen to them (today's beside the new ones) is with the owner.
- 16:43 **1.97.0 (142) passed**: run 51618374330, 54 minutes. IPA `YueJi-1.97.0-build142-run292`, kept until 31 December. The owner has the link. 1.98.0 waited for it, because the owner had just asked for that link.
- 17:36 **1.98.0 (143) passed**: run 51627660786, 51 minutes. IPA `YueJi-1.98.0-build143-run293`, kept until 31 December. The owner has the link. Final state in the lanes: 723 unit tests, 0 failures (9678959); sliding over the bars
  (3ce7b3b); the bank cards standing up (e6b8ef3); when each sound and touch plays (396e0c5). Nobody has felt the touches on a real iPhone yet.
- 25 December, 02:28 The before-and-after page and the listening page match 1.98.0. The laptop slept from about 17:00 to 02:26, so the owner got the link late: a watcher on the laptop doesn't run while it sleeps.
25 December, 13:05: **1.99.0 (144) shipped.** Checked before: 747 unit tests, 8 of 8 form tests and the walk (58 screens, nothing to check) on the tree of 12:30; pictures of every new page in three languages, large text and dark, recordings from tap to tap (stars, path, missing day, 7 days). Changed after those: the sheet of long runs became a piece of night sky, a page that is saving steps back behind a veil, the cross stays inside its round (pictures of the first two looked at, the third is two lines). Still running beside the build: forms and walk on the newest tree, the cost of the living moon at rest, the greeting film.
Next: 2.0.0 (145): the year's story (offered from 15 December to the end of January) told by the moon as one journey through the night sky instead of flat coloured cards; a card for it on the Overview in season.
- 25 December, 05:48 UTC: **1.99.0 (144) passed**: run 51728818497, 45 minutes. IPA `YueJi-1.99.0-build144-run294` (artifact 17827689676), kept until 1 January. The owner has the link. ios-money-parking is free for 2.0.0.
  Lanes on its final files: walk 58 pages, never stopped (6577787); the living moon costs 9 to 14.5 % of one core in the simulator while the Overview lies there, 0 % with animations off (01b0d4f), so from 2.0.0 it settles after 40 s.
- 25 December, 05:50 to 08:40 UTC: **2.0.0 (145) is ready.** The year's story, told by the smiling moon.
  What it is: nine scenes, one journey through one night sky (`YearStoryStage.swift` works out every moment from the scene and its clock, `YearStoryArt.swift` draws it, `YearStoryViews.swift` is the page). The star writes the year;
  the months rise as a town by night, the dearest one turns gold; the kinds of spending are planets, the biggest nearest; then the place, the dearest day, the calmest month, every day written down as a star; last the year and a picture to share.
  Tap right or left, hold to stop, swipe, pull down to close. Amounts follow the Overview's eye, the picture to share never has any. VoiceOver moves by hand and reads each scene. Reduce Motion: each scene stands finished, the next fades in.
  Offered from 15 December to the end of January: a card on the Overview (the star writes the year once, as soon as the card is in view), Tools > Year in review, and **once by the moon itself** (`MoonOffer`): after its first greeting it hops and says
  "I made a story of your year!" with a gold Play button; the story grows out of the moon and goes back into it. Not said again after it was seen for 3 seconds (key `yearStory.offered.v1` holds the year; a year that has since become whole is offered once more).
  Gold buttons (Play, Continue, Share) get the light that passes over the bank cards, once (`GoldCapsule`).
  The living moon settles after 40 s without a touch, and rests while the story lies over it.
  Fixed on the way: Share at the end began the whole story anew (a cover attached in a List row; see section 8 of README), the moon's glow, one test of the star's handwriting that allowed too little.
- 25 December, 08:43 UTC: **2.0.0 (145) shipped** (bdc6997). The season's card stands below Budget and not above it: there it pushed the budget off the first screen for six weeks.
  09:48 UTC: **passed**, run 51755465791, 65 minutes. IPA artifact 17839468001, kept until 1 January. The owner has the link.
- 25 December, about 08:50 UTC: The owner: "Can you change the app icon and notification icon too". Four icons are built in: Moon (the smiling moon of the app, the new one everybody gets), Hello (its face, near), Night, and Classic
  (the old one). They are chosen in Settings, Appearance & language. A private page with all four is with the owner; without an answer Moon stays the new icon.
  iOS has no separate notification icon: a notification always shows the icon that is worn.
- **2.1.0 (146)**: the icons (`AppIconViews.swift`, `scripts/generate_icon.py`), a jar of stars on every savings goal (`StarJar.swift`: each star falls by its own small physics; tap or tilt it), the moon beside the amount in
  every form (`AmountMoon.swift`), the star's flight on its own clock (`StarClock`), empty pages in the app's own layout (`IslandEmptyState`). Files: laptop/better.
  Tried in the lanes: 766 unit tests; the icon's change in the simulator (d10): the first change is taken, all later ones are refused with code 35 because the simulator can't show iOS's own message about it, whose
  token is then never given back. The app asks again three times (0.7, 1.4, 2.4 s), stops at once if the icon has changed after all, and otherwise says so in its own words, right where it was tapped.
- **2.2.0 (147)**, in work on laptop/moon: a star that carries money from one bank card to another (`MoonStage.expectMove/carryMove`), the months' moons under the runs of days (`MoonShelf.swift`), and the daily reminder in the
  moon's voice, only for days with nothing written down (`MoonReminder.swift`). Lane recordings: `testCardStar`, `testMoonShelf`, `testReminder`; driver `driver220.swift` (it needs 2.2.0's files), `plan_220a.sh`.
- 25 December, 11:38 UTC: **2.1.0 (146) passed**, run 51771689660, 61 minutes. IPA artifact 17845049674, kept until 1 January. The owner has the link. The simulator takes only the first change of an alternate icon (a known limit of
  the simulator); on a phone the choice can be changed as often as wanted.
- 25 December, about 11:50 UTC, the owner's brief (sent twice): the page where an expense is written down "is already well-designed", keep it as the baseline and bring **every other part of the app** (home, charts, accounts, settings,
  navigation) up to it: fewer taps, clear hierarchy, the same palette, corners, type, space and icons. Rules that came of it: `docs/apple-native-design.md`, "Every page on the entry form's standard (2.2.0)".
- **2.2.0 (147)** holds that redesign and what was ready before it: a star between two bank cards, the months' moons, the reminder in the moon's voice, the savings jar on the Home Screen.
  The redesign in short: one month capsule with a sheet of the year (`PeriodPicker.swift`), tiles under a page's figure (`QuickActionBar`), rows with one tile and the value at the end (`IslandRowLabel`), chips for filters
  (`ChipPicker`), finished things folded into one row with their number, pushed pages plain with a small title, + writes an entry on all five tabs, Settings in four cards, Parking rebuilt (one card, tiles, dial, map).
  Found on the way: any call on `CMMotionActivityManager`, even `stopActivityUpdates()`, makes iOS ask about Motion & Fitness. Signed-in people were asked with the parking timer off. Now it is only stopped where it runs.
  Lanes: `plan_230a.sh` to `plan_230f.sh` and `plan_230w.sh` with `driver220.swift` (new screens: billpage claimpage claimlist incomepage taxsum pricescan priceitem budgetsaved export months invest stock… parkdetail guidewall).
  Unit tests: 0 failures (cbde0e8).
- Next: **2.3.0**, a story for each month (`laptop/story`, only syntax checked so far).
- 25 December, about 16:30 UTC: **2.2.0 (147) passed**, run 51799523203, 60 minutes. IPA artifact 17856941048, kept until 1 January. The owner has the link.
- 26 December, the owner's wishes for 2.3.0, in their words: "make the design more user convienient and styles elegant"; "when festival end, there are no more decoration pop up ady, plsss enhance user experience , most important design and
  animation"; "make sure all these celebration dont affect those font and content"; "Make sure that every corner has elegant , clean and beautiful design and style".
- **2.3.0 (148)** holds six things.
  1. **A sky for every day** (`SkyViews.swift`, `FestivalSkies.swift`, `SkyRoom.swift`): something quiet flies by on ordinary days too (kites, paper planes, seeds, bubbles, butterflies, blossoms, balloons, lanterns), a festival has its own.
     It lives only in the free space beside the title and above the first card: `SkyRoom` measures what words, figures and buttons take and the sky keeps out of it. Switch: Settings, Appearance & language.
  2. **A story for each month** beside the year's, and Home shortcuts the owner of the phone chooses (`HomeShortcuts.swift`).
  3. **The reward for saving leaves the words alone:** no gold runs through the total any more. The light runs along the coloured bar (`RibbonLight`), and the star flies around the words (`StarWay`): down the lane between the month's switcher and
     the count to a total, along the screen's edge to a bank card, behind the balances from card to card. `DesignTests` hold it to that for 375, 402 and 440 points.
  4. **The pages nobody opens often**, all looked at in pictures: imports, editors, pickers, tax relief, claims, statements, price lists, parking on the Lock Screen, the recovery page, AI research (one company and two), and both PDFs, which are drawn
     by `ReportPaper.swift` now. What the phone itself asks (camera, place, motion, photos) and what Shortcuts say speak all three languages (`InfoPlist.xcstrings`; `check_project.py` watches it).
  5. **Celebrations in their own window** (`MoonCelebration.swift`): the moon of "15 days in a row" used to lie on the buttons behind its card and its stars flew over the words there. The card now has a window of sky at its top, at the hour it is;
     moon, stars and clouds stay inside it, the words stand below on plain card. Notices ("Saved", money in) are solid (`NotificationBannerSurface`): through glass the page's title and a balloon shone between their words.
  6. **Fewer taps:** holding the app's icon offers a new entry and the first three of one's own Overview shortcuts (`IconShortcut.items(stored:)`; the page opens through `HomeShortcut.destination`). Amounts that may be negative keep the number pad and get a ± key
     (`signedAmount`). Two companies can be compared check by check (`ResearchComparisonCards`). Lists to choose from have one round tick (`ChoiceTick`), and a server's time reads like the app's own dates (`momentLabel(text:)`).
     What the icon opens keeps amounts hidden when the Overview's eye hides them.
  Lanes: `plan_244a.sh` to `plan_244d.sh`, `plan_246c.sh`, `plan_247.sh` (the first day, with nothing written down: `-previewBare YES|first`), `plan_249d.sh` (parking timer and widgets, signed), driver `driver242.swift`, pages `pages242.py`; `testIconHold` holds the icon on the Home Screen. 807 unit tests on the state before the last pages: 0 failures.
- 26 December, 09:18 UTC: **2.3.0 (148) passed**, run 51920401274, 63 minutes. IPA artifact 17903682001, kept until 2 January 2027. The owner has the link.
- The parking timer on a signed simulator (`plan_251.sh`, `testParkingCard`): the island is empty for some seconds after the very first start, because iOS is still waking the widget extension; after 25 seconds the island, the opened island and the
  Lock Screen card are all there. What was wrong with it was its layout (next version). In a debug build on a busy simulator iOS also gives up on the widgets ("Disallowing reload due to bad extension" in chronod's log): the fourteen
  placeholders need more than the 30 seconds it allows, and it tries again a day later. That is why the widget gallery answered "No Results for 月记" there. Measure widgets only with `signed` and `optimised` together (`plan_262d.sh`).
- 26 December, evening, the owner's wish for the next version, in their words: "Ensure that every corner of the app has a clear layout and easy to operate, the most important it has elegant and wonderful design".
- **2.4.0 (149)** holds six things.
  1. **Every festival is drawn** (`FestivalArt.swift`, `FestivalSkies.swift`): lanterns and red packets, crescent and ketupat, lamps, lotus, marigolds, rice, gong, hibiscus, flag, moon kites, mooncakes, the fir tree. They replace the emoji, in the hand the moon is drawn in.
     The flourish after a touch on the moon brings the same things, and all of it passes behind the national flag. A long greeting takes a shorter date, so the sky keeps its size (`SkyHead.fitting`).
  2. **The star path knows the festivals** (`Festival.days(in:)`, `FestivalMark`): one that is still ahead waits with its drawing and its name, one that has passed leaves its sticker on the day's star.
  3. **The parking timer** says the whole place, plate and bay on the Lock Screen and in the opened island (`YueJiWidgets.swift`); before, all three were cut.
  4. **No page is ever blank**: whatever can be empty shows the moon and one sentence, and nobody is told they "missed" a day before their first entry.
  5. Solid buttons answer a press like everything else (0.97 and a little lighter).
  6. **Both Raya days as Malaysia keeps them** (`rayaDates`, `hajiDates` in `ElegantStyle.swift`, until 2030): iOS only has the calendar of Mecca, which is mostly a day ahead. 2027: Aidilfitri Wed 10 March, Haji Mon 17 May.
     From 2028 they are the expected dates; check them once a year when the federal list comes out in August (kabinet.gov.my), together with Thaipusam, Wesak and Deepavali.
  Its first full build (run 51955339683, 13:36 to 14:36 UTC) failed on one UI test, `testAMissingDayIsFilledInOnTheStarPath`: it still expected the word "Missing" on a day before the first entry, which point 4 leaves empty on purpose. Everything
  else passed. The test now takes either and checks that taking a day back leaves it as it was; shipped again at 14:45 UTC. `build-ipa-only.yml` is only for a commit whose tests all passed. After a change to words a UI test reads, search `YueJiUITests` for them.
  Lanes: `plan_260a.sh` (festivals), `plan_260b.sh` (empty pages and all unit tests), `plan_262c.sh` (timer in five states), `plan_264.sh` (long greetings, star path), and `plan_263a.sh` to `plan_263d.sh`: `testEveryPage` opens 199 pages one after another,
  measures every element and asks Apple's accessibility audit about small targets, cut words and weak contrast; `ocr.swift` reads the pictures for words that end in "…". `layout.py` lists what is too small, too close or off the margin.
