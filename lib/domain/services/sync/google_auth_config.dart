/// OAuth2 configuration for Epicordia's optional Google Drive sync.
///
/// Only the non-sensitive `drive.appdata` scope is requested so Epicordia can
/// ONLY read/write its own hidden backup folder and never sees any other files
/// in the user's Google Drive.
class GoogleAuthConfig {
  GoogleAuthConfig._();

  /// Non-sensitive Google Drive hidden appDataFolder scope (WhatsApp-style).
  static const String driveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  /// Minimal identity scopes used only to display the connected email in Settings.
  static const List<String> requiredScopes = <String>[
    driveAppDataScope,
  ];

  /// Desktop (Windows / Linux) OAuth2 scopes include email so we can display
  /// which Google account is connected after the browser loopback flow.
  static const List<String> desktopScopes = <String>[
    driveAppDataScope,
    'https://www.googleapis.com/auth/userinfo.email',
  ];

  /// Desktop OAuth Client ID (public, non-secret).
  /// Can be overridden via `--dart-define=GOOGLE_DESKTOP_CLIENT_ID=...`.
  static const String desktopClientId = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_ID',
    defaultValue:
        '677720985236-vms9u43th4uv834d4psa1jfo18lf9o3v.apps.googleusercontent.com',
  );

  /// Desktop OAuth Client Secret (Google Cloud Console -> Credentials -> Desktop app).
  /// Pass via `--dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=...` or `--dart-define-from-file=oauth_defines.json`.
  /// In local desktop dev runs, [GoogleAuthService] also auto-loads `oauth_defines.json` if present.
  static const String desktopClientSecret = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_SECRET',
    defaultValue: '',
  );

  /// Web OAuth Client ID (public, non-secret).
  static const String webClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue:
        '677720985236-l7a72psclgou9d9j1k7h36eolmf63pou.apps.googleusercontent.com',
  );

  /// iOS / macOS OAuth Client ID (public, non-secret; also configured in Info.plist).
  static const String iosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue:
        '677720985236-qj04d8514bj8m9pkr1l9qqaeduaev0ke.apps.googleusercontent.com',
  );

  /// Android Server Client ID (Web client ID in the same GCP project; required by google_sign_in v7 on Android).
  static const String serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '677720985236-l7a72psclgou9d9j1k7h36eolmf63pou.apps.googleusercontent.com',
  );

  static bool get hasDesktopCredentials =>
      desktopClientId.trim().isNotEmpty && desktopClientSecret.trim().isNotEmpty;
}

class GoogleAuthConfigException implements Exception {
  final String message;
  const GoogleAuthConfigException(this.message);

  @override
  String toString() => message;
}
