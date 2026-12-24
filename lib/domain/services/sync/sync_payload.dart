import 'dart:convert';

import 'sync_selection.dart';

/// Schema version of the cloud sync bundle format.
const int kSyncFormatVersion = 1;

/// Highest Drift DB schema version understood by this build.
const int kSupportedDbSchemaVersion = 6;

/// Serializable representation of all syncable Epicordia data across devices.
class SyncPayload {
  final int formatVersion;
  final int dbSchemaVersion;
  final String deviceId;
  final DateTime generatedAt;

  final List<Map<String, dynamic>> boards;
  final List<Map<String, dynamic>> pins;
  final List<Map<String, dynamic>> tasks;
  final List<Map<String, dynamic>> taskDependencies;
  final List<Map<String, dynamic>> connectors;
  final List<Map<String, dynamic>> attachments;
  final List<Map<String, dynamic>> timetableSlots;
  final List<Map<String, dynamic>> epiConversations;
  final List<Map<String, dynamic>> epiMessages;
  final List<SyncTombstoneRecord> tombstones;
  final Map<String, dynamic> preferences;
  final DateTime? preferencesModifiedAt;
  /// Maps note/pin ID -> `{deviceId, deviceName}` so remote devices know which
  /// device originally created/owns a synced note and place it in that device's folder.
  final Map<String, Map<String, String>> noteOrigins;

  const SyncPayload({
    required this.formatVersion,
    required this.dbSchemaVersion,
    required this.deviceId,
    required this.generatedAt,
    required this.boards,
    required this.pins,
    required this.tasks,
    required this.taskDependencies,
    required this.connectors,
    required this.attachments,
    required this.timetableSlots,
    required this.epiConversations,
    required this.epiMessages,
    required this.tombstones,
    required this.preferences,
    this.preferencesModifiedAt,
    this.noteOrigins = const {},
  });

  Map<String, dynamic> toJson() => {
        'app': 'Epicordia',
        'formatVersion': formatVersion,
        'dbSchemaVersion': dbSchemaVersion,
        'deviceId': deviceId,
        'generatedAt': generatedAt.toUtc().toIso8601String(),
        'boards': boards,
        'pins': pins,
        'tasks': tasks,
        'taskDependencies': taskDependencies,
        'connectors': connectors,
        'attachments': attachments,
        'timetableSlots': timetableSlots,
        'epiConversations': epiConversations,
        'epiMessages': epiMessages,
        'tombstones': tombstones.map((t) => t.toJson()).toList(),
        'preferences': preferences,
        'preferencesModifiedAt':
            preferencesModifiedAt?.toUtc().toIso8601String(),
        'noteOrigins': noteOrigins,
      };

  String toJsonString() => jsonEncode(toJson());

  factory SyncPayload.fromJsonString(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return SyncPayload.fromJson(map);
  }

  factory SyncPayload.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> readList(String key) {
      final raw = json[key] as List<dynamic>? ?? const [];
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    final rawTombstones = json['tombstones'] as List<dynamic>? ?? const [];
    final tombstones = rawTombstones
        .whereType<Map>()
        .map((e) => SyncTombstoneRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final prefsRaw = json['preferences'];
    final prefs = prefsRaw is Map
        ? Map<String, dynamic>.from(prefsRaw)
        : <String, dynamic>{};

    final originsRaw = json['noteOrigins'];
    final noteOrigins = <String, Map<String, String>>{};
    if (originsRaw is Map) {
      for (final entry in originsRaw.entries) {
        if (entry.value is Map) {
          noteOrigins[entry.key.toString()] = (entry.value as Map).map(
            (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
          );
        }
      }
    }

    return SyncPayload(
      formatVersion: (json['formatVersion'] as int?) ?? 1,
      dbSchemaVersion: (json['dbSchemaVersion'] as int?) ?? 6,
      deviceId: (json['deviceId'] as String?) ?? '',
      generatedAt: DateTime.tryParse(json['generatedAt'] as String? ?? '')
              ?.toUtc() ??
          DateTime.now().toUtc(),
      boards: readList('boards'),
      pins: readList('pins'),
      tasks: readList('tasks'),
      taskDependencies: readList('taskDependencies'),
      connectors: readList('connectors'),
      attachments: readList('attachments'),
      timetableSlots: readList('timetableSlots'),
      epiConversations: readList('epiConversations'),
      epiMessages: readList('epiMessages'),
      tombstones: tombstones,
      preferences: prefs,
      preferencesModifiedAt: json['preferencesModifiedAt'] != null
          ? DateTime.tryParse(json['preferencesModifiedAt'] as String)?.toUtc()
          : null,
      noteOrigins: noteOrigins,
    );
  }
}

class SyncTombstoneRecord {
  final String entityType;
  final String entityId;
  final DateTime deletedAt;

  const SyncTombstoneRecord({
    required this.entityType,
    required this.entityId,
    required this.deletedAt,
  });

  String get key => '$entityType::$entityId';

  Map<String, dynamic> toJson() => {
        'entityType': entityType,
        'entityId': entityId,
        'deletedAt': deletedAt.toUtc().toIso8601String(),
      };

  factory SyncTombstoneRecord.fromJson(Map<String, dynamic> json) {
    return SyncTombstoneRecord(
      entityType: json['entityType'] as String,
      entityId: json['entityId'] as String,
      deletedAt:
          DateTime.tryParse(json['deletedAt'] as String? ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Summary returned after a sync run completes.
class SyncResult {
  final DateTime syncedAt;
  final int uploadedBytes;
  final int mergedBoards;
  final int mergedPins;
  final int mergedTasks;
  final int conflictCopiesCreated;
  final int attachmentsUploaded;
  final int attachmentsDownloaded;
  final bool isEncrypted;
  final SyncSelection? updatedSelection;
  /// Remote device folder names created/updated during this sync (e.g. "Somto-PC", "Android").
  final Set<String> remoteDeviceFolders;
  /// Updated note origin map to persist locally so re-syncs preserve original ownership.
  final Map<String, Map<String, String>> noteOrigins;

  const SyncResult({
    required this.syncedAt,
    required this.uploadedBytes,
    required this.mergedBoards,
    required this.mergedPins,
    required this.mergedTasks,
    required this.conflictCopiesCreated,
    required this.attachmentsUploaded,
    required this.attachmentsDownloaded,
    required this.isEncrypted,
    this.updatedSelection,
    this.remoteDeviceFolders = const <String>{},
    this.noteOrigins = const {},
  });
}
