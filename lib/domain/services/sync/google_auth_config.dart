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

  /// Desktop OAuth Client ID (Google Cloud Console -> Credentials -> Desktop app).
  /// Pass via `--dart-define=GOOGLE_DESKTOP_CLIENT_ID=...` at build/run time.
  static const String desktopClientId = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_ID',
    defaultValue: '',
  );

  /// Desktop OAuth Client Secret (Google Cloud Console -> Credentials -> Desktop app).
  /// Pass via `--dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=...` at build/run time.
  static const String desktopClientSecret = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_SECRET',
    defaultValue: '',
  );

  /// Optional Web OAuth Client ID (for Flutter Web).
  static const String webClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  /// iOS / macOS OAuth Client ID (also configured in Info.plist).
  /// Pass via `--dart-define=GOOGLE_IOS_CLIENT_ID=...` at build/run time.
  static const String iosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  /// Optional Android Server Client ID (Web client ID in the same GCP project).
  static const String serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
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
