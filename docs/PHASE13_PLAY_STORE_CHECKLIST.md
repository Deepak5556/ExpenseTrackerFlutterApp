# Phase 13 — Kanakupillai Play Store Preparation & Publishing Guide

> **Verification Legend:** Facts marked **VERIFIED** were checked against Google Play Console Help, Android Developers, Google Cloud OAuth docs, and AdMob Data Safety docs on `2026-12-12`. Account-specific or dynamic Play Console fields are marked **VERIFY** so you confirm them directly inside your Play Console / Google Cloud UI before submitting.

---

## 1. Final Application ID & Versioning Strategy

- **Application ID:** `com.app.tracker.expense_journal_budget` (configured in `android/app/build.gradle.kts`, Android OAuth Client, and manifest). Keep this unchanged so existing Google Sign-In OAuth bindings continue working cleanly.
- **Version Format (`pubspec.yaml`):** `<major>.<minor>.<patch>+<versionCode>`
  - `1.0.0+1` — Initial **Internal testing** release
  - `1.0.0+2` — Fixes after internal device verification / **Closed testing** track
  - `1.0.0+3` — **Production** staged rollout (or `1.0.1+3` if code changed after closed testing)
- **Rule:** Never reuse a `versionCode`. Play Console strictly rejects any `.aab` upload whose `versionCode` is `<=` an existing release across any track.

---

## 2. Adaptive App Icon (Ember Palette) & Android 12+ Splash Screen

### Implemented Native Config (Zero extra splash/launcher dependencies needed)
- **Adaptive Icon XML:** `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`
  - `<background>`: `@drawable/ic_launcher_background` (Ember gradient `#B3260F` → `#C23212` → `#C93B12`)
  - `<foreground>`: `@drawable/ic_launcher_foreground` (`108dp` vector strictly inside `66dp` safezone: white wallet + amber accent + `₹` mark)
  - `<monochrome>`: `@drawable/ic_launcher_monochrome` (single-channel silhouette for Android 13+ themed icons)
- **Android 12+ SplashScreen API (`values-v31/styles.xml`, `values-night-v31/styles.xml`, `values/colors.xml`):**
  - Uses native platform attributes `android:windowSplashScreenBackground` (`#B3260F`), `android:windowSplashScreenAnimatedIcon` (`@drawable/ic_launcher_foreground`), and `android:windowSplashScreenIconBackgroundColor` (`#B3260F`) without adding `flutter_native_splash`.
  - Pre-API 31 (`drawable-v21/launch_background.xml`) displays centered `@drawable/ic_launcher_foreground` on `#B3260F`.

### Optional Raster Generation via Android Studio Image Asset / `flutter_launcher_icons`
If you want to generate raster `mipmap-xxxhdpi` PNG fallbacks directly from `assets/logo/AppLogo.png`:
1. In **Android Studio**: Right-click `android/app/src/main/res` → **New → Image Asset**.
2. **Icon Type:** `Launcher Icons (Adaptive and Legacy)`, Name: `ic_launcher`.
3. **Foreground Layer:** select PNG artwork padded inside the `66dp` safe circle (resize slider ~65–72%); **Background Layer:** Color `#B3260F`; **Monochrome:** white silhouette PNG.
4. Click **Next → Finish**. (Verify legacy PNG sizes `48 / 72 / 96 / 144 / 192 px` and re-confirm `mipmap-anydpi-v26/ic_launcher.xml` retains `<monochrome>`.)

---

## 3. Signing, Keystore & Dual SHA-1 for Google Sign-In

### Step 3.1 Create the Upload Keystore (Run once outside the repo)
```powershell
keytool -genkey -v -keystore D:\keys\kanakupillai-upload-keystore.jks `
  -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

### Step 3.2 Configure `android/key.properties` (Gitignored)
Copy `android/key.properties.example` to `android/key.properties`:
```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=upload
storeFile=D:/keys/kanakupillai-upload-keystore.jks
```
- `android/app/build.gradle.kts` now automatically loads `android/key.properties` for `signingConfigs.release`.
- **Keystore Backup Advice:** Back up the `.jks` file AND passwords in at least two offline encrypted locations (e.g., encrypted password manager + offline USB drive). Never commit `key.properties` or `*.jks`.

