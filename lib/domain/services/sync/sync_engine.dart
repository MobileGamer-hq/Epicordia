import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../data/database/database.dart';
import '../../epi/epi_chat_repository.dart';
import '../../models/note_model.dart';
import 'google_drive_service.dart';
import 'sync_crypto_service.dart';
import 'sync_payload.dart';
import 'sync_selection.dart';

/// Multi-device row-level merge sync engine backed by Google Drive `appDataFolder`.
///
/// Key guarantees:
/// - **Offline-first:** Local SQLite is always the source of truth while using the app.
/// - **Safe multi-device merge:** Merges rows by UUID + newest `modifiedAt` and
///   propagates deletions via `sync_tombstones`.
/// - **No lost note edits:** If the same note was modified offline on two devices
///   since the last sync, the newer edit wins and the older version is preserved as
///   a `(Conflict Copy)` note so nothing is ever lost.
/// - **Device-local safety:** Preserves local `calendarEventId`, `osReminderId`,
///   and app lock PIN/biometrics per device.
/// - **Optional E2EE & Attachment Sync:** Encrypts both the sync bundle and any
///   binary attachments with AES-256-GCM when a sync passphrase is set.
class SyncEngine {
  static const List<String> syncablePrefKeys = <String>[
    'user_name',
    'theme_mode',
    'app_primary_color',
    'board_grid_snap',
    'board_show_grid',
    'task_auto_delete_days',
    'task_default_priority',
    'task_show_completed',
  ];

  final AppDatabase _db;
  final CloudStorageTransport _transport;
  final SyncCryptoService _crypto;
  final Future<Directory> Function()? _attachmentsDirProvider;

  SyncEngine({
    required AppDatabase db,
    required CloudStorageTransport transport,
    SyncCryptoService? crypto,
    Future<Directory> Function()? attachmentsDirProvider,
  })  : _db = db,
        _transport = transport,
        _crypto = crypto ?? SyncCryptoService(),
        _attachmentsDirProvider = attachmentsDirProvider;

  /// Executes a full bidirectional pull → merge → attachment sync → push cycle.
  ///
  /// When [selection] has `mode == SyncScopeMode.selectedOnly`, only the user's
  /// selected notes, boards, tasks, and opted-in sections are uploaded/merged,
  /// and all local-only (unselected) items on this device are never touched or
  /// deleted.
  Future<SyncResult> sync({
    required String deviceId,
    String deviceName = 'Other Device',
    DateTime? lastSyncedAt,
    String? passphrase,
    SyncSelection selection = const SyncSelection.all(),
    Map<String, Map<String, String>> knownNoteOrigins = const {},
    bool syncPreferences = true,
  }) async {
    // Ensure Epi AI tables exist in SQLite before reading/writing them.
    final epiRepo = EpiChatRepository(_db);
    await epiRepo.init();

    final cleanDeviceName = _sanitizeFolderSegment(deviceName);
    final effectiveSyncPrefs =
        syncPreferences && (selection.isAllData || selection.syncPreferences);

    // 1. Export current local state (filtered to selection when selective mode is active)
    final localPayload = await _exportLocalPayload(
      deviceId: deviceId,
      deviceName: cleanDeviceName,
      selection: selection,
      knownNoteOrigins: knownNoteOrigins,
      includePreferences: effectiveSyncPrefs,
    );

    // 2. Pull remote bundle (if one exists)
    final remoteBundle = await _transport.downloadSyncBundle();
    SyncPayload? remotePayload;
    String? existingFileId;

    if (remoteBundle != null) {
      existingFileId = remoteBundle.meta.fileId;
      final decodedBytes = await _crypto.decodePayload(
        remoteBundle.bytes,
        passphrase: passphrase,
      );
      final jsonStr = utf8.decode(decodedBytes);
      remotePayload = SyncPayload.fromJsonString(jsonStr);

      if (remotePayload.dbSchemaVersion > kSupportedDbSchemaVersion) {
        throw const CloudSyncException(
          CloudSyncErrorType.schemaTooNew,
          'Your Google Drive backup was created by a newer version of Epicordia. '
          'Please update Epicordia on this device before syncing.',
        );
      }
    }

    // 3. Merge local + remote row-by-row
    final mergeOutcome = remotePayload == null
        ? _MergeOutcome(payload: localPayload, conflictCopiesCreated: 0)
        : _mergePayloads(
            local: localPayload,
            remote: remotePayload,
            lastSyncedAt: lastSyncedAt,
            deviceId: deviceId,
          );

    // 4. Sync binary attachments (Phase 3)
    final localAttachmentPaths = <String, String>{
      for (final a in localPayload.attachments)
        if ((a['id'] as String?) != null && (a['_localPath'] as String?) != null)
          a['id'] as String: a['_localPath'] as String,
    };
    final attStats = await _syncAttachments(
      attachments: mergeOutcome.payload.attachments,
      localAttachmentPaths: localAttachmentPaths,
      passphrase: passphrase,
    );

    // 5. Apply merged state to local SQLite + syncable preferences
    //    Remote notes from other devices are placed into a folder named after
    //    that origin device so users immediately see which device they came from.
    final remoteDeviceFolders = <String>{};
    if (remotePayload != null) {
      await _applyMergedPayloadLocally(
        merged: mergeOutcome.payload,
        currentDeviceId: deviceId,
        selectiveMode: !selection.isAllData,
        applyPreferences: effectiveSyncPrefs,
        outRemoteDeviceFolders: remoteDeviceFolders,
      );
    }

    // 6. Compute updated selection so items pulled from another device stay tracked as synced
    SyncSelection? updatedSelection;
    if (!selection.isAllData) {
      final mergedNoteIds = <String>{
        ...selection.noteIds,
        for (final p in mergeOutcome.payload.pins)
          if (p['type'] == 'note') p['id'] as String,
      };
      final mergedBoardIds = <String>{
        ...selection.boardIds,
        for (final b in mergeOutcome.payload.boards) b['id'] as String,
      };
      final mergedTaskIds = <String>{
        ...selection.taskIds,
        for (final t in mergeOutcome.payload.tasks) t['id'] as String,
      };
      // Remove IDs that were deleted by winning tombstones
      for (final tomb in mergeOutcome.payload.tombstones) {
        if (tomb.entityType == 'pin') mergedNoteIds.remove(tomb.entityId);
        if (tomb.entityType == 'board') mergedBoardIds.remove(tomb.entityId);
        if (tomb.entityType == 'task') mergedTaskIds.remove(tomb.entityId);
      }
      updatedSelection = selection.copyWith(
        noteIds: mergedNoteIds,
        boardIds: mergedBoardIds,
        taskIds: mergedTaskIds,
      );
    }

    // 7. Compress (+ optionally encrypt) and push merged bundle to Google Drive
    for (final att in mergeOutcome.payload.attachments) {
      att.remove('_resolvedLocalPath');
      att.remove('_localPath');
    }
    final plainBytes = Uint8List.fromList(
      utf8.encode(mergeOutcome.payload.toJsonString()),
    );
    final encodedBytes = await _crypto.encodePayload(
      plainBytes,
      passphrase: passphrase,
    );
    final savedMeta = await _transport.uploadSyncBundle(
      encodedBytes,
      existingFileId: existingFileId,
    );

    return SyncResult(
      syncedAt: savedMeta.modifiedTime ?? DateTime.now().toUtc(),
      uploadedBytes: savedMeta.sizeBytes,
      mergedBoards: mergeOutcome.payload.boards.length,
      mergedPins: mergeOutcome.payload.pins.length,
      mergedTasks: mergeOutcome.payload.tasks.length,
      conflictCopiesCreated: mergeOutcome.conflictCopiesCreated,
      attachmentsUploaded: attStats.uploaded,
      attachmentsDownloaded: attStats.downloaded,
      isEncrypted: passphrase != null && passphrase.isNotEmpty,
      updatedSelection: updatedSelection,
      remoteDeviceFolders: remoteDeviceFolders,
      noteOrigins: mergeOutcome.payload.noteOrigins,
    );
  }

