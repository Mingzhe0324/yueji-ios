# YueJi Android preview

Independent Kotlin / Jetpack Compose Android app, Android 8.0 or newer. This is a local prototype, not feature parity with YueJi for iOS and not a Play Store release.

Implemented: account creation/editing, opening balances, manual income/expenses, transfers with both account legs, budget-excluded expenses, dated ledger with weekdays, edit/delete with balance recalculation, and atomic local persistence. Linked accounts cannot be deleted.

Not implemented: notification ingestion, split debts, reimbursements/refunds, parking, budgets/limits, attachments, backups, cloud sync and iOS migration. Do not use this preview as the only copy of important records. Uninstalling removes its local data. No server credentials or existing iOS cloud data are used.

## Build

Use JDK 17, Android SDK 35 and Gradle 8.11.1:

```sh
gradle --no-daemon -p android testDebugUnitTest lintDebug assembleDebug
```

From GitHub Actions run **Build Android preview** on this branch. Download the APK artifact after successful checks. This is debug-signed; builds from different runners can have different signing keys and may require uninstalling the previous preview. Stable signing, backup/export and device UI tests must precede wider testing.

## Migration sequence

1. Validate this isolated accounting core and Android device layouts; add portable backups and stable preview signing.
2. Port the complete split/settlement/refund model and regression cases before exposing those actions.
3. Port notification classification and duplicate detection; request Android notification access only through an explicit setup flow.
4. Add cloud migration/version compatibility, privacy controls and release signing before public distribution.
