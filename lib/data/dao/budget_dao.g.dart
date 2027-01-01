// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'budget_dao.dart';

// ignore_for_file: type=lint
mixin _$BudgetDaoMixin on DatabaseAccessor<AppDatabase> {
  $BudgetSettingsTable get budgetSettings => attachedDatabase.budgetSettings;
  $BudgetAccountsTable get budgetAccounts => attachedDatabase.budgetAccounts;
  $BoardsTable get boards => attachedDatabase.boards;
  $PinsTable get pins => attachedDatabase.pins;
  $TasksTable get tasks => attachedDatabase.tasks;
  $BudgetPlannedItemsTable get budgetPlannedItems =>
      attachedDatabase.budgetPlannedItems;
  $BudgetEntriesTable get budgetEntries => attachedDatabase.budgetEntries;
  BudgetDaoManager get managers => BudgetDaoManager(this);
}

class BudgetDaoManager {
  final _$BudgetDaoMixin _db;
  BudgetDaoManager(this._db);
  $$BudgetSettingsTableTableManager get budgetSettings =>
      $$BudgetSettingsTableTableManager(
        _db.attachedDatabase,
        _db.budgetSettings,
      );
  $$BudgetAccountsTableTableManager get budgetAccounts =>
      $$BudgetAccountsTableTableManager(
        _db.attachedDatabase,
        _db.budgetAccounts,
      );
  $$BoardsTableTableManager get boards =>
      $$BoardsTableTableManager(_db.attachedDatabase, _db.boards);
  $$PinsTableTableManager get pins =>
      $$PinsTableTableManager(_db.attachedDatabase, _db.pins);
  $$TasksTableTableManager get tasks =>
      $$TasksTableTableManager(_db.attachedDatabase, _db.tasks);
  $$BudgetPlannedItemsTableTableManager get budgetPlannedItems =>
      $$BudgetPlannedItemsTableTableManager(
        _db.attachedDatabase,
        _db.budgetPlannedItems,
      );
  $$BudgetEntriesTableTableManager get budgetEntries =>
      $$BudgetEntriesTableTableManager(_db.attachedDatabase, _db.budgetEntries);
}
