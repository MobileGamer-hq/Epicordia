import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:remixicon/remixicon.dart';

import '../../../core/theme.dart';
import '../../../data/database/database.dart';
import '../../../data/repository/budget_repository.dart';
import '../../../domain/budget/budget_constants.dart';

const Color _kSoftIncome = Color(0xFF3E9C78);
const Color _kSoftExpense = Color(0xFFC96A6A);

enum BudgetSheetMode { expense, income, plan }

class BudgetQuickAddSheet extends ConsumerStatefulWidget {
  final String journalId;
  final BudgetSheetMode initialMode;
  final BudgetEntryEntity? entryToEdit;
  final String? initialAccountId;
  final String currencySymbol;

  const BudgetQuickAddSheet({
    super.key,
    this.journalId = BudgetConstants.pinId,
    this.initialMode = BudgetSheetMode.expense,
    this.entryToEdit,
    this.initialAccountId,
    this.currencySymbol = BudgetConstants.defaultCurrencySymbol,
  });

  static Future<bool?> show(
    BuildContext context, {
    String journalId = BudgetConstants.pinId,
    BudgetSheetMode initialMode = BudgetSheetMode.expense,
    BudgetEntryEntity? entryToEdit,
    String? initialAccountId,
    String currencySymbol = BudgetConstants.defaultCurrencySymbol,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BudgetQuickAddSheet(
        journalId: journalId,
        initialMode: initialMode,
        entryToEdit: entryToEdit,
        initialAccountId: initialAccountId,
        currencySymbol: currencySymbol,
      ),
    );
  }

  @override
  ConsumerState<BudgetQuickAddSheet> createState() =>
      _BudgetQuickAddSheetState();
}

class _BudgetQuickAddSheetState extends ConsumerState<BudgetQuickAddSheet> {
  late BudgetSheetMode _mode;
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _titleController = TextEditingController();
  late String _selectedCategory;
  late String _selectedAccountId;
  final Set<String> _selectedTags = {};
  DateTime? _dueDate;
  String? _recurrenceRule;
  bool _isSaving = false;
  String? _errorText;

  bool get _isEditing => widget.entryToEdit != null;