  /// Checks whether the remote Google Drive backup is encrypted with a passphrase.
  Future<bool> isRemoteBackupEncrypted() async {
    final bundle = await _transport.downloadSyncBundle();
    if (bundle == null) return false;
    return _crypto.isEncrypted(bundle.bytes);
  }

  // ── Export Local State ──────────────────────────────────────────────────

  Future<SyncPayload> _exportLocalPayload({
    required String deviceId,
    required String deviceName,
    required SyncSelection selection,
    required Map<String, Map<String, String>> knownNoteOrigins,
    required bool includePreferences,
  }) async {
    var boards = await _db.select(_db.boards).get();
    var pins = await _db.select(_db.pins).get();
    var tasks = await _db.select(_db.tasks).get();
    var deps = await _db.select(_db.taskDependencies).get();
    var connectors = await _db.select(_db.connectors).get();
    var attachments = await _db.select(_db.attachments).get();
    var timetableSlots = await _db.select(_db.timetableSlots).get();
    var tombstones = await _db.select(_db.syncTombstones).get();

    var epiConvRows = await _db.customSelect(
      'SELECT id, title, board_context, created_at, updated_at FROM epi_conversations;',
      readsFrom: {},
    ).get();
    var epiMsgRows = await _db.customSelect(
      'SELECT id, conversation_id, text, is_user, model_used, action_records_json, attached_items_json, timestamp FROM epi_messages;',
      readsFrom: {},
    ).get();

    if (!selection.isAllData) {
      // Expand selected boards to include any nested child boards
      final includedBoardIds = <String>{...selection.boardIds};
      bool addedMore = true;
      while (addedMore) {
        addedMore = false;
        for (final b in boards) {
          if (b.parentBoardId != null &&
              includedBoardIds.contains(b.parentBoardId) &&
              includedBoardIds.add(b.id)) {
            addedMore = true;
          }
        }
      }

      boards = boards.where((b) => includedBoardIds.contains(b.id)).toList();

      // Include pins that are explicitly selected notes OR belong to a selected board
      pins = pins.where((pin) {
        if (selection.noteIds.contains(pin.id)) return true;
        if (pin.boardId != null && includedBoardIds.contains(pin.boardId)) {
          return true;
        }
        return false;
      }).toList();
      final includedPinIds = {for (final pin in pins) pin.id};

      // Include tasks that are explicitly selected OR belong to a selected board/pin
      tasks = tasks.where((t) {
        if (selection.taskIds.contains(t.id)) return true;
        if (t.boardId != null && includedBoardIds.contains(t.boardId)) {
          return true;
        }
        if (t.pinId != null && includedPinIds.contains(t.pinId)) return true;
        if (t.groupPinId != null && includedPinIds.contains(t.groupPinId)) {
          return true;
        }
        return false;
      }).toList();
      final includedTaskIds = {for (final t in tasks) t.id};

      deps = deps
          .where((d) =>
              includedTaskIds.contains(d.taskId) &&
              includedTaskIds.contains(d.dependsOnTaskId))
          .toList();

      connectors = connectors
          .where((c) =>
              includedBoardIds.contains(c.boardId) &&
              includedPinIds.contains(c.fromPinId) &&
              includedPinIds.contains(c.toPinId))
          .toList();

      attachments = attachments
          .where((a) => includedPinIds.contains(a.pinId))
          .toList();

      if (!selection.syncTimetable) {
        timetableSlots = [];
      }
      if (!selection.syncEpiChats) {
        epiConvRows = [];
        epiMsgRows = [];
      }

      // Only export tombstones for items that belonged to the synced selection
      tombstones = tombstones.where((t) {
        switch (t.entityType) {
          case 'board':
            return selection.boardIds.contains(t.entityId);
          case 'pin':
            return selection.noteIds.contains(t.entityId);
          case 'task':
            return selection.taskIds.contains(t.entityId);
          case 'timetable_slot':
            return selection.syncTimetable;
          case 'epi_conversation':
          case 'epi_message':
            return selection.syncEpiChats;
          default:
            return true;
        }
      }).toList();
    }

    // Serialize attachments with contentHash & portable filename (never leak absolute local paths)
    final serializedAttachments = <Map<String, dynamic>>[];
    for (final att in attachments) {
      final map = <String, dynamic>{
        'id': att.id,
        'pinId': att.pinId,
        'fileName': p.basename(att.filePath),
        'fileType': att.fileType,
        'createdAt': att.createdAt.toUtc().toIso8601String(),
        '_localPath': att.filePath,
      };
      if (!kIsWeb && att.filePath.isNotEmpty) {
        final file = File(att.filePath);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          map['contentHash'] = sha256.convert(bytes).toString();
        }
      }
      serializedAttachments.add(map);
    }

