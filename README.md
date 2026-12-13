# Kanakupillai

**Kanakupillai** (`com.app.tracker.expense_journal_budget`) is a serverless Android personal finance application built with **Flutter**, **Riverpod**, and **GoRouter** that tracks daily expenses, income, monthly budgets, categories, and financial analytics directly inside the user's own **Google Drive** and **Google Sheets** workbook.

Instead of storing user financial ledgers on a developer backend server, Firebase, or third-party cloud database, Kanakupillai authenticates each user via **Google Sign-In (`drive.file` scope)**, synchronizes structured tabs inside their personal Google Sheet, pairs that authoritative store with a fast per-account **SharedPreferences JSON read cache**, and funds development cleanly through a single UMP-consent-aware **Google AdMob** anchored adaptive banner placed strictly below the bottom navigation bar.

---

## Table of Contents

1. [Project Title](#1-kanakupillai)
2. [Project Overview](#2-project-overview)
3. [Screenshots & Brand Assets](#3-screenshots--brand-assets)
4. [Features](#4-features)
5. [Technology Stack](#5-technology-stack)
6. [System Architecture](#6-system-architecture)
7. [Complete Application Flow](#7-complete-application-flow)
8. [Data Storage Architecture](#8-data-storage-architecture)
9. [Google Cloud Configuration](#9-google-cloud-configuration)
10. [AdMob Configuration](#10-admob-configuration)
11. [Project Setup](#11-project-setup)
12. [Environment Configuration](#12-environment-configuration)
13. [Running the Application](#13-running-the-application)
14. [Testing](#14-testing)
15. [Production Build](#15-production-build)
16. [Google Play Store Deployment](#16-google-play-store-deployment)
17. [Website and Privacy Policy](#17-website-and-privacy-policy)
18. [Troubleshooting](#18-troubleshooting)
19. [Known Limitations](#19-known-limitations)
20. [Maintenance](#20-maintenance)
21. [Privacy and Security](#21-privacy-and-security)
22. [License](#22-license)
23. [Changelog](#23-changelog)

---

## 2. Project Overview

### What the Application Does
Kanakupillai helps individuals manage day-to-day money flow cleanly in minor-unit integer precision (e.g. paise/cents) while retaining complete ownership of their financial records inside Google Drive. Users can record expenses and income, assign custom categories, track a monthly budget goal alongside category budgets, inspect yearly/monthly analytics charts, search and filter their expense journal, and schedule local 30-day rotating daily expense reminders.

### Intended Users
Individuals and families seeking a clean, mobile-first personal expense and income tracker who want instant dashboard speed offline and online without entrusting private bank/spending records to a developer-operated cloud database.

### Storage Architecture Summary
- **System of Record**: User-owned Google Sheets workbook inside `ExpenseTracker/<Year>/<WorkbookName>` on Google Drive (`Transactions`, `Categories`, `Settings`, `Budgets` tabs).
- **Local Read Cache & Metadata**: `SharedPreferences` stores non-sensitive connection metadata, UTC inactivity timestamps, reminder preferences, and a per-account JSON financial snapshot (`CachedFinancialSnapshot`).
- **Tokens**: Managed exclusively by `google_sign_in` 7.x and Android Credential Manager—never persisted in `SharedPreferences` or logs.

---

## 3. Screenshots & Brand Assets

The repository includes the application launcher/brand artwork and splash logo assets:

| Asset | Relative Path |
| :--- | :--- |
| Application Logo | [`assets/logo/AppLogo.png`](assets/logo/AppLogo.png) |
| Splash Screen Artwork | [`assets/logo/AppFlashScreen.png`](assets/logo/AppFlashScreen.png) |
| Website Logo Asset | [`website/assets/logo.png`](website/assets/logo.png) |

> **Note:** End-user phone and tablet UI screenshots for Google Play Store listing (`phone`, `7-inch tablet`, `10-inch tablet`) are planned in [`docs/PHASE13_PLAY_STORE_CHECKLIST.md`](docs/PHASE13_PLAY_STORE_CHECKLIST.md) and have not yet been committed to the repository.

---

## 4. Features

All features below are verified in the Dart/Flutter codebase:

- **Google Authentication & Silent Session Restoration**: Google Sign-In (`google_sign_in ^7.2.0`) with one-time login, silent Play Services scope restoration (`restoreSavedSession`) avoiding repeated One-Tap prompts, offline cached sign-in fallback, 10-day UTC inactivity auto-logout, manual logout, account switching with per-account cache isolation, and guided recovery screens (`/reconnect?reason=session|revoked|missing|quota|schema|offline`).
- **Expense & Income Management**: Dedicated Add/Edit workflow (`AddTransactionScreen`, `/add`, `/transaction/:id/edit`), detail receipt view (`TransactionDetailScreen`, `/transaction/:id`), minor-unit integer arithmetic (`FormValidators.parseAmountMinor`), conflict detection via row fingerprints (`sheetRowVersion`), idempotent appends (`appendWithIdempotencyCheck`), and deterministic ID-based duplicate prevention (`TransactionDeduplicator`).
- **Dashboard (`HomeScreen`, `/home`)**: Monthly balance calculation (`MonthlyFinancialSummary` applying salary overrides and `setupMonth`), 4 KPI cards (`Monthly salary`, `Expenses`, `Extra income`, `Savings rate`), interactive **Monthly Budget Goal** card (`BudgetGoalCard`), 6-month spending trajectory bar chart (`fl_chart`), category spend summary, and top-5 deduplicated recent transactions.
- **Expense Journal (`JournalScreen`, `/journal`)**: Live text & amount search, horizontal filter pills (`Month`, `All` / `Expenses` / `Income`, `Category`, `Payment Method`), sorting (`Newest first`, `Oldest first`, `Amount: high to low`, `Amount: low to high`), daily/summary header totals, pull-to-refresh, and lazy `SliverList.builder` rendering.
- **Analytics (`AnalyticsScreen`, `/analytics`)**: Period mode switch (`Month` | `Year`), year picker, interactive 12-month bar chart on gradient header with percentage comparison badge, Highest Expense & Frequent Spend cards, Income vs. Expenses grouped bars, Savings Trend line chart, Category-wise Donut + ranked list, Daily Average comparison, and Monthly Category Comparison (`FinanceCalculator` with `RepaintBoundary`, tooltips, semantic labels, and 320dp short-month adaptation).
- **Categories & Budgets**: Full category lifecycle (`CategoriesScreen`, `/categories`) supporting custom expense/income creation, edits, safe category reassignment (`reassignAndResolveCategory`), archiving, and deletion blocking when transactions reference a category; monthly per-category budgets (`BudgetsScreen`, `/budgets`).
- **Salary, Currency & Profile (`SalaryScreen`, `/salary`, `ProfileScreen`, `/profile`)**: Monthly salary configuration, `setupMonth`, display name, and display currency selection (`INR`, `USD`, `EUR`, `GBP`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`).
- **Google Drive & Sheets Sync**: Per-file `drive.file` folder discovery (`ExpenseTracker/<Year>`), unique workbook naming (`Expense_Tracker_Data`, `_001`, …), interrupted first-time setup recovery (`pending_setup_spreadsheet_id`), paste-URL/ID external sheet connection with `.xlsx` detection and user-consented schema repair (`GoogleSheetsConnectionScreen`), rollback on failed switch (`safeSwitchSpreadsheet`), and typed-`DELETE` removal restricted strictly to app-created spreadsheets.
- **WhatsApp-Style Settings UI (`SettingsScreen`, `/settings`)**: Top user profile header row + clean flat list for **Account Settings** (`/account-settings`), **Monthly salary**, **Monthly budget goal**, collapsible **Notification Preferences**, and bottom Kanakupillai watermark.
- **Notifications**: Opt-in first-time permission dialog and local Android scheduling (`flutter_local_notifications` + `timezone` + `flutter_timezone`) across 30 days of non-repeating breakfast, lunch, and dinner reminders (`ReminderScheduler`, `ReminderMessageRepository`).
- **AdMob**: Google UMP consent initialization (`AdsService`) + single anchored adaptive banner (`AdSlot`) strictly below `AppBottomNav` / content column in `AppShell`.

---

## 5. Technology Stack

| Component | Package / Version (Verified) | Usage in Kanakupillai |
| :--- | :--- | :--- |
| **Framework & Language** | Flutter `3.50.0` (stable), Dart SDK `^3.14.0` (`3.14.0`) | Cross-screen UI, `Isolate.run` row parsing, responsive Material 3 (`material_ui ^1.11.0`) design system |
| **State Management** | `flutter_riverpod ^3.5.0` | `Notifier`, `AsyncNotifier`, `Provider` (`AuthController`, `ExpenseDataController`, `TransactionsController`, `CategoriesController`, `AdsService`, `NotificationSettingsController`) |
| **Routing** | `go_router ^18.1.4` | Stateful 5-branch `StatefulShellRoute.indexedStack` + auth/sheet redirect guards & detail routes |
| **Google Sign-In** | `google_sign_in ^7.2.0`, `extension_google_sign_in_as_googleapis_auth ^3.0.0` | Android Google Sign-In, Credential Manager integration, scoped `AuthClient` minting |
| **Google Drive & Sheets** | `googleapis ^19.0.0`, `googleapis_auth ^2.3.7` | `drive.file` folder/file APIs and `sheets.v4` `batchGet` / `append` / `update` / `batchUpdate` |
| **Charts** | `fl_chart ^1.3.1` | 6-month dashboard trajectory + interactive Analytics charts |
| **Local Persistence** | `shared_preferences ^2.5.6` | Account-scoped workbook metadata, JSON read cache, session inactivity timestamps, reminder preferences |
| **Notifications & Timezones** | `flutter_local_notifications ^23.0.4`, `timezone ^0.11.2`, `flutter_timezone ^5.1.1` | 30-day zoned local daily meal reminders (`inexactAllowWhileIdle`) |
| **Monetization & Consent** | `google_mobile_ads ^9.2.0` | UMP consent (`ConsentInformation` / `ConsentForm`) and single bottom adaptive `BannerAd` |
| **Formatting, IDs & Links** | `intl ^0.20.3`, `uuid ^4.6.0`, `url_launcher ^6.3.3` | `en_IN`/currency formatting, UUID v4 transaction & category IDs, external sheet launch |
| **Linting & Tests** | `flutter_lints ^6.0.0`, `flutter_test`, `integration_test` | Static analysis + 176 automated unit/widget tests + happy-path integration test |

---

## 6. System Architecture

Deep-dive reference: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)

```mermaid
flowchart LR
  subgraph Presentation
    Screens["Screens & Design System Widgets"]
  end
  subgraph Riverpod_State["Riverpod State Layer"]
    Auth["AuthController"]
    Data["ExpenseDataController"]
    TxCtrl["TransactionsController &<br/>CategoriesController"]
    Conn["SpreadsheetConnectionProvider"]
    Ads["AdsService"]
    Notif["NotificationSettingsController"]
  end
  subgraph Repositories
    ExpRepo["ExpenseRepository &<br/>SheetsExpenseRepository"]
    ConnRepo["SpreadsheetConnectionRepository"]
    CatSettings["SheetsCategoryRepository &<br/>SheetsSettingsRepository"]
    NotifRepo["NotificationSettingsRepository &<br/>ReminderMessageRepository"]
  end
  subgraph Services_Storage["Services & Storage"]
    GAuth["GoogleAuthService"]
    GDrive["GoogleDriveService"]
    GSheets["GoogleSheetsService"]
    Cache["CacheManager (SharedPreferences)"]
    RemindSvc["NotificationService &<br/>ReminderScheduler"]
    AdMobSDK["GoogleMobileAdsBackend &<br/>ConnectivityMonitor"]
  end

  Screens --> Riverpod_State
  Auth --> GAuth
  Auth --> Cache
  Data --> ExpRepo
  Data --> Cache
  Data --> AdMobSDK
  TxCtrl --> ExpRepo
  TxCtrl --> CatSettings
  Conn --> ConnRepo
  ExpRepo --> GAuth
  ExpRepo --> GSheets
  ExpRepo --> GDrive
  ConnRepo --> GAuth
  ConnRepo --> GDrive
  ConnRepo --> GSheets
  ConnRepo --> Cache
  Notif --> NotifRepo
  Notif --> RemindSvc
  Ads --> AdMobSDK
```

### Folder Structure
```text
ExpenseTracker/
├── .github/workflows/          # GitHub Actions Pages deployment (deploy-website.yml)
├── android/                    # Gradle Kotlin DSL, AndroidManifest.xml, adaptive icons, ProGuard rules
├── assets/                     # Bundled Inter font, logo PNGs, and sound effect (expense_success.wav)
├── config/                     # Local gitignored --dart-define config (google_oauth.json)
├── docs/                       # Architecture, Flow, Storage, Google, AdMob, Testing, Release, Security & Privacy docs
├── integration_test/           # App happy-path integration test (app_happy_path_test.dart)
├── lib/
│   ├── app.dart                # Provider-driven MaterialApp.router, GoRouter & lifecycle observer
│   ├── main.dart               # App entry point, global error hooks, SharedPreferences injection
│   ├── core/                   # AdsConfig, AppFailure/AuthFailure/ConflictFailure, CacheManager, Ember theme, utils, widgets
│   ├── features/               # analytics, authentication, dashboard, data, expenses, settings, transactions
│   ├── models/                 # CategoryModel, ExpenseCategory, ExpenseTransaction, TransactionModel, UserSettingsModel
│   ├── repositories/           # Sheets, Drive, Connection, Expense, Category, Settings & Notification repositories
│   ├── routing/                # GoRouter routes & AppShell (BottomNav / NavigationRail + AdSlot)
│   └── services/               # GoogleAuth, GoogleDrive, GoogleSheets, Ads, Notification, ReminderScheduler, ConnectivityMonitor
├── test/                       # Unit and widget tests grouped by core, models, routing, services, and features
├── website/                    # Public static homepage, privacy policy, SEO sitemap/robots & app-ads.txt
├── pubspec.yaml
├── run_dev.ps1                 # Local Windows/Android run helper
└── README.md
```

---

## 7. Complete Application Flow

Deep-dive reference: [`docs/APPLICATION_FLOW.md`](docs/APPLICATION_FLOW.md)

```mermaid
flowchart TD
  Splash["/splash -> AuthController._restore()"] --> Onboard{"onboardingComplete?"}
  Onboard -- No --> Ob["/onboarding"]
  Onboard -- Yes --> Inact{"Active session &<br/>&lt; 10 days inactive?"}
  Inact -- Expired / Absent --> Login["/login"]
  Inact -- Valid --> Silent["Silent GoogleAuthService.restoreSavedSession()"]
  Silent -- Network offline + cached sheet --> Offline["AuthSignedIn (Offline mode)"]
  Silent -- Revoked / Expired --> Reconnect["/reconnect"]
  Silent -- OK --> SheetCheck{"Account spreadsheet<br/>connected?"}
  SheetCheck -- No / Missing --> SelectSheet["/select-spreadsheet"]
  SheetCheck -- Yes --> Home["/home (AppShell + cached snapshot + background sync)"]
```

- **First-Time User**: Onboarding → Login → `drive.file` consent → `ExpenseTracker/<Year>` folder discovery/creation → `Expense_Tracker_Data` workbook & worksheet initialization (with `pending_setup_spreadsheet_id` interruption recovery) → `/home`.
- **Returning User**: Silent Play Services restoration within the 10-day UTC inactivity window → immediate cache restore in `ExpenseDataController.build()` → non-blocking refresh if stale (`> 2 minutes`).
- **Account Switch & Logout**: Per-account `SharedPreferences` keys (`account_conn_<account>`, `financial_cache_<account>_<sheetId>`) keep financial snapshots strictly isolated across Google accounts.

---

## 8. Data Storage Architecture

Deep-dive reference: [`docs/DATABASE_AND_STORAGE.md`](docs/DATABASE_AND_STORAGE.md)

- **Transactions (`Transactions!A:K`)**: `id`, `type`, `title`, `amountMinor` (`int`), `categoryId`, `categoryName`, `occurredAt`, `paymentMethod`, `notes`, `deletedAt`, `updatedAt`.
- **Categories (`Categories!A:E`)**: `id`, `name`, `type`, `isActive`, `monthlyBudgetMinor`.
- **Settings (`Settings!A:B`)**: `schemaVersion`, `setupCompleted`, `setupMonth`, `monthlySalary` / `salaryMinor`, `monthlyBudget` / `monthlyBudgetMinor`, `currency`, `displayName`, `defaultMonth`.
- **Budgets (`Budgets!A:C`)**: `month` (`YYYY-MM`), `categoryId`, `amountMinor`.
- **Local Cache**: Structured JSON `CachedFinancialSnapshot` (`cacheFormatVersion = 1`) deduplicated on read/write (`deduplicateExpenseTransactions`), retained cleanly across offline failures.

---

## 9. Google Cloud Configuration

Deep-dive reference: [`docs/GOOGLE_INTEGRATION.md`](docs/GOOGLE_INTEGRATION.md)

1. Enable **Google Drive API** and **Google Sheets API** in Google Cloud Console.
2. Create an **Android OAuth 2.0 Client** for package `com.app.tracker.expense_journal_budget` with your Debug SHA-1, Upload Keystore SHA-1, and Play App Signing SHA-1.
3. Create a **Web Application OAuth 2.0 Client** and supply its client ID via `GOOGLE_SERVER_CLIENT_ID` in `config/google_oauth.json`.
4. Configure OAuth Consent Screen (**External**) using `https://kanakupillai.online/` (Homepage), `https://kanakupillai.online/privacy.html` (Privacy Policy), support email `dkcreativesupport@gmail.com`, and minimal `drive.file` scope.

---

## 10. AdMob Configuration

Deep-dive reference: [`docs/ADMOB_CONFIGURATION.md`](docs/ADMOB_CONFIGURATION.md)

- Controlled by [`lib/core/config/ads_config.dart`](lib/core/config/ads_config.dart) and [`android/app/build.gradle.kts`](android/app/build.gradle.kts).
- **Development safety**: `USE_TEST_ADS` defaults to `true` in both `AdsConfig` and the local `config/google_oauth.json`, which forces Google's official test App ID (`ca-app-pub-3940256099942544~3347511713`) and test adaptive banner unit ID (`ca-app-pub-3940256099942544/9214589741`).
- **`app-ads.txt`**: Committed at [`website/app-ads.txt`](website/app-ads.txt) for `https://kanakupillai.online/app-ads.txt`.

---

## 11. Project Setup

### Prerequisites
- Flutter `3.50.0` (or compatible stable 3.x supporting Dart `^3.14.0`)
- Android Studio with Android SDK `37.0.0`, Build Tools `37.0.0`, and OpenJDK 21 (verified via `flutter doctor -v`)
- Android device (API 24+) or Android emulator with Google Play Services

### Clone and Install Dependencies
```powershell
git clone https://github.com/Deepak5556/ExpenseTrackerFlutterApp.git
cd ExpenseTrackerFlutterApp
flutter --no-version-check pub get
```

---

## 12. Environment Configuration

Create a gitignored `config/google_oauth.json` file (excluded via `.gitignore` under `config/`) with your build-time defines:

```json
{
  "GOOGLE_SERVER_CLIENT_ID": "YOUR_WEB_OAUTH_CLIENT_ID.apps.googleusercontent.com",
  "ADMOB_APP_ID": "ca-app-pub-3940256099942544~3347511713",
  "ADMOB_BANNER_ID": "ca-app-pub-3940256099942544/9214589741",
  "ADMOB_TEST_DEVICE_IDS": "OPTIONAL_TEST_DEVICE_ID",
  "USE_TEST_ADS": true
}
```

For production Play Store releases, use a separate non-committed `config/google_oauth.prod.json` setting `"USE_TEST_ADS": false`, your live `ADMOB_APP_ID` and `ADMOB_BANNER_ID`, and `"ADMOB_TEST_DEVICE_IDS": ""`.

---

## 13. Running the Application

```powershell
# Quick development workflow (pub get, analyze, test, run)
.\run_dev.ps1

# Or run directly on a connected Android device / emulator
flutter --no-version-check run --dart-define-from-file=config/google_oauth.json
```

---

## 14. Testing

Deep-dive reference: [`docs/TESTING_GUIDE.md`](docs/TESTING_GUIDE.md) and [`docs/PHASE11_MANUAL_QA.md`](docs/PHASE11_MANUAL_QA.md)

```powershell
flutter --no-version-check analyze
flutter --no-version-check test
flutter --no-version-check test --coverage
# Requires a connected Android device or emulator
flutter --no-version-check test integration_test/app_happy_path_test.dart -d <android-device-id>
```

- All unit, widget, and integration tests execute against mocked Google/Notification/AdMob doubles without hitting live user data or real ad traffic.

---

## 15. Production Build

Deep-dive reference: [`docs/RELEASE_GUIDE.md`](docs/RELEASE_GUIDE.md)

```powershell
# Debug APK (local QA)
flutter --no-version-check build apk --debug --dart-define-from-file=config/google_oauth.json

# Release APK
flutter --no-version-check build apk --release --dart-define-from-file=config/google_oauth.json

# Production Play Store App Bundle (requires android/key.properties and production AdMob/OAuth defines)
flutter --no-version-check build appbundle --release `
  --obfuscate `
  --split-debug-info=build/app/outputs/symbols `
  --dart-define-from-file=config/google_oauth.prod.json
```

Outputs are generated under `build/app/outputs/flutter-apk/` (`.apk`) and `build/app/outputs/bundle/release/` (`.aab`).

---

## 16. Google Play Store Deployment

Deep-dive reference: [`docs/PHASE13_PLAY_STORE_CHECKLIST.md`](docs/PHASE13_PLAY_STORE_CHECKLIST.md)

Key Play Store configuration status:
- **Target API Level**: `targetSdk = 36`, `compileSdk = 37`, `minSdk = 24` (`android/app/build.gradle.kts`).
- **Release Signing**: `android/key.properties` is **not** currently present in the workspace (`build.gradle.kts` falls back to debug signing locally). An upload keystore + `android/key.properties` must be created and backed up before Play Console upload.
- **Tracks**: Internal Testing (verify Play App Signing SHA-1 with Google Sign-In) → Closed Testing → Production staged rollout.

---

## 17. Website and Privacy Policy

- **Homepage**: [`https://kanakupillai.online/`](https://kanakupillai.online/) (`website/index.html`)
- **Privacy Policy**: [`https://kanakupillai.online/privacy.html`](https://kanakupillai.online/privacy.html) (`website/privacy.html`)
- **`app-ads.txt`**: [`https://kanakupillai.online/app-ads.txt`](https://kanakupillai.online/app-ads.txt) (`website/app-ads.txt`)
- **Deployment**: Automated via GitHub Actions ([`.github/workflows/deploy-website.yml`](.github/workflows/deploy-website.yml)) publishing only the `website/` directory on pushes to `main`. See [`website/README.md`](website/README.md) for custom domain DNS and Google Search Console setup.

---

## 18. Troubleshooting

Deep-dive reference: [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md)

Covers Google Sign-In SHA-1 mismatches, `drive.file` permission recovery, `.xlsx` conversion guidance, `WorkManager` R8 keep rules, `AdSlot` load failures, Android 13+ notification permissions, and `--no-version-check` on Windows.

---

## 19. Known Limitations

Verified from actual implementation and repository state:
1. **No Upload Keystore in Repo**: `android/key.properties` is absent; release builds fall back to debug signing locally and cannot yet be uploaded to Google Play until a release upload keystore is generated.
2. **Test Ad Configuration Active by Default**: Local `config/google_oauth.json` currently enables `USE_TEST_ADS=true` and Google's test banner ID; production builds require swapping in live AdMob IDs with `USE_TEST_ADS=false`.
3. **Device Cache Encryption**: Local `SharedPreferences` caches (`financial_cache_*`) rely on Android app-private sandbox isolation (`allowBackup=false`) without an additional app-level encryption wrapper.
4. **Google Picker Not Used for Arbitrary Drive Files**: Because Kanakupillai uses `drive.file` (without a hosted Google Picker web page + API key), users can connect external spreadsheets by URL/ID only when the app already holds `drive.file` permission for that file; `.xlsx` files must first be converted to Google Sheets in Drive.
5. **Sheets Optimistic Locking**: Google Sheets has no atomic compare-and-set primitive; row edits/deletes check `sheetRowVersion` right before mutation (`ConflictFailure`), leaving a narrow window during concurrent multi-device updates.
6. **Hardcoded Fallback Web Client ID Constant**: `GoogleAuthService` keeps a `_defaultGoogleServerClientId` fallback constant when `GOOGLE_SERVER_CLIENT_ID` is not passed via `--dart-define`.

---

## 20. Maintenance

- **Versioning**: Increment `version: <major>.<minor>.<patch>+<versionCode>` in `pubspec.yaml` before every Play Console upload (never reuse a `versionCode`).
- **Dependencies**: Run `flutter --no-version-check pub outdated` periodically and re-run `flutter analyze`, `flutter test`, and release AAB R8 builds after upgrades.
- **Documentation Index**: All supporting technical docs reside in [`docs/`](docs/):
  - [`ARCHITECTURE.md`](docs/ARCHITECTURE.md)
  - [`APPLICATION_FLOW.md`](docs/APPLICATION_FLOW.md)
  - [`DATABASE_AND_STORAGE.md`](docs/DATABASE_AND_STORAGE.md)
  - [`GOOGLE_INTEGRATION.md`](docs/GOOGLE_INTEGRATION.md)
  - [`ADMOB_CONFIGURATION.md`](docs/ADMOB_CONFIGURATION.md)
  - [`TESTING_GUIDE.md`](docs/TESTING_GUIDE.md)
  - [`RELEASE_GUIDE.md`](docs/RELEASE_GUIDE.md)
  - [`TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md)
  - [`SECURITY_AND_PRIVACY.md`](docs/SECURITY_AND_PRIVACY.md)
  - [`PHASE11_MANUAL_QA.md`](docs/PHASE11_MANUAL_QA.md)
  - [`PHASE13_PLAY_STORE_CHECKLIST.md`](docs/PHASE13_PLAY_STORE_CHECKLIST.md)

---

## 21. Privacy and Security

Deep-dive reference: [`docs/SECURITY_AND_PRIVACY.md`](docs/SECURITY_AND_PRIVACY.md)

- `android:usesCleartextTraffic="false"`, `android:allowBackup="false"`, `android:fullBackupContent="false"`, `data_extraction_rules.xml`, formula-injection escaping (`sanitizeSheetText`), sanitized debug error logs (`sanitizeLogMessage`), per-account cache isolation, 10-day inactivity timeout, and zero token persistence in `SharedPreferences`.

---

## 22. License

No `LICENSE` or `LICENSE.md` file exists in this repository. License terms have not yet been specified.

---

## 23. Changelog

### Unreleased / Current Branch (`main` — `v1.0.0+1`)
- Redesigned `SettingsScreen` into a clean WhatsApp-style profile header + flat settings rows layout while preserving sub-screens and collapsible notification controls.
- Fixed currency propagation on `BudgetsScreen`, `HomeScreen` category summary, and `TransactionDetailScreen` delete prompts; synced `ProfileScreen` display name/avatar/disconnect with `AuthController`.
- Fixed duplicate Recent/Journal transaction prevention via shared `TransactionDeduplicator`, `parseTransactions` deduplication + legacy row safety, `ExpenseRepository.addTransaction` idempotency, selective Riverpod watches in `TransactionsController`/`CategoriesController`, and concurrent `refresh()` reconciliation.
- Built public responsive Ember website (`website/index.html`, `website/privacy.html`), SEO metadata/sitemap/robots for `https://kanakupillai.online/`, `website/app-ads.txt`, and GitHub Actions Pages deployment (`.github/workflows/deploy-website.yml`).
- Hardened `AdSlot` load error handling, Phase 11 error/recovery/security/accessibility/isolate parsing, Phase 12 AdMob + UMP consent banner, and Phase 13 Play Store Android build configuration (`targetSdk 36`, R8 shrinking, adaptive icons).
