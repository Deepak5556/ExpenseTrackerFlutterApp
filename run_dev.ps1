$ErrorActionPreference = "Stop"

$ConfigFile = "config/google_oauth.json"
if (!(Test-Path $ConfigFile)) {
  Write-Error "Missing $ConfigFile. Copy config/google_oauth.example.json (or create config/google_oauth.json) with your GOOGLE_SERVER_CLIENT_ID and AdMob defines."
  exit 1
}

Write-Host "Getting Flutter dependencies..."
flutter pub get

if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Running Flutter analyzer..."
flutter analyze

if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Running Flutter tests..."
flutter test

if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Launching Android application..."
flutter run --dart-define-from-file=$ConfigFile
