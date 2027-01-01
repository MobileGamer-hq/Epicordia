import 'package:drift/drift.dart';
import 'schema.dart';
import '../dao/board_dao.dart';
import '../dao/pin_dao.dart';
import '../dao/task_dao.dart';
import '../dao/connector_dao.dart';
import '../dao/timetable_dao.dart';
import '../dao/budget_dao.dart';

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
    BudgetSettings,
    BudgetAccounts,
    BudgetPlannedItems,
    BudgetEntries,
  ],
  daos: [BoardDao, PinDao, TaskDao, ConnectorDao, TimetableDao, BudgetDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? openConnection());

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          await _safeAddColumn(m, tasks, tasks.osReminderId as GeneratedColumn<Object>);
        }
        if (from < 3) {
          await _safeCreateTable(m, timetableSlots);
        }
        if (from < 4) {
          await _safeAddColumn(m, pins, pins.tags as GeneratedColumn<Object>);
          await _safeAddColumn(m, pins, pins.isLocked as GeneratedColumn<Object>);
          await _safeAddColumn(m, pins, pins.entryDate as GeneratedColumn<Object>);
        }
        if (from < 5) {
          await _safeAddColumn(m, pins, pins.folder as GeneratedColumn<Object>);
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
          await _safeCreateTable(m, syncTombstones);
        }
        if (from < 7) {
          await _safeCreateTable(m, budgetSettings);
          await _safeCreateTable(m, budgetPlannedItems);
          await _safeCreateTable(m, budgetEntries);
        }
        if (from < 8) {
          await _safeCreateTable(m, budgetAccounts);
          await _safeAddColumn(m, budgetEntries, budgetEntries.accountId as GeneratedColumn<Object>);
          await _safeAddColumn(m, budgetEntries, budgetEntries.tags as GeneratedColumn<Object>);
          await _safeAddColumn(m, budgetPlannedItems, budgetPlannedItems.accountId as GeneratedColumn<Object>);
          await _safeAddColumn(m, budgetPlannedItems, budgetPlannedItems.tags as GeneratedColumn<Object>);
        }
        if (from < 9) {
          await _safeAddColumn(m, budgetAccounts, budgetAccounts.journalId as GeneratedColumn<Object>);
          await _safeAddColumn(m, budgetEntries, budgetEntries.journalId as GeneratedColumn<Object>);
          await _safeAddColumn(m, budgetPlannedItems, budgetPlannedItems.journalId as GeneratedColumn<Object>);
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

  /// Idempotently adds a column to [table], skipping if it already exists in
  /// SQLite (prevents `duplicate column name` crashes when upgrading existing
  /// TestFlight/production installs).
  Future<void> _safeAddColumn(
    Migrator m,
    TableInfo<Table, dynamic> table,
    GeneratedColumn<Object> column,
  ) async {
    try {
      final rows = await customSelect('PRAGMA table_info("${table.actualTableName}");').get();
      final exists = rows.any((r) => r.read<String>('name') == column.$name);
      if (exists) return;
    } catch (_) {
      // Fall through to try/catch addColumn
    }
    try {
      await m.addColumn(table, column);
    } catch (_) {
      // Column already exists
    }
  }

  /// Idempotently creates [table], ignoring if it already exists.
  Future<void> _safeCreateTable(
    Migrator m,
    TableInfo<Table, dynamic> table,
  ) async {
    try {
      await m.createTable(table);
    } catch (_) {
      // Table already exists
    }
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
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_budget_entries_delete
      AFTER DELETE ON budget_entries
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('budget_entry', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_budget_planned_delete
      AFTER DELETE ON budget_planned_items
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('budget_planned_item', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
      END;
      ''',
      '''
      CREATE TRIGGER IF NOT EXISTS trg_tombstone_budget_accounts_delete
      AFTER DELETE ON budget_accounts
      BEGIN
        INSERT OR REPLACE INTO sync_tombstones (entity_type, entity_id, deleted_at)
        VALUES ('budget_account', OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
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
