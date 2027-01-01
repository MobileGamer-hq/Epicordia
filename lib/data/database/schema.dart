import 'package:drift/drift.dart';

@DataClassName('BoardEntity')
class Boards extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().withLength(min: 1, max: 255)();
  TextColumn get parentBoardId => text().nullable().references(Boards, #id, onDelete: KeyAction.cascade)();
  TextColumn get defaultViewMode => text().withDefault(const Constant('canvas'))();
  BoolColumn get kanbanEnabled => boolean().withDefault(const Constant(false))();
  DateTimeColumn get milestoneDate => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PinEntity')
class Pins extends Table {
  TextColumn get id => text()();
  TextColumn get boardId => text().nullable().references(Boards, #id, onDelete: KeyAction.cascade)();
  TextColumn get type => text()();
  RealColumn get x => real().withDefault(const Constant(0.0))();
  RealColumn get y => real().withDefault(const Constant(0.0))();
  RealColumn get width => real().withDefault(const Constant(200.0))();
  RealColumn get height => real().withDefault(const Constant(100.0))();
  IntColumn get zIndex => integer().withDefault(const Constant(0))();
  RealColumn get rotation => real().withDefault(const Constant(0.0))();
  TextColumn get colorTag => text().nullable()();
  TextColumn get content => text().nullable()(); // JSON or raw string depending on type
  TextColumn get parentFrameId => text().nullable().references(Pins, #id, onDelete: KeyAction.setNull)();
  TextColumn get linkedBoardId => text().nullable().references(Boards, #id, onDelete: KeyAction.cascade)();
  TextColumn get tags => text().nullable()();
  TextColumn get folder => text().nullable()();
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get entryDate => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TaskEntity')
class Tasks extends Table {
  TextColumn get id => text()();
  TextColumn get pinId => text().nullable().references(Pins, #id, onDelete: KeyAction.setNull)();
  TextColumn get boardId => text().nullable().references(Boards, #id, onDelete: KeyAction.cascade)();
  TextColumn get groupPinId => text().nullable().references(Pins, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text().withLength(min: 1)();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get dueDate => dateTime().nullable()();
  DateTimeColumn get scheduledDate => dateTime().nullable()();
  IntColumn get priority => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('todo'))();
  TextColumn get recurrenceParentId => text().nullable().references(Tasks, #id, onDelete: KeyAction.cascade)();
  TextColumn get recurrenceRule => text().nullable()();
  TextColumn get calendarEventId => text().nullable()();
  TextColumn get osReminderId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TaskDependencyEntity')
class TaskDependencies extends Table {
  TextColumn get taskId => text().references(Tasks, #id, onDelete: KeyAction.cascade)();
  TextColumn get dependsOnTaskId => text().references(Tasks, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {taskId, dependsOnTaskId};
}

@DataClassName('ConnectorEntity')
class Connectors extends Table {
  TextColumn get id => text()();
  TextColumn get boardId => text().references(Boards, #id, onDelete: KeyAction.cascade)();
  TextColumn get fromPinId => text().references(Pins, #id, onDelete: KeyAction.cascade)();
  TextColumn get toPinId => text().references(Pins, #id, onDelete: KeyAction.cascade)();
  TextColumn get label => text().nullable()();
  TextColumn get style => text().withDefault(const Constant('straight'))();
  RealColumn get bendOffsetX => real().nullable()();
  RealColumn get bendOffsetY => real().nullable()();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('AttachmentEntity')
class Attachments extends Table {
  TextColumn get id => text()();
  TextColumn get pinId => text().references(Pins, #id, onDelete: KeyAction.cascade)();
  TextColumn get filePath => text()();
  TextColumn get fileType => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TimetableSlotEntity')
class TimetableSlots extends Table {
  TextColumn get id => text()();
  TextColumn get title => text().withLength(min: 1, max: 255)();
  TextColumn get location => text().nullable()();
  IntColumn get dayOfWeek => integer()(); // 1 = Monday ... 7 = Sunday
  TextColumn get startTime => text()(); // "09:00"
  TextColumn get endTime => text()();   // "10:30"
  TextColumn get colorTag => text().nullable()();
  TextColumn get boardId => text().nullable().references(Boards, #id, onDelete: KeyAction.cascade)();
  TextColumn get notes => text().nullable()();
  IntColumn get reminderMinutesBefore => integer().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Records deleted entity IDs so deletions propagate cleanly across synced devices.
@DataClassName('SyncTombstoneEntity')
class SyncTombstones extends Table {
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  /// ISO-8601 UTC timestamp of deletion.
  TextColumn get deletedAt => text()();

  @override
  Set<Column> get primaryKey => {entityType, entityId};
}

@DataClassName('BudgetSettingsEntity')
class BudgetSettings extends Table {
  TextColumn get id => text()();
  TextColumn get currencyCode => text().withDefault(const Constant('NGN'))();
  TextColumn get currencySymbol => text().withDefault(const Constant('₦'))();
  /// Starting balance stored in integer minor units (e.g., kobo/cents).
  IntColumn get startingBalanceMinor => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextIncomeDate => dateTime().nullable()();
  /// Fallback window when no nextIncomeDate is set: 'week', 'month', or 'next7days'.
  TextColumn get fallbackWindow => text().withDefault(const Constant('week'))();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BudgetAccountEntity')
class BudgetAccounts extends Table {
  TextColumn get id => text()();
  TextColumn get journalId => text().nullable()();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  /// 'bank', 'cash', 'savings', 'investment', or 'other'.
  TextColumn get kind => text().withDefault(const Constant('bank'))();
  /// Starting balance stored in integer minor units (e.g., kobo/cents).
  IntColumn get startingBalanceMinor => integer().withDefault(const Constant(0))();
  BoolColumn get includeInTotal => boolean().withDefault(const Constant(true))();
  IntColumn get colorValue => integer().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BudgetPlannedItemEntity')
class BudgetPlannedItems extends Table {
  TextColumn get id => text()();
  TextColumn get journalId => text().nullable()();
  TextColumn get taskId => text().nullable().references(Tasks, #id, onDelete: KeyAction.setNull)();
  TextColumn get accountId => text().nullable()();
  TextColumn get title => text().withLength(min: 1, max: 255)();
  /// 'expense' or 'income'
  TextColumn get type => text().withDefault(const Constant('expense'))();
  /// Planned amount in integer minor units (positive magnitude).
  IntColumn get amountMinor => integer()();
  TextColumn get category => text().withDefault(const Constant('Other'))();
  TextColumn get tags => text().nullable()();
  DateTimeColumn get dueDate => dateTime().nullable()();
  /// Null / '' for one-off, or 'daily', 'weekly', 'monthly'.
  TextColumn get recurrenceRule => text().nullable()();
  BoolColumn get isPaid => boolean().withDefault(const Constant(false))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BudgetEntryEntity')
class BudgetEntries extends Table {
  TextColumn get id => text()();
  TextColumn get journalId => text().nullable()();
  TextColumn get accountId => text().nullable()();
  /// 'expense', 'income', or 'adjustment'
  TextColumn get type => text()();
  /// Amount in integer minor units (positive for expense/income; signed delta for adjustment).
  IntColumn get amountMinor => integer()();
  TextColumn get category => text().withDefault(const Constant('Other'))();
  /// Optional comma-separated tags (e.g. 'savings,investment').
  TextColumn get tags => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  TextColumn get plannedItemId => text().nullable().references(BudgetPlannedItems, #id, onDelete: KeyAction.setNull)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
