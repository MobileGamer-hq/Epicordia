import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../domain/budget/budget_constants.dart';
import '../database/database.dart';
import '../providers.dart';

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository(ref);
});

final budgetSeedProvider = FutureProvider<void>((ref) async {
  await ref.read(budgetRepositoryProvider).ensureSeeded();
});

final budgetSettingsProvider = StreamProvider<BudgetSettingsEntity?>((ref) {
  return ref
      .watch(budgetDaoProvider)
      .watchSettings(BudgetConstants.settingsId);
});

final budgetAccountsProvider = StreamProvider<List<BudgetAccountEntity>>((ref) {
  return ref.watch(budgetDaoProvider).watchAllAccounts();
});

final budgetEntriesProvider = StreamProvider<List<BudgetEntryEntity>>((ref) {
  return ref.watch(budgetDaoProvider).watchAllEntries();
});

final budgetPlannedItemsProvider =
    StreamProvider<List<BudgetPlannedItemEntity>>((ref) {
  return ref.watch(budgetDaoProvider).watchAllPlannedItems();
});

final budgetSummaryProvider = Provider<BudgetSummary>((ref) {
  final settings = ref.watch(budgetSettingsProvider).value;
  final accounts = ref.watch(budgetAccountsProvider).value ?? const [];
  final entries = ref.watch(budgetEntriesProvider).value ?? const [];
  final planned = ref.watch(budgetPlannedItemsProvider).value ?? const [];
  return BudgetSummary.compute(
    settings: settings,
    accounts: accounts,
    entries: entries,
    plannedItems: planned,
  );
});

/// Helper to match rows belonging to a specific journal pin ID.
/// Rows with `journalId == null` belong to the default built-in journal.
bool _belongsToJournal(String? rowJournalId, String targetJournalId) {
  final effective =
      (rowJournalId == null || rowJournalId.isEmpty) ? BudgetConstants.pinId : rowJournalId;
  return effective == targetJournalId;
}

String _settingsIdForJournal(String journalId) =>
    journalId == BudgetConstants.pinId ? BudgetConstants.settingsId : 'budget_settings_$journalId';

final budgetSettingsForProvider =
    StreamProvider.family<BudgetSettingsEntity?, String>((ref, journalId) {
  return ref
      .watch(budgetDaoProvider)
      .watchSettings(_settingsIdForJournal(journalId));
});

final budgetAccountsForProvider =
    Provider.family<List<BudgetAccountEntity>, String>((ref, journalId) {
  final all = ref.watch(budgetAccountsProvider).value ?? const [];
  return all.where((a) => _belongsToJournal(a.journalId, journalId)).toList();
});

final budgetEntriesForProvider =
    Provider.family<List<BudgetEntryEntity>, String>((ref, journalId) {
  final all = ref.watch(budgetEntriesProvider).value ?? const [];
  return all.where((e) => _belongsToJournal(e.journalId, journalId)).toList();
});

final budgetPlannedItemsForProvider =
    Provider.family<List<BudgetPlannedItemEntity>, String>((ref, journalId) {
  final all = ref.watch(budgetPlannedItemsProvider).value ?? const [];
  return all.where((p) => _belongsToJournal(p.journalId, journalId)).toList();
});

final budgetSummaryForProvider =
    Provider.family<BudgetSummary, String>((ref, journalId) {
  final settings = ref.watch(budgetSettingsForProvider(journalId)).value;
  final accounts = ref.watch(budgetAccountsForProvider(journalId));
  final entries = ref.watch(budgetEntriesForProvider(journalId));
  final planned = ref.watch(budgetPlannedItemsForProvider(journalId));
  return BudgetSummary.compute(
    settings: settings,
    accounts: accounts,
    entries: entries,
    plannedItems: planned,
  );
});

class BudgetAccountSummary {
  final BudgetAccountEntity account;
  final int balanceMinor;
  final int totalInMinor;
  final int totalOutMinor;
  final int totalAdjustmentMinor;

  const BudgetAccountSummary({
    required this.account,
    required this.balanceMinor,
    required this.totalInMinor,
    required this.totalOutMinor,
    required this.totalAdjustmentMinor,
  });
}

