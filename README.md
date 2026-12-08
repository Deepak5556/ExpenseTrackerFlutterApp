# Expense Journal & Budget

A serverless Android personal finance application built with **Flutter**, **Riverpod**, and **GoRouter** that uses the user's own **Google Drive** and **Google Sheets** as the authoritative system of record—paired with structured local `SharedPreferences` caching, 10-day session persistence, multi-chart analytics (`fl_chart`), and 30-day rotating daily meal reminders.

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Problem Statement](#2-problem-statement)
3. [Proposed Solution](#3-proposed-solution)
4. [Key Features](#4-key-features)
5. [Technology Stack](#5-technology-stack)
6. [Application Architecture](#6-application-architecture)
7. [Project Folder Structure](#7-project-folder-structure)
8. [Application Workflow](#8-application-workflow)
9. [Database and Data Storage Design](#9-database-and-data-storage-design)
10. [Authentication and Security](#10-authentication-and-security)
11. [UI/UX Design](#11-uiux-design)
12. [Notifications](#12-notifications)
13. [Installation and Setup](#13-installation-and-setup)
14. [Build Commands](#14-build-commands)
15. [Testing](#15-testing)
16. [Limitations and Future Improvements](#16-limitations-and-future-improvements)
17. [Troubleshooting](#17-troubleshooting)
18. [Author and License](#18-author-and-license)

---

## 1. Project Overview

**Expense Journal & Budget** (`com.app.tracker.expense_journal_budget`, `v1.0.0+1`) is an Android mobile expense tracker designed for individuals who want fast, structured daily money management without handing their financial ledger to a third-party backend or proprietary database.

Instead of storing user transactions on developer-operated servers, the app authenticates the user directly with Google Sign-In (`drive.file` scope), creates or connects a structured workbook inside the user's personal Google Drive (`ExpenseTracker/<Year>/Expense_Tracker_Data`), caches a snapshot locally for instant startup, and synchronizes changes directly with Google Sheets.

**Target Users:**
- Individuals tracking daily breakfast, lunch, dinner, bills, extra income, and monthly budgets on Android.
- Spreadsheet-minded users who want complete ownership, inspectability, and portability of their financial records in Google Sheets without manual cell entry on mobile.

---

## 2. Problem Statement

Personal expense tracking frequently fails in practice due to friction and fragmentation:

1. **Manual Spreadsheet Entry Friction:** Directly opening mobile Google Sheets multiple times a day to scroll rows, convert amounts, format timestamps, and pick consistent categories is slow and error-prone (forgetting categories, breaking formulas, or overwriting rows).
2. **Loss of Data Ownership in Proprietary Apps:** Most expense apps lock user history inside third-party cloud databases, require separate account registrations, or charge subscriptions just to export clean records.
3. **Lack of Immediate Insight:** Raw transaction tables do not immediately surface month-over-month spend comparisons, category frequency vs. spend dominance, salary-override logic, or savings trends without building pivot tables.
4. **Inconsistent Logging Habits & Repeated Logins:** Users forget to log small daily meal purchases without timely reminders, and repeated sign-in prompts on cold app restarts discourage quick entry.

**Intended Goals vs. Current Implementation:**
The project solves daily mobile entry, Google Drive workbook ownership, local startup caching, 10-day session continuity, 30-day rotating daily meal reminders, and `fl_chart` analytics directly on Android. Certain secondary capabilities (such as scheduled budget-threshold push alerts, weekly digest push jobs, multi-device real-time sync listeners, and full multi-platform deployment beyond Android) remain unimplemented or preference-only in the current codebase and are explicitly separated in [Section 4](#4-key-features) and [Section 16](#16-limitations-and-future-improvements).

---

## 3. Proposed Solution

Expense Journal & Budget bridges mobile convenience and spreadsheet ownership through five architectural choices:

1. **Google Sheets as Authoritative Ledger:** Every transaction, category, user setting, and category budget is read from and written directly to a 4-tab workbook (`Transactions`, `Settings`, `Categories`, `Budgets`) stored in the user's Google Drive (`ExpenseTracker/<Year>/`).
2. **Least-Privilege Drive Integration:** Uses `https://www.googleapis.com/auth/drive.file`, restricting access exclusively to folders and spreadsheets created or opened via this app.
3. **Cache-First Responsiveness:** A structured JSON snapshot (`CachedFinancialSnapshot`) and account-scoped connection metadata live in `SharedPreferences`, allowing the Home Dashboard to render immediately on startup while synchronizing with Google Sheets in the background.
4. **10-Day Session Persistence:** Tracks `last_active_timestamp` and `login_timestamp` alongside Google Sign-In 7.x lightweight session restoration (`attemptLightweightAuthentication`) so users remain logged in across restarts, recent-app removals, and offline startups inside a 10-day inactivity window.
5. **Habit Support Without Tracking Totals:** Uses `flutter_local_notifications` + IANA timezone scheduling (`ReminderScheduler`) to schedule 30 days of non-repeating breakfast, lunch, and dinner reminders locally on the device.

---

## 4. Key Features

### Implemented Features

- **Google Authentication & 10-Day Persistence**
  - Google Sign-In `7.x` event-driven authentication (`AuthController` + `GoogleAuthService`).
  - Automatic session restoration across restarts, task swipes, and device reboots, including offline session continuity (`CachedGoogleAccount`) when a saved workbook exists.
  - Configurable **10-day inactivity timeout** (`inactivityTimeout = Duration(days: 10)` in `lib/core/storage/cache_config.dart`) tracked across navigation, lifecycle pause/resume, and app launch.
  - Explicit reconnect flow (`/reconnect`) and missing/revoked permission handling.

- **Google Drive Organization & Spreadsheet Selection**
  - Organizes workbooks under `ExpenseTracker/<Year>/` using auto-incrementing names (`Expense_Tracker_Data`, `Expense_Tracker_Data_001`, etc.).
  - Spreadsheet selection screen (`/select-spreadsheet`) lists existing year spreadsheets, supports creating and initializing a new 4-tab workbook in one `batchUpdate`, and lets users switch workbooks or open the active file externally in Google Sheets.
  - Missing, trashed, or inaccessible workbooks invalidate only the spreadsheet connection and route cleanly to `/select-spreadsheet` without signing out the user.

- **Expense & Income Management**
  - Unified `AddTransactionScreen` supporting **Expense** and **Income** modes, quick income source chips (`Salary`, `Freelancing`, `Business`, `Other income`, plus custom income categories), inline calculator/amount parsing, date/time pickers, payment method, and notes.
  - Optimistic concurrency control (`ConflictFailure` + FNV-1a row fingerprint `sheetRowVersion`) detecting external edits made directly in Google Sheets before overwriting or deleting rows.
  - Soft-delete (`deletedAt` timestamp) preserving spreadsheet integrity and preventing Google formula injection via `sanitizeSheetText`.

- **Category Management & Batch Reassignment**
  - Full `CategoryRepository` CRUD with trimmed, case-insensitive duplicate checks scoped per type (`expense` or `income`).
  - Deterministic category icons and colors (`CategoryVisuals`) for defaults plus FNV-1a hash-based warm palettes for custom categories—without storing icon/color metadata in the spreadsheet.
  - `CategoriesScreen` shows per-category transaction usage counts, modal add/edit sheet, and swipe-to-delete. Deleting an in-use category is blocked until all affected rows are moved via `Reassign N transactions to…` in a single `values.batchUpdate` with progress indicator and conflict handling.

- **Home Dashboard & Financial Rules**
  - Ember curved gradient header displaying monthly remaining balance, salary, expenses, extra income KPI, and savings rate (`computeMonthlySummary` / `FinanceCalculator`).
  - **Salary-Override Rule:** A logged transaction in the `Salary` category replaces the recurring `monthlySalary` setting for that month; the recurring salary setting applies only from `setupMonth` onward.
  - Dashboard `BudgetGoalCard` banner (`Set your monthly budget goal` with `+` trigger) showing amber warning tint at `80–99%` and red exceeded state at `>= 100%`.

- **Analytics & Reports (`fl_chart`)**
  - Dedicated Ember gradient Analytics header with back navigation, hero spend figure (`Spent in <Month>` / `Spent in <Year>`), `Month | Year` range dropdown, and year selector.
  - Interactive animated Jan–Dec gradient `BarChart` (inactive bars white at 20%, active bar solid white, tap to highlight/select) with month-over-month delta pill (`12% less spent vs Oct`, green down / red up arrow, hidden when previous data is absent).
  - Side-by-side **Categories spend** cards (**Highest expense** and **Frequent spend**).
  - Five white chart cards powered purely by `FinanceCalculator` with touch tooltips, `RepaintBoundary`, `Semantics`, empty-data states, divide-by-zero guards, `350 ms` animations, shortened `J F M A...` labels at `<= 320 dp`, and a two-column masonry layout on expanded screens (`>= 840 dp`):
    - **Income vs Expenses** (grouped `BarChart`)
    - **Savings trend** (`LineChart` of monthly savings rate `%`)
    - **Category-wise spending** (interactive `PieChart` donut + ranked breakdown)
    - **Daily average** (current vs previous period comparison bar chart)
    - **Monthly comparison** (current vs previous period by category)

- **GPay-Inspired Journal & Transaction Details**
  - Searchable, filterable transaction feed grouped cleanly by date with green `+` styling for Income entries, category visual tiles, and `TransactionDetailScreen` for inspecting/editing/deleting individual entries.

- **Local Caching & Synchronization**
  - `SharedPreferencesCacheManager` stores account-scoped spreadsheet connection metadata (`AccountSpreadsheetConnection`) and serialized `CachedFinancialSnapshot` data.
  - Time-based background refresh intervals (`2 min` dashboard, `5 min` transactions/analytics, `30 min` categories) and exponential-backoff Google API retries (`retryGoogleRequest`).

- **Salary, Currency & Category Budgets**
  - `SalaryScreen` updates recurring monthly salary (with `setupMonth` note), display name, and currency (`INR` default plus `USD`, `EUR`, `GBP`, `AED`, `SGD`, `AUD`, `CAD`, `JPY` formatted via `intl` without converting historical values) using batched key-value upserts (`SettingsRepository.upsertSettings`).
  - `BudgetsScreen` manages per-month, per-category limits in the `Budgets` worksheet.

- **30-Day Rotating Daily Meal Notifications**
  - First-time permission prompt dialog shown in `AppShell` explaining meal expense reminders (`8:30 AM`, `1:00 PM`, `8:30 PM` defaults).
  - Configurable master switch, individual Morning/Afternoon/Night toggles, custom `TimeOfDay` pickers, Android permission status indicator, and 30 non-repeating daily messages per slot scheduled offline via `zonedSchedule` and preserved across Android reboots.

### Partially Implemented / Unfinished / Legacy Items

- **In-App Notification Toggles Without Schedulers:** `NotificationsScreen` exposes **Budget progress reminders** (`budgetAlerts`) and **Weekly summary** (`weeklySummary`) switches that persist booleans in `SharedPreferences`, **but no background job or local notification currently triggers for those two toggles**. Only the 3 daily meal reminders are actively scheduled.
- **Release Signing Configuration:** In `android/app/build.gradle.kts`, `buildTypes.release` currently uses `signingConfig = signingConfigs.getByName("debug")`; a production release keystore (`key.properties`) is not yet configured.
- **Target Platforms:** Google notification permissions, boot receivers, and OAuth setup are configured for **Android** (`android/`). No `ios/`, `web/`, `macos/`, `linux/`, or `windows/` runner directories are present in the repository.
- **Legacy/Unused UI Files & Stale Copy:** `EditTransactionScreen` (`lib/features/transactions/presentation/edit_transaction_screen.dart`), `SpreadsheetSetupScreen` (`lib/features/settings/presentation/spreadsheet_setup_screen.dart`), and `FeaturePlaceholderScreen` remain in the tree (active routes `/transaction/:id/edit` and `/setup-sheet` point to `AddTransactionScreen` and `SpreadsheetSelectionScreen`), and `PrivacyScreen` / `GoogleSheetsConnectionScreen` still contain pre-cache wording stating there is no local cache despite `CachedFinancialSnapshot` existing.

---

## 5. Technology Stack

All dependencies verified against [`pubspec.yaml`](pubspec.yaml):

| Category | Technology / Package | Version Constraint | Actual Usage in Project |
|---|---|---|---|
| Framework | **Flutter SDK & Dart** | Dart SDK `^3.14.0` | Cross-platform UI runtime and compilation (Android build configured) |
| State Management | `flutter_riverpod` | `^3.5.0` | `NotifierProvider`, `AsyncNotifierProvider`, `Provider` overrides & dependency injection |
| Navigation | `go_router` | `^18.1.4` | `StatefulShellRoute.indexedStack` 5-tab shell, auth/connection redirect guards, deep detail routes |
| UI Components | `material_ui` | `^1.11.0` | Material 3 widgets, dialogs, chips, inputs, and theming across all screens |
| Charts | `fl_chart` | `^1.3.1` | Analytics gradient `BarChart`, grouped Income/Expense `BarChart`, Savings `LineChart`, and Donut `PieChart` |
| Authentication | `google_sign_in` | `^7.2.0` | `GoogleSignIn.instance`, lightweight silent restore, interactive auth, and OAuth scope authorization |
| Google APIs | `googleapis` | `^19.0.0` | Google Drive API v3 (`DriveApi`) and Google Sheets API v4 (`SheetsApi`) client calls |
| Auth HTTP Bridge | `googleapis_auth` & `extension_google_sign_in_as_googleapis_auth` | `^2.3.7` / `^3.0.0` | Converting `GoogleSignInClientAuthorization` into short-lived authorized HTTP `AuthClient` instances |
| Local Storage | `shared_preferences` | `^2.5.6` | Persistent session timestamps, account-scoped sheet metadata, financial JSON cache, and notification settings |
| Notifications | `flutter_local_notifications` | `^23.0.4` | Android 13+ permission check/request and `zonedSchedule` daily reminders |
| Timezones | `timezone` & `flutter_timezone` | `^0.11.2` / `^5.1.1` | Resolving device IANA timezone and constructing DST-safe `tz.TZDateTime` reminder schedules |
| Formatting | `intl` | `^0.20.3` | `en_IN` rupee formatting, multi-currency formatting (`USD`, `EUR`, etc.), and date formatting |
| Identifiers | `uuid` | `^4.6.0` | Client-side UUID v4 generation for transactions and custom categories |
| External Links | `url_launcher` | `^6.3.3` | Opening the active Google Sheet URL externally in browser / Google Sheets app |
| Linting & Tests | `flutter_lints` / `flutter_test` | `^6.0.0` | Static analysis (`package:flutter_lints/flutter.yaml`) and unit/widget test suite |

---

## 6. Application Architecture

The app uses a **feature-first layered architecture** wired via Riverpod providers (`main.dart` injects `SharedPreferencesCacheManager` and notification `SharedPreferences` at startup).

- **Presentation Layer (`lib/features/*/presentation/`):** Stateless/Stateful Consumer widgets for Authentication, Dashboard, Journal, Add/Edit Transactions, Analytics, and Settings. Renders UI states from providers and dispatches user intents.
- **State Management Layer (`AuthController`, `ExpenseDataController`, `SpreadsheetConnectionNotifier`, `TransactionsController`, `NotificationSettingsController`):** Riverpod `Notifier` / `AsyncNotifier` controllers orchestrating cache-first initialization, optimistic local state updates, conflict surfacing, and lifecycle synchronization.
- **Domain / Calculation Utilities (`lib/core/utils/`):** Pure static helpers including `FinanceCalculator`, `financial_summary.dart`, `CategoryVisuals`, `FormValidators`, and `money_formatter.dart`.
- **Repository Layer (`lib/repositories/`):** Abstracts data operations behind testable interfaces (`ExpenseRepository`, `ExpenseRepositoryV4`, `CategoryRepository`, `SettingsRepository`, `SpreadsheetConnectionRepository`, `NotificationSettingsRepository`, `ReminderMessageRepository`).
- **Service Layer (`lib/services/`):** Encapsulates external SDK and platform interactions (`GoogleAuthService`, `GoogleDriveService`, `GoogleSheetsService`, `NotificationService`, `ReminderScheduler`).
- **Local Storage & External APIs:** `SharedPreferencesCacheManager` manages non-sensitive device persistence while Google Drive API v3 and Google Sheets API v4 serve as the authoritative cloud store.

```mermaid
flowchart TB
    UI["Presentation Screens (Home, Journal, Add, Analytics, Settings)"]
    Controllers["Riverpod State Controllers (Auth, ExpenseData, Connection, Notifications)"]
    Calc["Pure Utilities (FinanceCalculator, CategoryVisuals, MoneyFormatter)"]
    Repos["Repository Layer (Expense, Category, Settings, Connection, Notification Repos)"]
    Services["Service Layer (GoogleAuthService, GoogleDriveService, GoogleSheetsService, NotificationService)"]
    Local["Local Storage (SharedPreferencesCacheManager and Notification Prefs)"]
    Cloud["Google APIs (Google Sign-In 7.x, Drive API v3, Sheets API v4)"]
    OS["Android OS (NotificationManager and BootReceiver)"]

    UI --> Controllers
    UI --> Calc
    Controllers --> Calc
    Controllers --> Repos
    Controllers --> Local
    Repos --> Services
    Services --> Cloud
    Services --> OS
```

**Data Flow Summary:**
1. User taps or triggers an action on a screen (e.g., adding a transaction or changing budget goal).
2. Screen invokes a method on a Riverpod controller (`ExpenseDataController`).
3. The controller calls the corresponding repository (`ExpenseRepository` / `SettingsRepository` / `CategoryRepository`), which requests a fresh short-lived `AuthClient` from `GoogleAuthService` and delegates to `GoogleSheetsService` with `retryGoogleRequest`.
4. Upon Google Sheets confirmation, the controller updates Riverpod `state` and persists the updated `CachedFinancialSnapshot` into `SharedPreferencesCacheManager`.
5. Reactive screens (`HomeScreen`, `JournalScreen`, `AnalyticsScreen`) rebuild automatically using `FinanceCalculator`.

---

## 7. Project Folder Structure

Verified workspace layout (`d:\ExpenseTracker`):

```text
ExpenseTracker/
├── android/
│   ├── app/
│   │   ├── build.gradle.kts              # Android SDK (compileSdk 37, minSdk 24), desugaring, debug release signing
│   │   └── src/main/AndroidManifest.xml  # INTERNET, POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED, notification receivers
│   ├── build.gradle.kts
│   └── settings.gradle.kts
├── assets/
│   ├── fonts/Inter-Variable.ttf          # Bundled primary UI font
│   ├── logo/                             # App launcher & splash artwork
│   └── sounds/
├── config/
│   └── google_oauth.json                 # Gitignored runtime dart-define file for GOOGLE_SERVER_CLIENT_ID
├── lib/
│   ├── app.dart                          # ExpenseJournalApp, WidgetsBindingObserver lifecycle & resume refresh
│   ├── main.dart                         # App bootstrap, SharedPreferences overrides, edge-to-edge UI config
│   ├── core/
│   │   ├── errors/                       # AppFailure, AuthFailure, ConflictFailure
│   │   ├── storage/                      # cache_config.dart (10-day timeout & TTLs), cache_manager.dart
│   │   ├── theme/                        # app_colors.dart (Ember palette), app_design_tokens.dart, app_theme.dart
│   │   ├── utils/                        # finance_calculator.dart, financial_summary.dart, category_visuals.dart,
│   │   │                                 # money_formatter.dart, validators.dart, google_retry.dart,
│   │   │                                 # date_formatters.dart, app_feedback.dart, sound_effects.dart,
│   │   │                                 # window_size_class.dart
│   │   └── widgets/                      # design_system_widgets.dart, budget_goal_card.dart, offline_banner.dart,
│   │                                     # responsive_builder.dart, responsive_layout.dart, skeleton_loader.dart,
│   │                                     # feature_placeholder_screen.dart
│   ├── dev/                              # design_preview_screen.dart, sheet_debug_screen.dart (/dev/* routes)
│   ├── features/
│   │   ├── analytics/presentation/       # analytics_screen.dart & widgets/analytics_charts.dart (fl_chart cards)
│   │   ├── authentication/               # auth_controller.dart, auth_state.dart, presentation/auth_screens.dart
│   │   ├── dashboard/presentation/       # home_screen.dart (Ember dashboard, KPIs, budget banner, recent entries)
│   │   ├── data/                         # expense_data_provider.dart, spreadsheet_connection_provider.dart
│   │   ├── expenses/presentation/        # add_transaction_screen.dart (Expense/Income add & edit UI)
│   │   ├── settings/                     # notification_settings_controller.dart & settings/budget/category/salary screens
│   │   └── transactions/                 # application/transactions_controller.dart, journal_screen.dart,
│   │                                     # transaction_detail_screen.dart, edit_transaction_screen.dart (legacy)
│   ├── models/                           # expense_transaction.dart, transaction_model.dart, expense_category.dart,
│   │                                     # category_model.dart, user_settings_model.dart, expense_model.dart, income_model.dart
│   ├── repositories/                     # expense_repository.dart, expense_repository_v4.dart, category_repository.dart,
│   │                                     # settings_repository.dart, sheets_repositories.dart,
│   │                                     # spreadsheet_connection_repository.dart, notification_settings_repository.dart,
│   │                                     # reminder_message_repository.dart
│   ├── routing/                          # app_router.dart (GoRouter redirects & routes), app_shell.dart (bottom nav/rail)
│   └── services/                         # google_auth_service.dart, google_drive_service.dart, google_sheets_service.dart,
│                                         # notification_service.dart, reminder_scheduler.dart
├── test/                                 # Unit, widget, storage, routing, auth, and notification tests (20 test files)
├── analysis_options.yaml                 # flutter_lints rules
├── pubspec.yaml                          # Packages, assets, font declarations
└── run_dev.ps1                           # Convenience PowerShell script for pub get, analyze, test, run
```

---

## 8. Application Workflow

1. **Application Startup & Session Check:** `AuthController.build()` starts in `AuthRestoring` (`/splash`). It initializes `GoogleAuthService`, loads onboarding status, and checks `CacheManager.isInactivityExpired(now)` (`10` days since `last_active_timestamp`) or corrupted timestamp flags.
2. **Session Restoration or Login:**
   - **Expired (`>= 10 days`):** Calls `signOut()`, clears local session metadata (`clearSessionOnLogout`), and routes to `/login` (or `/onboarding` on first launch).
   - **Valid & Online:** Calls `attemptLightweightAuthentication()` and `authorizationForScopes()`. Restores `AuthSignedIn` without showing login.
   - **Valid & Offline:** If `authenticated_account_id`, `connected_account_email`, and a saved spreadsheet ID exist locally, restores `AuthSignedIn` with `CachedGoogleAccount` in `'Offline mode'`.
3. **Spreadsheet Selection & Validation:** `GoRouter` redirect checks `AccountSpreadsheetConnection`. If missing/unselected/marked `'missing'`, routes to `/select-spreadsheet` where `GoogleDriveService` ensures `ExpenseTracker/<Year>/` exists and lets the user open or create `Expense_Tracker_Data`.
4. **Cache-First Dashboard Load & Sync:** `AppShell` invokes `ExpenseDataController.initialize()`. `build()` synchronously hydrates `CachedFinancialSnapshot` so `HomeScreen` renders cached balances/transactions immediately, then `initialize()` validates Drive access and triggers background `refresh()` when stale or forced.
5. **Adding / Editing Transactions:** `AddTransactionScreen` validates amount (`<= 10^9` minor units via `FinancialLimits`), category, and date; writes via `GoogleSheetsService` (`RAW` input + formula sanitization + optimistic `sheetRowVersion` checks), updates local Riverpod state, and refreshes the cached snapshot.
6. **Foreground & Activity Tracking:** Route changes and app lifecycle events (`paused` / `inactive` / `resumed`) update `last_active_timestamp`. Returning to the foreground re-checks the 10-day timeout (`handleAppResumed()`), refreshes reminder schedules on timezone/permission changes, and syncs stale sheet data.
7. **Manual Disconnect / Logout:** Signing out clears session metadata, invalidates `expenseDataProvider`, and signs out of Google Play Services without deleting any spreadsheet in the user's Google Drive.

```mermaid
flowchart TD
    Start["App Launch (/splash)"] --> Init["AuthController._restore() + Check 10-Day Inactivity"]
    Init -->|"Expired >= 10d or Corrupted"| AutoLogout["Sign Out & Clear Local Session"]
    AutoLogout --> OnboardingOrLogin{"Onboarding Done?"}
    OnboardingOrLogin -->|"No"| Onboarding["/onboarding"]
    OnboardingOrLogin -->|"Yes"| Login["/login (Google Sign-In)"]

    Init -->|"Within 10d"| Restore["Google Lightweight Auth / Offline Cached Account"]
    Restore -->|"No Session"| OnboardingOrLogin
    Restore -->|"Needs Scope"| Reauth["Consent Prompt (drive.file)"]
    Restore -->|"Authenticated"| CheckSheet{"Valid Account Spreadsheet Saved?"}
    Login -->|"Success"| CheckSheet
    Reauth -->|"Granted"| CheckSheet

    CheckSheet -->|"None or Missing"| SelectSheet["/select-spreadsheet (List or Create in ExpenseTracker/Year)"]
    SelectSheet -->|"Initialized"| CacheBuild["Load CachedFinancialSnapshot"]
    CheckSheet -->|"Connected"| CacheBuild

    CacheBuild --> Home["/home Dashboard Ready"]
    Home --> Sync["Background Sync with Google Sheets"]
    Sync -->|"Missing or Trashed File"| SelectSheet
    Home -->|"User CRUD"| WriteSheet["Write to Sheets API + Update Local Cache"]
    Home -->|"Resume After >= 10d"| AutoLogout
```

---

## 9. Database and Data Storage Design

### Cloud Source of Truth: Google Drive & Google Sheets

The app has **no dedicated backend server or SQL database**. Financial data is stored in the user's Google Drive:

- **Folder Hierarchy:** `ExpenseTracker/<Year>/` (e.g., `ExpenseTracker/2026/`)
- **Workbook Naming:** `Expense_Tracker_Data`, incrementing automatically to `Expense_Tracker_Data_001`, `Expense_Tracker_Data_002`, etc., when creating additional workbooks.
- **Metadata Tagging:** `appProperties: { "app": "expense_journal_budget" }`.

Every initialized workbook contains **4 worksheets** with frozen header row `1` and `valueInputOption: 'RAW'`:

#### 1. `Transactions` (`Transactions!A:K`)
| Column | Header | Type / Format | Notes |
|---|---|---|---|
| `A` | `id` | String (UUID v4) | Unique transaction identifier |
| `B` | `type` | `'expense'` \| `'income'` | Transaction direction |
| `C` | `title` | String (<= 500 chars) | Escaped with `'` if starting with `= + - @` |
| `D` | `amountMinor` | Integer (`NUMBER`) | Stored in minor currency units (e.g., paise/cents) |
| `E` | `categoryId` | String | References `Categories.id` |
| `F` | `categoryName` | String | Denormalized category label |
| `G` | `occurredAt` | ISO-8601 String (`TEXT`) | Date/time string |
| `H` | `paymentMethod` | String | Optional payment method (`UPI`, `Cash`, etc.) |
| `I` | `notes` | String | Optional transaction note |
| `J` | `deletedAt` | ISO-8601 String (`TEXT`) | Soft-delete timestamp (blank = active) |
| `K` | `updatedAt` | ISO-8601 String | Version timestamp paired with FNV-1a row hash for `ConflictFailure` |

#### 2. `Categories` (`Categories!A:E`)
| Column | Header | Type / Format | Notes |
|---|---|---|---|
| `A` | `id` | String | Unique category ID (`food`, `salary`, or UUID) |
| `B` | `name` | String | Display name (unique trimmed & case-insensitive per `type`) |
| `C` | `type` | `'expense'` \| `'income'` | Scoped category type |
| `D` | `isActive` | Boolean / String | Soft-archive status (`true` / `false`) |
| `E` | `monthlyBudgetMinor` | Integer (`NUMBER`) | Optional default monthly category budget in minor units |

*Note: Icons and colors are intentionally not stored in the sheet; they are resolved deterministically in `CategoryVisuals`.*

#### 3. `Settings` (`Settings!A:B`)
Key-value pairs upserted by key:
- `schemaVersion` (`1`)
- `setupCompleted` (`true` / `false`)
- `setupMonth` (`YYYY-MM`)
- `monthlySalary` (whole major units) and `salaryMinor` (minor units)
- `monthlyBudget` (whole major units) and `monthlyBudgetMinor` (minor units)
- `currency` (`INR` default)
- `displayName`
- `defaultMonth` (`YYYY-MM`)

#### 4. `Budgets` (`Budgets!A:C`)
| Column | Header | Type / Format | Notes |
|---|---|---|---|
| `A` | `month` | `YYYY-MM` | Target budget month |
| `B` | `categoryId` | String | Category identifier |
| `C` | `amountMinor` | Integer (`NUMBER`) | Monthly category spending limit in minor units |

### Local Storage & Sync Strategy (`SharedPreferences`)

Implemented in `SharedPreferencesCacheManager` (`lib/core/storage/cache_manager.dart`) and `NotificationSettingsRepository`:

- **Session & Navigation Metadata:** `authenticated_account_id`, `connected_account_id`, `connected_account_email`, `last_active_timestamp`, `login_timestamp`, `session_status` (`active`, `signed_out`, `expired`, `revoked`), `onboarding_complete`.
- **Spreadsheet Connection Metadata:** `selected_spreadsheet_id`, `selected_spreadsheet_name`, `selected_financial_year`, plus per-account JSON records under `selected_spreadsheet_<normalized_account_key>` (`AccountSpreadsheetConnection` with `connectionStatus`: `'connected'` or `'missing'`).
- **Structured Financial Cache:** Serialized `CachedFinancialSnapshot` stored under `financial_cache_<account>_<sheet>` (`cacheVersion = 1`) holding cached `transactions`, `categories`, `settings`, `budgets`, and sync timestamps.
- **Background Refresh TTLs (`CachePolicyConfig`):**
  - Dashboard summary: `2 minutes`
  - Transactions & Analytics: `5 minutes`
  - Categories: `30 minutes`
- **Google API Retry:** `retryGoogleRequest` retries transient transport/429/5xx errors with exponential backoff before surfacing `AppFailure` and showing `OfflineBanner` while preserving cached data.

---

## 10. Authentication and Security

- **Google Sign-In 7.x Architecture:** `GoogleAuthService` wraps `GoogleSignIn.instance` and listens to `authenticationEvents`. It never stores OAuth access tokens, refresh tokens, passwords, or OAuth client secrets in `SharedPreferences` or logs.
- **OAuth Configuration:** Reads `String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID')` at build time (supplied via `--dart-define-from-file=config/google_oauth.json` or `--dart-define`). `config/` is listed in `.gitignore`. A fallback Web client ID constant (`_defaultGoogleServerClientId`) is present in `GoogleAuthService` and `run_dev.ps1`; replace or inject your own Web OAuth Client ID via `config/google_oauth.json` for custom Firebase/Cloud projects.
- **Scope Minimization:** Requests only `https://www.googleapis.com/auth/drive.file`.
- **Session Restoration & 10-Day Inactivity Logout:**
  - `inactivityTimeout = Duration(days: 10)`.
  - Every route change and app background transition updates `last_active_timestamp` (UTC ISO-8601).
  - On cold start and `AppLifecycleState.resumed`, `AuthController` verifies the timestamp against `inactivityTimeout`. If `>= 10 days` have elapsed or the stored timestamp is malformed, the app clears local session metadata and signs out cleanly.
- **Backup & Formula Safety:**
  - `android:allowBackup="false"` and `android:fullBackupContent="false"` in `AndroidManifest.xml` prevent unencrypted Android cloud backup of local app preferences.
  - `sanitizeSheetText` prefixes strings beginning with `=`, `+`, `-`, or `@` with `'` before writing to Sheets (`valueInputOption: 'RAW'`) to prevent spreadsheet formula injection on export.

---

## 11. UI/UX Design

- **Ember Color Palette (`AppColors` & `AppThemeExtension`):**
  - Brand gradient: `#B3260F` (`brandStart`) -> `#D5401A` (`brandMiddle`) -> `#E85A1C` (`brandEnd`)
  - Neutral warm canvas: `#F5F1EF` (`pageBackground`), `#FFFFFF` (`card`), `#FAF7F6` (`mutedSurface`), `#EDE6E3` (`border`)
  - Semantic accents: Income green `#12A150`, Amber warning `#E08A0B`, Primary ink `#1C1917`
- **Typography:** Bundled `Inter` variable font (`assets/fonts/Inter-Variable.ttf`) with accessible text scale clamping (`0.9x` to `1.3x`) configured globally in `ExpenseJournalApp`.
- **Key Screens & Patterns:**
  - **Home Dashboard:** Curved `GradientHeader` with quick balance stats, monthly salary, expenses, extra income KPI, Phase 8 `BudgetGoalCard`, savings indicator, and recent activity feed.
  - **Expense Journal (`JournalScreen` & `TransactionDetailScreen`):** GPay-inspired clean feed with search bar, month/type/category filter pills, date-grouped cards, green `+` amounts for income, and detail inspection sheet.
  - **Add / Edit Transaction (`AddTransactionScreen`):** Segmented Expense/Income toggle, Income source `ChoiceChip` bar, quick amount formatting, category selector with `CategoryVisuals` badges, and conflict error reporting.
  - **Analytics (`AnalyticsScreen`):** Ember gradient header + animated `fl_chart` Jan–Dec selector bar chart, `BudgetGoalCard`, side-by-side category highlights, and 5 white `SurfaceCard` visualizations.
  - **Responsive Breakpoints (`WindowSizeClass`):**
    - `Compact` (`< 600 dp`, tested down to `320 dp`): Single-column layouts, `AppBottomNav` with center floating `+` button, shortened single-letter month labels (`J F M A...`).
    - `Medium` (`600–839 dp`): Centered `maxWidth: 760` layout.
    - `Expanded` (`>= 840 dp`): Persistent `NavigationRail`, `4`-column dashboard grids, and **two-column masonry** (`Row` of two balanced columns) on `AnalyticsScreen`.
- **Feedback States:** Skeleton loaders (`AnalyticsSkeleton`, dashboard skeletons) during initial loads, `OfflineBanner` for transient Google outages without blanking cached data, and `AppFeedback` toast/confirmation dialogs.

---

## 12. Notifications

Implemented with `flutter_local_notifications ^23.0.4`, `timezone ^0.11.2`, and `flutter_timezone ^5.1.1`:

- **Android Manifest Permissions & Receivers (`android/app/src/main/AndroidManifest.xml`):**
  - `android.permission.POST_NOTIFICATIONS` (Android 13+ runtime permission)
  - `android.permission.RECEIVE_BOOT_COMPLETED`
  - `ScheduledNotificationReceiver` and `ScheduledNotificationBootReceiver` (re-arms schedules after device reboot or package update)
- **First-Time Permission Flow (`showFirstTimeNotificationPermissionDialog`):**
  - Prompted once inside `AppShell` after launch explaining breakfast, lunch, and dinner reminders, with **Enable Notifications** and **Not Now** choices. Never loops repeatedly if declined; offers **Open Settings** when permanently denied.
- **Settings Controls (`NotificationSettingsSection` & `NotificationsScreen`):**
  - Master switch (`notifications_master_enabled`)
  - Individual slot toggles & `TimeOfDay` pickers with defaults:
    - **Morning (Breakfast):** `8:30 AM` (channel `daily_breakfast_reminders`)
    - **Afternoon (Lunch):** `1:00 PM` (channel `daily_lunch_reminders`)
    - **Night (Dinner):** `8:30 PM` (channel `daily_dinner_reminders`)
  - Live Android notification permission status badge and Open App Settings action.
- **30-Day Rotating Messages & Scheduling (`ReminderMessageRepository` & `ReminderScheduler`):**
  - Maintains **30 unique messages** per meal slot (`morningMessages`, `afternoonMessages`, `nightMessages`).
  - `ReminderScheduler.reschedule()` cancels existing managed IDs (`1000..1029`, `2000..2029`, `3000..3029`) and schedules up to 30 days ahead via `zonedSchedule(..., androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle)` **only when** system permission is granted and `masterEnabled` is true.
  - Refreshes automatically on app resume (`handleAppResume` / timezone change check).
- **Incomplete Notification Functionality:** As noted in [Section 4](#4-key-features), the two extra switches on `NotificationsScreen` (**Budget progress reminders** and **Weekly summary**) only persist boolean preferences in `SharedPreferences` and are **not yet connected** to any background trigger or scheduled notification.

---

## 13. Installation and Setup

### Prerequisites

- **Flutter SDK** compatible with Dart `^3.14.0`
- **Android Studio** (with Android SDK Platform 37 / Build-Tools & **Java 21 JBR** runtime)
- A physical Android device (Android 7.0+ / API 24+, with Google Play Services) or Android Emulator using a **Google Play** system image
- A Google Cloud account for OAuth and API enablement

### Step 1: Clone and Install Dependencies

```bash
git clone https://github.com/Deepak5556/ExpenseTrackerFlutterApp.git
cd ExpenseTrackerFlutterApp
flutter pub get
```

If a newer JDK (e.g., Java 26) appears first on your `PATH` and causes Gradle/Kotlin compatibility errors, point Flutter once to Android Studio's Java 21 runtime:

```powershell
flutter config --jdk-dir="C:\Program Files\Android\Android Studio\jbr"
```

*(Restart your terminal after changing `flutter config`.)*

### Step 2: Configure Google Cloud Project & OAuth

1. Open [Google Cloud Console](https://console.cloud.google.com/) and create or select a project.
2. Enable **Google Drive API** and **Google Sheets API**.
3. Configure the **OAuth consent screen** (External/Internal), adding scope:
   - `https://www.googleapis.com/auth/drive.file`
   - *(If in Testing mode, add your Google account under Test Users.)*
4. Create an **Android OAuth 2.0 Client ID**:
   - Package name: `com.app.tracker.expense_journal_budget`
   - SHA-1 fingerprint: obtain from your debug/release keystore (e.g., `keytool -list -v -keystore %USERPROFILE%\.android\debug.keystore -alias androiddebugkey`).
5. Create a **Web application OAuth 2.0 Client ID** (used as `serverClientId` for Google Sign-In). **Do not embed any OAuth client secret into the Flutter codebase.**

### Step 3: Create `config/google_oauth.json`

Create `config/google_oauth.json` in the project root (already gitignored):

```json
{
  "GOOGLE_SERVER_CLIENT_ID": "<YOUR_WEB_APPLICATION_CLIENT_ID>.apps.googleusercontent.com"
}
```

### Step 4: Run the Application

```bash
flutter run --dart-define-from-file=config/google_oauth.json
```

---

## 14. Build Commands

Ensure `config/google_oauth.json` exists with your `GOOGLE_SERVER_CLIENT_ID` before running or building:

```bash
flutter pub get
flutter analyze
flutter test
flutter run --dart-define-from-file=config/google_oauth.json
flutter build apk --debug --dart-define-from-file=config/google_oauth.json
flutter build apk --release --dart-define-from-file=config/google_oauth.json
```

*Output APKs are written to `build/app/outputs/flutter-apk/`.*

---

## 15. Testing

The `test/` directory contains **20 test files** organized by architectural layer and feature:

| Area | Test File(s) | What Is Covered |
|---|---|---|
| **Core & Errors** | `test/core/errors/app_failure_test.dart`, `test/core/errors/google_retry_test.dart`, `test/core/utils/google_retry_test.dart` | HTTP status mapping (`401/403/404/429/5xx`), exponential backoff retry logic |
| **Storage & Sync** | `test/core/storage/cache_manager_test.dart`, `test/core/storage/financial_cache_and_sync_test.dart` | `InMemoryCacheManager`, `CachedFinancialSnapshot` serialization, TTL staleness, offline cache retention |
| **Utilities & Formatting** | `test/core/utils/money_formatter_test.dart`, `test/core/utils/validators_test.dart`, `test/core/utils/window_size_class_test.dart` | Indian rupee & multi-currency formatting, form/amount boundary validators, breakpoint classification |
| **Models & Services** | `test/models/transaction_model_test.dart`, `test/services/google_sheets_service_test.dart` | Sheet row parsing, formula-injection escaping, FNV-1a row versioning, `GoogleSheetsService` API calls |
| **Authentication & Session** | `test/features/authentication/session_persistence_and_inactivity_test.dart`, `test/features/spreadsheet_selection_and_auth_test.dart` | Session restoration, offline continuity, inactivity timeout auto-logout, missing/trashed spreadsheet redirect (`/select-spreadsheet`), Year folder listing |
| **Dashboard, Forms & Phase 8** | `test/features/dashboard/home_dashboard_zaxis_and_skeleton_test.dart`, `test/features/expenses/add_expense_form_test.dart`, `test/features/phase8_features_test.dart` | Dashboard skeleton & layout, add transaction form feedback, Income chips, Salary-override & `setupMonth`, Category CRUD & `batchUpdate` reassignment + `ConflictFailure`, `BudgetGoalCard`, `SalaryScreen` upserts |
| **Analytics (Phase 9)** | `test/features/analytics/phase9_analytics_test.dart` | `FinanceCalculator` unit tests, Ember gradient `AnalyticsScreen` widget flow, `320 dp` zero-overflow labels, `Expanded` two-column masonry layout |
| **Notifications** | `test/features/notifications/daily_expense_reminders_test.dart` | 30-day unique non-repeating messages per slot, `ReminderScheduler` plan & ID lifecycle, permission state handling, Settings UI controls |
| **Routing & Screen Smoke Tests** | `test/routing/app_router_test.dart`, `test/all_pages_render_test.dart`, `test/dev/design_preview_layout_test.dart` | Stateful tab branch retention, detail/edit routes, all app screens rendering without layout errors |

**Observed Verification During This Task:**
- `flutter analyze`: **`No issues found!`** (`exit code 0`)
- `flutter test`: **`+115: All tests passed!`** (`exit code 0`)

---

## 16. Limitations and Future Improvements

### Current Limitations & Technical Gaps
- **Android-Only Configuration:** Permissions, manifest receivers, and OAuth setup target Android; iOS, Web, and desktop targets are not configured.
- **No Offline Write Queue:** Local caching enables fast startup and offline **reading**, whereas adding, editing, deleting, or reassigning transactions requires live connectivity to Google Sheets.
- **Single-Writer Optimistic Concurrency:** Concurrent edits from multiple devices on the same Google Sheet are detected via `ConflictFailure` and require manual refresh/retry rather than automatic field-level merge.
- **Unfinished Notification Triggers:** `Budget progress reminders` and `Weekly summary` switches in `NotificationsScreen` save preferences only and do not yet schedule alerts.
- **Release Signing Key:** `android/app/build.gradle.kts` still signs release APKs with the debug signing config (`signingConfig = signingConfigs.getByName("debug")`).
- **Minor Codebase Cleanup Needed:** Legacy unused screens (`EditTransactionScreen`, `SpreadsheetSetupScreen`, `FeaturePlaceholderScreen`), duplicate retry test files (`test/core/errors/google_retry_test.dart` and `test/core/utils/google_retry_test.dart`), fallback `_defaultGoogleServerClientId` in `GoogleAuthService` / `run_dev.ps1`, and outdated "no offline cache" text on `PrivacyScreen` / `GoogleSheetsConnectionScreen`.

### Future Improvements
- Implement an offline mutation outbox queue so transactions logged offline sync automatically when connectivity returns.
- Wire `budgetAlerts` (e.g., notifying when spending crosses 80%/100% of `monthlyBudgetMinor`) and `weeklySummary` local notifications.
- Configure production release signing via `android/key.properties` and add iOS OAuth / `UNUserNotificationCenter` setup if cross-platform distribution is desired.
- Support CSV/PDF statement export and receipt attachments via Google Drive.

---

## 17. Troubleshooting

| Area | Symptom / Cause | Verified Solution |
|---|---|---|
| **Google Sign-In** | Sign-in fails immediately or shows OAuth configuration error | Verify package name (`com.app.tracker.expense_journal_budget`) and Android keystore **SHA-1** are registered in Google Cloud Console, and pass `--dart-define-from-file=config/google_oauth.json` containing the **Web application** OAuth Client ID. |
| **Google Drive / Sheets Access** | Spreadsheet was deleted, moved to Trash, or `drive.file` consent was revoked | The app clears only the broken spreadsheet pointer and routes to `/select-spreadsheet` (or `/reconnect`). Re-select or create a workbook under `ExpenseTracker/<Year>/`; do not expect pasted raw Sheet IDs without Drive consent to work under `drive.file`. |
| **External Edit Conflicts** | Reassigning or updating a transaction fails with external modification error (`ConflictFailure`) | Tap **Refresh** (or pull to refresh) so the app re-fetches updated `updatedAt` row versions from Google Sheets, then retry. |
| **Android Notification Permission** | Meal reminders do not appear on Android 13+ or after denial | Grant notification access in **Settings -> Notifications -> Open Settings** (or Android App Info). Note that `ReminderScheduler` skips scheduling whenever permission is denied or master toggle is off. |
| **Gradle / Java Build Errors** | Kotlin or Gradle plugin fails when system `JAVA_HOME` points to JDK 22+ | Run `flutter config --jdk-dir="C:\Program Files\Android\Android Studio\jbr"` (Java 21) and restart your terminal. |
| **Windows Sandbox / Pub Errors** | `flutter pub get` or Gradle fails due to restricted network/file locks | Ensure normal network access for initial Gradle/pub resolution and clean stale locks with `flutter clean; flutter pub get`. |
| **Stale Cached Figures** | Dashboard shows cached values after editing Google Sheets directly in a browser | Pull down on Home/Analytics/Journal or tap the sync button to force `ExpenseDataController.refresh(force: true)`. |

---

## 18. Author and License

- **Author:** Deepak5556 (`deepakviji5556@gmail.com`) — [ExpenseTrackerFlutterApp](https://github.com/Deepak5556/ExpenseTrackerFlutterApp)
- **License:** No `LICENSE` file is currently present in this repository; license terms have not yet been specified.