  @override
  void initState() {
    super.initState();
    final edit = widget.entryToEdit;
    if (edit != null) {
      _mode = edit.type == 'income'
          ? BudgetSheetMode.income
          : BudgetSheetMode.expense;
      final absMinor = edit.amountMinor.abs();
      final whole = absMinor ~/ 100;
      final frac = absMinor % 100;
      _amountController.text = frac > 0
          ? '$whole.${frac.toString().padLeft(2, '0')}'
          : '$whole';
      _selectedCategory = edit.category;
      _selectedAccountId = edit.accountId ?? BudgetConstants.defaultAccountId;
      if (edit.tags != null && edit.tags!.trim().isNotEmpty) {
        _selectedTags.addAll(
          edit.tags!.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty),
        );
      }
      _noteController.text = edit.note ?? '';
    } else {
      _mode = widget.initialMode;
      _selectedCategory = _mode == BudgetSheetMode.income ? 'Salary' : 'Food';
      _selectedAccountId =
          widget.initialAccountId ?? BudgetConstants.defaultAccountId;
      if (_mode == BudgetSheetMode.plan) {
        _dueDate = DateTime.now().add(const Duration(days: 1));
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  List<BudgetCategoryDef> get _categories => _mode == BudgetSheetMode.income
      ? BudgetConstants.incomeCategories
      : BudgetConstants.expenseCategories;

  void _switchMode(BudgetSheetMode mode) {
    if (_mode == mode || _isEditing) return;
    HapticFeedback.selectionClick();
    setState(() {
      _mode = mode;
      _errorText = null;
      final names = _categories.map((c) => c.name).toSet();
      if (!names.contains(_selectedCategory)) {
        _selectedCategory = _categories.first.name;
      }
      if (mode == BudgetSheetMode.plan && _dueDate == null) {
        _dueDate = DateTime.now().add(const Duration(days: 1));
      }
    });
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? now.add(const Duration(days: 1)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) {
      setState(() => _dueDate = picked);
    }
  }

  Future<void> _save() async {
    final amountMinor = BudgetConstants.parseToMinor(_amountController.text);
    if (amountMinor == null || amountMinor <= 0) {
      setState(() => _errorText = 'Enter an amount');
      return;
    }

    if (_mode == BudgetSheetMode.plan && _titleController.text.trim().isEmpty) {
      setState(() => _errorText = 'Add a short title');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    HapticFeedback.lightImpact();
    final repo = ref.read(budgetRepositoryProvider);
    final tagsCsv =
        _selectedTags.isEmpty ? null : _selectedTags.join(',');
    final journalAccounts = ref.read(budgetAccountsForProvider(widget.journalId));
    final resolvedAccountId = journalAccounts.any((a) => a.id == _selectedAccountId)
        ? _selectedAccountId
        : (journalAccounts.isNotEmpty
            ? journalAccounts.first.id
            : BudgetConstants.defaultAccountId);

    try {
      if (_isEditing) {
        final existing = widget.entryToEdit!;
        await repo.updateEntry(
          existing.copyWith(
            accountId: Value(resolvedAccountId),
            type: _mode == BudgetSheetMode.income ? 'income' : 'expense',
            amountMinor: amountMinor,
            category: _selectedCategory,
            tags: Value(tagsCsv),
            note: Value(
              _noteController.text.trim().isEmpty
                  ? null
                  : _noteController.text.trim(),
            ),
          ),
        );
      } else if (_mode == BudgetSheetMode.plan) {
        await repo.addPlannedItem(
          journalId: widget.journalId,
          title: _titleController.text.trim(),
          amountMinor: amountMinor,
          category: _selectedCategory,
          accountId: resolvedAccountId,
          tags: tagsCsv,
          type: 'expense',
          dueDate: _dueDate,
          recurrenceRule: _recurrenceRule,
          note: _noteController.text.trim(),
        );
      } else {
        await repo.addEntry(
          journalId: widget.journalId,
          type: _mode == BudgetSheetMode.income ? 'income' : 'expense',
          amountMinor: amountMinor,
          category: _selectedCategory,
          accountId: resolvedAccountId,
          tags: tagsCsv,
          note: _noteController.text.trim(),
        );
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorText = 'Could not save';
        });
      }
    }
  }

  String _formatDate(DateTime d) {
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final sheetBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final tonalBg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF3F4F7);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFECEEF2);
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary =
        isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;

    final accentColor = _mode == BudgetSheetMode.income
        ? _kSoftIncome
        : (_mode == BudgetSheetMode.expense ? primary : primary);

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final accounts = ref.watch(budgetAccountsForProvider(widget.journalId));
    final minHeight = MediaQuery.of(context).size.height * 0.56;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          minHeight: minHeight,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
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

