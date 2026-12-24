import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:drift/drift.dart' show TableUpdate;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../data/providers.dart';
import '../domain/services/sync/google_auth_config.dart';
import '../domain/services/sync/google_auth_service.dart';
import '../domain/services/sync/google_drive_service.dart';
import '../domain/services/sync/sync_crypto_service.dart';
import '../domain/services/sync/sync_engine.dart';
import '../domain/services/sync/sync_payload.dart';
import '../domain/services/sync/sync_selection.dart';

enum CloudSyncStatus {
  disconnected,
  idle,
  syncing,
  synced,
  passphraseRequired,
  error,
}

class CloudSyncState {
  final bool isInitialized;
  final bool isConnected;
  final GoogleAccountInfo? account;
  final CloudSyncStatus status;
  final bool autoSyncEnabled;
  final bool e2eeEnabled;
  final SyncSelection selection;
  final String deviceName;
  /// Folder names created for remote synced devices (e.g. "Somto-PC", "Android").
  final Set<String> syncedDeviceFolders;
  final DateTime? lastSyncedAt;
  final int? lastBackupSizeBytes;
  final int lastConflictCount;
  final String? errorMessage;

  const CloudSyncState({
    this.isInitialized = false,
    this.isConnected = false,
    this.account,
    this.status = CloudSyncStatus.disconnected,
    this.autoSyncEnabled = true,
    this.e2eeEnabled = false,
    this.selection = const SyncSelection(),
    this.deviceName = 'This Device',
    this.syncedDeviceFolders = const <String>{},
    this.lastSyncedAt,
    this.lastBackupSizeBytes,
    this.lastConflictCount = 0,
    this.errorMessage,
  });

