# Security and Privacy — Kanakupillai

## Architectural Security Guarantees

1. **Zero Backend Server / Zero Shared Database**: Financial ledgers never leave the user's own Google Drive (`ExpenseTracker/<Year>/...`) except for encrypted device-local read caching.
2. **Minimal OAuth Scope (`drive.file`)**: Requests `https://www.googleapis.com/auth/drive.file` only — never broad `drive` or `spreadsheets` scopes.
3. **Token Management**: OAuth access tokens, refresh tokens, and Android Credential Manager state are managed strictly by `google_sign_in` 7.x and Android Play Services. `SharedPreferences` never persists passwords, access tokens, or refresh tokens.
4. **Sanitized Logging (`lib/core/errors/app_failure.dart`)**: `sanitizeLogMessage()` strips `Bearer ...` headers, token parameters, email addresses, and long identifiers (28+ chars) before `debugPrint` in debug builds.
5. **10-Day Inactivity Timeout**: `CacheManager.isInactivityExpired()` automatically clears session state and triggers Google Sign-In `signOut()` when unattended for 10 days (`inactivityTimeout` in `lib/core/storage/cache_config.dart`).
6. **Per-Account Cache Isolation**: Cached snapshots and workbook metadata are keyed by normalized Google account ID/email (`financial_cache_<account>_<sheetId>`, `account_conn_<account>`). Switching Google accounts never mixes ledgers.
7. **Spreadsheet Injection Guard**: `sanitizeSheetText()` / `_safe()` prefix values starting with `=`, `+`, `-`, `@` with `'` before writing to Google Sheets to neutralize CSV/spreadsheet formula injection on export.
8. **Transport & Backup Hardening (`AndroidManifest.xml`, `data_extraction_rules.xml`)**:
   - `android:usesCleartextTraffic="false"` disables unencrypted HTTP traffic.
   - `android:allowBackup="false"`, `android:fullBackupContent="false"`, and `data_extraction_rules.xml` exclude local caches and preferences from Android cloud backup and device transfer.
9. **AdMob Privacy**: `BannerAd` sends a clean `const AdRequest()` with zero financial attributes, categories, or user data, and honors UMP consent (`ConsentInformation` / `ConsentForm`).

## Data Security Disclosures & Known Limitations

- The on-device JSON cache (`SharedPreferences`) stores cached transactions for offline viewing without an additional app-level encryption layer beyond Android's app-private sandbox (`allowBackup=false`). Logging out or uninstalling the app removes local cache entries.
- Sensitive local config files (`config/`, `android/key.properties`, `*.jks`, `*.keystore`, `.env*`) are excluded in `.gitignore`.
- Public Privacy Policy URL: [`https://kanakupillai.online/privacy.html`](https://kanakupillai.online/privacy.html) (source in `website/privacy.html`, also bundled in-app via `PrivacyScreen`).
