# Application Flow — Kanakupillai

## Startup, Session Restoration, and Routing (`lib/routing/app_router.dart`, `lib/features/authentication/auth_controller.dart`)

```mermaid
flowchart TD
  Start["App Launch -> /splash"] --> Onboarding{"onboardingComplete?"}
  Onboarding -- No --> OnboardingScreen["/onboarding"]
  Onboarding -- Yes --> ActiveRec{"Active saved session &<br/>< 10 days inactive?"}
  ActiveRec -- No --> TimeoutOrOut["Clear local session if expired -> /login"]
  ActiveRec -- Yes --> SilentRestore["GoogleAuthService.restoreSavedSession()<br/>(No One-Tap picker)"]
  SilentRestore -- Network offline + cached sheet --> OfflineHome["AuthSignedIn (Offline cached) -> /home"]
  SilentRestore -- Online success + drive.file ok --> CheckSheet{"Account spreadsheet<br/>connected & not missing?"}
  SilentRestore -- Scope revoked / expired --> Reconnect["/reconnect?reason=revoked|session"]
  CheckSheet -- Yes --> Home["/home (Cache-first render + stale check sync)"]
  CheckSheet -- No / Missing --> SelectSheet["/select-spreadsheet"]
```

## Key Flows Verified in Source Code

1. **First-Time Login & Spreadsheet Initialization (`lib/features/settings/presentation/spreadsheet_selection_screen.dart`, `lib/repositories/spreadsheet_connection_repository.dart`)**:
   - User taps **Continue with Google** on `LoginScreen` (`GoogleAuthService.authenticate()` + `requestScopes()` for `drive.file`).
   - Router directs to `/select-spreadsheet`.
   - `getOrCreateYearFolder()` locates or creates `ExpenseTracker/<CurrentYear>` inside Google Drive cleanly without duplicating existing folders on timeout retries.
   - Lists existing workbooks inside that year folder; if none exist or user creates a new one, generates a unique name (`Expense_Tracker_Data`, `Expense_Tracker_Data_001`, …) tagged with `appProperties: { "app": "expense_journal_budget" }`.
   - Initializes `Transactions`, `Settings`, `Categories`, and `Budgets` tabs, seeds headers and default categories idempotently, persists a `pending_setup_spreadsheet_id_<account>` recovery key during setup so interrupted setups resume without creating duplicate workbooks, saves per-account metadata, and navigates to `/home`.

2. **Returning User & 10-Day Inactivity Policy (`lib/core/storage/cache_config.dart`, `lib/core/storage/cache_manager.dart`)**:
   - `AuthController._restore()` enforces `inactivityTimeout = Duration(days: 10)` using UTC timestamps (`lastActiveTimestamp`) before restoring signed-in state.
   - If active and within 10 days, `restoreSavedSession()` restores the saved Google identity silently via `clientAuthorizationTokensForScopes(promptIfUnauthorized: false)` without showing the Android Credential Manager account chooser.
   - On `AppLifecycleState.resumed`, `handleAppResumed()` re-validates inactivity and authorization, and `ExpenseDataController.refresh(force: false)` refreshes only if the dashboard cache exceeds its 2-minute interval.

3. **Transaction Create / Edit / Delete & Duplicate Prevention (`lib/features/transactions/application/transactions_controller.dart`, `lib/features/data/expense_data_provider.dart`)**:
   - User creates or edits in `AddTransactionScreen` using integer minor units (`FormValidators.parseAmountMinor`) and a stable UUID `transactionId`.
   - `TransactionsController.add()` appends via `SheetsExpenseRepository.append()` (which runs duplicate-ID pre-checks + `appendWithIdempotencyCheck`) and calls `syncExternalTransaction()`, which upserts by trimmed `id` (`upsertExpenseTransaction`), updates the JSON cache immediately, and schedules remote reconciliation.
   - Concurrent `refresh()` calls share `_inFlightRefresh`, and mutations overlapping an in-flight fetch track `_mutationSeq` so stale snapshots never drop or duplicate newly saved transactions.
   - Edits/deletes compare row fingerprints (`sheetRowVersion`) to detect concurrent modifications on other devices and trigger `MutationConflict` resolution (`Review changes` or `Keep mine`).

4. **Manual Logout, Account Switch & Reconnect (`lib/features/settings/presentation/navigation_settings_screen.dart`, `lib/features/authentication/presentation/auth_screens.dart`)**:
   - **Log out** ends the SDK session (`signOut`), clears session activity markers and connection keys, preserves spreadsheet rows in Google Drive, and routes to `/login`.
   - **Disconnect** calls Google Sign-In `disconnect()` to revoke Drive authorization on-device while preserving the user's Google Sheet.
   - Switching Google accounts isolates cached snapshots (`financial_cache_<account>_<sheetId>`) and connection records per account key.