  CloudSyncState copyWith({
    bool? isInitialized,
    bool? isConnected,
    GoogleAccountInfo? account,
    bool clearAccount = false,
    CloudSyncStatus? status,
    bool? autoSyncEnabled,
    bool? e2eeEnabled,
    SyncSelection? selection,
    String? deviceName,
    Set<String>? syncedDeviceFolders,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    int? lastBackupSizeBytes,
    bool clearLastBackupSizeBytes = false,
    int? lastConflictCount,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CloudSyncState(
      isInitialized: isInitialized ?? this.isInitialized,
      isConnected: isConnected ?? this.isConnected,
      account: clearAccount ? null : (account ?? this.account),
      status: status ?? this.status,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      e2eeEnabled: e2eeEnabled ?? this.e2eeEnabled,
      selection: selection ?? this.selection,
      deviceName: deviceName ?? this.deviceName,
      syncedDeviceFolders: syncedDeviceFolders ?? this.syncedDeviceFolders,
      lastSyncedAt:
          clearLastSyncedAt ? null : (lastSyncedAt ?? this.lastSyncedAt),
      lastBackupSizeBytes: clearLastBackupSizeBytes
          ? null
          : (lastBackupSizeBytes ?? this.lastBackupSizeBytes),
      lastConflictCount: lastConflictCount ?? this.lastConflictCount,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final googleAuthServiceProvider = Provider<GoogleAuthService>((ref) {
  return GoogleAuthService();
});

final cloudSyncProvider =
    NotifierProvider<CloudSyncNotifier, CloudSyncState>(CloudSyncNotifier.new);

class CloudSyncNotifier extends Notifier<CloudSyncState> {
  static const _deviceIdKey = 'epicordia_sync_device_id';
  static const _deviceNameKey = 'epicordia_sync_device_name';
  static const _syncedFoldersKey = 'epicordia_sync_device_folders_v1';
  static const _noteOriginsKey = 'epicordia_sync_note_origins_v1';
  static const _autoSyncKey = 'epicordia_sync_auto_enabled';
  static const _lastSyncedKey = 'epicordia_sync_last_synced_at';
  static const _lastSizeKey = 'epicordia_sync_last_size_bytes';
  static const _e2eeEnabledKey = 'epicordia_sync_e2ee_enabled';
  static const _selectionKey = 'epicordia_sync_selection_v1';
  static const _e2eePassphraseSecureKey = 'epicordia_sync_e2ee_passphrase_v1';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final SyncCryptoService _crypto = SyncCryptoService();

  StreamSubscription<Set<TableUpdate>>? _dbUpdateSub;
  Timer? _debounceTimer;
  bool _isSyncingInternally = false;
  bool _didInitialize = false;
  String _deviceId = '';
  Map<String, Map<String, String>> _knownNoteOrigins = {};

  @override
  CloudSyncState build() {
    ref.onDispose(() {
      _dbUpdateSub?.cancel();
      _debounceTimer?.cancel();
    });
    return const CloudSyncState();
  }

  GoogleAuthService get _auth => ref.read(googleAuthServiceProvider);

  SyncEngine _buildEngine() {
    final db = ref.read(databaseProvider);
    final transport = GoogleDriveTransport(_auth);
    return SyncEngine(db: db, transport: transport, crypto: _crypto);
  }

  /// Restores any previously connected Google Drive session, starts the debounced
  /// DB watcher, and performs an initial background sync if connected.
  Future<void> initialize() async {
    if (_didInitialize) return;
    _didInitialize = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      var deviceId = prefs.getString(_deviceIdKey);
      if (deviceId == null || deviceId.isEmpty) {
        deviceId = const Uuid().v4();
        await prefs.setString(_deviceIdKey, deviceId);
      }
      _deviceId = deviceId;

      var deviceName = prefs.getString(_deviceNameKey);
      if (deviceName == null || deviceName.trim().isEmpty) {
        deviceName = _detectDefaultDeviceName();
        await prefs.setString(_deviceNameKey, deviceName);
      }

      final syncedFoldersList = prefs.getStringList(_syncedFoldersKey) ?? const [];
      final originsRaw = prefs.getString(_noteOriginsKey);
      if (originsRaw != null && originsRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(originsRaw) as Map<String, dynamic>;
          _knownNoteOrigins = decoded.map(
            (k, v) => MapEntry(
              k,
              Map<String, String>.from(v as Map),
            ),
          );
        } catch (_) {}
      }

      final autoSync = prefs.getBool(_autoSyncKey) ?? true;
      final e2ee = prefs.getBool(_e2eeEnabledKey) ?? false;
      final selectionRaw = prefs.getString(_selectionKey);
      final selection = (selectionRaw != null && selectionRaw.isNotEmpty)
          ? SyncSelection.fromJsonString(selectionRaw)
          : const SyncSelection();
      final lastSyncRaw = prefs.getString(_lastSyncedKey);
      final lastSyncedAt =
          lastSyncRaw != null ? DateTime.tryParse(lastSyncRaw)?.toUtc() : null;
      final lastSize = prefs.getInt(_lastSizeKey);

      final restoredAccount = await _auth.restoreSession();

      state = state.copyWith(
        isInitialized: true,
        isConnected: restoredAccount != null,
        account: restoredAccount,
        status: restoredAccount != null
            ? CloudSyncStatus.idle
            : CloudSyncStatus.disconnected,
        autoSyncEnabled: autoSync,
        e2eeEnabled: e2ee,
        selection: selection,
        deviceName: deviceName,
        syncedDeviceFolders: Set<String>.from(syncedFoldersList),
        lastSyncedAt: lastSyncedAt,
        lastBackupSizeBytes: lastSize,
        clearError: true,
      );

      // Only attach the DB watcher if the user actually opted in to Google Drive
      if (restoredAccount != null) {
        _startDbChangeWatcher();
        if (autoSync) {
          unawaited(syncNow(silent: true));
        }
      }
    } catch (e) {
      debugPrint('CloudSyncNotifier.initialize error: $e');
      state = state.copyWith(isInitialized: true);
    }
  }

  void _startDbChangeWatcher() {
    _dbUpdateSub?.cancel();
    final db = ref.read(databaseProvider);
    _dbUpdateSub = db.tableUpdates().listen((updates) {
      if (_isSyncingInternally) return;
      if (!state.isConnected || !state.autoSyncEnabled) return;
      if (state.status == CloudSyncStatus.passphraseRequired) return;
      if (updates.isEmpty) return;

      _debounceTimer?.cancel();
      _debounceTimer = Timer(const Duration(seconds: 15), () {
        if (state.isConnected && state.autoSyncEnabled) {
          unawaited(syncNow(silent: true));
        }
      });
    });
  }

  /// Called from `main.dart` when the app returns to foreground.
  Future<void> onAppResumed() async {
    if (!state.isInitialized) {
      await initialize();
      return;
    }
    if (state.isConnected &&
        state.autoSyncEnabled &&
        state.status != CloudSyncStatus.passphraseRequired) {
      await syncNow(silent: true);
    }
  }

  /// Interactively connects the user's Google Drive account and performs an initial sync.
  Future<bool> connectGoogleDrive() async {
    state = state.copyWith(
      status: CloudSyncStatus.syncing,
      clearError: true,
    );

    try {
      final account = await _auth.signIn();
      if (account == null) {
        state = state.copyWith(
          isConnected: false,
          status: CloudSyncStatus.disconnected,
        );
        return false;
      }

      state = state.copyWith(
        isConnected: true,
        account: account,
        status: CloudSyncStatus.idle,
        clearError: true,
      );

      _startDbChangeWatcher();
      await syncNow(silent: false);
      return true;
    } on GoogleAuthConfigException catch (e) {
      state = state.copyWith(
        isConnected: false,
        status: CloudSyncStatus.error,
        errorMessage: e.message,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isConnected: false,
        status: CloudSyncStatus.error,
        errorMessage: 'Could not connect to Google Drive: $e',
      );
      return false;
    }
  }

  /// Runs a full bidirectional pull → merge → push sync cycle.
  Future<SyncResult?> syncNow({bool silent = false}) async {
    if (!state.isConnected || _isSyncingInternally) return null;

    _isSyncingInternally = true;
    state = state.copyWith(
      status: CloudSyncStatus.syncing,
      clearError: true,
    );

    try {
      final passphrase = await _readStoredPassphrase();
      final engine = _buildEngine();
      final result = await engine.sync(
        deviceId: _deviceId.isEmpty ? const Uuid().v4() : _deviceId,
        deviceName: state.deviceName,
        lastSyncedAt: state.lastSyncedAt,
        passphrase: passphrase,
        selection: state.selection,
        knownNoteOrigins: _knownNoteOrigins,
      );

      final updatedSelection = result.updatedSelection ?? state.selection;
      final updatedDeviceFolders = <String>{
        ...state.syncedDeviceFolders,
        ...result.remoteDeviceFolders,
      };
      if (result.noteOrigins.isNotEmpty) {
        _knownNoteOrigins = result.noteOrigins;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _lastSyncedKey,
        result.syncedAt.toUtc().toIso8601String(),
      );
      await prefs.setInt(_lastSizeKey, result.uploadedBytes);
      await prefs.setBool(_e2eeEnabledKey, result.isEncrypted);
      await prefs.setString(_selectionKey, updatedSelection.toJsonString());
      await prefs.setStringList(
        _syncedFoldersKey,
        updatedDeviceFolders.toList(),
      );
      await prefs.setString(_noteOriginsKey, jsonEncode(_knownNoteOrigins));

      state = state.copyWith(
        status: CloudSyncStatus.synced,
        selection: updatedSelection,
        syncedDeviceFolders: updatedDeviceFolders,
        lastSyncedAt: result.syncedAt,
        lastBackupSizeBytes: result.uploadedBytes,
        lastConflictCount: result.conflictCopiesCreated,
        e2eeEnabled: result.isEncrypted,
        clearError: true,
      );
      return result;
    } on CloudSyncException catch (e) {
      if (e.type == CloudSyncErrorType.passphraseRequired ||
          e.type == CloudSyncErrorType.wrongPassphrase) {
        state = state.copyWith(
          status: CloudSyncStatus.passphraseRequired,
          e2eeEnabled: true,
          errorMessage: e.message,
        );
      } else {
        state = state.copyWith(
          status: CloudSyncStatus.error,
          errorMessage: e.message,
        );
      }
      if (!silent) debugPrint('CloudSyncException: ${e.message}');
      return null;
    } catch (e) {
      state = state.copyWith(
        status: CloudSyncStatus.error,
        errorMessage: 'Sync failed: $e',
      );
      if (!silent) debugPrint('Sync failed: $e');
      return null;
    } finally {
      _isSyncingInternally = false;
    }
  }

  /// Disconnects Google Drive without touching any local data on this device.
  Future<void> disconnectGoogleDrive() async {
    _debounceTimer?.cancel();
    await _auth.signOut();
    await _secureStorage.delete(key: _e2eePassphraseSecureKey);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastSyncedKey);
    await prefs.remove(_lastSizeKey);
    await prefs.setBool(_e2eeEnabledKey, false);

    state = state.copyWith(
      isConnected: false,
      clearAccount: true,
      status: CloudSyncStatus.disconnected,
      e2eeEnabled: false,
      clearLastSyncedAt: true,
      clearLastBackupSizeBytes: true,
      lastConflictCount: 0,
      clearError: true,
    );
  }

  /// Permanently deletes Epicordia's cloud backup files from Google Drive `appDataFolder`.
  /// Local data on this device is NOT deleted.
  Future<bool> deleteCloudBackup() async {
    if (!state.isConnected) return false;
    state = state.copyWith(status: CloudSyncStatus.syncing, clearError: true);
    try {
      final transport = GoogleDriveTransport(_auth);
      await transport.deleteAllCloudData();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_lastSyncedKey);
      await prefs.remove(_lastSizeKey);

      state = state.copyWith(
        status: CloudSyncStatus.idle,
        clearLastSyncedAt: true,
        clearLastBackupSizeBytes: true,
        clearError: true,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        status: CloudSyncStatus.error,
        errorMessage: 'Could not delete cloud backup: $e',
      );
      return false;
    }
  }

