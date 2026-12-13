# Google Cloud, Sign-In, Drive, and Sheets Integration

Kanakupillai integrates directly with Google Play Services and Google REST APIs (`google_sign_in ^7.2.0`, `googleapis ^19.0.0`, `googleapis_auth ^2.3.7`, `extension_google_sign_in_as_googleapis_auth ^3.0.0`) using minimal per-file OAuth scope access.

## Required Google Cloud APIs

Enable these APIs in your Google Cloud Console project:
1. **Google Drive API** (`drive.googleapis.com`)
2. **Google Sheets API** (`sheets.googleapis.com`)

## Minimal OAuth Scope (`lib/services/google_auth_service.dart`)

- Requested scope: **`https://www.googleapis.com/auth/drive.file`**
- Because `drive.file` grants access only to folders and files created by or explicitly opened with the app, Kanakupillai cannot browse or read unrelated files in the user's Google Drive and avoids restricted-scope CASA Tier 2/3 verification requirements.

## OAuth 2.0 Clients Required

1. **Android OAuth 2.0 Client**:
   - Package name: `com.app.tracker.expense_journal_budget`
   - SHA-1 fingerprints to register in Google Cloud Console:
     - Local debug keystore SHA-1 (for development builds)
     - Upload keystore SHA-1 (for local `--release` testing if using upload key)
     - **Google Play App Signing key SHA-1** (mandatory for Play Store Internal/Closed/Production installs)
2. **Web Application OAuth 2.0 Client**:
   - Passed via `--dart-define=GOOGLE_SERVER_CLIENT_ID=...` (or `--dart-define-from-file=config/google_oauth.json`) to `GoogleSignIn.initialize(serverClientId: ...)`.

> Note: `lib/services/google_auth_service.dart` currently contains a default `_defaultGoogleServerClientId` constant used only when `GOOGLE_SERVER_CLIENT_ID` is not supplied via `--dart-define`. Web client IDs identify an app's public OAuth client (not a client secret), while no client secret is stored anywhere in the repository.

## Connecting Existing Spreadsheets (`lib/repositories/spreadsheet_connection_repository.dart`)

- Uses Drive `files.get` + Sheets schema validation (`WorkbookInspectionResult`):
  - Detects `.xlsx` files (`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`) and guides the user to save them as native Google Sheets inside Google Drive before connecting.
  - Verifies edit permissions (`capabilities.canEdit`) and offers user-consented repair (`repairWorkbookWithConsent`) to create missing tabs/headers without altering existing unrelated tabs or user financial data.
  - Preserves the previous workbook ID for automatic rollback if switching spreadsheets fails (`safeSwitchSpreadsheet`).

## OAuth Consent Screen & Branding Requirements

Before switching the OAuth Consent Screen from **Testing** to **In Production**:
- Configure **External** user type, App Name (`Kanakupillai` / `Expense Tracker`), support email (`dkcreativesupport@gmail.com`), and app logo (`website/assets/logo.png`).
- Verify domain ownership in **Google Search Console** (`https://kanakupillai.online/`) and set Homepage (`https://kanakupillai.online/`) and Privacy Policy (`https://kanakupillai.online/privacy.html`) links.
- Submit Google's Brand / OAuth verification review before public launch.
