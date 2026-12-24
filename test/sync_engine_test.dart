import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:epicordia/data/database/database.dart';
import 'package:epicordia/domain/models/note_model.dart';
import 'package:epicordia/domain/services/sync/google_drive_service.dart';
import 'package:epicordia/domain/services/sync/sync_crypto_service.dart';
import 'package:epicordia/domain/services/sync/sync_engine.dart';
import 'package:epicordia/domain/services/sync/sync_selection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

class InMemoryCloudTransport implements CloudStorageTransport {
  Uint8List? _bundleBytes;
  DateTime? _bundleModifiedAt;
  final Map<String, Uint8List> _attachments = {};

  Uint8List? get rawBundleBytes => _bundleBytes;
  Map<String, Uint8List> get rawAttachments => _attachments;

  @override
  Future<RemoteSyncFileMeta?> getSyncBundleMetadata() async {
    if (_bundleBytes == null) return null;
    return RemoteSyncFileMeta(
      fileId: 'mock-file-1',
      sizeBytes: _bundleBytes!.length,
      modifiedTime: _bundleModifiedAt,
    );
  }

  @override
  Future<RemoteSyncBundle?> downloadSyncBundle() async {
    if (_bundleBytes == null) return null;
    return RemoteSyncBundle(
      meta: RemoteSyncFileMeta(
        fileId: 'mock-file-1',
        sizeBytes: _bundleBytes!.length,
        modifiedTime: _bundleModifiedAt,
      ),
      bytes: Uint8List.fromList(_bundleBytes!),
    );
  }

  @override
  Future<RemoteSyncFileMeta> uploadSyncBundle(
    Uint8List bytes, {
    String? existingFileId,
  }) async {
    _bundleBytes = Uint8List.fromList(bytes);
    _bundleModifiedAt = DateTime.now().toUtc();
    return RemoteSyncFileMeta(
      fileId: existingFileId ?? 'mock-file-1',
      sizeBytes: bytes.length,
      modifiedTime: _bundleModifiedAt,
    );
  }

  @override
  Future<Set<String>> listAttachmentHashes() async => _attachments.keys.toSet();

