# YueJi Android preview

Independent Kotlin / Jetpack Compose Android app, Android 8.0 or newer. This is a local prototype, not feature parity with YueJi for iOS and not a Play Store release.

Implemented: accounts, manual income/expenses, two-sided transfers, split objects, net settlement, linked merchant refunds and money returned to others, reimbursement claims/receipts, conservative notification capture/review, monthly budget, weekday ledger dates and Android backup export/restore. Linked accounting records are guarded against destructive edits. See [the exact parity and verification checklist](PARITY.md).

This is **not yet the complete iOS port**: cloud/iOS migration, PDF reconciliation, parking, recurring/savings, full reporting, investments and other checklist items remain. Export a backup before uninstalling; uninstalling removes local data. Existing iOS cloud records are not accessed or changed.

## Build

Use JDK 17, Android SDK 35 and Gradle 8.11.1:

```sh
gradle --no-daemon -p android testDebugUnitTest lintDebug assembleDebug
```

From GitHub Actions run **Build Android preview** on this branch (Android source pushes also build). Download the APK artifact only after the job succeeds, including emulator tests. CI supplies increasing version codes but signing currently uses the runner's ephemeral debug key. Builds from different runners can require reinstalling. **Export the Android backup before uninstalling**; reinstall and restore it after installing the new APK. Stable CI-managed signing remains pending; no signing credentials are committed.

## Migration sequence

1. Validate this isolated accounting core and Android device layouts; add portable backups and stable preview signing.
2. Port the complete split/settlement/refund model and regression cases before exposing those actions.
3. Port notification classification and duplicate detection; request Android notification access only through an explicit setup flow.
4. Add cloud migration/version compatibility, privacy controls and release signing before public distribution.