class BudgetSummary {
  final int startingBalanceMinor;
  final int totalInMinor;
  final int totalOutMinor;
  final int totalAdjustmentMinor;
  final int balanceMinor;
  final int upcomingOutMinor;
  final int freeToSpendMinor;
  final DateTime windowEnd;
  final String windowLabel;
  final String currencyCode;
  final String currencySymbol;
  final List<BudgetPlannedItemEntity> upcomingInWindow;
  final List<BudgetPlannedItemEntity> overdueItems;
  final List<BudgetAccountSummary> accountSummaries;
  final Map<String, int> totalsByKind;

  const BudgetSummary({
    required this.startingBalanceMinor,
    required this.totalInMinor,
    required this.totalOutMinor,
    required this.totalAdjustmentMinor,
    required this.balanceMinor,
    required this.upcomingOutMinor,
    required this.freeToSpendMinor,
    required this.windowEnd,
    required this.windowLabel,
    required this.currencyCode,
    required this.currencySymbol,
    required this.upcomingInWindow,
    required this.overdueItems,
    required this.accountSummaries,
    required this.totalsByKind,
  });

  BudgetAccountSummary? summaryForAccount(String accountId) {
    for (final s in accountSummaries) {
      if (s.account.id == accountId) return s;
    }
    return null;
  }

  static BudgetSummary compute({
    required BudgetSettingsEntity? settings,
    List<BudgetAccountEntity> accounts = const [],
    required List<BudgetEntryEntity> entries,
    required List<BudgetPlannedItemEntity> plannedItems,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final code = settings?.currencyCode ?? BudgetConstants.defaultCurrencyCode;
    final symbol =
        settings?.currencySymbol ?? BudgetConstants.defaultCurrencySymbol;

    final accountById = {for (final a in accounts) a.id: a};
    final perAccountIn = <String, int>{for (final a in accounts) a.id: 0};
    final perAccountOut = <String, int>{for (final a in accounts) a.id: 0};
    final perAccountAdj = <String, int>{for (final a in accounts) a.id: 0};

    var globalIn = 0;
    var globalOut = 0;
    var globalAdj = 0;

    for (final e in entries) {
      final acctId =
          (e.accountId != null && accountById.containsKey(e.accountId))
              ? e.accountId!
              : (accountById.containsKey(BudgetConstants.defaultAccountId)
                  ? BudgetConstants.defaultAccountId
                  : (accounts.isNotEmpty ? accounts.first.id : ''));

      final acct = accountById[acctId];
      final included = acct?.includeInTotal ?? true;

      if (e.type == 'income') {
        if (acctId.isNotEmpty) {
          perAccountIn[acctId] = (perAccountIn[acctId] ?? 0) + e.amountMinor;
        }
        if (included) globalIn += e.amountMinor;
      } else if (e.type == 'expense') {
        if (acctId.isNotEmpty) {
          perAccountOut[acctId] = (perAccountOut[acctId] ?? 0) + e.amountMinor;
        }
        if (included) globalOut += e.amountMinor;
      } else if (e.type == 'adjustment') {
        if (acctId.isNotEmpty) {
          perAccountAdj[acctId] = (perAccountAdj[acctId] ?? 0) + e.amountMinor;
        }
        if (included) globalAdj += e.amountMinor;
      }
    }

    final accountSummaries = <BudgetAccountSummary>[];
    final totalsByKind = <String, int>{};
    var startingSum = 0;

    if (accounts.isEmpty) {
      startingSum = settings?.startingBalanceMinor ?? 0;
    } else {
      for (final acct in accounts) {
        final inc = perAccountIn[acct.id] ?? 0;
        final out = perAccountOut[acct.id] ?? 0;
        final adj = perAccountAdj[acct.id] ?? 0;
        final bal = acct.startingBalanceMinor + inc - out + adj;
        accountSummaries.add(
          BudgetAccountSummary(
            account: acct,
            balanceMinor: bal,
            totalInMinor: inc,
            totalOutMinor: out,
            totalAdjustmentMinor: adj,
          ),
        );
        if (acct.includeInTotal) {
          startingSum += acct.startingBalanceMinor;
          totalsByKind[acct.kind] = (totalsByKind[acct.kind] ?? 0) + bal;
        }
      }
    }

    final balance = startingSum + globalIn - globalOut + globalAdj;

    // Determine window end for "Free to spend"
    final nextIncome = settings?.nextIncomeDate;
    final fallback = settings?.fallbackWindow ?? 'week';
    late final DateTime windowEnd;
    late final String windowLabel;

    if (nextIncome != null && nextIncome.isAfter(todayStart)) {
      windowEnd = DateTime(
        nextIncome.year,
        nextIncome.month,
        nextIncome.day,
        23,
        59,
        59,
      );
      windowLabel = 'before payday (${_shortDate(nextIncome)})';
    } else if (fallback == 'month') {
      final lastDay = DateTime(now.year, now.month + 1, 0);
      windowEnd = DateTime(lastDay.year, lastDay.month, lastDay.day, 23, 59, 59);
      windowLabel = 'this month';
    } else if (fallback == 'next7days') {
      final end = todayStart.add(const Duration(days: 7));
      windowEnd = DateTime(end.year, end.month, end.day, 23, 59, 59);
      windowLabel = 'next 7 days';
    } else {
      final daysUntilSunday = 7 - now.weekday;
      final end = todayStart.add(Duration(days: daysUntilSunday));
      windowEnd = DateTime(end.year, end.month, end.day, 23, 59, 59);
      windowLabel = 'this week';
    }

    final upcomingInWindow = <BudgetPlannedItemEntity>[];
    final overdueItems = <BudgetPlannedItemEntity>[];
    var upcomingOut = 0;

    for (final item in plannedItems) {
      if (item.isPaid) continue;
      if (item.type != 'expense') continue;

      final due = item.dueDate;
      if (due != null && due.isBefore(todayStart)) {
        overdueItems.add(item);
        upcomingInWindow.add(item);
        upcomingOut += item.amountMinor;
      } else if (due == null || !due.isAfter(windowEnd)) {
        upcomingInWindow.add(item);
        upcomingOut += item.amountMinor;
      }
    }

    return BudgetSummary(
      startingBalanceMinor: startingSum,
      totalInMinor: globalIn,
      totalOutMinor: globalOut,
      totalAdjustmentMinor: globalAdj,
      balanceMinor: balance,
      upcomingOutMinor: upcomingOut,
      freeToSpendMinor: balance - upcomingOut,
      windowEnd: windowEnd,
      windowLabel: windowLabel,
      currencyCode: code,
      currencySymbol: symbol,
      upcomingInWindow: upcomingInWindow,
      overdueItems: overdueItems,
      accountSummaries: accountSummaries,
      totalsByKind: totalsByKind,
    );
  }

  static String _shortDate(DateTime d) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]}';
  }
}