  @override
  Future<void> uploadAttachment(String contentHash, Uint8List bytes) async {
    _attachments[contentHash] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> downloadAttachment(String contentHash) async {
    final data = _attachments[contentHash];
    return data == null ? null : Uint8List.fromList(data);
  }

  @override
  Future<void> deleteAllCloudData() async {
    _bundleBytes = null;
    _bundleModifiedAt = null;
    _attachments.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  AppDatabase openMemoryDb() => AppDatabase(NativeDatabase.memory());

  test('merges data across two devices without overwriting either device',
      () async {
    final transport = InMemoryCloudTransport();
    final dbA = openMemoryDb();
    final dbB = openMemoryDb();

    try {
      final now = DateTime.now().toUtc();

      // Device A creates a board and a note
      await dbA.boardDao.insertBoard(
        BoardsCompanion.insert(
          id: 'board-1',
          title: 'Work Board',
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
      await dbA.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'note-1',
          boardId: const Value('board-1'),
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Phone Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      // Device B creates a task and a timetable slot offline
      await dbB.taskDao.insertTask(
        TasksCompanion.insert(
          id: 'task-1',
          title: 'Laptop Task',
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
      await dbB.timetableDao.insertSlot(
        TimetableSlotsCompanion.insert(
          id: 'slot-1',
          title: 'Deep Work',
          dayOfWeek: 1,
          startTime: '09:00',
          endTime: '11:00',
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      final engineA = SyncEngine(db: dbA, transport: transport);
      final engineB = SyncEngine(db: dbB, transport: transport);

      // A syncs first, then B syncs, then A syncs again
      await engineA.sync(deviceId: 'device-a', syncPreferences: false);
      await engineB.sync(deviceId: 'device-b', syncPreferences: false);
      await engineA.sync(deviceId: 'device-a', syncPreferences: false);

      // Both devices should now have all items
      expect((await dbA.boardDao.getAllBoards()).length, 1);
      expect((await dbA.pinDao.getAllNotes()).length, 1);
      expect((await dbA.taskDao.getAllTasks()).length, 1);
      expect((await dbA.timetableDao.getAllSlots()).length, 1);

      expect((await dbB.boardDao.getAllBoards()).length, 1);
      expect((await dbB.pinDao.getAllNotes()).length, 1);
      expect((await dbB.taskDao.getAllTasks()).length, 1);
      expect((await dbB.timetableDao.getAllSlots()).length, 1);
    } finally {
      await dbA.close();
      await dbB.close();
    }
  });

  test('propagates deletions via SQLite AFTER DELETE tombstone triggers',
      () async {
    final transport = InMemoryCloudTransport();
    final dbA = openMemoryDb();
    final dbB = openMemoryDb();

    try {
      final earlier = DateTime.now().toUtc().subtract(const Duration(minutes: 5));

      await dbA.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'note-to-delete',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Temporary Note')]),
          ),
          createdAt: Value(earlier),
          modifiedAt: Value(earlier),
        ),
      );

      final engineA = SyncEngine(db: dbA, transport: transport);
      final engineB = SyncEngine(db: dbB, transport: transport);

      // Sync to B so both devices have the note
      await engineA.sync(deviceId: 'device-a', syncPreferences: false);
      await engineB.sync(deviceId: 'device-b', syncPreferences: false);
      expect((await dbB.pinDao.getAllNotes()).length, 1);

      // Delete on Device A (triggers sync_tombstones automatically)
      await dbA.pinDao.deletePin('note-to-delete');

      // Sync A -> cloud -> B
      await engineA.sync(deviceId: 'device-a', syncPreferences: false);
      await engineB.sync(deviceId: 'device-b', syncPreferences: false);

      expect(await dbB.pinDao.getAllNotes(), isEmpty);
    } finally {
      await dbA.close();
      await dbB.close();
    }
  });

  test('preserves a conflict copy when both devices edit the same note offline',
      () async {
    final transport = InMemoryCloudTransport();
    final dbA = openMemoryDb();
    final dbB = openMemoryDb();

    try {
      final t0 = DateTime.now().toUtc().subtract(const Duration(minutes: 10));
      final lastSync =
          DateTime.now().toUtc().subtract(const Duration(minutes: 5));
      final tA = DateTime.now().toUtc().subtract(const Duration(minutes: 2));
      final tB = DateTime.now().toUtc().subtract(const Duration(minutes: 1));

      await dbA.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'shared-note',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Original Note')]),
          ),
          createdAt: Value(t0),
          modifiedAt: Value(t0),
        ),
      );

      final engineA = SyncEngine(db: dbA, transport: transport);
      final engineB = SyncEngine(db: dbB, transport: transport);

      await engineA.sync(deviceId: 'device-a', syncPreferences: false);
      await engineB.sync(deviceId: 'device-b', syncPreferences: false);

      // Both edit the same note offline after lastSync
      final pinA = (await dbA.pinDao.getPin('shared-note'))!;
      await dbA.pinDao.updatePin(
        pinA.copyWith(
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Edit from Phone')]),
          ),
          modifiedAt: tA,
        ),
      );

      final pinB = (await dbB.pinDao.getPin('shared-note'))!;
      await dbB.pinDao.updatePin(
        pinB.copyWith(
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Edit from PC')]),
          ),
          modifiedAt: tB,
        ),
      );

      await engineA.sync(
        deviceId: 'device-a',
        lastSyncedAt: lastSync,
        syncPreferences: false,
      );
      final resB = await engineB.sync(
        deviceId: 'device-b',
        lastSyncedAt: lastSync,
        syncPreferences: false,
      );

      expect(resB.conflictCopiesCreated, 1);
      final allNotesOnB = await dbB.pinDao.getAllNotes();
      expect(allNotesOnB.length, 2);

      final texts = allNotesOnB
          .map((n) => NoteDocument.extractPlainText(n.content ?? ''))
          .toList();
      expect(texts, contains('Edit from PC'));
      expect(texts.any((t) => t.contains('Edit from Phone')), isTrue);
      expect(texts.any((t) => t.contains('Conflict Copy')), isTrue);
    } finally {
      await dbA.close();
      await dbB.close();
    }
  });

