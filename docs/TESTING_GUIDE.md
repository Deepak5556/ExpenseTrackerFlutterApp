# Testing Guide — Kanakupillai

Automated tests mock platform plugins (`GoogleSignIn`, `GoogleDriveService`, `GoogleSheetsService`, `NotificationBackend`, `AdsBackend`, `SharedPreferences`) so all unit, widget, and router tests run deterministically without real Google accounts or live AdMob traffic.

## Test Commands

```powershell
# Static analysis
flutter --no-version-check analyze

# Full unit & widget test suite
flutter --no-version-check test

# Coverage report (writes coverage/lcov.info)
flutter --no-version-check test --coverage

# Happy-path integration test (requires a connected Android device or emulator)
flutter --no-version-check test integration_test/app_happy_path_test.dart -d <android-device-id>
```

## Automated Test Suite Organization (`test/`)

| Category | Representative Test Files | What Is Covered |
| :--- | :--- | :--- |
| **Models & Validation** | `test/models/transaction_model_test.dart`, `test/models/models_and_currency_fixes_test.dart`, `test/core/utils/validators_test.dart`, `test/core/utils/money_formatter_test.dart` | Minor-unit serialization, row version fingerprints, formula unescaping, `CategoryModel`, `UserSettingsModel`, decimal limits, non-INR formatting. |
| **Auth & Session Persistence** | `test/features/authentication/google_auth_persistence_test.dart`, `test/features/authentication/session_persistence_and_inactivity_test.dart`, `test/features/spreadsheet_selection_and_auth_test.dart` | Silent startup restoration without One-Tap picker, offline session restoration, 10-day UTC inactivity logout, manual logout, account-switch isolation. |
| **Drive / Sheets & Sync** | `test/services/google_sheets_service_test.dart`, `test/features/settings/first_time_setup_recovery_test.dart`, `test/features/transactions/recent_tab_dedup_and_perf_test.dart`, `test/core/storage/financial_cache_and_sync_test.dart` | 12 first-time workbook setup & recovery scenarios, duplicate ID prevention, legacy blank-ID preservation, concurrent refresh races, cache staleness windows. |
| **Errors & Retry** | `test/core/errors/app_failure_test.dart`, `test/core/errors/google_retry_test.dart`, `test/core/utils/google_retry_test.dart`, `test/features/phase11_hardening_test.dart` | Sanitized error logs, status mapping, backoff retries, idempotent appends, 2,000-row isolate parsing, contrast & 48dp accessibility checks. |
| **UI, Charts, Ads & Routing** | `test/all_pages_render_test.dart`, `test/features/analytics/phase9_analytics_test.dart`, `test/features/phase8_features_test.dart`, `test/core/widgets/ad_slot_test.dart`, `test/features/settings/`, `test/features/expenses/`, `test/core/modal_lifecycle_and_category_test.dart`, `test/routing/app_router_test.dart` | All screens render, `FinanceCalculator` & charts, `AdSlot` load/retry/failure/dispose, modal lifecycle safety, WhatsApp Settings layout, GoRouter branch preservation. |
| **Notifications** | `test/features/notifications/daily_expense_reminders_test.dart` | 30-day rotating message scheduling, slot time edits, permission states, timezone updates. |
| **Integration** | `integration_test/app_happy_path_test.dart` | End-to-end happy path (login, add expense, Journal verification, Analytics check, Settings check) against fake repositories. |

## Manual Verification Script

See [`PHASE11_MANUAL_QA.md`](PHASE11_MANUAL_QA.md) for the 20-case manual Android device checklist (new login, offline mode, revoked access, multi-device conflict, restart restoration, and notification delivery).
