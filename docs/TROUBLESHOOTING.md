# Troubleshooting — Kanakupillai

## Google Sign-In & Authorization

- **Sign-in fails in release or Play Store install (`clientConfiguration` / developer error 10)**:
  Confirm the Android OAuth 2.0 Client in Google Cloud Console matches package name `com.app.tracker.expense_journal_budget` AND contains the SHA-1 of the signing certificate actually used by the installed build (Debug SHA-1, Upload Keystore SHA-1, or Play App Signing SHA-1). Also verify `--dart-define=GOOGLE_SERVER_CLIENT_ID=...` is passed at build time.
- **`Permission revoked` or Drive 403 error**:
  The user revoked Google Drive permission or declined the `drive.file` consent screen. Use the in-app **Reconnect** screen (`/reconnect?reason=revoked`) to re-authorize scopes cleanly.

## Google Drive & Sheets

- **`.xlsx` file rejected during Connect Existing**:
  Google Sheets API operates only on native Google Sheets (`application/vnd.google-apps.spreadsheet`). Open the `.xlsx` file in Google Drive → **File → Save as Google Sheets**, then connect the saved Sheet.
- **Spreadsheet not found (`missing` 404) when pasting a Sheet URL**:
  Because the app uses `drive.file`, it can only open files created by Kanakupillai or already opened with this app. Create a workbook in-app or move/reconnect an app-created sheet.
- **Interrupted first-time setup**:
  If network drops after Drive creates the sheet but before tabs/headers finish, reopen Spreadsheet Selection — the **Resume** flow recovers `pending_setup_spreadsheet_id` without creating a second file.

## Local Builds & Windows Sandbox

- **Flutter commands hang checking git tags on Windows**: Pass `--no-version-check` (e.g. `flutter --no-version-check test`).
- **Missing OAuth / AdMob defines when running `flutter run`**: Run via `--dart-define-from-file=config/google_oauth.json` or `./run_dev.ps1`.
- **R8 crash on WorkManager / `flutter_local_notifications` in release APK**: Verify `android/app/proguard-rules.pro` keeps `androidx.room.RoomDatabase`, `androidx.work.**`, `androidx.startup.Initializer`, and `com.dexterous.flutterlocalnotifications.models.**`.

## AdMob & Notifications

- **Ad banner stays hidden in development**: Confirm internet connectivity, valid `ADMOB_TEST_DEVICE_IDS` (if testing with your personal device), or `USE_TEST_ADS=true`. Consent denial or ad load failure collapses `AdSlot` cleanly to zero height.
- **Notifications not appearing on Android 13+**: Ensure notification permission is granted via **Settings → Notification Preferences** or Android app notification settings.
