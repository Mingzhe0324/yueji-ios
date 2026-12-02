# Android migration acceptance list

The requested target is the existing iOS app's behavior, not just a demo. This list must remain explicit until parity is verified. A checked implementation still needs the device checks below; a successful APK build alone does not establish parity.

Design direction updated by the user on 2026-12-02: preserve iOS functionality, but use an Android-native Material 3 presentation instead of copying iOS layout. `ios-view-parity.json` inventories 248 detected SwiftUI views and reusable components, with separate behavior/design statuses and Android implementation mappings. Design status now means equivalent usability and reviewed Android adaptation, not pixel equality. This number is NOT a count of user features. `node scripts/audit_android_parity.mjs` detects unmapped source additions; `--require-complete` rejects any claim of completed parity while reviews remain. Verified entries require evidence. Core ledger, background services, permissions and data compatibility still need the independent checks below; view inventory alone cannot establish parity.

Material 3 refresh: tonal blue light/dark palette, native navigation bar and floating recording action, dashboard balance/budget cards, compact statistics/plans actions, top app bars in editors, short edit-entry transition, real-value balance crossfade and animated budget progress, successful-save snackbar. All custom motion respects the in-app preference and system animator setting. No continuous decorative animation or artificial balance counting. Runtime verification pending.

## Implemented in the current branch

- Accounts, opening balances, manual income/expense, editing and guarded deletion.
- Account transfers with both balance legs; a second notification can link without posting twice.
- Categories, search, weekday dates, budget-excluded expenses, monthly base budget, itemized purchases, manual place labels, monthly category reports and CSV export.
- Multiple split objects, exact equal/custom shares, one other payer, lending/borrowing.
- Full/partial repayment, opposing-debt offsets, net cash settlements, explicit excess-receipt credit.
- Merchant refund linked to original purchase, proportional/custom refund allocation, return of overpaid money to a split object. Original receipts are preserved.
- Separate reimbursement claims for self-paid or other-paid expenses, partial receipts and explicit positive rounding difference.
- Unified manual/notification transaction forms and visible fixed save action.
- Local opt-in notification listener with selected application/account mappings, conservative completed-payment rules, pending review, ignore, replay prevention and cross-source duplicate review.
- Android JSON backup export/validated restore; backward read of 0.1 preview format. Restore retains a local pre-restore copy.
- Simple share-sheet statements and light/dark theme.
- Income allocations raise that income's month budget; exact repeating weekly/monthly/yearly templates with explicit posting and linking to already-recorded payments; savings goals track an existing account balance without inventing cash movements. These passed run 46660739848.
- Monthly base-budget overrides and monthly category limits, excluding outside-budget expenses from limit usage while retaining all spending in reports. Backup format 4 preserves these settings and reads formats 1–3. Run 46663686364 passed.
- Shared presentation now follows iOS IslandTheme system-blue/grouped panels, 26dp card corners, capsule navigation and DaylightPalette color anchors. Appearance controls, overview amount hiding, animation preference/system reduced-motion behavior and foreground cash-direction sounds use the original iOS WAV files. Visual/device and new regression verification pending; this is not full screen-by-screen parity.

## Still to implement or validate before calling this a complete port

- iOS ledger v6 import/export with full settlement audit semantics and lossless fixtures; existing production cloud compatibility, sign-in, offline retries and conflicts.
- Mixed-purpose receipts, credit application to new purchases and short-payment write-offs. Other-paid purchases currently support me and that payer, consistent with the existing iOS validation rule.
- Background recurring reminders/automation, currency rates, charges, receipt scan, full reports/year review. Monthly/category budgets are implemented, with verification pending.
- PDF statement extraction/reconciliation for all supported banks and TNG, duplicate import prevention.
- Places search and coordinates, vehicles, parking session recovery and automatic parking detection on Android; physical permission/background/battery tests.
- Investment tracking/research/education and backend authentication parity.
- Complete Chinese/English/Malay localization, screen-by-screen layout and interaction parity, opening animation, refined animations and reduced-motion checks. Foreground sound/haptic/appearance controls and background result channels with original incoming/outgoing/reminder sounds are implemented; new device tests pending and not all iOS feedback cues are ported. Notification permission is requested from settings, not on launch; pending items use reminder sounds and advertise no confirmed account movement.
- Process-independent external backup retry/scheduling and encrypted credential storage. User-selected-folder backup after writes and a corrupt-file restore entry point are implemented; original damaged files are preserved. External document-provider behavior still needs device checks.
- Additional provider-specific notification fixtures, real bank/TNG/Grab notification delivery, multiple cards per app and notification edits/reposts.
- Stable CI-managed preview and release signing without committing credentials, privacy/deletion controls and store release review.

## Verification

Run unit tests, lint, APK build and emulator flow tests in `build-android.yml`. Regression tests cover both cash directions, refund before/after repayment, exact sen allocation across varied amounts, claims independent of payer debt, rounding, failed/stale operations, backup round trips, advertising/authorization holds and duplicate notices. Run 46611672240 passed compilation, lint, 17 JVM tests and both Android 15 emulator flows (first entry/account persistence and returning a refunded share with a visible Save button). Later edits require a new run.

Physical testing still required: install/update, process kill and recovery, exported backup on another phone, screen rotation during edits/writes, small screens and large text, notification permission revoke/regrant, actual financial notification formats. Do not describe these as passed based on compilation or unit tests.

Run 46661755875 passed the external-backup and stricter backup/notification validation changes. Run 46662079423 failed during dependency resolution (Maven Central HTTP 429), before tests; visual changes from that revision remain unverified. No percentage-complete claim is made until the missing modules and physical tests above are completed.

Run 46805829360 (commit c4afb6f, 2026-12-02) passed compilation, lint, 28 JVM tests and 6 Android 15 emulator tests. Added checks verify hidden overview amounts are absent from accessibility text without changing ledger data, and result notifications use the outgoing channel, retain one alert per source notice and do not disclose raw bank text. The generated empty-ledger light-mode screenshot was visually inspected: grouped white panels, blue actions, capsule navigation and readable system bars are present. Dark mode, populated screens, physical audio playback, large text and complete iOS layout equivalence remain unverified. Runtime permission and channel behavior still need physical-device checks. APK is a preview, not a complete port.
