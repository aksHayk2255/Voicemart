# VoiceMart AI — Android Public APK Installation Guide

This guide explains how to verify and install the signed VoiceMart AI Android release APK outside the Google Play Store.

---

## Release Artifact Details

- **Application Name:** VoiceMart AI
- **Package ID:** `com.voicemart.ai.voicemart_ai`
- **Version:** `1.0.0` (Build `1`)
- **Public Distribution Page (GitHub Pages):** `https://akshayk2255.github.io/Voicemart/distribution/`
- **GitHub Release Tag:** `https://github.com/aksHayk2255/Voicemart/releases/tag/v1.0.0`
- **APK Download Asset URL:** `https://github.com/aksHayk2255/Voicemart/releases/latest/download/voicemart-ai-v1.0.0-release.apk`
- **Signed APK Location (local build):** `mobile/build/app/outputs/flutter-apk/app-release.apk`
- **File Size:** `57,976,086` bytes (`55.3 MB`)
- **APK SHA-256 Checksum:**
  ```text
  5b13d00bf4fde62d89e6fb14db29ebdb966993b43751a4a589fabc88a0e111a6
  ```
- **Release Signing Certificate SHA-256:**
  ```text
  A5:6B:B0:64:0D:1E:18:CB:F1:5B:7D:7E:CA:75:59:68:B7:D3:CE:FA:70:45:C8:5A:0D:42:61:F8:F1:F5:15:67
  ```
- **Configured Production Backend URL:** `https://voicemart-ai-backend-ijmm.onrender.com/api/v1` (HTTPS enforced; release builds block cleartext HTTP, temporary tunnels, and `localhost`/`10.0.2.2`)

---

## Step 1: Verify Checksum & Signature

### Windows (PowerShell)
```powershell
Get-FileHash .\app-release.apk -Algorithm SHA256
```

### macOS / Linux
```bash
sha256sum voicemart-ai-v1.0.0-release.apk
# Or verify using the downloaded .sha256 file:
sha256sum -c voicemart-ai-v1.0.0-release.apk.sha256
```

### Android Signing Certificate Check
```powershell
apksigner verify --print-certs .\app-release.apk
```
Verify the APK SHA-256 digest matches `5b13d00bf4fde62d89e6fb14db29ebdb966993b43751a4a589fabc88a0e111a6` and the v2 certificate digest matches `a56bb0640d1e18cbf15b7d7eca755968b7d3cefa7045c85a0d4261f8f1f51567` (`A5:6B:B0:64:0D:1E:18:CB:F1:5B:7D:7E:CA:75:59:68:B7:D3:CE:FA:70:45:C8:5A:0D:42:61:F8:F1:F5:15:67`).

---

## Step 2: Install on Android Device (Sideload)

1. Transfer or download `app-release.apk` (renamed as `voicemart-ai-v1.0.0-release.apk` on your distribution server) onto your Android 7.0+ phone.
2. Open the APK from Chrome / Files.
3. When Android asks to allow installing unknown apps, tap **Settings** -> toggle **Allow from this source** -> navigate back.
4. Tap **Install**, wait for completion, then tap **Open**.

### Alternatively Install Over USB (ADB)
```powershell
adb install -r mobile\build\app\outputs\flutter-apk\app-release.apk
```

---

## Step 3: First-Time Accessibility & Voice Setup

1. Choose **Blind Accessibility Mode** (large controls, automatic screen summaries, high-contrast layout, full TalkBack semantics) or **Regular Shopping Mode**.
2. Register or Sign In using email and password.
3. Open **Voice Assistant** and grant **Microphone** access when prompted to speak multi-item shopping plans, budgets, cart actions, and order confirmations (text input works even if microphone permission is denied).

---

## Hosting via GitHub Pages & GitHub Releases ($0 Cost)

The responsive, screen-reader-accessible download page is located at [docs/distribution/index.html](docs/distribution/index.html).
To publish at zero cost:
1. Create a **GitHub Release** (e.g., tag `v1.0.0`) and upload `mobile/build/app/outputs/flutter-apk/app-release.apk` renamed as `voicemart-ai-v1.0.0-release.apk` alongside `voicemart-ai-v1.0.0-release.apk.sha256`.
2. Enable **GitHub Pages** from `main` -> `/docs`, making your public APK distribution page live at `https://akshayk2255.github.io/Voicemart/distribution/` (with `/docs/index.html` redirecting cleanly from `https://akshayk2255.github.io/Voicemart/`).