  test('preserves device-local calendarEventId and osReminderId on tasks',
      () async {
    final transport = InMemoryCloudTransport();
    final dbA = openMemoryDb();
    final dbB = openMemoryDb();

    try {
      final t1 = DateTime.now().toUtc().subtract(const Duration(minutes: 2));
      final t2 = DateTime.now().toUtc();

      await dbA.taskDao.insertTask(
        TasksCompanion.insert(
          id: 'task-local-ids',
          title: 'Dentist',
          calendarEventId: const Value('android-cal-999'),
          osReminderId: const Value('android-rem-888'),
          createdAt: Value(t1),
          modifiedAt: Value(t1),
        ),
      );

      final engineA = SyncEngine(db: dbA, transport: transport);
      final engineB = SyncEngine(db: dbB, transport: transport);

      await engineA.sync(deviceId: 'device-a', syncPreferences: false);
      await engineB.sync(deviceId: 'device-b', syncPreferences: false);

      // Device B should NOT have received Device A's Android OS IDs
      final taskOnB = (await dbB.taskDao.getTask('task-local-ids'))!;
      expect(taskOnB.calendarEventId, isNull);
      expect(taskOnB.osReminderId, isNull);

      // Device B updates title and syncs back
      await dbB.taskDao.updateTask(
        taskOnB.copyWith(title: 'Dentist Appointment', modifiedAt: t2),
      );
      await engineB.sync(deviceId: 'device-b', syncPreferences: false);
      await engineA.sync(deviceId: 'device-a', syncPreferences: false);

      // Device A gets the new title while keeping its local Android OS IDs
      final updatedOnA = (await dbA.taskDao.getTask('task-local-ids'))!;
      expect(updatedOnA.title, 'Dentist Appointment');
      expect(updatedOnA.calendarEventId, 'android-cal-999');
      expect(updatedOnA.osReminderId, 'android-rem-888');
    } finally {
      await dbA.close();
      await dbB.close();
    }
  });

  test('supports end-to-end AES-256-GCM encryption and attachment binary sync',
      () async {
    final transport = InMemoryCloudTransport();
    final crypto = SyncCryptoService();
    final dbA = openMemoryDb();
    final dbB = openMemoryDb();

    final tempDirA = await Directory.systemTemp.createTemp('epicordia_a_');
    final tempDirB = await Directory.systemTemp.createTemp('epicordia_b_');

    try {
      final now = DateTime.now().toUtc();
      await dbA.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'secret-note',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Top Secret Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      // Create a local binary attachment file on Device A
      final localFile = File(p.join(tempDirA.path, 'sketch.bin'));
      final sampleBytes = Uint8List.fromList([1, 2, 3, 4, 5, 42, 99, 255]);
      await localFile.writeAsBytes(sampleBytes);

      await dbA.into(dbA.attachments).insert(
            AttachmentsCompanion.insert(
              id: 'att-1',
              pinId: 'secret-note',
              filePath: localFile.path,
              fileType: 'image/png',
              createdAt: Value(now),
            ),
          );

      final engineA = SyncEngine(
        db: dbA,
        transport: transport,
        crypto: crypto,
        attachmentsDirProvider: () async => tempDirA,
      );
      final engineB = SyncEngine(
        db: dbB,
        transport: transport,
        crypto: crypto,
        attachmentsDirProvider: () async => tempDirB,
      );

      // Sync encrypted from Device A
      final resA = await engineA.sync(
        deviceId: 'device-a',
        passphrase: 'my-strong-passphrase',
        syncPreferences: false,
      );
      expect(resA.isEncrypted, isTrue);
      expect(resA.attachmentsUploaded, 1);
      expect(crypto.isEncrypted(transport.rawBundleBytes!), isTrue);

      // Device B without passphrase -> passphraseRequired
      await expectLater(
        () => engineB.sync(deviceId: 'device-b', syncPreferences: false),
        throwsA(
          isA<CloudSyncException>().having(
            (e) => e.type,
            'type',
            CloudSyncErrorType.passphraseRequired,
          ),
        ),
      );

      // Device B with wrong passphrase -> wrongPassphrase
      await expectLater(
        () => engineB.sync(
          deviceId: 'device-b',
          passphrase: 'wrong-passphrase',
          syncPreferences: false,
        ),
        throwsA(
          isA<CloudSyncException>().having(
            (e) => e.type,
            'type',
            CloudSyncErrorType.wrongPassphrase,
          ),
        ),
      );

      // Device B with correct passphrase -> decrypts note + attachment
      final resB = await engineB.sync(
        deviceId: 'device-b',
        passphrase: 'my-strong-passphrase',
        syncPreferences: false,
      );
      expect(resB.isEncrypted, isTrue);
      expect(resB.attachmentsDownloaded, 1);

      final notesOnB = await dbB.pinDao.getAllNotes();
      expect(notesOnB.length, 1);
      expect(
        NoteDocument.extractPlainText(notesOnB.first.content ?? ''),
        'Top Secret Note',
      );

      final attsOnB = await dbB.select(dbB.attachments).get();
      expect(attsOnB.length, 1);
      final downloadedFile = File(attsOnB.first.filePath);
      expect(await downloadedFile.exists(), isTrue);
      expect(await downloadedFile.readAsBytes(), sampleBytes);
    } finally {
      await dbA.close();
      await dbB.close();
      if (await tempDirA.exists()) await tempDirA.delete(recursive: true);
      if (await tempDirB.exists()) await tempDirB.delete(recursive: true);
    }
  });