            // Clean borderless mode selector
            if (!_isEditing) ...[
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: tonalBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  children: [
                    _ModePill(
                      label: 'Expense',
                      selected: _mode == BudgetSheetMode.expense,
                      selectedBg: isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.white,
                      textColor: _mode == BudgetSheetMode.expense
                          ? textPrimary
                          : textSecondary,
                      onTap: () => _switchMode(BudgetSheetMode.expense),
                    ),
                    _ModePill(
                      label: 'Income',
                      selected: _mode == BudgetSheetMode.income,
                      selectedBg: isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.white,
                      textColor: _mode == BudgetSheetMode.income
                          ? _kSoftIncome
                          : textSecondary,
                      onTap: () => _switchMode(BudgetSheetMode.income),
                    ),
                    _ModePill(
                      label: 'Plan',
                      selected: _mode == BudgetSheetMode.plan,
                      selectedBg: isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.white,
                      textColor: _mode == BudgetSheetMode.plan
                          ? primary
                          : textSecondary,
                      onTap: () => _switchMode(BudgetSheetMode.plan),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Center(
                child: Text(
                  'Edit entry',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
            ],

            // Spacious scrollable body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 26, bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Hero borderless amount right on the sheet surface
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          widget.currencySymbol,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                            color: _mode == BudgetSheetMode.income
                                ? _kSoftIncome
                                : textTertiary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        IntrinsicWidth(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 72),
                            child: TextField(
                              controller: _amountController,
                              autofocus: true,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.text,
                              style: TextStyle(
                                fontSize: 44,
                                fontWeight: FontWeight.w700,
                                color: _mode == BudgetSheetMode.income
                                    ? _kSoftIncome
                                    : textPrimary,
                                letterSpacing: -1.2,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                fillColor: Colors.transparent,
                                hintText: '0',
                                hintStyle: TextStyle(
                                  fontSize: 44,
                                  fontWeight: FontWeight.w700,
                                  color: textTertiary.withValues(alpha: 0.35),
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                errorBorder: InputBorder.none,
                                focusedErrorBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                              onSubmitted: (_) => _save(),
                            ),
                          ),
                        ),
                      ],
                    ),

                    if (_errorText != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _errorText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: _kSoftExpense,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),
                    Divider(height: 1, color: dividerColor),
                    const SizedBox(height: 18),

                    // Title for planned items (flat, no heavy box)
                    if (_mode == BudgetSheetMode.plan) ...[
                      TextField(
                        controller: _titleController,
                        textCapitalization: TextCapitalization.sentences,
                        style: TextStyle(fontSize: 15, color: textPrimary),
                        decoration: InputDecoration(
                          filled: false,
                          fillColor: Colors.transparent,
                          hintText: 'What are you planning?',
                          hintStyle: TextStyle(color: textTertiary, fontSize: 15),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                      ),
                      Divider(height: 18, color: dividerColor),
                    ],

                    // Category chips (flat tonal, no outlines)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _categories.map((cat) {
                        final selected =
                            _selectedCategory.toLowerCase() ==
                            cat.name.toLowerCase();
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedCategory = cat.name);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? cat.color.withValues(alpha: isDark ? 0.24 : 0.14)
                                  : tonalBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  cat.icon,
                                  size: 14.5,
                                  color: selected ? cat.color : textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  cat.name,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: selected ? cat.color : textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    // Date & recurrence for Plan mode
                    if (_mode == BudgetSheetMode.plan) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          GestureDetector(
                            onTap: _pickDueDate,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: tonalBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Remix.calendar_event_line,
                                    size: 15,
                                    color: primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _dueDate != null
                                        ? _formatDate(_dueDate!)
                                        : 'Date',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: tonalBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String?>(
                                value: _recurrenceRule,
                                isDense: true,
                                dropdownColor: sheetBg,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: textPrimary,
                                ),
                                items: const [
                                  DropdownMenuItem(value: null, child: Text('One-off')),
                                  DropdownMenuItem(value: 'daily', child: Text('Daily')),
                                  DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                                  DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                                ],
                                onChanged: (val) =>
                                    setState(() => _recurrenceRule = val),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Account selector (only when 2+ accounts exist)
                    if (accounts.length > 1) ...[
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: accounts.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final acct = accounts[idx];
                            final selected = _selectedAccountId == acct.id;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedAccountId = acct.id);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? primary.withValues(alpha: isDark ? 0.24 : 0.12)
                                      : tonalBg,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  acct.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: selected ? primary : textSecondary,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    Divider(height: 1, color: dividerColor),

                    // Clean flat note row (no box!)
                    TextField(
                      controller: _noteController,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(fontSize: 14.5, color: textPrimary),
                      decoration: InputDecoration(
                        filled: false,
                        fillColor: Colors.transparent,
                        hintText: 'Add a note...',
                        hintStyle: TextStyle(color: textTertiary, fontSize: 14),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onSubmitted: (_) => _save(),
                    ),
                  ],
                ),
              ),
            ),

            // Save pill button anchored at bottom
            SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _isEditing
                            ? 'Save'
                            : _mode == BudgetSheetMode.plan
                                ? 'Save plan'
                                : 'Save',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color selectedBg;
  final Color textColor;
  final VoidCallback onTap;

  const _ModePill({
    required this.label,
    required this.selected,
    required this.selectedBg,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? selectedBg : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: textColor,
            ),
          ),
        ),
      ),
    );
  }
}
