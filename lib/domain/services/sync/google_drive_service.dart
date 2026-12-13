import 'dart:async';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import 'google_auth_service.dart';

/// Metadata describing the remote sync bundle in Google Drive's `appDataFolder`.
class RemoteSyncFileMeta {
  final String fileId;
  final int sizeBytes;
  final DateTime? modifiedTime;

  const RemoteSyncFileMeta({
    required this.fileId,
    required this.sizeBytes,
    this.modifiedTime,
  });
}

/// Result of downloading the remote sync bundle.
class RemoteSyncBundle {
  final RemoteSyncFileMeta meta;
  final Uint8List bytes;

  const RemoteSyncBundle({
    required this.meta,
    required this.bytes,
  });
}

enum CloudSyncErrorType {
  notSignedIn,
  quotaExceeded,
  network,
  authExpired,
  passphraseRequired,
  wrongPassphrase,
  schemaTooNew,
  unknown,
}

class CloudSyncException implements Exception {
  final CloudSyncErrorType type;
  final String message;

  const CloudSyncException(this.type, this.message);

  @override
  String toString() => message;
}

/// Abstract cloud storage transport so [SyncEngine] can be unit-tested cleanly
/// without requiring live Google Drive OAuth credentials.
abstract class CloudStorageTransport {
  Future<RemoteSyncFileMeta?> getSyncBundleMetadata();
  Future<RemoteSyncBundle?> downloadSyncBundle();
  Future<RemoteSyncFileMeta> uploadSyncBundle(
    Uint8List bytes, {
    String? existingFileId,
  });
  Future<void> uploadAttachment(String contentHash, Uint8List bytes);
  Future<Uint8List?> downloadAttachment(String contentHash);
  Future<Set<String>> listAttachmentHashes();
  Future<void> deleteAllCloudData();
}

/// Google Drive API v3 transport storing all sync files in the hidden `appDataFolder`.
class GoogleDriveTransport implements CloudStorageTransport {
  static const String syncBundleFileName = 'epicordia_sync_v1.bin';
  static const String attachmentPrefix = 'att_';

  final GoogleAuthService _authService;

  GoogleDriveTransport(this._authService);

  Future<T> _withDriveApi<T>(Future<T> Function(drive.DriveApi api) action) async {
    final client = await _authService.getAuthenticatedClient(interactive: false);
    if (client == null) {
      throw const CloudSyncException(
        CloudSyncErrorType.notSignedIn,
        'Not connected to Google Drive. Connect your account in Settings to sync.',
      );
    }

    try {
      final api = drive.DriveApi(client);
      return await action(api);
    } on drive.DetailedApiRequestError catch (e) {
      throw _mapDriveError(e);
    } on http.ClientException catch (e) {
      throw CloudSyncException(
        CloudSyncErrorType.network,
        'Network error while communicating with Google Drive: ${e.message}',
      );
    } catch (e) {
      if (e is CloudSyncException) rethrow;
      throw CloudSyncException(
        CloudSyncErrorType.unknown,
        'Google Drive sync error: $e',
      );
    } finally {
      client.close();
    }
  }

  CloudSyncException _mapDriveError(drive.DetailedApiRequestError error) {
    final msg = error.message ?? error.toString();
    final lower = msg.toLowerCase();
    if (error.status == 401) {
      return const CloudSyncException(
        CloudSyncErrorType.authExpired,
        'Google Drive session expired. Please reconnect your Google account.',
      );
    }
    if (error.status == 403 &&
        (lower.contains('quota') || lower.contains('storage'))) {
      return const CloudSyncException(
        CloudSyncErrorType.quotaExceeded,
        'Your Google Drive storage is full. Free up space in Google Drive and try again.',
      );
    }
    return CloudSyncException(
      CloudSyncErrorType.unknown,
      'Google Drive error (${error.status}): $msg',
    );
  }

