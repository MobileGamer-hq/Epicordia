import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:remixicon/remixicon.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../data/database/database.dart';
import '../../data/providers.dart';
import '../../data/repository/budget_repository.dart';
import '../../domain/budget/budget_constants.dart';
import '../../domain/models/note_model.dart';
import '../widgets/budget/animated_rolling_amount.dart';
import '../widgets/budget/budget_accounts_sheet.dart';
import '../widgets/budget/budget_quick_add_sheet.dart';
import 'budget_journal_setup_screen.dart';

const Color _kIncomeGreen = Color(0xFF3E9C78);
const Color _kExpenseRed = Color(0xFFC96A6A);

class BudgetJournalScreen extends ConsumerStatefulWidget {
  final String journalId;

  const BudgetJournalScreen({
    super.key,
    this.journalId = BudgetConstants.pinId,
  });

  @override
  ConsumerState<BudgetJournalScreen> createState() =>
      _BudgetJournalScreenState();
}

class _BudgetJournalScreenState extends ConsumerState<BudgetJournalScreen> {
  final Set<String> _completingIds = {};
  String? _selectedAccountId; // null = All included accounts summed up
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String _journalTitle = 'Budget Journal';

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  void _shiftMonth(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.year,
        _selectedMonth.month + delta,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    await ref.read(budgetRepositoryProvider).ensureSeeded();
    final pin = await ref.read(pinDaoProvider).getPin(widget.journalId);
    if (pin != null && mounted) {
      final blocks = NoteDocument.decodeBlocks(pin.content ?? '');
      if (blocks.isNotEmpty && blocks.first.text.trim().isNotEmpty) {
        setState(() => _journalTitle = blocks.first.text.trim());
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getBool(
            '${BudgetConstants.setupCompletePrefKey}_${widget.journalId}') ??
        (widget.journalId == BudgetConstants.pinId
            ? (prefs.getBool(BudgetConstants.setupCompletePrefKey) ?? false)
            : false);
    if (!done && mounted) {
      final settings =
          ref.read(budgetSettingsForProvider(widget.journalId)).value;
      await BudgetJournalSetupScreen.show(
        context,
        journalId: widget.journalId,
        initialSettings: settings,
        isFirstTime: true,
      );
    }
  }

  Future<void> _showRenameDialog() async {
    final controller = TextEditingController(text: _journalTitle);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename journal'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'e.g. 2026 Budget, May Budget...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    Future.delayed(const Duration(milliseconds: 350), controller.dispose);
    if (saved != null && saved.isNotEmpty) {
      await ref
          .read(budgetRepositoryProvider)
          .renameBudgetJournal(widget.journalId, saved);
      if (mounted) setState(() => _journalTitle = saved);
    }
  }

  Future<void> _tickPlannedItem(BudgetPlannedItemEntity item) async {
    if (_completingIds.contains(item.id)) return;
    HapticFeedback.lightImpact();

    setState(() => _completingIds.add(item.id));
    await Future.delayed(const Duration(milliseconds: 340));
    if (!mounted) return;

    final repo = ref.read(budgetRepositoryProvider);
    final token = await repo.markPlannedItemPaid(item);

    if (mounted) {
      setState(() => _completingIds.remove(item.id));
      _showUndoSnackBar(
        message: 'Logged ${item.title}',
        onUndo: () => repo.undoMarkPaid(token),
      );
    }
  }

  Future<void> _showEntryMenu(
    BudgetEntryEntity entry,
    String sym,
    String? accountName,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final cat = BudgetConstants.categoryFor(entry.category, type: entry.type);
    final isIncome = entry.type == 'income';
    final isAdjustment = entry.type == 'adjustment';
    final displayMinor =
        entry.type == 'expense' ? -entry.amountMinor : entry.amountMinor;
    final amountColor = isIncome || (isAdjustment && displayMinor > 0)
        ? _kIncomeGreen
        : (entry.type == 'expense' || (isAdjustment && displayMinor < 0)
            ? _kExpenseRed
            : textSecondary);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: cat.color.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(cat.icon, size: 19, color: cat.color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (entry.note != null && entry.note!.isNotEmpty)
                              ? entry.note!
                              : entry.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          [
                            entry.category,
                            ?accountName,
                            _shortDate(entry.occurredAt),
                          ].join(' · '),
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    BudgetConstants.formatMinor(
                      displayMinor,
                      symbol: sym,
                      showPlus: isIncome || isAdjustment,
                    ),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: amountColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (!isAdjustment)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(Remix.edit_line, size: 20, color: textPrimary),
                title: Text(
                  'Edit entry',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  BudgetQuickAddSheet.show(
                    context,
                    journalId: widget.journalId,
                    entryToEdit: entry,
                    currencySymbol: sym,
                  );
                },
              ),
            if (!isAdjustment)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(Remix.file_copy_line, size: 20, color: textPrimary),
                title: Text(
                  'Duplicate for today',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  HapticFeedback.lightImpact();
                  final created =
                      await ref.read(budgetRepositoryProvider).addEntry(
                            type: entry.type,
                            amountMinor: entry.amountMinor,
                            category: entry.category,
                            accountId: entry.accountId,
                            tags: entry.tags,
                            note: entry.note,
                          );
                  if (created != null && mounted) {
                    _showUndoSnackBar(
                      message: 'Entry duplicated',
                      onUndo: () => ref
                          .read(budgetRepositoryProvider)
                          .deleteEntry(created.id),
                    );
                  }
                },
              ),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(
                Remix.delete_bin_6_line,
                size: 20,
                color: _kExpenseRed,
              ),
              title: const Text(
                'Delete entry',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: _kExpenseRed,
                ),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _deleteEntry(entry);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPlannedMenu(BudgetPlannedItemEntity item, String sym) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '-${BudgetConstants.formatMinor(item.amountMinor, symbol: sym)}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _kExpenseRed,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(
                Remix.checkbox_circle_line,
                size: 20,
                color: _kIncomeGreen,
              ),
              title: Text(
                'Mark as paid',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: textPrimary,
                ),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _tickPlannedItem(item);
              },
            ),
            if (item.taskId != null)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(Remix.task_line, size: 20, color: textPrimary),
                title: Text(
                  'Open linked task',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/task/${item.taskId}');
                },
              ),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              leading: const Icon(
                Remix.delete_bin_6_line,
                size: 20,
                color: _kExpenseRed,
              ),
              title: const Text(
                'Delete planned item',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: _kExpenseRed,
                ),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                await ref
                    .read(budgetRepositoryProvider)
                    .deletePlannedItem(item);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteEntry(BudgetEntryEntity entry) async {
    HapticFeedback.mediumImpact();
    final repo = ref.read(budgetRepositoryProvider);
    await repo.deleteEntry(entry.id);
    if (!mounted) return;
    _showUndoSnackBar(
      message: 'Entry removed',
      onUndo: () => repo.restoreEntry(entry),
    );
  }

  void _showUndoSnackBar({
    required String message,
    required VoidCallback onUndo,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isDark ? EpicordiaColors.surfaceCardDark : const Color(0xFF1F232B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        duration: const Duration(seconds: 4),
        content: Text(
          message,
          style: const TextStyle(color: Colors.white, fontSize: 13.5),
        ),
        action: SnackBarAction(
          label: 'Undo',
          textColor: isDark ? primary : const Color(0xFF93B4FF),
          onPressed: onUndo,
        ),
      ),
    );
  }

  Future<void> _showAdjustBalanceDialog(BudgetSummary summary) async {
    final controller = TextEditingController(
      text: (summary.balanceMinor / 100).toStringAsFixed(
        summary.balanceMinor % 100 == 0 ? 0 : 2,
      ),
    );
    final primary = Theme.of(context).colorScheme.primary;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Adjust actual balance'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter what you actually have right now. We’ll add a quiet adjustment entry so your journal stays accurate.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                prefixText: '${summary.currencySymbol} ',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: primary, width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Update'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final raw = controller.text.trim();
      final int? targetMinor = (raw == '0' || raw == '0.0' || raw == '0.00')
          ? 0
          : BudgetConstants.parseToMinor(raw);
      if (targetMinor != null) {
                        await ref.read(budgetRepositoryProvider).adjustBalance(
                              targetMinor,
                              journalId: widget.journalId,
                              accountId: _selectedAccountId,
                            );
      }
    }
    Future.delayed(const Duration(milliseconds: 350), controller.dispose);
  }

  void _showAnalysisSheet(
    List<BudgetEntryEntity> monthEntries,
    BudgetSummary summary,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFECEEF2);
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary =
        isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final sym = summary.currencySymbol;

    var totalIn = 0;
    var totalOut = 0;
    final byCategory = <String, int>{};
    for (final e in monthEntries) {
      if (e.type == 'income') {
        totalIn += e.amountMinor;
      } else if (e.type == 'expense') {
        totalOut += e.amountMinor;
        byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amountMinor;
      }
    }
    final net = totalIn - totalOut;
    final sortedCats = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          minHeight: MediaQuery.of(ctx).size.height * 0.5,
          maxHeight: MediaQuery.of(ctx).size.height * 0.82,
        ),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: textTertiary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '${_monthNames[_selectedMonth.month - 1]} ${_selectedMonth.year}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: textPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Net flow: ${BudgetConstants.formatMinor(net, symbol: sym, showPlus: true)}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: net >= 0 ? _kIncomeGreen : _kExpenseRed,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 18),
            Divider(height: 1, color: dividerColor),
            const SizedBox(height: 16),
            Flexible(
              child: sortedCats.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          'No spending logged in ${_monthNames[_selectedMonth.month - 1]} yet.',
                          style: TextStyle(fontSize: 13.5, color: textSecondary),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: sortedCats.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 14),
                      itemBuilder: (_, i) {
                        final item = sortedCats[i];
                        final cat = BudgetConstants.categoryFor(item.key);
                        final share = totalOut > 0 ? item.value / totalOut : 0.0;
                        final pct = (share * 100).round();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(cat.icon, size: 16, color: cat.color),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    item.key,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '$pct%  ·  ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: textTertiary,
                                  ),
                                ),
                                Text(
                                  BudgetConstants.formatMinor(
                                    item.value,
                                    symbol: sym,
                                  ),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                height: 6,
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : const Color(0xFFF0F2F5),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: share.clamp(0.03, 1.0),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: cat.color.withValues(alpha: 0.85),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _showInfoSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final primary = Theme.of(context).colorScheme.primary;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'How Budget Journal works',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            _InfoItem(
              icon: Remix.wallet_3_line,
              color: primary,
              title: 'Balance',
              description:
                  'Your starting balance plus money in minus money out. Tap it anytime to adjust to your real cash.',
            ),
            const SizedBox(height: 12),
            const _InfoItem(
              icon: Remix.shield_check_line,
              color: _kIncomeGreen,
              title: 'Free to spend',
              description:
                  'Your balance minus upcoming planned or recurring bills due in your current window (before payday, this week, or this month).',
            ),
            const SizedBox(height: 12),
            const _InfoItem(
              icon: Remix.repeat_2_line,
              color: Color(0xFFF59E0B),
              title: 'Coming up',
              description:
                  'One-off and recurring spendings also live as normal tasks on your Budget Journal board. They only reduce your Balance once ticked paid.',
            ),
            const SizedBox(height: 12),
            const _InfoItem(
              icon: Remix.book_open_line,
              color: Color(0xFF8B5CF6),
              title: 'Journal',
              description:
                  'Every entry grouped by day. Green is money in, red is money out. Tap to edit, swipe left to delete with undo.',
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(
                  'Got it',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFreeToSpendBreakdown(BudgetSummary summary) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final sym = summary.currencySymbol;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Free to spend (${summary.windowLabel})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            _BreakdownRow(
              label: 'Current balance',
              value:
                  BudgetConstants.formatMinor(summary.balanceMinor, symbol: sym),
              color: textPrimary,
            ),
            const SizedBox(height: 8),
            _BreakdownRow(
              label: 'Planned & due (${summary.upcomingInWindow.length})',
              value: summary.upcomingOutMinor > 0
                  ? '-${BudgetConstants.formatMinor(summary.upcomingOutMinor, symbol: sym)}'
                  : BudgetConstants.formatMinor(0, symbol: sym),
              color: summary.upcomingOutMinor > 0 ? _kExpenseRed : textSecondary,
            ),
            const Divider(height: 24),
            _BreakdownRow(
              label: 'Free to spend',
              value: BudgetConstants.formatMinor(
                summary.freeToSpendMinor,
                symbol: sym,
              ),
              color: summary.freeToSpendMinor < 0
                  ? _kExpenseRed
                  : _kIncomeGreen,
              bold: true,
            ),
          ],
        ),
      ),
    );
  }

  Map<String, List<BudgetEntryEntity>> _groupByDay(
    List<BudgetEntryEntity> entries,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    final grouped = <String, List<BudgetEntryEntity>>{};
    for (final e in entries) {
      final d = DateTime(e.occurredAt.year, e.occurredAt.month, e.occurredAt.day);
      final String label;
      if (d == today) {
        label = 'Today';
      } else if (d == yesterday) {
        label = 'Yesterday';
      } else {
        label = '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';
      }
      grouped.putIfAbsent(label, () => []).add(e);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(budgetSettingsForProvider(widget.journalId));
    final entries = ref.watch(budgetEntriesForProvider(widget.journalId));
    final allPlanned = ref.watch(budgetPlannedItemsForProvider(widget.journalId));
    final summary = ref.watch(budgetSummaryForProvider(widget.journalId));

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final bgApp = Theme.of(context).scaffoldBackgroundColor;
    final surfaceCard = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final borderSubtle = isDark
        ? EpicordiaColors.borderSubtleDark
        : EpicordiaColors.borderSubtleLight;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary =
        isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;

    // Rich vertical gradient header inspired by the pocket-ledger aesthetic
    final heroTop = Color.lerp(primary, const Color(0xFF1E3AE8), 0.35)!;
    final heroMid = Color.lerp(primary, const Color(0xFF0A1442), 0.55)!;

    final unpaidPlanned = allPlanned.where((p) => !p.isPaid).toList();
    final accounts = summary.accountSummaries;
    final selectedAcctSummary = _selectedAccountId != null
        ? summary.summaryForAccount(_selectedAccountId!)
        : null;
    if (_selectedAccountId != null && selectedAcctSummary == null) {
      _selectedAccountId = null;
    }

    final displayBalance = selectedAcctSummary?.balanceMinor ?? summary.balanceMinor;
    final visibleEntries = entries.where((e) {
      final inMonth = e.occurredAt.year == _selectedMonth.year &&
          e.occurredAt.month == _selectedMonth.month;
      if (!inMonth) return false;
      if (selectedAcctSummary == null) return true;
      final aid = e.accountId ?? BudgetConstants.defaultAccountId;
      return aid == selectedAcctSummary.account.id;
    }).toList();

    var monthIn = 0;
    var monthOut = 0;
    for (final e in visibleEntries) {
      if (e.type == 'income') {
        monthIn += e.amountMinor;
      } else if (e.type == 'expense') {
        monthOut += e.amountMinor;
      }
    }
    final displayIn = monthIn;
    final displayOut = monthOut;
    final accountNameMap = {
      for (final s in accounts) s.account.id: s.account.name,
    };

    final groupedEntries = _groupByDay(visibleEntries);
    final sym = summary.currencySymbol;

    final freeIsNegative = summary.freeToSpendMinor < 0;

    return Scaffold(
      backgroundColor: bgApp,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 760;
          final scrollView = CustomScrollView(
            slivers: [
          // ── Gradient Hero Header ────────────────────────────────────────
          SliverToBoxAdapter(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [heroTop, heroMid, bgApp],
                  stops: const [0.0, 0.78, 1.0],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 28),
                  child: Column(
                    children: [
                      // Clean top bar: Back, Title, Info, Epi, Vertical menu
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => context.pop(),
                            icon: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 19,
                              color: Colors.white,
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: _showRenameDialog,
                              child: Text(
                                _journalTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ),
                          _HeroIconButton(
                            tooltip: 'How this works',
                            icon: Icons.info_outline_rounded,
                            onTap: _showInfoSheet,
                          ),
                          const SizedBox(width: 6),
                          _HeroIconButton(
                            tooltip: 'Ask Epi',
                            icon: Remix.sparkling_2_line,
                            onTap: () => context.push(
                              '/epi',
                              extra: {
                                'boardTitle': BudgetConstants.boardTitle,
                                'prompt':
                                    'Give me a quick recap of my budget journal',
                              },
                            ),
                          ),
                          PopupMenuButton<String>(
                            icon: const Icon(
                              Icons.more_vert_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                            onSelected: (val) {
                              if (val == 'rename') {
                                _showRenameDialog();
                              } else if (val == 'setup') {
                                BudgetJournalSetupScreen.show(
                                  context,
                                  journalId: widget.journalId,
                                  initialSettings: settingsAsync.value,
                                );
                              } else if (val == 'accounts') {
                                BudgetAccountsSheet.showManager(
                                  context,
                                  journalId: widget.journalId,
                                  currencySymbol: sym,
                                );
                              } else if (val == 'adjust') {
                                _showAdjustBalanceDialog(summary);
                              } else if (val == 'board') {
                                context.push('/board/${BudgetConstants.boardId}');
                              }
                            },
                            itemBuilder: (ctx) => const [
                              PopupMenuItem(
                                value: 'rename',
                                child: Row(
                                  children: [
                                    Icon(Remix.edit_line, size: 16),
                                    SizedBox(width: 10),
                                    Text('Rename journal'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'accounts',
                                child: Row(
                                  children: [
                                    Icon(Remix.bank_line, size: 16),
                                    SizedBox(width: 10),
                                    Text('Manage accounts'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'setup',
                                child: Row(
                                  children: [
                                    Icon(Remix.settings_3_line, size: 16),
                                    SizedBox(width: 10),
                                    Text('Setup & currency'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'adjust',
                                child: Row(
                                  children: [
                                    Icon(Remix.equalizer_line, size: 16),
                                    SizedBox(width: 10),
                                    Text('Adjust actual balance'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'board',
                                child: Row(
                                  children: [
                                    Icon(Remix.layout_grid_line, size: 16),
                                    SizedBox(width: 10),
                                    Text('Open Budget Journal board'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(height: 18),

                      // Quiet label above hero figure
                      Text(
                        selectedAcctSummary == null
                            ? 'Free to spend'
                            : '${selectedAcctSummary.account.name} · ${BudgetConstants.accountKindFor(selectedAcctSummary.account.kind).label}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),

                      // Large centered hero: Free to spend (or selected account balance)
                      GestureDetector(
                        onTap: () => selectedAcctSummary == null
                            ? _showFreeToSpendBreakdown(summary)
                            : _showAdjustBalanceDialog(summary),
                        child: AnimatedHeroAmount(
                          amountMinor: selectedAcctSummary == null
                              ? summary.freeToSpendMinor
                              : displayBalance,
                          symbol: sym,
                          color: selectedAcctSummary == null && freeIsNegative
                              ? const Color(0xFFE0A5A5)
                              : Colors.white,
                          fontSize: 48,
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Subtle Total balance line (tap to adjust)
                      GestureDetector(
                        onTap: () => _showAdjustBalanceDialog(summary),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              selectedAcctSummary == null
                                  ? 'Total balance · '
                                  : 'Free to spend · ',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.76),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            AnimatedRollingAmount(
                              amountMinor: selectedAcctSummary == null
                                  ? summary.balanceMinor
                                  : summary.freeToSpendMinor,
                              symbol: sym,
                              duration: const Duration(milliseconds: 560),
                              style: TextStyle(
                                color: selectedAcctSummary == null
                                    ? Colors.white.withValues(alpha: 0.92)
                                    : (freeIsNegative
                                        ? const Color(0xFFE0A5A5)
                                        : const Color(0xFF8CCFB4)),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.info_outline_rounded,
                              size: 13,
                              color: Colors.white.withValues(alpha: 0.6),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Month slider pill (< December 2026 >)
                      GestureDetector(
                        onHorizontalDragEnd: (details) {
                          final v = details.primaryVelocity ?? 0;
                          if (v > 120) {
                            _shiftMonth(-1);
                          } else if (v < -120) {
                            _shiftMonth(1);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => _shiftMonth(-1),
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.chevron_left_rounded,
                                    size: 18,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 132,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  transitionBuilder: (child, anim) =>
                                      FadeTransition(
                                    opacity: anim,
                                    child: child,
                                  ),
                                  child: Text(
                                    '${_monthNames[_selectedMonth.month - 1]} ${_selectedMonth.year}',
                                    key: ValueKey(
                                      '${_selectedMonth.year}-${_selectedMonth.month}',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => _shiftMonth(1),
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 26),

                      // 4 Circular Quick Actions (Record, Analysis, Income, Setup)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _QuickActionCircle(
                              icon: Icons.add_rounded,
                              label: 'Record',
                              onTap: () => BudgetQuickAddSheet.show(
                                context,
                                journalId: widget.journalId,
                                initialMode: BudgetSheetMode.expense,
                                initialAccountId: _selectedAccountId,
                                currencySymbol: sym,
                              ),
                            ),
                            _QuickActionCircle(
                              icon: Remix.bar_chart_2_line,
                              label: 'Analysis',
                              onTap: () => _showAnalysisSheet(
                                visibleEntries,
                                summary,
                              ),
                            ),
                            _QuickActionCircle(
                              icon: Remix.arrow_left_down_line,
                              label: 'Income',
                              onTap: () => BudgetQuickAddSheet.show(
                                context,
                                journalId: widget.journalId,
                                initialMode: BudgetSheetMode.income,
                                initialAccountId: _selectedAccountId,
                                currencySymbol: sym,
                              ),
                            ),
                            _QuickActionCircle(
                              icon: Remix.equalizer_line,
                              label: 'Setup',
                              onTap: () => BudgetJournalSetupScreen.show(
                                context,
                                journalId: widget.journalId,
                                initialSettings: settingsAsync.value,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Account Filter Pills ────────────────────────────────────────
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                children: [
                  _AccountFilterPill(
                    label: 'All',
                    selected: _selectedAccountId == null,
                    activeColor: primary,
                    onTap: () => setState(() => _selectedAccountId = null),
                  ),
                  for (final acctSum in accounts) ...[
                    const SizedBox(width: 8),
                    _AccountFilterPill(
                      label: acctSum.account.name,
                      icon: BudgetConstants.accountKindFor(acctSum.account.kind)
                          .icon,
                      selected: _selectedAccountId == acctSum.account.id,
                      activeColor: primary,
                      onTap: () => setState(
                        () => _selectedAccountId = acctSum.account.id,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  _AccountFilterPill(
                    label: 'Account',
                    icon: Icons.add_rounded,
                    selected: false,
                    activeColor: textSecondary,
                    dashed: true,
                    onTap: () => BudgetAccountsSheet.showAddEdit(
                      context,
                      journalId: widget.journalId,
                      currencySymbol: sym,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Summary Card (Money in / Money out) ─────────────────────────
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: surfaceCard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderSubtle, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selectedAcctSummary == null
                          ? _monthNames[_selectedMonth.month - 1]
                          : '${selectedAcctSummary.account.name} · ${_monthNames[_selectedMonth.month - 1]}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _SummaryRow(
                      icon: Remix.arrow_left_down_line,
                      iconColor: _kIncomeGreen,
                      label: 'Money in',
                      value: BudgetConstants.formatMinor(
                        displayIn,
                        symbol: sym,
                        showPlus: true,
                      ),
                      valueColor: _kIncomeGreen,
                    ),
                    const SizedBox(height: 12),
                    _SummaryRow(
                      icon: Remix.arrow_right_up_line,
                      iconColor: _kExpenseRed,
                      label: 'Money out',
                      value: BudgetConstants.formatMinor(
                        displayOut > 0 ? -displayOut : 0,
                        symbol: sym,
                      ),
                      valueColor: _kExpenseRed,
                    ),
                    if (selectedAcctSummary == null && accounts.length > 1) ...[
                      Divider(height: 26, color: borderSubtle),
                      for (final acctSum in accounts) ...[
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(
                            () => _selectedAccountId = acctSum.account.id,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Icon(
                                  BudgetConstants.accountKindFor(
                                          acctSum.account.kind)
                                      .icon,
                                  size: 16,
                                  color: primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    acctSum.account.name,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: primary.withValues(
                                      alpha: isDark ? 0.18 : 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    BudgetConstants.accountKindFor(
                                            acctSum.account.kind)
                                        .label,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  BudgetConstants.formatMinor(
                                    acctSum.balanceMinor,
                                    symbol: sym,
                                  ),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: acctSum.balanceMinor < 0
                                        ? _kExpenseRed
                                        : textPrimary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),

          // ── Coming Up (Planned & Recurring Tasks) ───────────────────────
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: surfaceCard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderSubtle, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Coming up',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => BudgetQuickAddSheet.show(
                            context,
                            journalId: widget.journalId,
                            initialMode: BudgetSheetMode.plan,
                            initialAccountId: _selectedAccountId,
                            currencySymbol: sym,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: isDark ? 0.2 : 0.1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '+ Plan',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (unpaidPlanned.isEmpty)
                      GestureDetector(
                        onTap: () => BudgetQuickAddSheet.show(
                          context,
                          journalId: widget.journalId,
                          initialMode: BudgetSheetMode.plan,
                          initialAccountId: _selectedAccountId,
                          currencySymbol: sym,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Icon(
                                Remix.checkbox_blank_circle_line,
                                size: 18,
                                color: textTertiary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Add a planned spend or recurring bill — it also shows up in Tasks.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Column(
                        children: [
                          for (var i = 0; i < unpaidPlanned.length; i++) ...[
                            if (i > 0)
                              Divider(height: 18, color: borderSubtle),
                            _buildPlannedRow(
                              unpaidPlanned[i],
                              sym,
                              primary,
                              isDark,
                              textPrimary,
                              textSecondary,
                              textTertiary,
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),

          // ── Journal Feed ────────────────────────────────────────────────
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
              child: Text(
                'Journal',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),

          if (visibleEntries.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 64),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        Remix.book_open_line,
                        size: 32,
                        color: textTertiary.withValues(alpha: 0.6),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No entries in ${_monthNames[_selectedMonth.month - 1]}',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tap Add above to log what came in or went out.',
                        style: TextStyle(fontSize: 12.5, color: textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 48),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  for (final dayEntry in groupedEntries.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                      child: Text(
                        dayEntry.key.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                          color: textTertiary,
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: surfaceCard,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: borderSubtle, width: 1),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < dayEntry.value.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                indent: 58,
                                color: borderSubtle,
                              ),
                            _JournalEntryRow(
                              entry: dayEntry.value[i],
                              symbol: sym,
                              accountName: accounts.length > 1
                                  ? accountNameMap[dayEntry.value[i].accountId ??
                                      BudgetConstants.defaultAccountId]
                                  : null,
                              onTap: () => _showEntryMenu(
                                dayEntry.value[i],
                                sym,
                                accounts.length > 1
                                    ? accountNameMap[dayEntry.value[i].accountId ??
                                        BudgetConstants.defaultAccountId]
                                    : null,
                              ),
                              onDismissed: () =>
                                  _deleteEntry(dayEntry.value[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ]),
              ),
            ),
        ],
      );

          if (!isDesktop) return scrollView;

          return Container(
            color: isDark
                ? EpicordiaColors.surfaceSunkenDark
                : EpicordiaColors.surfaceSunkenLight,
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Container(
                decoration: BoxDecoration(
                  color: bgApp,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: borderSubtle),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.07),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: scrollView,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPlannedRow(
    BudgetPlannedItemEntity item,
    String sym,
    Color primary,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color textTertiary,
  ) {
    final isCompleting = _completingIds.contains(item.id);
    final cat = BudgetConstants.categoryFor(item.category, type: item.type);
    final isRecurring =
        item.recurrenceRule != null && item.recurrenceRule!.isNotEmpty;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isOverdue = item.dueDate != null && item.dueDate!.isBefore(today);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 220),
      opacity: isCompleting ? 0.4 : 1.0,
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _tickPlannedItem(item),
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: BudgetCheckRing(
                isChecked: isCompleting,
                activeColor: _kIncomeGreen,
                borderColor: isOverdue
                    ? _kExpenseRed.withValues(alpha: 0.7)
                    : (isDark
                        ? EpicordiaColors.borderStrongDark
                        : EpicordiaColors.borderStrongLight),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showPlannedMenu(item, sym),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                    decoration:
                        isCompleting ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      item.category,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cat.color,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (item.dueDate != null) ...[
                      Text(' · ',
                          style:
                              TextStyle(fontSize: 11.5, color: textTertiary)),
                      Text(
                        isOverdue ? 'Overdue' : _shortDate(item.dueDate!),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              isOverdue ? FontWeight.w600 : FontWeight.w400,
                          color: isOverdue ? _kExpenseRed : textSecondary,
                        ),
                      ),
                    ],
                    if (isRecurring) ...[
                      Text(' · ',
                          style:
                              TextStyle(fontSize: 11.5, color: textTertiary)),
                      Icon(Remix.repeat_2_line,
                          size: 11, color: textSecondary),
                      const SizedBox(width: 2),
                      Text(
                        BudgetConstants.recurrenceLabel(item.recurrenceRule),
                        style: TextStyle(fontSize: 11.5, color: textSecondary),
                      ),
                    ],
                  ],
                ),
              ],
            ),
              ),
            ),
          ),
          Text(
            '-${BudgetConstants.formatMinor(item.amountMinor, symbol: sym)}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: _kExpenseRed,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _shortDate(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(d.year, d.month, d.day);
    final diff = target.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]}';
  }
}

class _HeroIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeroIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 17, color: Colors.white),
        ),
      ),
    );
  }
}

class _QuickActionCircle extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickActionCircle({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color valueColor;

  const _SummaryRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: isDark ? 0.18 : 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 17, color: iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: textSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: valueColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _JournalEntryRow extends StatelessWidget {
  final BudgetEntryEntity entry;
  final String symbol;
  final String? accountName;
  final VoidCallback? onTap;
  final VoidCallback onDismissed;

  const _JournalEntryRow({
    required this.entry,
    required this.symbol,
    this.accountName,
    required this.onTap,
    required this.onDismissed,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final cat = BudgetConstants.categoryFor(entry.category, type: entry.type);

    final isIncome = entry.type == 'income';
    final isAdjustment = entry.type == 'adjustment';
    final displayMinor =
        entry.type == 'expense' ? -entry.amountMinor : entry.amountMinor;

    final Color amountColor;
    if (isIncome || (isAdjustment && displayMinor > 0)) {
      amountColor = _kIncomeGreen;
    } else if (entry.type == 'expense' || (isAdjustment && displayMinor < 0)) {
      amountColor = _kExpenseRed;
    } else {
      amountColor = textSecondary;
    }

    final timeStr =
        '${entry.occurredAt.hour.toString().padLeft(2, '0')}:${entry.occurredAt.minute.toString().padLeft(2, '0')}';

    return Dismissible(
      key: ValueKey('entry_${entry.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDismissed(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        color: _kExpenseRed.withValues(alpha: 0.14),
        child: const Icon(
          Remix.delete_bin_6_line,
          color: _kExpenseRed,
          size: 18,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: cat.color.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(cat.icon, size: 17, color: cat.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (entry.note != null && entry.note!.isNotEmpty)
                          ? entry.note!
                          : entry.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      [
                        entry.category,
                        if (accountName != null) accountName!,
                        if (entry.tags != null && entry.tags!.isNotEmpty)
                          entry.tags!.split(',').map((t) => '#${t.trim()}').join(' '),
                        timeStr,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                BudgetConstants.formatMinor(
                  displayMinor,
                  symbol: symbol,
                  showPlus: isIncome || isAdjustment,
                ),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: amountColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountFilterPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final Color activeColor;
  final bool dashed;
  final VoidCallback onTap;

  const _AccountFilterPill({
    required this.label,
    this.icon,
    required this.selected,
    required this.activeColor,
    this.dashed = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final borderSubtle = isDark
        ? EpicordiaColors.borderSubtleDark
        : EpicordiaColors.borderSubtleLight;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? activeColor : cardBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? activeColor : borderSubtle,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : (dashed ? textSecondary : activeColor),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? Colors.white : textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String description;

  const _InfoItem({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.2 : 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(
                  fontSize: 12.5,
                  color: textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool bold;

  const _BreakdownRow({
    required this.label,
    required this.value,
    required this.color,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: bold ? 14.5 : 13.5,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: color,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 15.5 : 13.5,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