### Step 3.3 Why Google Sign-In Fails in Play Store Builds Unless BOTH SHA-1s Are Registered
- When you enroll in **Play App Signing** (mandatory for new Play Store apps), you sign `.aab` uploads with your **Upload Key**, and Google Play **re-signs the delivered APK** with Google's **App Signing Key**.
- Debug builds use `~/.android/debug.keystore` SHA-1. Play-distributed builds carry Google's **App Signing Key** SHA-1!
- Therefore, in **Google Cloud Console → APIs & Services → Credentials → Android OAuth 2.0 Client (`com.app.tracker.expense_journal_budget`)**, register **ALL** matching SHA-1 fingerprints:
  1. Debug keystore SHA-1 (for local `flutter run`)
  2. Upload keystore SHA-1 (`keytool -list -v -keystore ...`)
  3. **Play App Signing key SHA-1** (copied from **Play Console → Setup → App integrity → App signing key certificate** after creating the app release)

---

## 4. Hardened Release App Bundle (`appbundle`) Build & Symbol Storage

```powershell
flutter --no-version-check build appbundle --release `
  --obfuscate `
  --split-debug-info=build/app/outputs/symbols `
  --dart-define-from-file=config/google_oauth.json
```
*(Remember to also pass `--dart-define=USE_TEST_ADS=false`, `--dart-define=ADMOB_APP_ID=ca-app-pub-...`, and `--dart-define=ADMOB_BANNER_ID=ca-app-pub-...` for production builds—see Phase 12 AdMob setup!)*

- **Output AAB:** `build/app/outputs/bundle/release/app-release.aab`
- **Debug Symbols to Archive per Version:** Compress `build/app/outputs/symbols` into `symbols-v1.0.0+1.zip` cleanly outside git, AND upload `app.*.symbols` (plus R8 mapping file `build/app/outputs/mapping/release/mapping.txt`) to **Play Console → App bundle explorer** for deobfuscating crash stack traces!
- **Internal Testing Smoke Check (Mandatory before Closed/Production):**
  Install ONLY via Play Console **Internal testing opt-in link** on a physical phone and verify Google Sign-In + Sheet creation + sync + live/test AdMob banner work cleanly.

---

## 5. Target API Level, 16 KB Page Size & Large-Screen Quality

- **Target API Level (VERIFIED):** Starting **August 31, 2026**, Google Play requires new apps and app updates to target **Android 16 (API level 36)** or higher (existing non-updated apps must target API 35+ for discoverability). `android/app/build.gradle.kts` explicitly sets `targetSdk = 36` (`compileSdk = 37`, `minSdk = 24`).
- **16 KB Page Size (VERIFIED):** Apps targeting Android 15 (API 35+) with native `.so` code must support 16 KB memory page sizes on 64-bit devices; Play Console update enforcement takes effect **February 1, 2027**.
  - Verified on our built APK (`build/app/outputs/flutter-apk/app-release.apk`) via SDK 37 `zipalign -c -P 16 -v 4`: `libapp.so`, `libflutter.so`, `libdartjni.so`, and `libdatastore_shared_counter.so` all passed `Verification successful`.
  - **VERIFY before Production:** Run the app on an Android 15/16 **16 KB page-size emulator image** in Android Studio and verify **Pre-Launch Report / App Bundle Explorer** in Play Console shows zero 16 KB alignment warnings.
- **Large-Screen Adaptive Quality (VERIFIED):**
  - Google Play evaluates apps against **Tier 3 (Baseline Ready)** and **Tier 2 (Adaptive Optimized)** frameworks: full-screen without forced letterboxing, state continuity on resize/fold, and adaptive multi-column layouts on `$sw >= 600dp$`.
  - Kanakupillai uses `ResponsiveBuilder` (`WindowSizeClass`), `NavigationRail` on expanded screens, 2-column Dashboard/Analytics masonry, and unlocked `portraitUp`/`landscapeLeft`/`landscapeRight` orientations.

---

## 6. OAuth Consent Screen to Production (`drive.file`)

- **`drive.file` Sensitivity Status (VERIFIED):** Google classifies `https://www.googleapis.com/auth/drive.file` as a **non-sensitive scope** because it only accesses files created by or explicitly opened with the app.
- **Implications vs. Broader Scopes:**
  - Broad Drive/Sheets scopes (`drive`, `drive.readonly`, `spreadsheets`) trigger Google's **Sensitive / Restricted Scope Verification** and potentially a **CASA Tier 2/3 annual security assessment** unless strictly downscoped to `drive.file`.
  - Because Kanakupillai uses ONLY `drive.file` (+ basic profile email/name/avatar), it avoids CASA assessment, requiring **Brand / App Logo Verification** to leave Testing status publicly:
    1. Open **Google Cloud Console → Google Auth Platform / OAuth consent screen → Audience**.
    2. Set **User Type** to **External**.
    3. Fill App Name (`Kanakupillai`), User Support Email, App Logo (`AppLogo.png`), Authorized Domain (e.g., `yourusername.github.io` verified in Google Search Console), Homepage URL, Privacy Policy URL (`https://yourusername.github.io/kanakupillai/privacy/`), and Terms URL (optional/same domain).
    4. Confirm only non-sensitive profile + `drive.file` scopes are listed.
    5. Click **Publish App** and submit **Verification** if prompted so new users do not see the `"Google hasn't verified this app"` block. (**VERIFY:** Verify domain ownership in Google Search Console for `github.io` custom repo or custom domain.)

