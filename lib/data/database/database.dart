import 'package:drift/drift.dart';
import 'schema.dart';
import '../dao/board_dao.dart';
import '../dao/pin_dao.dart';
import '../dao/task_dao.dart';
import '../dao/connector_dao.dart';
import '../dao/timetable_dao.dart';

import 'connection/connection_stub.dart'
    if (dart.library.io) 'connection/connection_native.dart'
    if (dart.library.html) 'connection/connection_web.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    Boards,
    Pins,
    Tasks,
    TaskDependencies,
    Connectors,
    Attachments,
    TimetableSlots,
    SyncTombstones,
  ],
  daos: [BoardDao, PinDao, TaskDao, ConnectorDao, TimetableDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? openConnection());

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await m.addColumn(this.tasks, this.tasks.osReminderId as GeneratedColumn<Object>);
        }
        if (from < 3) {
          await m.createTable(this.timetableSlots);
        }
        if (from < 4) {
          await m.addColumn(this.pins, this.pins.tags as GeneratedColumn<Object>);
          await m.addColumn(this.pins, this.pins.isLocked as GeneratedColumn<Object>);
          await m.addColumn(this.pins, this.pins.entryDate as GeneratedColumn<Object>);
        }
        if (from < 5) {
          await m.addColumn(this.pins, this.pins.folder as GeneratedColumn<Object>);
        }
        if (from < 6) {
          // SQLite forbids non-constant expressions (like strftime) in
          // ALTER TABLE ADD COLUMN, so use a constant Unix-seconds default.
          final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
          try {
            await customStatement(
              'ALTER TABLE connectors ADD COLUMN modified_at INTEGER NOT NULL DEFAULT $nowSec;',
            );
          } catch (_) {
            // Column may already exist if the DB was created at v6.
          }
          await m.createTable(syncTombstones);
        }
      },
      beforeOpen: (details) async {
        // Foreign keys & recursive triggers logic might fail on web, so wrap safely
        try {
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA recursive_triggers = ON;');
        } catch (_) {}

        await _installSyncTombstoneTriggers();
      },
    );
  }

  /// Installs AFTER DELETE triggers so any local deletion (including cascade deletes)
  /// is automatically recorded in [sync_tombstones] for multi-device sync.
  Future<void> _installSyncTombstoneTriggers() async {
    const triggers = <String>[
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_boards_delete
      AFTER DELETE ON boards
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('board', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_pins_delete
      AFTER DELETE ON pins
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('pin', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_tasks_delete
      AFTER DELETE ON tasks
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('task', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_connectors_delete
      AFTER DELETE ON connectors
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('connector', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_timetable_slots_delete
      AFTER DELETE ON timetable_slots
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('timetable_slot', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_attachments_delete
      AFTER DELETE ON attachments
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('attachment', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_task_deps_delete
      AFTER DELETE ON task_dependencies
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('task_dependency', OLD.task_id || '|' || OLD.depends_on_task_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
    ];

    for (final sql in triggers) {
      try {
        await customStatement(sql);
      } catch (_) {}
    }
  }
}
