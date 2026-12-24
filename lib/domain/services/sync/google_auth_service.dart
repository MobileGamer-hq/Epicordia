import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis_auth/auth_io.dart' as auth_io;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'google_auth_config.dart';

/// Lightweight info about the currently connected Google account.
class GoogleAccountInfo {
  final String email;
  final String? displayName;
  final String? photoUrl;

  const GoogleAccountInfo({
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  Map<String, dynamic> toJson() => {
        'email': email,
        'displayName': displayName,
        'photoUrl': photoUrl,
      };

  factory GoogleAccountInfo.fromJson(Map<String, dynamic> json) {
    return GoogleAccountInfo(
      email: json['email'] as String? ?? '',
      displayName: json['displayName'] as String?,
      photoUrl: json['photoUrl'] as String?,
    );
  }
}

/// Cross-platform Google Sign-In & OAuth2 service for Epicordia.
///
/// - Android / iOS / macOS / Web: uses `google_sign_in` v7 (`GoogleSignIn.instance`).
/// - Windows / Linux: uses `googleapis_auth` loopback OAuth2 via the system browser
///   and persists refresh tokens in `flutter_secure_storage`.
class GoogleAuthService {
  static const _desktopCredsKey = 'epicordia_gdrive_desktop_creds_v1';
  static const _desktopAccountKey = 'epicordia_gdrive_desktop_account_v1';

  final FlutterSecureStorage _secureStorage;
  bool _mobileInitialized = false;
  GoogleSignInAccount? _mobileAccount;
  GoogleAccountInfo? _cachedAccount;

  GoogleAuthService({FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  bool get _isDesktopLoopbackPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  GoogleAccountInfo? get currentAccount => _cachedAccount;

  Future<void> _ensureMobileInitialized() async {
    if (_mobileInitialized) return;
    final String? clientId = kIsWeb
        ? (GoogleAuthConfig.webClientId.isNotEmpty
            ? GoogleAuthConfig.webClientId
            : null)
        : ((Platform.isIOS || Platform.isMacOS) &&
                GoogleAuthConfig.iosClientId.isNotEmpty
            ? GoogleAuthConfig.iosClientId
            : null);
    final serverClientId = GoogleAuthConfig.serverClientId.isNotEmpty
        ? GoogleAuthConfig.serverClientId
        : null;

    await GoogleSignIn.instance.initialize(
      clientId: clientId,
      serverClientId: serverClientId,
    );
    _mobileInitialized = true;
  }

  /// Attempts to silently restore a previously connected Google Drive session.
  Future<GoogleAccountInfo?> restoreSession() async {
    if (_isDesktopLoopbackPlatform) {
      return _restoreDesktopSession();
    }
    try {
      await _ensureMobileInitialized();
      final future = GoogleSignIn.instance.attemptLightweightAuthentication();
      final account = future == null ? null : await future;
      if (account == null) {
        _mobileAccount = null;
        _cachedAccount = null;
        return null;
      }
      _mobileAccount = account;
      _cachedAccount = GoogleAccountInfo(
        email: account.email,
        displayName: account.displayName,
        photoUrl: account.photoUrl,
      );
      return _cachedAccount;
    } catch (e) {
      debugPrint('GoogleAuthService.restoreSession failed: $e');
      return null;
    }
  }

  /// Interactively signs in the user and requests the `drive.appdata` scope.
  Future<GoogleAccountInfo?> signIn() async {
    if (_isDesktopLoopbackPlatform) {
      return _signInDesktop();
    }

    await _ensureMobileInitialized();
    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: GoogleAuthConfig.requiredScopes,
    );

    // Ensure Drive appDataFolder scope is explicitly authorized.
    final authClient = account.authorizationClient;
    var authorization = await authClient.authorizationForScopes(
      GoogleAuthConfig.requiredScopes,
    );
    authorization ??= await authClient.authorizeScopes(
      GoogleAuthConfig.requiredScopes,
    );

    // Confirm headers can be obtained.
    final headers = await authClient.authorizationHeaders(
      GoogleAuthConfig.requiredScopes,
    );
    if (headers == null || headers.isEmpty) {
      throw const GoogleAuthConfigException(
        'Google Drive permission was not granted. Please allow access to Epicordia app data to enable sync.',
      );
    }

    _mobileAccount = account;
    _cachedAccount = GoogleAccountInfo(
      email: account.email,
      displayName: account.displayName,
      photoUrl: account.photoUrl,
    );
    return _cachedAccount;
  }

  /// Returns an authenticated [http.Client] ready for `googleapis` Drive v3 calls.
  /// Caller is responsible for calling `client.close()` when done.
  Future<http.Client?> getAuthenticatedClient({bool interactive = false}) async {
    if (_isDesktopLoopbackPlatform) {
      return _getDesktopClient(interactive: interactive);
    }

    await _ensureMobileInitialized();
    _mobileAccount ??= (await GoogleSignIn.instance.attemptLightweightAuthentication());
    if (_mobileAccount == null && interactive) {
      await signIn();
    }
    final account = _mobileAccount;
    if (account == null) return null;

    final authClient = account.authorizationClient;
    var headers = await authClient.authorizationHeaders(
      GoogleAuthConfig.requiredScopes,
      promptIfNecessary: interactive,
    );
    if (headers == null && interactive) {
      await authClient.authorizeScopes(GoogleAuthConfig.requiredScopes);
      headers = await authClient.authorizationHeaders(
        GoogleAuthConfig.requiredScopes,
        promptIfNecessary: true,
      );
    }
    if (headers == null || headers.isEmpty) return null;

    return _GoogleHeaderClient(headers, http.Client());
  }

  /// Disconnects Google Drive sync and clears stored credentials.
  Future<void> signOut() async {
    if (_isDesktopLoopbackPlatform) {
      await _secureStorage.delete(key: _desktopCredsKey);
      await _secureStorage.delete(key: _desktopAccountKey);
      _cachedAccount = null;
      return;
    }

    try {
      await _ensureMobileInitialized();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    } finally {
      _mobileAccount = null;
      _cachedAccount = null;
    }
  }

  // ── Desktop (Windows / Linux) Loopback OAuth2 Flow ──────────────────────

  Future<GoogleAccountInfo?> _restoreDesktopSession() async {
    try {
      final credsJson = await _secureStorage.read(key: _desktopCredsKey);
      final accountJson = await _secureStorage.read(key: _desktopAccountKey);
      if (credsJson == null || credsJson.isEmpty) return null;

      if (accountJson != null && accountJson.isNotEmpty) {
        _cachedAccount = GoogleAccountInfo.fromJson(
          jsonDecode(accountJson) as Map<String, dynamic>,
        );
      } else {
        _cachedAccount = const GoogleAccountInfo(email: 'Connected Google Account');
      }
      return _cachedAccount;
    } catch (e) {
      debugPrint('GoogleAuthService._restoreDesktopSession failed: $e');
      return null;
    }
  }

  /// Resolves Desktop OAuth2 client ID & secret from compile-time `--dart-define`
  /// values, falling back to a local `oauth_defines.json` file if present (so
  /// `flutter run -d windows` works out of the box without extra CLI flags).
  auth_io.ClientId? _resolveDesktopClientId() {
    var id = GoogleAuthConfig.desktopClientId.trim();
    var secret = GoogleAuthConfig.desktopClientSecret.trim();

    if (id.isEmpty || secret.isEmpty) {
      final candidates = <String>[
        p.join(Directory.current.path, 'oauth_defines.json'),
        p.join(File(Platform.resolvedExecutable).parent.path, 'oauth_defines.json'),
      ];
      for (final path in candidates) {
        try {
          final f = File(path);
          if (f.existsSync()) {
            final map = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
            if (id.isEmpty) {
              id = (map['GOOGLE_DESKTOP_CLIENT_ID'] as String? ?? '').trim();
            }
            if (secret.isEmpty) {
              secret =
                  (map['GOOGLE_DESKTOP_CLIENT_SECRET'] as String? ?? '').trim();
            }
            if (id.isNotEmpty && secret.isNotEmpty) break;
          }
        } catch (e) {
          debugPrint('Failed reading $path: $e');
        }
      }
    }

    if (id.isEmpty || secret.isEmpty) return null;
    return auth_io.ClientId(id, secret);
  }

  Future<GoogleAccountInfo?> _signInDesktop() async {
    final clientId = _resolveDesktopClientId();
    if (clientId == null) {
      throw const GoogleAuthConfigException(
        'Desktop Google OAuth Client Secret is missing in this build. '
        'Build with --dart-define-from-file=oauth_defines.json (or set '
        'GOOGLE_DESKTOP_CLIENT_SECRET in GitHub Actions secrets).',
      );
    }

    final baseClient = http.Client();
    try {
      final credentials = await auth_io.obtainAccessCredentialsViaUserConsent(
        clientId,
        GoogleAuthConfig.desktopScopes,
        baseClient,
        (String url) async {
          final uri = Uri.parse(url);
          if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
            throw const GoogleAuthConfigException(
              'Could not open browser for Google Sign-In.',
            );
          }
        },
      );

      await _saveDesktopCredentials(credentials);

      // Fetch the user's email address for display in Settings.
      final accountInfo = await _fetchDesktopUserInfo(credentials.accessToken.data);
      _cachedAccount = accountInfo;
      await _secureStorage.write(
        key: _desktopAccountKey,
        value: jsonEncode(accountInfo.toJson()),
      );
      return accountInfo;
    } finally {
      baseClient.close();
    }
  }

  Future<http.Client?> _getDesktopClient({bool interactive = false}) async {
    final clientId = _resolveDesktopClientId();
    if (clientId == null) {
      if (interactive) {
        throw const GoogleAuthConfigException(
          'Desktop Google OAuth Client Secret is missing in this build. '
          'Build with --dart-define-from-file=oauth_defines.json (or set '
          'GOOGLE_DESKTOP_CLIENT_SECRET in GitHub Actions secrets).',
        );
      }
      return null;
    }

    final credsJson = await _secureStorage.read(key: _desktopCredsKey);
    if (credsJson == null || credsJson.isEmpty) {
      if (!interactive) return null;
      await _signInDesktop();
      return _getDesktopClient(interactive: false);
    }

    final storedCreds = _decodeCredentials(credsJson);

    final baseClient = http.Client();
    final autoClient = auth_io.autoRefreshingClient(
      clientId,
      storedCreds,
      baseClient,
    );

    // Persist refreshed tokens whenever googleapis_auth refreshes them.
    autoClient.credentialUpdates.listen((updatedCreds) {
      _saveDesktopCredentials(updatedCreds);
    });

    return autoClient;
  }

  Future<GoogleAccountInfo> _fetchDesktopUserInfo(String accessToken) async {
    try {
      final response = await http.get(
        Uri.parse('https://www.googleapis.com/oauth2/v2/userinfo'),
        headers: {'Authorization': 'Bearer $accessToken'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return GoogleAccountInfo(
          email: data['email'] as String? ?? 'Connected Google Account',
          displayName: data['name'] as String?,
          photoUrl: data['picture'] as String?,
        );
      }
    } catch (e) {
      debugPrint('Failed to fetch Google userinfo: $e');
    }
    return const GoogleAccountInfo(email: 'Connected Google Account');
  }

  Future<void> _saveDesktopCredentials(auth_io.AccessCredentials creds) async {
    final map = <String, dynamic>{
      'accessToken': {
        'type': creds.accessToken.type,
        'data': creds.accessToken.data,
        'expiry': creds.accessToken.expiry.toUtc().toIso8601String(),
      },
      'refreshToken': creds.refreshToken,
      'idToken': creds.idToken,
      'scopes': creds.scopes,
    };
    await _secureStorage.write(key: _desktopCredsKey, value: jsonEncode(map));
  }

  auth_io.AccessCredentials _decodeCredentials(String rawJson) {
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    final tokenMap = map['accessToken'] as Map<String, dynamic>;
    final accessToken = auth_io.AccessToken(
      tokenMap['type'] as String,
      tokenMap['data'] as String,
      DateTime.parse(tokenMap['expiry'] as String).toUtc(),
    );
    return auth_io.AccessCredentials(
      accessToken,
      map['refreshToken'] as String?,
      List<String>.from(map['scopes'] as List<dynamic>),
      idToken: map['idToken'] as String?,
    );
  }
}

/// Injects `google_sign_in` authorization headers into every outgoing HTTP request.
class _GoogleHeaderClient extends http.BaseClient {
  final Map<String, String> _headers;
  final http.Client _inner;

  _GoogleHeaderClient(this._headers, this._inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}
