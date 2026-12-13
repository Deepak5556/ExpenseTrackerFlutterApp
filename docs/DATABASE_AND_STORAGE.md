# Database and Storage Design — Kanakupillai

Kanakupillai treats the user's **personal Google Sheet** as the authoritative system of record and pairs it with a structured **SharedPreferences JSON read cache** for instant startup and offline resilience. No relational database (SQLite/Hive/Isar/Firestore) is used.

## Google Drive Organization (`lib/services/google_drive_service.dart`)

- Folder hierarchy: `ExpenseTracker/<FinancialYear>/<WorkbookName>` (for example `ExpenseTracker/2026/Expense_Tracker_Data`).
- App-created workbooks include Drive metadata `appProperties: { "app": "expense_journal_budget" }` so the Danger Zone deletion control only unlocks for files created by Kanakupillai.

## Google Sheets Worksheet Schemas (`lib/services/google_sheets_service.dart`)

### 1. `Transactions` (`A:K`)

| Column | Header | Type / Representation | Notes |
| :--- | :--- | :--- | :--- |
| `A` | `id` | UUID string | Primary stable identifier (`transactionId`), trimmed on read/match. |
| `B` | `type` | `'expense'` \| `'income'` | Transaction direction. |
| `C` | `title` | Formula-sanitized string (max 500 chars) | Leading `=`, `+`, `-`, `@` prefixed with `'` on write and unescaped on read. |
| `D` | `amountMinor` | Integer (`int`) | Stored in minor units (e.g., paise/cents) to avoid floating-point rounding drift. |
| `E` | `categoryId` | String | Linked category identifier. |
| `F` | `categoryName` | String | Category display label at time of entry. |
| `G` | `occurredAt` | ISO-8601 / `YYYY-MM-DDTHH:mm:ss` | Local user-chosen date/time text; falls back cleanly across formats. |
| `H` | `paymentMethod` | String | e.g., `UPI`, `Cash`, `Card`, `Net banking`, `Other`. |
| `I` | `notes` | String (max 500 chars) | Optional description. |
| `J` | `deletedAt` | String | Empty for active rows; non-empty soft-delete timestamp ignored on read. |
| `K` | `updatedAt` | ISO-8601 UTC + `#crc` fingerprint | Used by `sheetRowVersion()` to detect concurrent edits in Sheets or other devices. |

### 2. `Categories` (`A:E`)

Headers: `id`, `name`, `type` (`'expense'` or `'income'`), `isActive` (`true`/`false`), `monthlyBudgetMinor` (`int`).

### 3. `Settings` (`A:B`)

Key-value pairs (`key`, `value`):
- `schemaVersion` (`1`)
- `setupCompleted` (`true` / `false`)
- `setupMonth` (`YYYY-MM`)
- `monthlySalary` / `salaryMinor`
- `monthlyBudget` / `monthlyBudgetMinor`
- `currency` (`INR`, `USD`, `EUR`, `GBP`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`)
- `displayName`, `defaultMonth`

### 4. `Budgets` (`A:C`)

Columns: `month` (`YYYY-MM`), `categoryId`, `amountMinor` (`int`).

## Local Persistence (`lib/core/storage/cache_manager.dart`, `lib/core/storage/cache_config.dart`)

| Key / Prefix | Contents | Purpose |
| :--- | :--- | :--- |
| `financial_cache_<account>_<sheetId>` | JSON `CachedFinancialSnapshot` (`cacheVersion = 1`) | Instant dashboard/journal rendering + offline viewing; deduplicated on load and save. |
| `account_conn_<account>` | JSON `AccountSpreadsheetConnection` | Isolates `spreadsheetId`, `spreadsheetName`, `ownerName`, `isAppCreated`, `financialYear`, `connectionStatus`, `schemaVersion` per Google account. |
| `session_status`, `last_active_timestamp`, `login_timestamp`, `authenticated_account_id` | Session lifecycle metadata (UTC) | Drives 10-day inactivity timeout and silent session restoration without storing tokens. |
| `notification_prefs_*` (`lib/repositories/notification_settings_repository.dart`) | Master toggle, meal slots, cycle start date, permission prompt flag | Persists 30-day rotating reminder preferences on-device. |

### Cache Staleness Intervals (`CachePolicyConfig`)
- Dashboard summary: `2 minutes`
- Transactions / Analytics: `5 minutes`
- Categories: `30 minutes`
- Remote Google Sheets API requests execute inside a 20-second timeout with exponential jittered backoff (`retryGoogleRequest`) for quota/rate-limit/transient network errors, and never erase local cache on offline failures.
