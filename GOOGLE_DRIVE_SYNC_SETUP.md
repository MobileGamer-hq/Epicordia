# Google Drive Cloud Backup & Sync — Setup Guide

Epicordia's optional Google Drive sync uses the **free Google Drive API v3 Standard Tier** and the non-sensitive **`https://www.googleapis.com/auth/drive.appdata`** scope (hidden app folder, WhatsApp-style).

No backend server or Google Cloud billing account is required.

---

## 1. Create a Google Cloud Project (Free)

1. Open [Google Cloud Console](https://console.cloud.google.com/) and create a project (e.g., **Epicordia**).
2. Go to **APIs & Services → Library**, search for **Google Drive API**, and click **Enable**.
3. Go to **Google Auth Platform → Branding / OAuth consent screen**:
   - Choose **External**.
   - Add your app name (**Epicordia**), logo, and support email.
   - Under **Data Access / Scopes**, add `https://www.googleapis.com/auth/drive.appdata` (non-sensitive).
   - Under **Audience → Test users**, add your own Google account(s) for immediate testing (up to 100 testers free before publishing).

---

## 2. Create OAuth Client IDs per Platform

Go to **Google Auth Platform → Clients** (or **APIs & Services → Credentials → Create Credentials → OAuth client ID**):

### Android
- **Application type:** Android
- **Package name:** Your Android `applicationId` from `android/app/build.gradle.kts`
- **SHA-1 certificate fingerprint:**
  - Debug: `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`
  - Release: run `keytool -list -v -keystore android/app/epicordia-release.jks`
- Also create a **Web application** client ID in the same project if you want to pass `--dart-define=GOOGLE_SERVER_CLIENT_ID=<web_client_id>` for `google_sign_in` v7.

### Windows & Linux (Desktop Loopback OAuth2)
- **Application type:** Desktop app
- Copy the generated **Client ID** and **Client Secret**.
- Run or build Epicordia with:
  ```bash
  flutter run -d windows \
    --dart-define=GOOGLE_DESKTOP_CLIENT_ID=YOUR_CLIENT_ID.apps.googleusercontent.com \
    --dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=YOUR_CLIENT_SECRET
  ```
  *(Or set the defaults directly in `lib/domain/services/sync/google_auth_config.dart` for private builds.)*

### iOS & macOS
- **Application type:** iOS (enter your Bundle ID).
- Add the reversed client ID URL scheme to `ios/Runner/Info.plist` (and `macos/Runner/Info.plist`):
  ```xml
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>com.googleusercontent.apps.YOUR_REVERSED_CLIENT_ID</string>
      </array>
    </dict>
  </array>
  ```
- Pass `--dart-define=GOOGLE_IOS_CLIENT_ID=YOUR_IOS_CLIENT_ID.apps.googleusercontent.com` (or add `GIDClientID` in `Info.plist`).
- `com.apple.security.network.client` is already enabled in `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`.

### Web
- **Application type:** Web application
- Add your authorized JavaScript origins (e.g., `http://localhost:8080`, `https://epicordia.app`).
- Pass `--dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com`.

---

## 3. Publishing to the Public
- Because `drive.appdata` is a **non-sensitive** scope, **no CASA security audit (\$0)** is required.
- Simply host a Privacy Policy on your domain explaining that Epicordia stores backups only in the user's own Google Drive, submit free OAuth Brand Verification in Google Cloud Console, and switch Audience status from **Testing** to **In Production**.
