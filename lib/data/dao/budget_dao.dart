import 'package:drift/drift.dart';
import '../database/database.dart';
import '../database/schema.dart';

part 'budget_dao.g.dart';

@DriftAccessor(tables: [
  BudgetSettings,
  BudgetAccounts,
  BudgetEntries,
  BudgetPlannedItems,
])
class BudgetDao extends DatabaseAccessor<AppDatabase> with _$BudgetDaoMixin {
  BudgetDao(super.db);

  // ── Settings ─────────────────────────────────────────────────────────────

  Stream<BudgetSettingsEntity?> watchSettings(String id) {
    return (select(budgetSettings)..where((t) => t.id.equals(id)))
        .watchSingleOrNull();
  }

  Future<BudgetSettingsEntity?> getSettings(String id) {
    return (select(budgetSettings)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<void> upsertSettings(Insertable<BudgetSettingsEntity> settings) {
    return into(budgetSettings).insertOnConflictUpdate(settings);
  }

  // ── Accounts ─────────────────────────────────────────────────────────────

  Stream<List<BudgetAccountEntity>> watchAllAccounts() {
    return (select(budgetAccounts)
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch();
  }

  Future<List<BudgetAccountEntity>> getAllAccounts() {
    return (select(budgetAccounts)
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Future<BudgetAccountEntity?> getAccount(String id) {
    return (select(budgetAccounts)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<int> insertAccount(Insertable<BudgetAccountEntity> account) {
    return into(budgetAccounts).insert(account);
  }

  Future<bool> updateAccount(Insertable<BudgetAccountEntity> account) {
    return update(budgetAccounts).replace(account);
  }

  Future<int> deleteAccount(String id) {
    return (delete(budgetAccounts)..where((t) => t.id.equals(id))).go();
  }

  // ── Journal Entries ──────────────────────────────────────────────────────

  Stream<List<BudgetEntryEntity>> watchAllEntries() {
    return (select(budgetEntries)
          ..orderBy([
            (t) => OrderingTerm.desc(t.occurredAt),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch();
  }

  Future<List<BudgetEntryEntity>> getAllEntries() {
    return (select(budgetEntries)
          ..orderBy([
            (t) => OrderingTerm.desc(t.occurredAt),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .get();
  }

  Future<BudgetEntryEntity?> getEntry(String id) {
    return (select(budgetEntries)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<int> insertEntry(Insertable<BudgetEntryEntity> entry) {
    return into(budgetEntries).insert(entry);
  }

  Future<bool> updateEntry(Insertable<BudgetEntryEntity> entry) {
    return update(budgetEntries).replace(entry);
  }

  Future<int> deleteEntry(String id) {
    return (delete(budgetEntries)..where((t) => t.id.equals(id))).go();
  }

  // ── Planned / Recurring Items ────────────────────────────────────────────

  Stream<List<BudgetPlannedItemEntity>> watchAllPlannedItems() {
    return (select(budgetPlannedItems)
          ..orderBy([
            (t) => OrderingTerm.asc(t.isPaid),
            (t) => OrderingTerm.asc(t.dueDate),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch();
  }

  Future<List<BudgetPlannedItemEntity>> getAllPlannedItems() {
    return (select(budgetPlannedItems)
          ..orderBy([
            (t) => OrderingTerm.asc(t.isPaid),
            (t) => OrderingTerm.asc(t.dueDate),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .get();
  }

  Stream<List<BudgetPlannedItemEntity>> watchUnpaidPlannedItems() {
    return (select(budgetPlannedItems)
          ..where((t) => t.isPaid.equals(false))
          ..orderBy([
            (t) => OrderingTerm.asc(t.dueDate),
            (t) => OrderingTerm.desc(t.createdAt),
          ]))
        .watch();
  }

  Future<BudgetPlannedItemEntity?> getPlannedItem(String id) {
    return (select(budgetPlannedItems)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<int> insertPlannedItem(Insertable<BudgetPlannedItemEntity> item) {
    return into(budgetPlannedItems).insert(item);
  }

  Future<bool> updatePlannedItem(Insertable<BudgetPlannedItemEntity> item) {
    return update(budgetPlannedItems).replace(item);
  }

  Future<int> deletePlannedItem(String id) {
    return (delete(budgetPlannedItems)..where((t) => t.id.equals(id))).go();
  }
}