---

## 7. Privacy Policy & Free GitHub Pages Hosting

- Static HTML page created at: `docs/privacy/index.html` (replace `REPLACE_WITH_SUPPORT_EMAIL@example.com` before publishing!).
- **Free GitHub Pages Hosting Steps:**
  1. Ensure repository GitHub Pages source is enabled in **GitHub Repo → Settings → Pages → Source: Deploy from branch (`main`, `/docs`)** — OR copy `docs/privacy/index.html` to a clean public `kanakupillai-legal` repo on GitHub Pages so source files remain private if your main repo is private.
  2. GitHub assigns `https://<your-username>.github.io/<repo-name>/privacy/` over HTTPS.
  3. Verify the exact URL in **Google Search Console** (URL prefix property using HTML meta tag or HTML file upload) so **OAuth Consent Screen** accepts your Authorized Domain.
  4. Paste the identical Privacy Policy URL into BOTH:
     - **Play Console → App content → Privacy policy**
     - **Google Cloud Console → OAuth consent screen → Application privacy policy link**

---

## 8. Play Console Data Safety Form (Field-by-Field Guide)

> **Rule (VERIFIED):** Google Play requires declaring BOTH app code collection/sharing AND third-party SDK collection (Google Mobile Ads SDK). Review exact toggles inside Play Console before final save (**VERIFY**).

| Data Category / Field | Answer | Collected / Shared | Ephemeral / Purpose | Verification Notes |
| :--- | :---: | :---: | :--- | :--- |
| **Encrypt all data in transit?** | **Yes** | — | HTTPS only (`usesCleartextTraffic="false"`) | **VERIFIED** |
| **User deletion mechanism provided?** | **Yes** | — | In-app Disconnect / Delete app-created sheet (`DELETE`) + Google Permissions revoke URL | **VERIFIED** |
| **Personal info: Name & Email address** | **Yes** | **Collected** (not shared with third parties) | App functionality (display profile, scope local cache & `drive.file` workbook ownership) | Google Sign-In profile |
| **Files & docs (User Google Drive / Sheet)** | **No / VERIFY** | Stored directly in **user's own Google Drive (`drive.file`)** — never sent to developer servers | App functionality | Check Play Console tooltip on user-controlled cloud files (**VERIFY**) |
| **Financial info (Expenses / Income / Budgets)** | **No / VERIFY** | Stored solely in **user's own Google Sheet** + on-device read cache; never sent to developer server or AdMob | App functionality | Never shared with advertisers (**VERIFIED**) |
| **Device or other IDs (Advertising ID)** *(AdMob)* | **Yes** | **Collected & Shared** (with Google AdMob ad network) | Advertising or marketing, Analytics, Fraud prevention | Required because `AD_ID` permission is merged by `google_mobile_ads` (**VERIFIED**) |
| **App activity: App interactions** *(AdMob)* | **Yes** | **Collected & Shared** | Advertising or marketing, Analytics, Fraud prevention | Auto-collected by Google Mobile Ads SDK (`com.google.android.gms:play-services-ads`) (**VERIFY exact SDK version notes**) |
| **Location: Approximate location (IP-based)** *(AdMob)* | **Yes** | **Collected & Shared** | Advertising or marketing, Analytics, Fraud prevention | Derived by AdMob from IP address (**VERIFIED**) |
| **App info & performance: Crash logs / Diagnostics** *(AdMob)* | **Yes (Optional / SDK)** | **Collected & Shared** | Analytics, Fraud prevention | AdMob SDK diagnostics; custom app crash logs do NOT transmit to any developer server (**VERIFY**) |

