# VoiceMart AI — Android Release Preparation Guide

## 1. Security & Transport Hardening
- **Cleartext HTTP Disabled in Release**: `mobile/android/app/src/main/AndroidManifest.xml` sets `android:usesCleartextTraffic="false"`. Local HTTP (`10.0.2.2` / LAN) is allowed **only** in `mobile/android/app/src/debug/AndroidManifest.xml`.
- **Production API URL**: Pass HTTPS URL at build time via `--dart-define`:
  ```powershell
  --dart-define=API_BASE_URL=https://api.voicemart.example.com/api/v1
  ```
- **Permissions Audited**: Retains strictly `INTERNET`, `RECORD_AUDIO`, `BLUETOOTH`, `BLUETOOTH_CONNECT`, plus Android `TTS_SERVICE` and `RecognitionService` package-visibility `<queries>` required for Blind Accessibility Mode and voice interaction.

## 2. Version Management
Update `version: <versionName>+<versionCode>` in [mobile/pubspec.yaml](../mobile/pubspec.yaml) (currently `1.0.0+1`), or override per release build:
```powershell
flutter build appbundle --release --build-name=1.0.0 --build-number=2
```

## 3. Generating & Configuring Release Signing Credentials

Never commit `.jks` keystores or `mobile/android/key.properties` (both excluded by `.gitignore`).

1. Generate an upload keystore securely offline:
   ```powershell
   keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias voicemart-release
   ```
2. Place `upload-keystore.jks` at `mobile/android/app/upload-keystore.jks` (local only) and create `mobile/android/key.properties` from [key.properties.example](../mobile/android/key.properties.example).
3. For GitHub Actions ([android-build.yml](../.github/workflows/android-build.yml)), encode the keystore to Base64 and store in GitHub Repository Secrets:
   - `ANDROID_KEYSTORE_BASE64`
   - `ANDROID_KEYSTORE_PASSWORD`
   - `ANDROID_KEY_ALIAS`
   - `ANDROID_KEY_PASSWORD`
   - `PROD_API_BASE_URL`

## 4. Building Release APK & App Bundle (AAB)

```powershell
cd C:\Users\aksha\Desktop\voicemartapp\VoiceMart-AI\mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=API_BASE_URL=https://api.voicemart.example.com/api/v1
flutter build appbundle --release --dart-define=API_BASE_URL=https://api.voicemart.example.com/api/v1
```

Outputs:
- APK: `mobile/build/app/outputs/flutter-apk/app-release.apk`
- AAB: `mobile/build/app/outputs/bundle/release/app-release.aab`
