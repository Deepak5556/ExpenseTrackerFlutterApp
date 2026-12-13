# Release & Play Store Readiness Guide — Kanakupillai

> For the detailed policy checklist, see [`PHASE13_PLAY_STORE_CHECKLIST.md`](PHASE13_PLAY_STORE_CHECKLIST.md).

## Current Android Build Settings (`android/app/build.gradle.kts`, `pubspec.yaml`)

- **Application ID**: `com.app.tracker.expense_journal_budget`
- **Version**: `1.0.0+1` (`versionName = 1.0.0`, `versionCode = 1`)
- **SDK Levels**: `minSdk = 24`, `targetSdk = 36`, `compileSdk = 37`
- **Shrinking**: `isMinifyEnabled = true`, `isShrinkResources = true` (ProGuard/R8 rules in `android/app/proguard-rules.pro`)
- **Signing Fallback**: If `android/key.properties` does not exist, release builds temporarily sign with the local **debug keystore**. Play Store uploads require an upload keystore configured in `android/key.properties`.

## Production Release Preparation Steps

1. **Create Upload Keystore & `android/key.properties`** (never commit to Git):
   ```powershell
   keytool -genkey -v -keystore D:\keys\kanakupillai-upload-keystore.jks `
     -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   Copy `android/key.properties.example` to `android/key.properties` and enter your store/key passwords and path.

2. **Prepare Production `config/google_oauth.prod.json`** (or pass `--dart-define` values):
   - Set `"USE_TEST_ADS": false`
   - Set production `"ADMOB_APP_ID"` and `"ADMOB_BANNER_ID"`
   - Clear `"ADMOB_TEST_DEVICE_IDS": ""`
   - Ensure `"GOOGLE_SERVER_CLIENT_ID"` matches your Web OAuth 2.0 Client ID.

3. **Register All SHA-1 Fingerprints in Google Cloud Console**:
   Add debug SHA-1, Upload Keystore SHA-1, and (after uploading first bundle to Internal Testing) the **Play App Signing SHA-1** from Play Console → Setup → App integrity to your Android OAuth 2.0 Client (`com.app.tracker.expense_journal_budget`).

4. **Build Signed Release App Bundle (`.aab`) with Obfuscated Debug Symbols**:
   ```powershell
   flutter --no-version-check build appbundle --release `
     --obfuscate `
     --split-debug-info=build/app/outputs/symbols `
     --dart-define-from-file=config/google_oauth.prod.json
   ```
   - Output bundle: `build/app/outputs/bundle/release/app-release.aab`
   - Archive `build/app/outputs/symbols` and `build/app/outputs/mapping/release/mapping.txt` per release and upload symbols to Play Console for crash deobfuscation.
