# Architecture — Kanakupillai

Kanakupillai (`com.app.tracker.expense_journal_budget`) follows a layered serverless Flutter architecture built on **Riverpod**, **GoRouter**, **Google Drive/Sheets APIs**, and **SharedPreferences**. There is no custom backend server, Firebase instance, or third-party cloud database.

## Layer Overview

```mermaid
flowchart TB
  UI["Presentation Layer<br/>(Screens & Design System Widgets)"]
  State["State Management (Riverpod)<br/>AuthController, ExpenseDataController,<br/>TransactionsController, CategoriesController,<br/>SpreadsheetConnectionController,<br/>NotificationSettingsController, AdsService"]
  Repo["Repository Layer<br/>ExpenseRepository, SheetsExpenseRepository,<br/>SheetsCategoryRepository, SheetsSettingsRepository,<br/>SpreadsheetConnectionRepository,<br/>NotificationSettingsRepository, ReminderMessageRepository"]
  Svc["Platform & External Services<br/>GoogleAuthService, GoogleDriveService,<br/>GoogleSheetsService, ConnectivityMonitor,<br/>NotificationService, ReminderScheduler, AdsBackend"]
  Local["Device Storage<br/>CacheManager (SharedPreferences)<br/>& Google Sign-In SDK Token Cache"]
  Cloud["User Google Account<br/>Google Drive (drive.file) & Google Sheets"]

  UI --> State
  State --> Repo
  State --> Svc
  Repo --> Svc
  State --> Local
  Repo --> Local
  Svc --> Cloud
```

## Layer Responsibilities

| Layer | Directory / Key Files | Responsibility |
| :--- | :--- | :--- |
| **Entry & App Shell** | `lib/main.dart`, `lib/app.dart`, `lib/routing/` | Initializes bindings, `FlutterError`/`PlatformDispatcher` error hooks, `en_IN` date formatting, edge-to-edge UI, `SharedPreferences`, lifecycle observers (`AppLifecycleState`), `GoRouter`, and `AppShell` (`NavigationRail` / `AppBottomNav` + bottom `AdSlot`). |
| **Presentation** | `lib/features/*/presentation/`, `lib/core/widgets/` | Responsive Ember-themed screens (`SplashScreen`, `OnboardingScreen`, `LoginScreen`, `ReconnectScreen`, `HomeScreen`, `JournalScreen`, `AddTransactionScreen`, `AnalyticsScreen`, `SettingsScreen`, `NavigationSettingsScreen`, etc.) built with `ResponsiveBuilder` (`WindowSizeClass`: compact `< 600dp`, medium `600–839dp`, expanded `>= 840dp`). |
| **State Management** | `lib/features/authentication/auth_controller.dart`, `lib/features/data/`, `lib/features/transactions/application/`, `lib/features/settings/` | Coordinates silent startup restoration, 10-day inactivity expiration, cache-first snapshot loading, optimistic updates, ID deduplication, and background synchronization. |
| **Repositories** | `lib/repositories/` | Translates domain operations into Google Sheets/Drive calls, short-lived authorized HTTP clients (`withClient`), idempotent appends, conflict checks, and notification/message persistence. |
| **Services** | `lib/services/` | Low-level wrappers over Google Sign-In 7.x, Drive v3 (`drive.file`), Sheets v4 (`batchGet` + `Isolate.run` parsing at 250+ rows), DNS connectivity probing, `flutter_local_notifications`, and `google_mobile_ads` (UMP + banner). |
| **Domain & Utils** | `lib/models/`, `lib/core/utils/`, `lib/core/errors/` | Immutable models, minor-unit money math (`FinanceCalculator`, `financial_summary.dart`), `TransactionDeduplicator`, `FormValidators`, `TextCapitalizer`, `SpreadsheetUrlParser`, exponential retry (`google_retry.dart`), and sanitized `AppFailure` / `AuthFailure` mapping. |

## Navigation Structure (`lib/routing/app_router.dart`)

- **Entry & Recovery Routes**: `/splash`, `/onboarding`, `/login`, `/reconnect`, `/auth/connected`, `/select-spreadsheet`, `/setup-sheet` (alias to `SpreadsheetSelectionScreen`).
- **Primary Shell (`StatefulShellRoute.indexedStack`)**:
  1. `/home` — `HomeScreen` (KPIs, Budget Goal Card, 6-month trajectory, Category summary, Recent transactions)
  2. `/journal` — `JournalScreen` (Search, filters, sort, grouped daily ledger via `SliverList.builder`)
  3. `/add` — `AddTransactionScreen` (Create expense or income)
  4. `/analytics` — `AnalyticsScreen` (Yearly/Monthly `fl_chart` reports)
  5. `/settings` — `SettingsScreen` (WhatsApp-style header + Account Settings, Salary, Budget Goal, collapsible Notification Preferences)
- **Secondary Push Routes**: `/account-settings` (and `/navigation-settings` alias), `/profile`, `/salary`, `/categories`, `/budgets`, `/notifications`, `/privacy`, `/connect-spreadsheet`, `/transaction/:id`, `/transaction/:id/edit`.