---

## 9. Play Console Declarations (Ads, Rating, Audience, Financial Features)

- **Ads Declaration:** **Yes, my app contains ads** (single anchored adaptive AdMob banner below bottom navigation bar).
- **Advertising ID (`AD_ID`):** **Yes** — check **Advertising or marketing** and **Analytics** (required because `google_mobile_ads` merges `com.google.android.gms.permission.AD_ID`).
- **Target Audience & Content:** **18 and over** (or `13–15, 16–17, 18+`; **NOT directed to children under 13**). Ensure `tagForChildDirectedTreatment` remains off / non-child-directed.
- **Category:** **Finance** (Tools also viable, **Finance** is best fit for personal expense tracking).
- **Content Rating (IARC):** No violence, sexual content, gambling, profanity, or user-to-user chat; shares user-visible location? **No**; financial transactions conducted in-app? **No** → Typical rating: **Everyone / PEGI 3 / USK 0**.
- **Financial Features Declaration (VERIFIED):**
  - Every app must submit **App content → Financial features**.
  - Because Kanakupillai is strictly a **manual personal expense ledger and budgeting tool** (does NOT link bank accounts via Open Banking, move real money, issue loans, offer credit/crypto/investments, or scrape SMS/bank notifications), select: **"My app doesn't provide any financial features"** (**VERIFY** exact wording on the current Play Console radio option before submitting).

---

## 10. Google Play Store Listing Copy & Creative Brief

- **App Name (29 / 30 chars max):**
  `Kanakupillai: Expense Tracker`
- **Short Description (77 / 80 chars max):**
  `Track daily expenses, budgets & income stored privately in your Google Sheet.`
- **Full Description (`<= 4,000` chars):**
  > Meet **Kanakupillai** — a fast, private expense tracker where **your financial data stays in your own Google Sheet**. No developer servers, no third-party cloud lock-in, and complete ownership of every rupee you track.
  >
  > **Why Kanakupillai?**
  > • **Your Google Sheet is the Database:** Connects cleanly with minimal `drive.file` access to manage a structured `ExpenseTracker/<Year>/Expense_Tracker_Data` workbook in your own Google Drive—or connect an existing Google Sheet URL.
  > • **Instant Offline-First Speed:** Caches transactions locally for sub-second startup and offline viewing, then syncs automatically when you reconnect.
  > • **Smart Dashboard & Budgets:** See your monthly balance, effective salary, total spend, extra income, and real-time budget goal alerts at a glance.
  > • **Rich Year & Month Analytics:** Interactive bar charts, Income vs Expenses grouped comparisons, Savings Rate trends, Category spending donuts, and Daily Averages.
  > • **Flexible Expense & Income Journal:** Filter by month, type, category, payment method (UPI, Cash, Card), and instant search.
  > • **Custom Categories & Safe Reassignment:** Create, edit, archive, and set per-category monthly limits—or safely reassign transactions between categories with conflict detection.
  > • **Gentle Meal-Time Reminders:** Optional local breakfast, lunch, and dinner reminders with 30 rotating messages—scheduled completely on-device without uploading amounts.
  > • **Built-in Data Control:** Export, edit directly in Google Sheets anytime, move app-created sheets to Trash, or disconnect with one tap.
- **Keywords / Search Tags (Play Console Tags):** Personal Finance, Expense Tracker, Budget Planner, Money Manager, Google Sheets Sync *(select official Finance/Budgeting Play tags inside Console)*.
- **Screenshot Plan (JPEG or 24-bit PNG, no alpha):**
  - **Phone (`1080 × 1920 px`, 9:16 portrait — upload 6–8 shots):**
    1. Home Dashboard (Ember gradient hero balance + quick actions + budget goal card)
    2. Add Expense / Income form (UPI/Card chips, clean numeric keypad layout)
    3. Expense Journal (grouped day headers, search & filter pills)
    4. Analytics (Ember spending bar chart + category donut + savings trend)
    5. Google Sheets Integration (workbook tabs preview / connection status)
    6. Settings & Privacy ("Zero app server · Data stays in your Google Sheet")
  - **7-inch Tablet (`1200 × 1920` or `1920 × 1080` Landscape — min 4 shots, short edge `>= 1080 px`):** Dashboard, Analytics 2-column masonry, Journal, Categories.
  - **10-inch Tablet (`1920 × 1200` or `2560 × 1600` Landscape — min 4 shots):** NavigationRail + split Dashboard/Analytics 2-column views showcasing Tier 2 adaptive layout.