    // Export syncable preferences (excluding PIN/biometric lock & tutorial flags)
    final prefsMap = <String, dynamic>{};
    DateTime? prefsModifiedAt;
    if (includePreferences) {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final key in syncablePrefKeys) {
          final val = prefs.get(key);
          if (val != null) {
            prefsMap[key] = val;
          }
        }
        final ts = prefs.getString('epicordia_prefs_modified_at');
        if (ts != null) {
          prefsModifiedAt = DateTime.tryParse(ts)?.toUtc();
        }
      } catch (_) {}
    }

    // Build note origin map & canonical folder paths (strip remote device prefix
    // if a note originally came from another device so folders never double-nest)
    final exportedOrigins = <String, Map<String, String>>{};
    final serializedPins = pins.map((pin) {
      String? canonicalFolder = pin.folder;
      if (pin.type == 'note') {
        final existingOrigin = knownNoteOrigins[pin.id];
        if (existingOrigin != null &&
            (existingOrigin['deviceId']?.isNotEmpty ?? false) &&
            existingOrigin['deviceId'] != deviceId) {
          exportedOrigins[pin.id] = Map<String, String>.from(existingOrigin);
          final originName =
              _sanitizeFolderSegment(existingOrigin['deviceName'] ?? '');
          if (originName.isNotEmpty && canonicalFolder != null) {
            final trimmed = canonicalFolder.trim();
            if (trimmed == originName) {
              canonicalFolder = null;
            } else if (trimmed.startsWith('$originName/')) {
              canonicalFolder = trimmed.substring(originName.length + 1);
            }
          }
        } else {
          exportedOrigins[pin.id] = {
            'deviceId': deviceId,
            'deviceName': deviceName,
          };
        }
      }
      return {
        'id': pin.id,
        'boardId': pin.boardId,
        'type': pin.type,
        'x': pin.x,
        'y': pin.y,
        'width': pin.width,
        'height': pin.height,
        'zIndex': pin.zIndex,
        'rotation': pin.rotation,
        'colorTag': pin.colorTag,
        'content': pin.content,
        'parentFrameId': pin.parentFrameId,
        'linkedBoardId': pin.linkedBoardId,
        'tags': pin.tags,
        'folder': canonicalFolder,
        'isLocked': pin.isLocked,
        'entryDate': pin.entryDate?.toUtc().toIso8601String(),
        'createdAt': pin.createdAt.toUtc().toIso8601String(),
        'modifiedAt': pin.modifiedAt.toUtc().toIso8601String(),
      };
    }).toList();

    return SyncPayload(
      formatVersion: kSyncFormatVersion,
      dbSchemaVersion: _db.schemaVersion,
      deviceId: deviceId,
      generatedAt: DateTime.now().toUtc(),
      boards: boards
          .map((b) => {
                'id': b.id,
                'title': b.title,
                'parentBoardId': b.parentBoardId,
                'defaultViewMode': b.defaultViewMode,
                'kanbanEnabled': b.kanbanEnabled,
                'milestoneDate': b.milestoneDate?.toUtc().toIso8601String(),
                'createdAt': b.createdAt.toUtc().toIso8601String(),
                'modifiedAt': b.modifiedAt.toUtc().toIso8601String(),
              })
          .toList(),
      pins: serializedPins,
      tasks: tasks
          .map((t) => {
                'id': t.id,
                'pinId': t.pinId,
                'boardId': t.boardId,
                'groupPinId': t.groupPinId,
                'title': t.title,
                'notes': t.notes,
                'dueDate': t.dueDate?.toUtc().toIso8601String(),
                'scheduledDate': t.scheduledDate?.toUtc().toIso8601String(),
                'priority': t.priority,
                'status': t.status,
                'recurrenceParentId': t.recurrenceParentId,
                'recurrenceRule': t.recurrenceRule,
                // NOTE: calendarEventId and osReminderId are intentionally NOT synced
                // because they are OS-specific IDs tied to a single device.
                'createdAt': t.createdAt.toUtc().toIso8601String(),
                'modifiedAt': t.modifiedAt.toUtc().toIso8601String(),
              })
          .toList(),
      taskDependencies: deps
          .map((d) => {
                'taskId': d.taskId,
                'dependsOnTaskId': d.dependsOnTaskId,
              })
          .toList(),
      connectors: connectors
          .map((c) => {
                'id': c.id,
                'boardId': c.boardId,
                'fromPinId': c.fromPinId,
                'toPinId': c.toPinId,
                'label': c.label,
                'style': c.style,
                'bendOffsetX': c.bendOffsetX,
                'bendOffsetY': c.bendOffsetY,
                'modifiedAt': c.modifiedAt.toUtc().toIso8601String(),
              })
          .toList(),
      attachments: serializedAttachments,
      timetableSlots: timetableSlots
          .map((s) => {
                'id': s.id,
                'title': s.title,
                'location': s.location,
                'dayOfWeek': s.dayOfWeek,
                'startTime': s.startTime,
                'endTime': s.endTime,
                'colorTag': s.colorTag,
                'boardId': s.boardId,
                'notes': s.notes,
                'reminderMinutesBefore': s.reminderMinutesBefore,
                'createdAt': s.createdAt.toUtc().toIso8601String(),
                'modifiedAt': s.modifiedAt.toUtc().toIso8601String(),
              })
          .toList(),
      epiConversations: epiConvRows
          .map((r) => {
                'id': r.read<String>('id'),
                'title': r.read<String>('title'),
                'board_context': r.readNullable<String>('board_context'),
                'created_at': r.read<String>('created_at'),
                'updated_at': r.read<String>('updated_at'),
              })
          .toList(),
      epiMessages: epiMsgRows
          .map((r) => {
                'id': r.read<String>('id'),
                'conversation_id': r.read<String>('conversation_id'),
                'text': r.read<String>('text'),
                'is_user': r.read<int>('is_user'),
                'model_used': r.readNullable<String>('model_used'),
                'action_records_json':
                    r.readNullable<String>('action_records_json'),
                'attached_items_json':
                    r.readNullable<String>('attached_items_json'),
                'timestamp': r.read<String>('timestamp'),
              })
          .toList(),
      tombstones: tombstones
          .map((t) => SyncTombstoneRecord(
                entityType: t.entityType,
                entityId: t.entityId,
                deletedAt: DateTime.tryParse(t.deletedAt)?.toUtc() ??
                    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
              ))
          .toList(),
      preferences: prefsMap,
      preferencesModifiedAt: prefsModifiedAt,
      noteOrigins: exportedOrigins,
    );
  }

  // ── Merge Algorithm (Row-Level LWW + Tombstones + Note Conflict Copies) ──

  _MergeOutcome _mergePayloads({
    required SyncPayload local,
    required SyncPayload remote,
    required DateTime? lastSyncedAt,
    required String deviceId,
  }) {
    // 1. Merge tombstones (keep the latest deletion timestamp per entity)
    final tombMap = <String, SyncTombstoneRecord>{};
    for (final t in [...local.tombstones, ...remote.tombstones]) {
      final existing = tombMap[t.key];
      if (existing == null || t.deletedAt.isAfter(existing.deletedAt)) {
        tombMap[t.key] = t;
      }
    }

    int conflictCopies = 0;

    List<Map<String, dynamic>> mergeTable({
      required String entityType,
      required List<Map<String, dynamic>> localRows,
      required List<Map<String, dynamic>> remoteRows,
      String modifiedField = 'modifiedAt',
      bool preserveNoteConflicts = false,
    }) {
      final localById = {for (final r in localRows) r['id'] as String: r};
      final remoteById = {for (final r in remoteRows) r['id'] as String: r};
      final allIds = <String>{...localById.keys, ...remoteById.keys};

      final merged = <Map<String, dynamic>>[];

      for (final id in allIds) {
        final l = localById[id];
        final r = remoteById[id];
        final tombKey = '$entityType::$id';
        final tomb = tombMap[tombKey];

        Map<String, dynamic>? winner;
        if (l != null && r != null) {
          final lTime = _parseTime(l[modifiedField]);
          final rTime = _parseTime(r[modifiedField]);

          // Check for true offline conflict on notes: both edited since last sync
          // with different content.
          if (preserveNoteConflicts &&
              l['type'] == 'note' &&
              r['type'] == 'note' &&
              lastSyncedAt != null &&
              lTime.isAfter(lastSyncedAt) &&
              rTime.isAfter(lastSyncedAt) &&
              (l['content'] ?? '') != (r['content'] ?? '')) {
            final newer = lTime.isAfter(rTime) ? l : r;
            final older = lTime.isAfter(rTime) ? r : l;
            winner = newer;
            merged.add(_buildNoteConflictCopy(older));
            conflictCopies++;
          } else {
            winner = lTime.isAfter(rTime) || lTime.isAtSameMomentAs(rTime)
                ? l
                : r;
          }
        } else {
          winner = l ?? r;
        }

        if (winner == null) continue;
        final winnerTime = _parseTime(winner[modifiedField]);

        // Tombstone wins if deletion happened strictly after the latest edit.
        if (tomb != null && tomb.deletedAt.isAfter(winnerTime)) {
          continue;
        }
        // Otherwise row is alive; remove any stale tombstone.
        tombMap.remove(tombKey);
        merged.add(winner);
      }

      return merged;
    }

    final mergedBoards = mergeTable(
      entityType: 'board',
      localRows: local.boards,
      remoteRows: remote.boards,
    );
    final boardIds = {for (final b in mergedBoards) b['id'] as String};

    final mergedPins = mergeTable(
      entityType: 'pin',
      localRows: local.pins,
      remoteRows: remote.pins,
      preserveNoteConflicts: true,
    ).where((pin) {
      final bId = pin['boardId'] as String?;
      return bId == null || boardIds.contains(bId);
    }).map((pin) {
      final linked = pin['linkedBoardId'] as String?;
      if (linked != null && !boardIds.contains(linked)) {
        return {...pin, 'linkedBoardId': null};
      }
      return pin;
    }).toList();
    final pinIds = {for (final pin in mergedPins) pin['id'] as String};

    // Sanitize parentFrameId if parent frame was deleted
    final sanitizedPins = mergedPins.map((pin) {
      final parentFrame = pin['parentFrameId'] as String?;
      if (parentFrame != null && !pinIds.contains(parentFrame)) {
        return {...pin, 'parentFrameId': null};
      }
      return pin;
    }).toList();

    final mergedTasks = mergeTable(
      entityType: 'task',
      localRows: local.tasks,
      remoteRows: remote.tasks,
    ).where((t) {
      final bId = t['boardId'] as String?;
      if (bId != null && !boardIds.contains(bId)) return false;
      final gId = t['groupPinId'] as String?;
      if (gId != null && !pinIds.contains(gId)) return false;
      return true;
    }).map((t) {
      final pId = t['pinId'] as String?;
      if (pId != null && !pinIds.contains(pId)) {
        return {...t, 'pinId': null};
      }
      return t;
    }).toList();
    final taskIds = {for (final t in mergedTasks) t['id'] as String};

    // Sanitize recurrenceParentId
    final sanitizedTasks = mergedTasks.map((t) {
      final recParent = t['recurrenceParentId'] as String?;
      if (recParent != null && !taskIds.contains(recParent)) {
        return {...t, 'recurrenceParentId': null};
      }
      return t;
    }).toList();

    // Merge task dependencies (set union minus tombstones, filtered to live tasks)
    final depMap = <String, Map<String, dynamic>>{};
    for (final d in [...local.taskDependencies, ...remote.taskDependencies]) {
      final tId = d['taskId'] as String;
      final depId = d['dependsOnTaskId'] as String;
      if (!taskIds.contains(tId) || !taskIds.contains(depId)) continue;
      final key = '$tId|$depId';
      if (tombMap.containsKey('task_dependency::$key')) continue;
      depMap[key] = d;
    }

    final mergedConnectors = mergeTable(
      entityType: 'connector',
      localRows: local.connectors,
      remoteRows: remote.connectors,
    ).where((c) {
      return boardIds.contains(c['boardId']) &&
          pinIds.contains(c['fromPinId']) &&
          pinIds.contains(c['toPinId']);
    }).toList();

    final mergedAttachments = mergeTable(
      entityType: 'attachment',
      localRows: local.attachments,
      remoteRows: remote.attachments,
      modifiedField: 'createdAt',
    ).where((a) => pinIds.contains(a['pinId'])).toList();

    final mergedTimetable = mergeTable(
      entityType: 'timetable_slot',
      localRows: local.timetableSlots,
      remoteRows: remote.timetableSlots,
    ).where((s) {
      final bId = s['boardId'] as String?;
      return bId == null || boardIds.contains(bId);
    }).toList();

    final mergedEpiConversations = mergeTable(
      entityType: 'epi_conversation',
      localRows: local.epiConversations,
      remoteRows: remote.epiConversations,
      modifiedField: 'updated_at',
    );
    final convIds = {
      for (final c in mergedEpiConversations) c['id'] as String
    };

    final mergedEpiMessages = mergeTable(
      entityType: 'epi_message',
      localRows: local.epiMessages,
      remoteRows: remote.epiMessages,
      modifiedField: 'timestamp',
    ).where((m) => convIds.contains(m['conversation_id'])).toList();

    // Merge preferences using preferencesModifiedAt
    final lPrefsTime = local.preferencesModifiedAt ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final rPrefsTime = remote.preferencesModifiedAt ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final mergedPrefs = rPrefsTime.isAfter(lPrefsTime)
        ? {...local.preferences, ...remote.preferences}
        : {...remote.preferences, ...local.preferences};
    final mergedPrefsTime =
        rPrefsTime.isAfter(lPrefsTime) ? rPrefsTime : lPrefsTime;

    // Prune tombstones older than 90 days to keep the bundle compact
    final pruneCutoff = DateTime.now().toUtc().subtract(const Duration(days: 90));
    final activeTombstones = tombMap.values
        .where((t) => t.deletedAt.isAfter(pruneCutoff))
        .toList();

    // Merge note origins (remote origin wins if local didn't know it yet,
    // and only retain origins for live pins)
    final mergedOrigins = <String, Map<String, String>>{
      ...remote.noteOrigins,
      ...local.noteOrigins,
    };
    // Ensure remote notes not present locally keep their remote origin
    for (final entry in remote.noteOrigins.entries) {
      mergedOrigins.putIfAbsent(entry.key, () => entry.value);
    }
    mergedOrigins.removeWhere((id, _) => !pinIds.contains(id));

    return _MergeOutcome(
      conflictCopiesCreated: conflictCopies,
      payload: SyncPayload(
        formatVersion: kSyncFormatVersion,
        dbSchemaVersion: _db.schemaVersion,
        deviceId: deviceId,
        generatedAt: DateTime.now().toUtc(),
        boards: _topologicalSort(mergedBoards, 'id', 'parentBoardId'),
        pins: _topologicalSort(sanitizedPins, 'id', 'parentFrameId'),
        tasks: _topologicalSort(sanitizedTasks, 'id', 'recurrenceParentId'),
        taskDependencies: depMap.values.toList(),
        connectors: mergedConnectors,
        attachments: mergedAttachments,
        timetableSlots: mergedTimetable,
        epiConversations: mergedEpiConversations,
        epiMessages: mergedEpiMessages,
        tombstones: activeTombstones,
        preferences: mergedPrefs,
        preferencesModifiedAt: mergedPrefsTime,
        noteOrigins: mergedOrigins,
      ),
    );
  }

  Map<String, dynamic> _buildNoteConflictCopy(Map<String, dynamic> olderNote) {
    final now = DateTime.now().toUtc();
    final copy = Map<String, dynamic>.from(olderNote);
    copy['id'] = const Uuid().v4();
    copy['createdAt'] = now.toIso8601String();
    copy['modifiedAt'] = now.toIso8601String();

    final existingTags = (copy['tags'] as String?) ?? '';
    copy['tags'] = existingTags.isEmpty
        ? 'sync-conflict'
        : (existingTags.contains('sync-conflict')
            ? existingTags
            : '$existingTags,sync-conflict');

    // Prefix the first block title with "(Conflict Copy)" so it is unmistakable.
    final rawContent = copy['content'] as String? ?? '';
    try {
      final decoded = NoteDocument.decode(rawContent);
      final blocks = List<NoteBlock>.from(decoded.blocks);
      if (blocks.isNotEmpty) {
        final first = blocks.first;
        final title = first.text.trim().isEmpty
            ? 'Untitled Note (Conflict Copy)'
            : '${first.text} (Conflict Copy)';
        blocks[0] = first.copyWith(text: title);
      }
      copy['content'] = NoteDocument.encode(
        NoteDocumentPayload(blocks: blocks, drawing: decoded.drawing),
      );
    } catch (_) {
      copy['content'] = '[Conflict Copy]\n$rawContent';
    }
    return copy;
  }

  // ── Attachment Binary Sync (Phase 3) ────────────────────────────────────

  Future<_AttachmentSyncStats> _syncAttachments({
    required List<Map<String, dynamic>> attachments,
    required Map<String, String> localAttachmentPaths,
    required String? passphrase,
  }) async {
    if (kIsWeb || attachments.isEmpty) {
      return const _AttachmentSyncStats(uploaded: 0, downloaded: 0);
    }

    int uploaded = 0;
    int downloaded = 0;

    final remoteHashes = await _transport.listAttachmentHashes();
    final dir = await _getAttachmentsDirectory();

    for (final att in attachments) {
      final id = att['id'] as String? ?? '';
      final hash = att['contentHash'] as String?;
      // Strip transient local path before pushing payload to cloud
      att.remove('_localPath');
      if (hash == null || hash.isEmpty) continue;

      final localPath = localAttachmentPaths[id] ?? '';
      final fileName = att['fileName'] as String? ?? '$hash.bin';
      final portableLocalPath =
          p.join(dir.path, '${hash.substring(0, 12)}_$fileName');

      final localFile = localPath.isNotEmpty ? File(localPath) : null;
      final portableFile = File(portableLocalPath);

      final bool existsLocally =
          (localFile != null && await localFile.exists()) ||
              await portableFile.exists();

      if (existsLocally && !remoteHashes.contains(hash)) {
        final sourceFile =
            (localFile != null && await localFile.exists()) ? localFile : portableFile;
        final rawBytes = await sourceFile.readAsBytes();
        final encoded = await _crypto.encodePayload(
          rawBytes,
          passphrase: passphrase,
        );
        await _transport.uploadAttachment(hash, encoded);
        remoteHashes.add(hash);
        att['_resolvedLocalPath'] = sourceFile.path;
        uploaded++;
      } else if (!existsLocally && remoteHashes.contains(hash)) {
        final remoteBytes = await _transport.downloadAttachment(hash);
        if (remoteBytes != null) {
          final decoded = await _crypto.decodePayload(
            remoteBytes,
            passphrase: passphrase,
          );
          await portableFile.writeAsBytes(decoded, flush: true);
          att['_resolvedLocalPath'] = portableFile.path;
          downloaded++;
        }
      } else if (await portableFile.exists()) {
        att['_resolvedLocalPath'] = portableFile.path;
      } else if (localFile != null && await localFile.exists()) {
        att['_resolvedLocalPath'] = localFile.path;
      }
    }

    return _AttachmentSyncStats(uploaded: uploaded, downloaded: downloaded);
  }

  Future<Directory> _getAttachmentsDirectory() async {
    if (_attachmentsDirProvider != null) {
      final dir = await _attachmentsDirProvider();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'epicordia_attachments'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  // ── Apply Merged State to Local SQLite ──────────────────────────────────

  Future<void> _applyMergedPayloadLocally({
    required SyncPayload merged,
    required String currentDeviceId,
    required bool selectiveMode,
    required bool applyPreferences,
    required Set<String> outRemoteDeviceFolders,
  }) async {
    // Capture device-local OS calendar/reminder IDs before upserting tasks
    final existingTasks = await _db.select(_db.tasks).get();
    final localCalIds = <String, String?>{
      for (final t in existingTasks) t.id: t.calendarEventId,
    };
    final localRemIds = <String, String?>{
      for (final t in existingTasks) t.id: t.osReminderId,
    };

    await _db.transaction(() async {
      if (!selectiveMode) {
        // Full-sync mode: clear tables in reverse FK order before rewriting
        await _db.customStatement('DELETE FROM epi_messages;');
        await _db.customStatement('DELETE FROM epi_conversations;');
        await _db.delete(_db.timetableSlots).go();
        await _db.delete(_db.attachments).go();
        await _db.delete(_db.connectors).go();
        await _db.delete(_db.taskDependencies).go();
        await _db.delete(_db.tasks).go();
        await _db.delete(_db.pins).go();
        await _db.delete(_db.boards).go();
      } else {
        // Selective mode: NEVER wipe local-only items! Only delete items that
        // have an explicit winning tombstone from the merged cloud state.
        for (final tomb in merged.tombstones) {
          switch (tomb.entityType) {
            case 'board':
              await (_db.delete(_db.boards)
                    ..where((t) => t.id.equals(tomb.entityId)))
                  .go();
              break;
            case 'pin':
              await (_db.delete(_db.pins)
                    ..where((t) => t.id.equals(tomb.entityId)))
                  .go();
              break;
            case 'task':
              await (_db.delete(_db.tasks)
                    ..where((t) => t.id.equals(tomb.entityId)))
                  .go();
              break;
            case 'connector':
              await (_db.delete(_db.connectors)
                    ..where((t) => t.id.equals(tomb.entityId)))
                  .go();
              break;
            case 'attachment':
              await (_db.delete(_db.attachments)
                    ..where((t) => t.id.equals(tomb.entityId)))
                  .go();
              break;
            case 'timetable_slot':
              await (_db.delete(_db.timetableSlots)
                    ..where((t) => t.id.equals(tomb.entityId)))
                  .go();
              break;
            case 'epi_conversation':
              await _db.customStatement(
                'DELETE FROM epi_conversations WHERE id = ?;',
                [tomb.entityId],
              );
              break;
            case 'task_dependency':
              final parts = tomb.entityId.split('|');
              if (parts.length == 2) {
                await (_db.delete(_db.taskDependencies)
                      ..where((d) =>
                          d.taskId.equals(parts[0]) &
                          d.dependsOnTaskId.equals(parts[1])))
                    .go();
              }
              break;
          }
        }
      }

      // Re-insert in strict FK order (parents before children)
      for (final b in merged.boards) {
        await _db.into(_db.boards).insert(
              BoardsCompanion.insert(
                id: b['id'] as String,
                title: b['title'] as String,
                parentBoardId: Value(b['parentBoardId'] as String?),
                defaultViewMode:
                    Value((b['defaultViewMode'] as String?) ?? 'canvas'),
                kanbanEnabled: Value((b['kanbanEnabled'] as bool?) ?? false),
                milestoneDate: Value(_parseNullableTime(b['milestoneDate'])),
                createdAt: Value(_parseTime(b['createdAt'])),
                modifiedAt: Value(_parseTime(b['modifiedAt'])),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final pin in merged.pins) {
        final pinId = pin['id'] as String;
        final pinType = pin['type'] as String;
        String? resolvedFolder = pin['folder'] as String?;

        // Place notes synced from OTHER devices into a folder named after that device
        if (pinType == 'note') {
          final origin = merged.noteOrigins[pinId];
          final originDeviceId = origin?['deviceId'] ?? '';
          if (originDeviceId.isNotEmpty && originDeviceId != currentDeviceId) {
            final originName = _sanitizeFolderSegment(
              origin?['deviceName'] ?? 'Other Device',
            );
            outRemoteDeviceFolders.add(originName);
            final trimmed = resolvedFolder?.trim() ?? '';
            if (trimmed.isEmpty) {
              resolvedFolder = originName;
            } else if (trimmed != originName &&
                !trimmed.startsWith('$originName/')) {
              resolvedFolder = '$originName/$trimmed';
            }
          }
        }

        await _db.into(_db.pins).insert(
              PinsCompanion.insert(
                id: pinId,
                boardId: Value(pin['boardId'] as String?),
                type: pinType,
                x: Value(((pin['x'] as num?) ?? 0.0).toDouble()),
                y: Value(((pin['y'] as num?) ?? 0.0).toDouble()),
                width: Value(((pin['width'] as num?) ?? 200.0).toDouble()),
                height: Value(((pin['height'] as num?) ?? 100.0).toDouble()),
                zIndex: Value((pin['zIndex'] as int?) ?? 0),
                rotation: Value(((pin['rotation'] as num?) ?? 0.0).toDouble()),
                colorTag: Value(pin['colorTag'] as String?),
                content: Value(pin['content'] as String?),
                parentFrameId: Value(pin['parentFrameId'] as String?),
                linkedBoardId: Value(pin['linkedBoardId'] as String?),
                tags: Value(pin['tags'] as String?),
                folder: Value(resolvedFolder),
                isLocked: Value((pin['isLocked'] as bool?) ?? false),
                entryDate: Value(_parseNullableTime(pin['entryDate'])),
                createdAt: Value(_parseTime(pin['createdAt'])),
                modifiedAt: Value(_parseTime(pin['modifiedAt'])),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final t in merged.tasks) {
        final taskId = t['id'] as String;
        await _db.into(_db.tasks).insert(
              TasksCompanion.insert(
                id: taskId,
                pinId: Value(t['pinId'] as String?),
                boardId: Value(t['boardId'] as String?),
                groupPinId: Value(t['groupPinId'] as String?),
                title: t['title'] as String,
                notes: Value(t['notes'] as String?),
                dueDate: Value(_parseNullableTime(t['dueDate'])),
                scheduledDate: Value(_parseNullableTime(t['scheduledDate'])),
                priority: Value((t['priority'] as int?) ?? 0),
                status: Value((t['status'] as String?) ?? 'todo'),
                recurrenceParentId: Value(t['recurrenceParentId'] as String?),
                recurrenceRule: Value(t['recurrenceRule'] as String?),
                // Preserve device-local OS calendar/reminder IDs
                calendarEventId: Value(localCalIds[taskId]),
                osReminderId: Value(localRemIds[taskId]),
                createdAt: Value(_parseTime(t['createdAt'])),
                modifiedAt: Value(_parseTime(t['modifiedAt'])),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final d in merged.taskDependencies) {
        await _db.into(_db.taskDependencies).insert(
              TaskDependenciesCompanion.insert(
                taskId: d['taskId'] as String,
                dependsOnTaskId: d['dependsOnTaskId'] as String,
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final c in merged.connectors) {
        await _db.into(_db.connectors).insert(
              ConnectorsCompanion.insert(
                id: c['id'] as String,
                boardId: c['boardId'] as String,
                fromPinId: c['fromPinId'] as String,
                toPinId: c['toPinId'] as String,
                label: Value(c['label'] as String?),
                style: Value((c['style'] as String?) ?? 'straight'),
                bendOffsetX: Value((c['bendOffsetX'] as num?)?.toDouble()),
                bendOffsetY: Value((c['bendOffsetY'] as num?)?.toDouble()),
                modifiedAt: Value(_parseTime(c['modifiedAt'])),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final a in merged.attachments) {
        final resolvedPath = (a['_resolvedLocalPath'] as String?) ??
            (a['filePath'] as String?) ??
            '';
        await _db.into(_db.attachments).insert(
              AttachmentsCompanion.insert(
                id: a['id'] as String,
                pinId: a['pinId'] as String,
                filePath: resolvedPath,
                fileType: a['fileType'] as String? ?? 'file',
                createdAt: Value(_parseTime(a['createdAt'])),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final s in merged.timetableSlots) {
        await _db.into(_db.timetableSlots).insert(
              TimetableSlotsCompanion.insert(
                id: s['id'] as String,
                title: s['title'] as String,
                location: Value(s['location'] as String?),
                dayOfWeek: (s['dayOfWeek'] as int?) ?? 1,
                startTime: s['startTime'] as String,
                endTime: s['endTime'] as String,
                colorTag: Value(s['colorTag'] as String?),
                boardId: Value(s['boardId'] as String?),
                notes: Value(s['notes'] as String?),
                reminderMinutesBefore:
                    Value(s['reminderMinutesBefore'] as int?),
                createdAt: Value(_parseTime(s['createdAt'])),
                modifiedAt: Value(_parseTime(s['modifiedAt'])),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final c in merged.epiConversations) {
        await _db.customStatement(
          '''
          INSERT OR REPLACE INTO epi_conversations
            (id, title, board_context, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?);
          ''',
          [
            c['id'],
            c['title'],
            c['board_context'],
            c['created_at'],
            c['updated_at'],
          ],
        );
      }

      for (final m in merged.epiMessages) {
        await _db.customStatement(
          '''
          INSERT OR REPLACE INTO epi_messages
            (id, conversation_id, text, is_user, model_used, action_records_json, attached_items_json, timestamp)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            m['id'],
            m['conversation_id'],
            m['text'],
            m['is_user'],
            m['model_used'],
            m['action_records_json'],
            m['attached_items_json'],
            m['timestamp'],
          ],
        );
      }

      // Overwrite tombstones table with the exact merged tombstone set
      // (clearing any tombstones fired by the transaction's DELETE statements above).
      await _db.delete(_db.syncTombstones).go();
      for (final t in merged.tombstones) {
        await _db.into(_db.syncTombstones).insert(
              SyncTombstonesCompanion.insert(
                entityType: t.entityType,
                entityId: t.entityId,
                deletedAt: t.deletedAt.toUtc().toIso8601String(),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }
    });

    // Apply syncable preferences
    if (applyPreferences && merged.preferences.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        for (final entry in merged.preferences.entries) {
          if (!syncablePrefKeys.contains(entry.key)) continue;
          final v = entry.value;
          if (v is String) {
            await prefs.setString(entry.key, v);
          } else if (v is int) {
            await prefs.setInt(entry.key, v);
          } else if (v is bool) {
            await prefs.setBool(entry.key, v);
          } else if (v is double) {
            await prefs.setDouble(entry.key, v);
          }
        }
        if (merged.preferencesModifiedAt != null) {
          await prefs.setString(
            'epicordia_prefs_modified_at',
            merged.preferencesModifiedAt!.toUtc().toIso8601String(),
          );
        }
      } catch (e) {
        debugPrint('SyncEngine: failed to apply preferences: $e');
      }
    }
  }

  // ── Helpers ─────────────────────────────────────────────────────────────

  DateTime _parseTime(dynamic raw) {
    if (raw is DateTime) return raw.toUtc();
    if (raw is String) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toUtc();
    }
    return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  DateTime? _parseNullableTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toUtc();
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw)?.toUtc();
    }
    return null;
  }

  /// Sanitizes a device name so it is always a clean single folder segment.
  String _sanitizeFolderSegment(String raw) {
    final cleaned = raw.trim().replaceAll('/', '-').replaceAll('\\', '-');
    return cleaned.isEmpty ? 'Other Device' : cleaned;
  }

  /// Ensures self-referential rows (parentBoardId, parentFrameId, recurrenceParentId)
  /// are ordered parents-first so SQLite foreign-key inserts always succeed.
  List<Map<String, dynamic>> _topologicalSort(
    List<Map<String, dynamic>> rows,
    String idKey,
    String parentKey,
  ) {
    final byId = {for (final r in rows) r[idKey] as String: r};
    final visited = <String>{};
    final visiting = <String>{};
    final ordered = <Map<String, dynamic>>[];

    void visit(String id) {
      if (visited.contains(id) || visiting.contains(id)) return;
      final row = byId[id];
      if (row == null) return;
      visiting.add(id);
      final parentId = row[parentKey] as String?;
      if (parentId != null && byId.containsKey(parentId)) {
        visit(parentId);
      }
      visiting.remove(id);
      visited.add(id);
      ordered.add(row);
    }

    for (final row in rows) {
      visit(row[idKey] as String);
    }
    return ordered;
  }
}

class _MergeOutcome {
  final SyncPayload payload;
  final int conflictCopiesCreated;

  const _MergeOutcome({
    required this.payload,
    required this.conflictCopiesCreated,
  });
}

class _AttachmentSyncStats {
  final int uploaded;
  final int downloaded;

  const _AttachmentSyncStats({
    required this.uploaded,
    required this.downloaded,
  });
}