  Future<void> setAutoSyncEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoSyncKey, enabled);
    state = state.copyWith(autoSyncEnabled: enabled);
    if (!enabled) {
      _debounceTimer?.cancel();
    }
  }

  /// Switches between selective sync (offline-first default) and full-workspace sync.
  Future<void> setSyncScopeMode(SyncScopeMode mode) async {
    final updated = state.selection.copyWith(mode: mode);
    await updateSelection(updated);
  }

  /// Saves a new selective sync item selection.
  Future<void> updateSelection(SyncSelection selection) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_selectionKey, selection.toJsonString());
    state = state.copyWith(selection: selection);
  }

  /// Updates the friendly name for this device (used as its folder name on other devices).
  Future<void> setDeviceName(String newName) async {
    final cleaned = newName.trim().replaceAll('/', '-').replaceAll('\\', '-');
    if (cleaned.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceNameKey, cleaned);
    state = state.copyWith(deviceName: cleaned);
  }

  String _detectDefaultDeviceName() {
    if (kIsWeb) return 'Web Browser';
    try {
      if (Platform.isWindows) {
        final host = Platform.localHostname.trim();
        return host.isNotEmpty ? host : 'Windows PC';
      }
      if (Platform.isMacOS) {
        final host = Platform.localHostname.replaceAll('.local', '').trim();
        return host.isNotEmpty ? host : 'Mac';
      }
      if (Platform.isLinux) {
        final host = Platform.localHostname.trim();
        return host.isNotEmpty ? host : 'Linux PC';
      }
      if (Platform.isAndroid) return 'Android Phone';
      if (Platform.isIOS) return 'iPhone';
    } catch (_) {}
    return 'This Device';
  }

  /// Enables end-to-end encryption with [passphrase] and immediately syncs an encrypted backup.
  Future<bool> enableEncryption(String passphrase) async {
    final trimmed = passphrase.trim();
    if (trimmed.length < 6) {
      state = state.copyWith(
        status: CloudSyncStatus.error,
        errorMessage: 'Passphrase must be at least 6 characters long.',
      );
      return false;
    }

    await _secureStorage.write(key: _e2eePassphraseSecureKey, value: trimmed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_e2eeEnabledKey, true);
    state = state.copyWith(e2eeEnabled: true, clearError: true);

    final result = await syncNow(silent: false);
    return result != null;
  }

  /// Supplies the passphrase on a second device to decrypt an existing encrypted cloud backup.
  Future<bool> unlockWithPassphrase(String passphrase) async {
    final trimmed = passphrase.trim();
    if (trimmed.isEmpty) return false;

    await _secureStorage.write(key: _e2eePassphraseSecureKey, value: trimmed);
    final result = await syncNow(silent: false);
    if (result == null) {
      await _secureStorage.delete(key: _e2eePassphraseSecureKey);
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_e2eeEnabledKey, true);
    return true;
  }

  /// Turns off E2EE encryption and re-uploads the backup in compressed plaintext format.
  Future<bool> disableEncryption() async {
    await _secureStorage.delete(key: _e2eePassphraseSecureKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_e2eeEnabledKey, false);
    state = state.copyWith(e2eeEnabled: false, clearError: true);

    if (state.isConnected) {
      // Delete old encrypted bundle first so we cleanly push a fresh unencrypted bundle
      try {
        final transport = GoogleDriveTransport(_auth);
        await transport.deleteAllCloudData();
      } catch (_) {}
      final result = await syncNow(silent: false);
      return result != null;
    }
    return true;
  }

  Future<String?> _readStoredPassphrase() async {
    try {
      return await _secureStorage.read(key: _e2eePassphraseSecureKey);
    } catch (_) {
      return null;
    }
  }
}
