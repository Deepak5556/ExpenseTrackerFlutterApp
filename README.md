# Kanakupillai — Expense Tracker

**Kanakupillai** (`com.app.tracker.expense_journal_budget`) is a serverless Android personal finance application built with **Flutter 3.50.0** and **Dart 3.14.0** that manages expenses, income, monthly budgets, shared bills (`Paid By` / `Paid For`), **You Owe** settlements (including repayable income received from contacts), analytics, and red-orange multi-page A4 PDF reports directly inside your own **Google Drive** and **Google Sheets** workbook.

- **Website:** https://kanakupillai.online/
- **Privacy Policy:** https://kanakupillai.online/privacy.html
- **Repository:** https://github.com/Deepak5556/ExpenseTrackerFlutterApp
- **Release Version:** `1.0.0` (Build `1`)

---

## 1. Problem Statement & Project Idea

Many personal finance apps lock user financial ledgers behind proprietary developer servers and cloud databases. **Kanakupillai** solves this by treating the user's own **Google Sheet** (stored inside `ExpenseTracker/<Year>/` in their personal Google Drive) as the authoritative database—paired with an offline-capable `SharedPreferences` JSON cache for responsive local performance and zero developer backend storage.

---

## 2. Features

- **Google Sign-In & Session Persistence**: Silent authentication restoration (`google_sign_in ^7.2.0`), per-account cache isolation, offline read fallback, 10-day inactivity timeout, and guided recovery (`/reconnect`).
- **Google Drive & Google Sheets Sync**: Minimal `drive.file` OAuth scope, automatic yearly folder/workbook management (`YearWorkspaceService`), external sheet connection with validation/repair, idempotent row appends (`appendWithIdempotencyCheck`), and conflict detection.
- **Expense & Income Tracking**: Dedicated Add/Edit transaction workflow with an optional built-in expression calculator (`AmountCalculatorSheet`), minor-unit integer precision, unsaved-changes guard, and deduplicated local cache.
- **Journal & Filtering**: Date-range paginated Journal (`JournalPaginator`), search by title/category/amount/method, filters by type/category/payment method/month/custom range, and sorting.
- **Category & Budget Management**: Pre-organized categories, icon/color customization stored in `Settings!A:B`, archive/reassign safeguards, monthly salary, monthly budget goal, and per-category budgets.
- **People Management**: Searchable contacts list (`People!A:E`) supporting large contact lists, case-insensitive duplicate guards, and archive protection when referenced by transactions.
- **Expense Sharing, Splits & Unified Settlements**: Equal, custom, and percentage splits across `Paid By` and `Paid For` (`Expense_Allocations!A:H`), partial/full settlements (`Settlements!A:H`), and person-wise drill-down ledgers (`PersonSplitDetailScreen`).
- **Repayable Income Integrated into You Owe**: When recording income with an external `From` contact, selecting **Yes, Return** links the amount directly into **Settlements → You Owe** (`Repayments!A:I`, `Repayment_Payments!A:H`). Partial or full repayments update status (`Pending` → `Partially Paid` → `Paid`) and reduce the unified **You Owe** balance to zero without double counting expenses or income.
- **Analytics**: Interactive monthly/yearly spending bar charts, income vs. expenses, savings trend, category breakdown, daily averages, and top-3 Paid By / Paid For preview cards with full drill-down lists.
- **Multi-Page Red-Orange PDF & CSV Export**: `SinglePagePdfService` generates A4 red-orange themed expense reports with official logo branding (`assets/logo/AppLogo.png`), 10 summary KPIs, complete category analysis highlighting highest/lowest spend categories, and every matching expense transaction across multiple A4 pages for 11 period options (including local `Kanakupillai/PDF Reports/<Year>/` storage and CSV export).
- **Notifications & Built-In Sounds**: Dedicated Notifications Settings page (`/notifications`) featuring Notification Preferences, independent Morning/Afternoon/Night reminder toggles & time pickers, 30 rotating local messages, notification history, and 5 built-in previewable WAV sounds (`Coin Drop`, `Cash Chime`, `Soft Bell`, `Digital Tink`, `Classic Alert`).
- **Theme, Appearance & Accessibility**: Light/Dark/System mode, 9 predefined palettes plus custom RGB palette builder with WCAG contrast checks, optional delete sound/vibration feedback, responsive layouts across phone/tablet/landscape, and system accessibility font scaling (`0.85x–2.2x`).
- **About & Testing Diagnostics**: Central `AppInfo` version/build number (`1.0.0`, build `1`) plus a safe read-only **Testing** screen (`/testing`) under **Settings → About**.

---

## 3. Technical Architecture & Project Structure

- **State Management**: `flutter_riverpod ^3.5.0` (`AuthController`, `ExpenseDataController`, `TransactionsController`, `CategoriesController`, `AdsService`, `NotificationSettingsController`, `AppearancePreferencesController`)
- **Navigation**: `go_router ^18.1.4` (`StatefulShellRoute.indexedStack` for `/home`, `/journal`, `/add`, `/analytics`, `/settings` plus secondary routes and back-navigation coordination)
- **Authoritative Storage**: Google Sheets API v4 (`googleapis ^19.0.0`) & Google Drive API v3 (`drive.file` scope)
- **Local Persistence**: `shared_preferences ^2.5.6` (`SharedPreferencesCacheManager` for workbook metadata, read snapshot cache, UTC activity timestamps, reminder settings, and theme preferences)

