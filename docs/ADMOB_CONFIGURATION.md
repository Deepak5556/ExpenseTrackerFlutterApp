# AdMob & UMP Consent Configuration — Kanakupillai

Kanakupillai integrates `google_mobile_ads ^9.2.0` (`lib/core/config/ads_config.dart`, `lib/services/ads_service.dart`, `lib/core/widgets/ad_slot.dart`) strictly under the **single bottom anchored adaptive banner** placement rule.

## Placement Rules & Privacy Restrictions

- **Single placement**: Rendered once inside `AppShell` (`lib/routing/app_shell.dart`) **below** `AppBottomNav` (or below the main content column on expanded `NavigationRail` layouts) and above Android system navigation insets (`SafeArea`).
- **Zero other ads**: No ads in Journal rows, Analytics, Add/Edit screens, Settings, Auth, or error screens.
- **No financial targeting**: `BannerAd` constructs an uncustomized `const AdRequest()` without transaction titles, amounts, categories, or keywords.
- **General/adult audience**: `RequestConfiguration(ageRestrictedTreatment: AgeRestrictedTreatment.unspecified, ...)` (not marked child-directed).

## Build-Time Configuration

All runtime AdMob values live in [`lib/core/config/ads_config.dart`](../lib/core/config/ads_config.dart) and [`android/app/build.gradle.kts`](../android/app/build.gradle.kts):

| Define / Property | Development Default | Production Requirement |
| :--- | :--- | :--- |
| `USE_TEST_ADS` | `true` (default in `AdsConfig` and `config/google_oauth.json`) | Pass `--dart-define=USE_TEST_ADS=false` |
| `ADMOB_APP_ID` | Forced to Google test App ID `ca-app-pub-3940256099942544~3347511713` whenever `USE_TEST_ADS` is `true` | Pass production AdMob Android App ID (`ca-app-pub-XXXX~YYYY`) via `ADMOB_APP_ID` when `USE_TEST_ADS=false` |
| `ADMOB_BANNER_ID` | Google test adaptive banner ID `ca-app-pub-3940256099942544/9214589741` | Pass production banner unit ID (`ca-app-pub-XXXX/ZZZZ`) via `ADMOB_BANNER_ID` |
| `ADMOB_TEST_DEVICE_IDS` | Optional comma-separated test device hash IDs | Leave empty (`""`) in production release builds |

## Consent & Privacy (`AdsService` + `PrivacyScreen`)

1. `AdsService.initialize()` runs UMP (`ConsentInformation.instance.requestConsentInfoUpdate` -> `ConsentForm.loadAndShowConsentFormIfRequired`) **before** initializing `MobileAds.instance`.
2. When `getPrivacyOptionsRequirementStatus()` returns `required`, `PrivacyScreen` renders an **Ad privacy & consent preferences** card allowing users to update UMP consent choices.
3. Failed ad loads retry up to `maxRetries` (default `2`) with exponential backoff, dispose unused handles, and collapse gracefully (`SizedBox.shrink()`).

## Publisher `app-ads.txt` Verification

- Configured in [`website/app-ads.txt`](../website/app-ads.txt) (`google.com, pub-7641497638276280, DIRECT, f08c47fec0942fa0`), hosted alongside the public website at `https://kanakupillai.online/app-ads.txt`.
- Ensure the Play Console Store Listing **Developer Website** matches `https://kanakupillai.online/` so AdMob crawls `app-ads.txt` automatically.