  test('migrates existing v5 SQLite database to v6 cleanly without hanging',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('epicordia_mig_');
    final dbFile = File(p.join(tempDir.path, 'legacy_v5.sqlite'));

    try {
      // Create a realistic schemaVersion=5 database (connectors WITHOUT modified_at)
      final raw = sqlite.sqlite3.open(dbFile.path);
      raw.execute('''
        CREATE TABLE boards (
          id TEXT NOT NULL PRIMARY KEY,
          title TEXT NOT NULL,
          parent_board_id TEXT,
          default_view_mode TEXT NOT NULL DEFAULT 'canvas',
          kanban_enabled INTEGER NOT NULL DEFAULT 0,
          milestone_date INTEGER,
          created_at INTEGER NOT NULL DEFAULT 0,
          modified_at INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE pins (
          id TEXT NOT NULL PRIMARY KEY,
          board_id TEXT,
          type TEXT NOT NULL,
          x REAL NOT NULL DEFAULT 0.0,
          y REAL NOT NULL DEFAULT 0.0,
          width REAL NOT NULL DEFAULT 200.0,
          height REAL NOT NULL DEFAULT 100.0,
          z_index INTEGER NOT NULL DEFAULT 0,
          rotation REAL NOT NULL DEFAULT 0.0,
          color_tag TEXT,
          content TEXT,
          parent_frame_id TEXT,
          linked_board_id TEXT,
          tags TEXT,
          folder TEXT,
          is_locked INTEGER NOT NULL DEFAULT 0,
          entry_date INTEGER,
          created_at INTEGER NOT NULL DEFAULT 0,
          modified_at INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE connectors (
          id TEXT NOT NULL PRIMARY KEY,
          board_id TEXT NOT NULL,
          from_pin_id TEXT NOT NULL,
          to_pin_id TEXT NOT NULL,
          label TEXT,
          style TEXT NOT NULL DEFAULT 'straight',
          bend_offset_x REAL,
          bend_offset_y REAL
        );
        INSERT INTO boards (id, title) VALUES ('b1', 'Legacy Board');
        INSERT INTO pins (id, board_id, type, content) VALUES ('p1', 'b1', 'note', 'Note 1');
        INSERT INTO pins (id, board_id, type, content) VALUES ('p2', 'b1', 'note', 'Note 2');
        INSERT INTO connectors (id, board_id, from_pin_id, to_pin_id) VALUES ('c1', 'b1', 'p1', 'p2');
        PRAGMA user_version = 5;
      ''');
      raw.dispose();

      // Open with Drift AppDatabase (v6) — must migrate cleanly!
      final migratedDb = AppDatabase(NativeDatabase(dbFile));
      try {
        final connectors = await migratedDb.select(migratedDb.connectors).get();
        expect(connectors.length, 1);
        expect(connectors.first.id, 'c1');

        final tombstones =
            await migratedDb.select(migratedDb.syncTombstones).get();
        expect(tombstones, isEmpty);
      } finally {
        await migratedDb.close();
      }
    } finally {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    }
  });

  test('selective sync only syncs chosen items and keeps local-only items safe',
      () async {
    final transport = InMemoryCloudTransport();
    final dbA = openMemoryDb();
    final dbB = openMemoryDb();

    try {
      final now = DateTime.now().toUtc();

      // Device A has 1 offline-only note and 1 selected cloud note
      await dbA.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'offline-note-a',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Private Local Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
      await dbA.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'cloud-note-1',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Shared Cloud Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      // Device B has its own local-only note
      await dbB.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'offline-note-b',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Laptop Private Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      final engineA = SyncEngine(db: dbA, transport: transport);
      final engineB = SyncEngine(db: dbB, transport: transport);

      // Device A syncs ONLY 'cloud-note-1'
      await engineA.sync(
        deviceId: 'device-a',
        selection: const SyncSelection(
          mode: SyncScopeMode.selectedOnly,
          noteIds: {'cloud-note-1'},
        ),
        syncPreferences: false,
      );

      // Device B syncs in selective mode (initially 0 selected)
      final resB = await engineB.sync(
        deviceId: 'device-b',
        selection: const SyncSelection(mode: SyncScopeMode.selectedOnly),
        syncPreferences: false,
      );

      final notesOnB = await dbB.pinDao.getAllNotes();
      final idsOnB = notesOnB.map((n) => n.id).toSet();

      // Device B receives 'cloud-note-1', keeps 'offline-note-b', and NEVER sees 'offline-note-a'
      expect(idsOnB, contains('cloud-note-1'));
      expect(idsOnB, contains('offline-note-b'));
      expect(idsOnB, isNot(contains('offline-note-a')));
      expect(resB.updatedSelection?.noteIds, contains('cloud-note-1'));

      // Device A still has its own 'offline-note-a' intact
      final notesOnA = await dbA.pinDao.getAllNotes();
      expect(notesOnA.map((n) => n.id).toSet(),
          containsAll(['offline-note-a', 'cloud-note-1']));
    } finally {
      await dbA.close();
      await dbB.close();
    }
  });

  test(
      'places synced notes from another device into a device-named folder without double-nesting',
      () async {
    final transport = InMemoryCloudTransport();
    final dbPC = openMemoryDb();
    final dbPhone = openMemoryDb();

    try {
      final now = DateTime.now().toUtc();

      // PC has 1 root note and 1 note in "Work"
      await dbPC.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'pc-root-note',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'PC Root Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
      await dbPC.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'pc-work-note',
          type: 'note',
          folder: const Value('Work'),
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'PC Work Note')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      // Phone has 1 root note
      await dbPhone.pinDao.insertPin(
        PinsCompanion.insert(
          id: 'phone-note',
          type: 'note',
          content: Value(
            NoteDocument.encodeBlocks([NoteBlock(text: 'Phone Quick Idea')]),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );

      final enginePC = SyncEngine(db: dbPC, transport: transport);
      final enginePhone = SyncEngine(db: dbPhone, transport: transport);

      // 1. PC syncs
      final resPC1 = await enginePC.sync(
        deviceId: 'dev-pc',
        deviceName: 'Somto-PC',
        syncPreferences: false,
      );

      // 2. Phone syncs -> receives PC's notes inside "Somto-PC" folder
      final resPhone = await enginePhone.sync(
        deviceId: 'dev-phone',
        deviceName: 'Android Phone',
        syncPreferences: false,
      );

      expect(resPhone.remoteDeviceFolders, contains('Somto-PC'));
      expect((await dbPhone.pinDao.getPin('pc-root-note'))!.folder, 'Somto-PC');
      expect(
        (await dbPhone.pinDao.getPin('pc-work-note'))!.folder,
        'Somto-PC/Work',
      );
      expect((await dbPhone.pinDao.getPin('phone-note'))!.folder, isNull);

      // 3. PC syncs again -> receives Phone's note inside "Android Phone" folder,
      //    and keeps its own notes in their original folders (no double-nesting!)
      final resPC2 = await enginePC.sync(
        deviceId: 'dev-pc',
        deviceName: 'Somto-PC',
        knownNoteOrigins: resPC1.noteOrigins,
        syncPreferences: false,
      );

      expect(resPC2.remoteDeviceFolders, contains('Android Phone'));
      expect((await dbPC.pinDao.getPin('phone-note'))!.folder, 'Android Phone');
      expect((await dbPC.pinDao.getPin('pc-root-note'))!.folder, isNull);
      expect((await dbPC.pinDao.getPin('pc-work-note'))!.folder, 'Work');
    } finally {
      await dbPC.close();
      await dbPhone.close();
    }
  });
}