### Dependencies (`pubspec.yaml`)
`flutter_riverpod`, `go_router`, `intl`, `uuid`, `shared_preferences`, `url_launcher`, `fl_chart`, `material_ui`, `google_sign_in`, `googleapis`, `googleapis_auth`, `extension_google_sign_in_as_googleapis_auth`, `flutter_local_notifications`, `timezone`, `flutter_timezone`, `google_mobile_ads`, `pdf`, `printing`, `share_plus`, `path_provider`, and `flutter_lints`.

### Folder Structure
```text
ExpenseTracker/
├── .github/workflows/          # GitHub Pages deployment for kanakupillai.online
├── android/                    # Gradle config, AndroidManifest.xml, Kotlin MainActivity, icons & raw sounds
├── assets/                     # Bundled Inter font, official app logos, and WAV sound effects
├── config/                     # Local build defines (gitignored OAuth/AdMob JSON configs)
├── docs/                       # Architecture, storage, testing & Play Store release documentation
├── integration_test/           # Integration test suite
├── lib/
│   ├── app.dart                # Root MaterialApp.router, theme cache, and lifecycle resume handler
│   ├── main.dart               # App initialization & SharedPreferences bootstrap
│   ├── core/                   # AdsConfig, AppInfo, errors, CacheManager, theme/palettes, calculators, shared widgets
│   ├── features/               # analytics, authentication, dashboard, data, expenses, notifications, people, reports, settings, splits, transactions
│   ├── models/                 # Transaction, Category, Person, Allocation, Settlement, Repayment, Settings models
│   ├── repositories/           # Google Sheets, Drive, Connection, Settings, Notification repositories
│   ├── routing/                # AppRouter & responsive AppShell (BottomNav / NavigationRail + AdSlot)
│   └── services/               # GoogleAuth, GoogleDrive, GoogleSheets, Ads, Notifications, PDF, Storage & Year workspace
├── test/                       # Comprehensive unit & widget test suite
├── website/                    # Public site (https://kanakupillai.online/) & Privacy Policy
└── pubspec.yaml                # Project metadata (version: 1.0.0+1) & dependencies
```

---

## 4. Data Storage & Google Integration Architecture

- **Authentication Flow**: `GoogleAuthService` initializes Credential Manager / Google Sign-In, restores saved sessions silently when returning to foreground, and never stores OAuth tokens in `SharedPreferences` or logs.
- **Google Drive Integration**: `GoogleDriveService` discovers or creates `ExpenseTracker/<Year>/` using only `drive.file`.
- **Google Sheets Tabs**:
  - `Transactions`: Expenses, income, categories, timestamps, `Paid By`, `Paid For`, `From`, relationship & settlement references.
  - `Categories`: Category definitions, type (`expense`/`income`), status, and monthly budgets.
  - `Budgets` & `Settings`: Monthly limits, salary baseline, display currency, profile name, and category visual preferences.
  - `People`: Saved contacts for sharing and repayable income (`People!A:E`).
  - `Expense_Allocations`: Per-person expense shares (`Expense_Allocations!A:H`).
  - `Settlements`: Settlement payments between user and contacts (`Settlements!A:H`).
  - `Repayments` & `Repayment_Payments`: Repayable income obligations integrated into **You Owe** and their partial/full return payments (`Repayments!A:I`, `Repayment_Payments!A:H`).
- **On-Device Cache**: `CacheManager` caches snapshots locally for offline use, while `android:allowBackup="false"` disables cloud/device backup extraction.
- **AdMob**: Single banner ad below bottom navigation (`AdsConfig` defaults to Google test IDs unless `--dart-define=USE_TEST_ADS=false` and valid production IDs are provided in release builds), gated behind Google UMP consent (`AdsService`).

---

## 5. Setup, Configuration, Testing & Build

### Prerequisites
- Flutter SDK `3.50.0` (Dart `3.14.0`)
- Android SDK (compileSdk `37`, targetSdk `36`, minSdk `24`, Java 17)
- A Google Cloud project with Android OAuth 2.0 Client ID (`com.app.tracker.expense_journal_budget`) and Drive/Sheets APIs enabled

### Configuration Files (Not Committed)
1. Create a local Dart-define JSON file (e.g., `config/google_oauth.json`) containing your OAuth client / AdMob configuration keys without committing secrets:
   - `USE_TEST_ADS` (`true` for dev, `false` for Play Store production)
   - `ADMOB_APP_ID` and `ADMOB_BANNER_ID` (for production releases)
2. For signed Play Store releases, configure `android/key.properties` referencing your upload keystore (never commit `.jks`/`.keystore` or `key.properties`).

### Run & Test Commands
```powershell
flutter pub get
flutter analyze
flutter test
```

### Android Release App Bundle (AAB)
```powershell
flutter build appbundle --release --dart-define-from-file=config/google_oauth.json
```
Generated artifact location:
`build/app/outputs/bundle/release/app-release.aab`

For Play Store upload checklist details, see [`docs/PHASE13_PLAY_STORE_CHECKLIST.md`](docs/PHASE13_PLAY_STORE_CHECKLIST.md).