class BudgetPaidUndoToken {
  final String entryId;
  final BudgetPlannedItemEntity previousItem;
  final TaskEntity? previousTask;

  const BudgetPaidUndoToken({
    required this.entryId,
    required this.previousItem,
    this.previousTask,
  });
}

class BudgetRepository {
  final Ref ref;
  static const _uuid = Uuid();

  BudgetRepository(this.ref);

  Future<void> ensureSeeded() async {
    final boardDao = ref.read(boardDaoProvider);
    final pinDao = ref.read(pinDaoProvider);
    final budgetDao = ref.read(budgetDaoProvider);
    final now = DateTime.now();

    final existingBoard = await boardDao.getBoard(BudgetConstants.boardId);
    if (existingBoard == null) {
      await boardDao.insertBoard(
        BoardsCompanion.insert(
          id: BudgetConstants.boardId,
          title: BudgetConstants.boardTitle,
          defaultViewMode: const Value('list'),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
    }

    final existingPin = await pinDao.getPin(BudgetConstants.pinId);
    if (existingPin == null) {
      await pinDao.insertPin(
        PinsCompanion.insert(
          id: BudgetConstants.pinId,
          boardId: const Value(BudgetConstants.boardId),
          type: BudgetConstants.pinType,
          tags: const Value('Journal,Budget'),
          isLocked: const Value(false),
          content: Value(
            jsonEncode({
              'blocks': [
                {
                  'id': 'budget_journal_heading',
                  'type': 'heading',
                  'text': 'Budget Journal',
                  'marks': [],
                  'indentLevel': 0,
                  'checked': false,
                },
              ],
            }),
          ),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
    }

    var settings = await budgetDao.getSettings(BudgetConstants.settingsId);
    if (settings == null) {
      await budgetDao.upsertSettings(
        BudgetSettingsCompanion.insert(
          id: BudgetConstants.settingsId,
          currencyCode: const Value(BudgetConstants.defaultCurrencyCode),
          currencySymbol: const Value(BudgetConstants.defaultCurrencySymbol),
          startingBalanceMinor: const Value(0),
          fallbackWindow: const Value('week'),
          modifiedAt: Value(now),
        ),
      );
      settings = await budgetDao.getSettings(BudgetConstants.settingsId);
    }

    // Ensure at least one default account exists (migrates legacy starting balance).
    final existingDefault =
        await budgetDao.getAccount(BudgetConstants.defaultAccountId);
    final allAccounts = await budgetDao.getAllAccounts();
    if (existingDefault == null && allAccounts.isEmpty) {
      await budgetDao.insertAccount(
        BudgetAccountsCompanion.insert(
          id: BudgetConstants.defaultAccountId,
          name: BudgetConstants.defaultAccountName,
          kind: const Value('bank'),
          startingBalanceMinor: Value(settings?.startingBalanceMinor ?? 0),
          includeInTotal: const Value(true),
          createdAt: Value(now),
          modifiedAt: Value(now),
        ),
      );
    }
  }

  // ── Multi-Journal Creation & Rename ──────────────────────────────────────

  /// Creates a new Budget Journal note (can live in any folder and be renamed).
  Future<String> createBudgetJournal({
    required String title,
    String? folder,
    String currencyCode = BudgetConstants.defaultCurrencyCode,
    String currencySymbol = BudgetConstants.defaultCurrencySymbol,
    int startingBalanceMinor = 0,
  }) async {
    await ensureSeeded();
    final pinDao = ref.read(pinDaoProvider);
    final budgetDao = ref.read(budgetDaoProvider);
    final now = DateTime.now();
    final pinId = 'budget_${_uuid.v4()}';
    final acctId = 'acct_${_uuid.v4()}';
    final cleanTitle = title.trim().isEmpty ? 'Budget Journal' : title.trim();

    await pinDao.insertPin(
      PinsCompanion.insert(
        id: pinId,
        boardId: const Value(BudgetConstants.boardId),
        type: BudgetConstants.pinType,
        folder: Value(folder?.trim().isEmpty == true ? null : folder?.trim()),
        tags: const Value('Journal,Budget'),
        isLocked: const Value(false),
        content: Value(
          jsonEncode({
            'blocks': [
              {
                'id': 'heading_$pinId',
                'type': 'heading',
                'text': cleanTitle,
                'marks': [],
                'indentLevel': 0,
                'checked': false,
              },
            ],
          }),
        ),
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );

    await budgetDao.upsertSettings(
      BudgetSettingsCompanion.insert(
        id: _settingsIdForJournal(pinId),
        currencyCode: Value(currencyCode),
        currencySymbol: Value(currencySymbol),
        startingBalanceMinor: Value(startingBalanceMinor),
        fallbackWindow: const Value('week'),
        modifiedAt: Value(now),
      ),
    );

    await budgetDao.insertAccount(
      BudgetAccountsCompanion.insert(
        id: acctId,
        journalId: Value(pinId),
        name: BudgetConstants.defaultAccountName,
        kind: const Value('bank'),
        startingBalanceMinor: Value(startingBalanceMinor),
        includeInTotal: const Value(true),
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );

    return pinId;
  }

  /// Renames a Budget Journal note by updating its heading block.
  Future<void> renameBudgetJournal(String journalId, String newTitle) async {
    final clean = newTitle.trim();
    if (clean.isEmpty) return;
    final pinDao = ref.read(pinDaoProvider);
    final pin = await pinDao.getPin(journalId);
    if (pin == null) return;

    await pinDao.updatePin(
      pin.copyWith(
        content: Value(
          jsonEncode({
            'blocks': [
              {
                'id': 'heading_$journalId',
                'type': 'heading',
                'text': clean,
                'marks': [],
                'indentLevel': 0,
                'checked': false,
              },
            ],
          }),
        ),
        modifiedAt: DateTime.now(),
      ),
    );
  }

  // ── Settings & Balance Adjustments ───────────────────────────────────────

  Future<void> updateSettings({
    String? journalId,
    int? startingBalanceMinor,
    DateTime? nextIncomeDate,
    bool clearNextIncomeDate = false,
    String? fallbackWindow,
    String? currencyCode,
    String? currencySymbol,
  }) async {
    await ensureSeeded();
    final dao = ref.read(budgetDaoProvider);
    final targetJournalId = journalId ?? BudgetConstants.pinId;
    final settingsId = _settingsIdForJournal(targetJournalId);
    final current = await dao.getSettings(settingsId);
    final now = DateTime.now();

    await dao.upsertSettings(
      BudgetSettingsCompanion(
        id: Value(settingsId),
        currencyCode: Value(
          currencyCode ??
              current?.currencyCode ??
              BudgetConstants.defaultCurrencyCode,
        ),
        currencySymbol: Value(
          currencySymbol ??
              current?.currencySymbol ??
              BudgetConstants.defaultCurrencySymbol,
        ),
        startingBalanceMinor: Value(
          startingBalanceMinor ?? current?.startingBalanceMinor ?? 0,
        ),
        nextIncomeDate: Value(
          clearNextIncomeDate
              ? null
              : (nextIncomeDate ?? current?.nextIncomeDate),
        ),
        fallbackWindow: Value(
          fallbackWindow ?? current?.fallbackWindow ?? 'week',
        ),
        modifiedAt: Value(now),
      ),
    );

    // Keep this journal's primary account starting balance aligned with setup.
    if (startingBalanceMinor != null) {
      if (targetJournalId == BudgetConstants.pinId) {
        final defaultAcct =
            await dao.getAccount(BudgetConstants.defaultAccountId);
        if (defaultAcct != null) {
          await dao.updateAccount(
            defaultAcct.copyWith(
              startingBalanceMinor: startingBalanceMinor,
              modifiedAt: now,
            ),
          );
        }
      } else {
        final allAccounts = await dao.getAllAccounts();
        final journalAccounts = allAccounts
            .where((a) => _belongsToJournal(a.journalId, targetJournalId))
            .toList();
        if (journalAccounts.isNotEmpty) {
          final primaryAcct = journalAccounts.first;
          await dao.updateAccount(
            primaryAcct.copyWith(
              startingBalanceMinor: startingBalanceMinor,
              modifiedAt: now,
            ),
          );
        } else {
          await dao.insertAccount(
            BudgetAccountsCompanion.insert(
              id: 'acct_${_uuid.v4()}',
              journalId: Value(targetJournalId),
              name: BudgetConstants.defaultAccountName,
              kind: const Value('bank'),
              startingBalanceMinor: Value(startingBalanceMinor),
              includeInTotal: const Value(true),
              createdAt: Value(now),
              modifiedAt: Value(now),
            ),
          );
        }
      }
    }
  }

  Future<BudgetEntryEntity?> adjustBalance(
    int actualBalanceMinor, {
    String? journalId,
    String? accountId,
  }) async {
    await ensureSeeded();
    final targetJournalId = journalId ?? BudgetConstants.pinId;
    final summary = ref.read(budgetSummaryForProvider(targetJournalId));
    final fallbackAcct = summary.accountSummaries.isNotEmpty
        ? summary.accountSummaries.first.account.id
        : BudgetConstants.defaultAccountId;
    final targetAcctId = accountId ?? fallbackAcct;

    final int currentBal;
    if (accountId != null) {
      currentBal = summary.summaryForAccount(accountId)?.balanceMinor ?? 0;
    } else {
      currentBal = summary.balanceMinor;
    }

    final delta = actualBalanceMinor - currentBal;
    if (delta == 0) return null;

    final now = DateTime.now();
    final id = _uuid.v4();
    await ref.read(budgetDaoProvider).insertEntry(
          BudgetEntriesCompanion.insert(
            id: id,
            journalId: Value(targetJournalId),
            accountId: Value(targetAcctId),
            type: 'adjustment',
            amountMinor: delta,
            category: const Value('Adjustment'),
            note: const Value('Balance adjusted'),
            occurredAt: now,
            createdAt: Value(now),
            modifiedAt: Value(now),
          ),
        );
    return ref.read(budgetDaoProvider).getEntry(id);
  }

  // ── Accounts ─────────────────────────────────────────────────────────────

  Future<BudgetAccountEntity?> addAccount({
    String? journalId,
    required String name,
    String kind = 'bank',
    int startingBalanceMinor = 0,
    bool includeInTotal = true,
    int? colorValue,
  }) async {
    await ensureSeeded();
    final now = DateTime.now();
    final id = _uuid.v4();
    await ref.read(budgetDaoProvider).insertAccount(
          BudgetAccountsCompanion.insert(
            id: id,
            journalId: Value(journalId ?? BudgetConstants.pinId),
            name: name.trim(),
            kind: Value(kind.toLowerCase()),
            startingBalanceMinor: Value(startingBalanceMinor),
            includeInTotal: Value(includeInTotal),
            colorValue: Value(colorValue),
            createdAt: Value(now),
            modifiedAt: Value(now),
          ),
        );
    return ref.read(budgetDaoProvider).getAccount(id);
  }

  Future<void> updateAccount(BudgetAccountEntity account) async {
    await ref.read(budgetDaoProvider).updateAccount(
          account.copyWith(modifiedAt: DateTime.now()),
        );
  }

  Future<void> deleteAccount(String id) async {
    if (id == BudgetConstants.defaultAccountId) return;
    await ref.read(budgetDaoProvider).deleteAccount(id);
  }

  Future<void> transferBetweenAccounts({
    required String fromAccountId,
    required String toAccountId,
    required int amountMinor,
    String? note,
  }) async {
    if (fromAccountId == toAccountId || amountMinor <= 0) return;
    await ensureSeeded();
    final dao = ref.read(budgetDaoProvider);
    final fromAcct = await dao.getAccount(fromAccountId);
    final toAcct = await dao.getAccount(toAccountId);
    final now = DateTime.now();

    final baseNote = (note != null && note.trim().isNotEmpty)
        ? ' · ${note.trim()}'
        : '';

    await dao.insertEntry(
      BudgetEntriesCompanion.insert(
        id: _uuid.v4(),
        accountId: Value(fromAccountId),
        type: 'expense',
        amountMinor: amountMinor,
        category: const Value('Transfer'),
        tags: const Value('Transfer'),
        note: Value('To ${toAcct?.name ?? 'account'}$baseNote'),
        occurredAt: now,
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );
    await dao.insertEntry(
      BudgetEntriesCompanion.insert(
        id: _uuid.v4(),
        accountId: Value(toAccountId),
        type: 'income',
        amountMinor: amountMinor,
        category: const Value('Transfer'),
        tags: const Value('Transfer'),
        note: Value('From ${fromAcct?.name ?? 'account'}$baseNote'),
        occurredAt: now,
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );
  }

  // ── Journal Entries ──────────────────────────────────────────────────────

  Future<BudgetEntryEntity?> addEntry({
    String? journalId,
    required String type,
    required int amountMinor,
    required String category,
    String? accountId,
    String? tags,
    String? note,
    DateTime? occurredAt,
    String? plannedItemId,
  }) async {
    await ensureSeeded();
    final now = DateTime.now();
    final id = _uuid.v4();
    await ref.read(budgetDaoProvider).insertEntry(
          BudgetEntriesCompanion.insert(
            id: id,
            journalId: Value(journalId ?? BudgetConstants.pinId),
            accountId: Value(accountId ?? BudgetConstants.defaultAccountId),
            type: type,
            amountMinor: amountMinor,
            category: Value(category),
            tags: Value(tags?.trim().isEmpty == true ? null : tags?.trim()),
            note: Value(note?.trim().isEmpty == true ? null : note?.trim()),
            occurredAt: occurredAt ?? now,
            plannedItemId: Value(plannedItemId),
            createdAt: Value(now),
            modifiedAt: Value(now),
          ),
        );
    return ref.read(budgetDaoProvider).getEntry(id);
  }

  Future<void> updateEntry(BudgetEntryEntity entry) async {
    await ref.read(budgetDaoProvider).updateEntry(
          entry.copyWith(modifiedAt: DateTime.now()),
        );
  }

  Future<void> deleteEntry(String id) async {
    await ref.read(budgetDaoProvider).deleteEntry(id);
  }

  Future<void> restoreEntry(BudgetEntryEntity entry) async {
    await ref.read(budgetDaoProvider).insertEntry(entry);
  }

  // ── Planned / Recurring Spendings ────────────────────────────────────────

  Future<BudgetPlannedItemEntity?> addPlannedItem({
    String? journalId,
    required String title,
    required int amountMinor,
    required String category,
    String type = 'expense',
    String? accountId,
    String? tags,
    DateTime? dueDate,
    String? recurrenceRule,
    String? note,
  }) async {
    await ensureSeeded();
    final targetJournalId = journalId ?? BudgetConstants.pinId;
    final taskDao = ref.read(taskDaoProvider);
    final budgetDao = ref.read(budgetDaoProvider);
    final settings = await budgetDao.getSettings(_settingsIdForJournal(targetJournalId));
    final symbol =
        settings?.currencySymbol ?? BudgetConstants.defaultCurrencySymbol;

    final now = DateTime.now();
    final taskId = _uuid.v4();
    final plannedId = _uuid.v4();
    final normalizedRule = (recurrenceRule == null ||
            recurrenceRule.isEmpty ||
            recurrenceRule == 'none')
        ? null
        : recurrenceRule;

    final formattedAmt = BudgetConstants.formatMinor(amountMinor, symbol: symbol);
    final taskNotes = [
      '$formattedAmt · $category',
      if (note != null && note.trim().isNotEmpty) note.trim(),
    ].join('\n');

    await taskDao.insertTask(
      TasksCompanion.insert(
        id: taskId,
        pinId: Value(targetJournalId),
        boardId: const Value(BudgetConstants.boardId),
        title: title.trim(),
        notes: Value(taskNotes),
        dueDate: Value(dueDate),
        status: const Value('todo'),
        recurrenceRule: Value(normalizedRule),
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );

    await budgetDao.insertPlannedItem(
      BudgetPlannedItemsCompanion.insert(
        id: plannedId,
        journalId: Value(targetJournalId),
        taskId: Value(taskId),
        accountId: Value(accountId ?? BudgetConstants.defaultAccountId),
        title: title.trim(),
        type: Value(type),
        amountMinor: amountMinor,
        category: Value(category),
        tags: Value(tags?.trim().isEmpty == true ? null : tags?.trim()),
        dueDate: Value(dueDate),
        recurrenceRule: Value(normalizedRule),
        isPaid: const Value(false),
        note: Value(note?.trim().isEmpty == true ? null : note?.trim()),
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );

    return budgetDao.getPlannedItem(plannedId);
  }

  Future<BudgetPaidUndoToken> markPlannedItemPaid(
    BudgetPlannedItemEntity item, {
    int? actualAmountMinor,
  }) async {
    final budgetDao = ref.read(budgetDaoProvider);
    final taskDao = ref.read(taskDaoProvider);
    final now = DateTime.now();

    final previousTask =
        item.taskId != null ? await taskDao.getTask(item.taskId!) : null;

    final entryId = _uuid.v4();
    final amountToLog = actualAmountMinor ?? item.amountMinor;
    await budgetDao.insertEntry(
      BudgetEntriesCompanion.insert(
        id: entryId,
        journalId: Value(item.journalId ?? BudgetConstants.pinId),
        accountId: Value(item.accountId ?? BudgetConstants.defaultAccountId),
        type: item.type,
        amountMinor: amountToLog,
        category: Value(item.category),
        tags: Value(item.tags),
        note: Value(item.title),
        occurredAt: now,
        plannedItemId: Value(item.id),
        createdAt: Value(now),
        modifiedAt: Value(now),
      ),
    );

    final isRecurring =
        item.recurrenceRule != null && item.recurrenceRule!.isNotEmpty;

    if (isRecurring) {
      final baseDate = item.dueDate ?? now;
      final nextDue = BudgetConstants.advanceByRecurrence(
        baseDate,
        item.recurrenceRule!,
      );
      await budgetDao.updatePlannedItem(
        item.copyWith(dueDate: Value(nextDue), modifiedAt: now),
      );
      if (previousTask != null) {
        await taskDao.updateTask(
          previousTask.copyWith(
            dueDate: Value(nextDue),
            status: 'todo',
            modifiedAt: now,
          ),
        );
      }
    } else {
      await budgetDao.updatePlannedItem(
        item.copyWith(isPaid: true, modifiedAt: now),
      );
      if (previousTask != null) {
        await taskDao.updateTask(
          previousTask.copyWith(status: 'done', modifiedAt: now),
        );
      }
    }

    return BudgetPaidUndoToken(
      entryId: entryId,
      previousItem: item,
      previousTask: previousTask,
    );
  }

  Future<void> undoMarkPaid(BudgetPaidUndoToken token) async {
    final budgetDao = ref.read(budgetDaoProvider);
    final taskDao = ref.read(taskDaoProvider);
    await budgetDao.deleteEntry(token.entryId);
    await budgetDao.updatePlannedItem(token.previousItem);
    if (token.previousTask != null) {
      await taskDao.updateTask(token.previousTask!);
    }
  }

  Future<void> deletePlannedItem(BudgetPlannedItemEntity item) async {
    await ref.read(budgetDaoProvider).deletePlannedItem(item.id);
    if (item.taskId != null) {
      await ref.read(taskDaoProvider).deleteTask(item.taskId!);
    }
  }
}