  @override
  Future<RemoteSyncFileMeta?> getSyncBundleMetadata() {
    return _withDriveApi((api) async {
      final list = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '$syncBundleFileName' and trashed = false",
        orderBy: 'modifiedTime desc',
        pageSize: 1,
        $fields: 'files(id, size, modifiedTime)',
      );
      final files = list.files;
      if (files == null || files.isEmpty) return null;
      final f = files.first;
      if (f.id == null) return null;
      return RemoteSyncFileMeta(
        fileId: f.id!,
        sizeBytes: int.tryParse(f.size ?? '0') ?? 0,
        modifiedTime: f.modifiedTime?.toUtc(),
      );
    });
  }

  @override
  Future<RemoteSyncBundle?> downloadSyncBundle() {
    return _withDriveApi((api) async {
      final list = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '$syncBundleFileName' and trashed = false",
        orderBy: 'modifiedTime desc',
        pageSize: 1,
        $fields: 'files(id, size, modifiedTime)',
      );
      final files = list.files;
      if (files == null || files.isEmpty || files.first.id == null) {
        return null;
      }

      final f = files.first;
      final media = await api.files.get(
        f.id!,
        downloadOptions: drive.DownloadOptions.fullMedia,
      ) as drive.Media;

      final bytes = await _collectBytes(media.stream);
      return RemoteSyncBundle(
        meta: RemoteSyncFileMeta(
          fileId: f.id!,
          sizeBytes: bytes.length,
          modifiedTime: f.modifiedTime?.toUtc(),
        ),
        bytes: bytes,
      );
    });
  }

  @override
  Future<RemoteSyncFileMeta> uploadSyncBundle(
    Uint8List bytes, {
    String? existingFileId,
  }) {
    return _withDriveApi((api) async {
      final media = drive.Media(
        Stream<List<int>>.value(bytes),
        bytes.length,
        contentType: 'application/octet-stream',
      );

      drive.File saved;
      if (existingFileId != null) {
        saved = await api.files.update(
          drive.File(),
          existingFileId,
          uploadMedia: media,
          $fields: 'id, size, modifiedTime',
        );
      } else {
        final metadata = drive.File()
          ..name = syncBundleFileName
          ..parents = ['appDataFolder'];
        saved = await api.files.create(
          metadata,
          uploadMedia: media,
          $fields: 'id, size, modifiedTime',
        );
      }

      return RemoteSyncFileMeta(
        fileId: saved.id ?? existingFileId ?? '',
        sizeBytes: int.tryParse(saved.size ?? '${bytes.length}') ?? bytes.length,
        modifiedTime: saved.modifiedTime?.toUtc() ?? DateTime.now().toUtc(),
      );
    });
  }

  @override
  Future<Set<String>> listAttachmentHashes() {
    return _withDriveApi((api) async {
      final hashes = <String>{};
      String? pageToken;
      do {
        final list = await api.files.list(
          spaces: 'appDataFolder',
          q: "name contains '$attachmentPrefix' and trashed = false",
          pageSize: 100,
          pageToken: pageToken,
          $fields: 'nextPageToken, files(name)',
        );
        for (final f in list.files ?? const <drive.File>[]) {
          final name = f.name ?? '';
          if (name.startsWith(attachmentPrefix) && name.endsWith('.bin')) {
            hashes.add(
              name.substring(attachmentPrefix.length, name.length - 4),
            );
          }
        }
        pageToken = list.nextPageToken;
      } while (pageToken != null);
      return hashes;
    });
  }

  @override
  Future<void> uploadAttachment(String contentHash, Uint8List bytes) {
    return _withDriveApi((api) async {
      final fileName = '$attachmentPrefix$contentHash.bin';
      final existing = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '$fileName' and trashed = false",
        pageSize: 1,
        $fields: 'files(id)',
      );
      if (existing.files != null && existing.files!.isNotEmpty) {
        return; // Content-addressed: identical hash already exists remotely.
      }
      final metadata = drive.File()
        ..name = fileName
        ..parents = ['appDataFolder'];
      final media = drive.Media(
        Stream<List<int>>.value(bytes),
        bytes.length,
        contentType: 'application/octet-stream',
      );
      await api.files.create(metadata, uploadMedia: media);
    });
  }

  @override
  Future<Uint8List?> downloadAttachment(String contentHash) {
    return _withDriveApi((api) async {
      final fileName = '$attachmentPrefix$contentHash.bin';
      final list = await api.files.list(
        spaces: 'appDataFolder',
        q: "name = '$fileName' and trashed = false",
        pageSize: 1,
        $fields: 'files(id)',
      );
      final files = list.files;
      if (files == null || files.isEmpty || files.first.id == null) {
        return null;
      }
      final media = await api.files.get(
        files.first.id!,
        downloadOptions: drive.DownloadOptions.fullMedia,
      ) as drive.Media;
      return _collectBytes(media.stream);
    });
  }

  @override
  Future<void> deleteAllCloudData() {
    return _withDriveApi((api) async {
      String? pageToken;
      do {
        final list = await api.files.list(
          spaces: 'appDataFolder',
          pageSize: 100,
          pageToken: pageToken,
          $fields: 'nextPageToken, files(id)',
        );
        for (final f in list.files ?? const <drive.File>[]) {
          if (f.id != null) {
            await api.files.delete(f.id!);
          }
        }
        pageToken = list.nextPageToken;
      } while (pageToken != null);
    });
  }

  Future<Uint8List> _collectBytes(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}