- **Feature Graphic Brief (`1024 × 500 px`, exact, PNG/JPEG no alpha):**
  - Background: Smooth Ember gradient (`#B3260F` → `#C93B12`) keeping a 15% outer safe margin.
  - Left side: Crisp Kanakupillai wallet+`₹` logo + headline **"Own Every Rupee. Stored in Your Google Sheet."**
  - Right side: Tilted frameless phone mockup displaying Home Dashboard & Analytics donut card. Avoid center text (Play overlays promo video play button in dead center) and avoid "Free" / "#1" claims.

---

## 11. Testing Tracks & Staged Rollout Strategy

1. **Internal Testing (Up to 100 testers):**
   - Upload `1.0.0+1` `.aab` signed with Upload Key.
   - Obtain Play **App Signing SHA-1** from Play Console → add to Google Cloud Android OAuth Client.
   - Verify end-to-end on real Android phones: new Google Sign-In, first-time sheet creation, AdMob test/prod banner, offline auto-sync, notifications.
2. **Closed Testing (VERIFIED Personal Account Gate):**
   - For **personal developer accounts created on or after November 13, 2023**, Google Play requires **at least 12 testers opted in continuously for at least 14 consecutive days** on a Closed Testing track before applying for Production access.
   - Collect real tester feedback, check **Pre-Launch Report** crashes/ANRs/accessibility warnings, fix issues in `+2`, and answer Google's Production access questionnaire truthfully.
3. **Production Staged Rollout:**
   - Start at **10% → 25% → 50% → 100%** over 5–7 days while monitoring Crash/ANR vitals.

---

## 12. Printable Pre-Launch & Post-Launch Checklist

### Pre-Launch Checklist
- [ ] Replace `REPLACE_WITH_SUPPORT_EMAIL@example.com` in `docs/privacy/index.html` and host via HTTPS (GitHub Pages).
- [ ] Generate upload keystore (`upload-keystore.jks`), copy `android/key.properties.example` → `android/key.properties`, back up `.jks` securely offline.
- [ ] Add Upload SHA-1, Debug SHA-1, and **Play App Signing SHA-1** to Google Cloud Console Android OAuth Client (`com.app.tracker.expense_journal_budget`).
- [ ] Verify authorized domain in Google Search Console; submit OAuth consent screen (`drive.file`) to **Production** (Brand verification).
- [ ] Switch AdMob IDs from Google test IDs to real production AdMob App ID + Banner Unit ID (`USE_TEST_ADS=false`, `ADMOB_APP_ID`, `ADMOB_BANNER_ID`).
- [ ] Link Google Play Data Safety, Ads declaration (`Yes`), `AD_ID` permission (`Yes`), Financial features (`My app doesn't provide any financial features` — **VERIFY**), Target Audience (`18+`), and Content Rating (IARC).
- [ ] Build hardened AAB (`flutter build appbundle --release --obfuscate --split-debug-info=...`), archive symbols, upload symbols + `mapping.txt` to Play Console.
- [ ] Complete Internal testing, 12-tester / 14-day Closed testing (if personal account created >= Nov 13, 2023), and clear Pre-Launch Report issues (including 16 KB page-size & tablet checks).

### Post-Launch Monitoring Cadence
- **Daily (First 2 Weeks):** Monitor **Android Vitals** in Play Console (Bad behavior thresholds: User-perceived crash rate `< 1.09%`, User-perceived ANR rate `< 0.47%`), AdMob UMP consent fill rate, and Play reviews.
- **Monthly:** Check Play Policy Center for upcoming API level / SDK disclosures and verify `google_mobile_ads` / `google_sign_in` minor security updates.
- **Annually (Before August 31):** Bump `targetSdk` to the next required Android API level and verify 16 KB ELF alignment before February 1, 2027.
