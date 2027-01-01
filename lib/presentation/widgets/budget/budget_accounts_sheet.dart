import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:remixicon/remixicon.dart';

import '../../../core/theme.dart';
import '../../../data/database/database.dart';
import '../../../data/repository/budget_repository.dart';
import '../../../domain/budget/budget_constants.dart';

class BudgetAccountsSheet extends ConsumerStatefulWidget {
  final String journalId;
  final BudgetAccountEntity? accountToEdit;
  final String currencySymbol;

  const BudgetAccountsSheet({
    super.key,
    this.journalId = BudgetConstants.pinId,
    this.accountToEdit,
    this.currencySymbol = BudgetConstants.defaultCurrencySymbol,
  });

  static Future<void> showAddEdit(
    BuildContext context, {
    String journalId = BudgetConstants.pinId,
    BudgetAccountEntity? accountToEdit,
    String currencySymbol = BudgetConstants.defaultCurrencySymbol,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BudgetAccountsSheet(
        journalId: journalId,
        accountToEdit: accountToEdit,
        currencySymbol: currencySymbol,
      ),
    );
  }

  static Future<void> showManager(
    BuildContext context, {
    String journalId = BudgetConstants.pinId,
    required String currencySymbol,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AccountsManagerSheet(
        journalId: journalId,
        currencySymbol: currencySymbol,
      ),
    );
  }

  @override
  ConsumerState<BudgetAccountsSheet> createState() =>
      _BudgetAccountsSheetState();
}

class _BudgetAccountsSheetState extends ConsumerState<BudgetAccountsSheet> {
  final _nameCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController();
  late String _kind;
  late bool _includeInTotal;
  bool _isSaving = false;
  String? _error;

  bool get _isEditing => widget.accountToEdit != null;

  @override
  void initState() {
    super.initState();
    final edit = widget.accountToEdit;
    if (edit != null) {
      _nameCtrl.text = edit.name;
      _kind = edit.kind;
      _includeInTotal = edit.includeInTotal;
      if (edit.startingBalanceMinor != 0) {
        _balanceCtrl.text = (edit.startingBalanceMinor / 100).toStringAsFixed(
          edit.startingBalanceMinor % 100 == 0 ? 0 : 2,
        );
      }
    } else {
      _kind = 'bank';
      _includeInTotal = true;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter an account name (e.g. Savings, GTBank)');
      return;
    }
    final rawBal = _balanceCtrl.text.trim();
    final startMinor = rawBal.isEmpty || rawBal == '0'
        ? 0
        : (BudgetConstants.parseToMinor(rawBal) ?? 0);

    setState(() {
      _isSaving = true;
      _error = null;
    });
    HapticFeedback.lightImpact();

    final repo = ref.read(budgetRepositoryProvider);
    final kindDef = BudgetConstants.accountKindFor(_kind);

    if (_isEditing) {
      await repo.updateAccount(
        widget.accountToEdit!.copyWith(
          name: name,
          kind: _kind,
          startingBalanceMinor: startMinor,
          includeInTotal: _includeInTotal,
        ),
      );
    } else {
      await repo.addAccount(
        journalId: widget.journalId,
        name: name,
        kind: _kind,
        startingBalanceMinor: startMinor,
        includeInTotal: _includeInTotal,
        colorValue: kindDef.color.toARGB32(),
      );
    }

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: SingleChildScrollView(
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
              const SizedBox(height: 16),
              Text(
                _isEditing ? 'Edit account' : 'New account',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                autofocus: !_isEditing,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Account name',
                  hintText: 'e.g. PiggyVest, Access Bank, Stocks',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: EpicordiaColors.errorLight,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                'Type / tag',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in BudgetConstants.accountKinds)
                    ChoiceChip(
                      avatar: Icon(
                        k.icon,
                        size: 15,
                        color: _kind == k.kind ? k.color : textSecondary,
                      ),
                      label: Text(k.label),
                      selected: _kind == k.kind,
                      showCheckmark: false,
                      backgroundColor: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFFF1F3F7),
                      selectedColor:
                          k.color.withValues(alpha: isDark ? 0.25 : 0.14),
                      side: BorderSide.none,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _kind = k.kind);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _balanceCtrl,
                keyboardType: TextInputType.text,
                decoration: InputDecoration(
                  labelText: 'Starting balance',
                  prefixText: '${widget.currencySymbol} ',
                  hintText: '0',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Include in total balance',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Turn off to keep it tracked separately from your main total.',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                value: _includeInTotal,
                onChanged: (v) => setState(() => _includeInTotal = v),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (_isEditing &&
                      widget.accountToEdit!.id !=
                          BudgetConstants.defaultAccountId) ...[
                    IconButton(
                      tooltip: 'Delete account',
                      onPressed: () async {
                        await ref
                            .read(budgetRepositoryProvider)
                            .deleteAccount(widget.accountToEdit!.id);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      icon: const Icon(
                        Remix.delete_bin_6_line,
                        color: Color(0xFFEF4444),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _isSaving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          _isEditing ? 'Save account' : 'Create account',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountsManagerSheet extends ConsumerWidget {
  final String journalId;
  final String currencySymbol;
  const _AccountsManagerSheet({
    required this.journalId,
    required this.currencySymbol,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(budgetSummaryForProvider(journalId));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : Colors.white;
    final borderSubtle = isDark
        ? EpicordiaColors.borderSubtleDark
        : EpicordiaColors.borderSubtleLight;
    final textPrimary =
        isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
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
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Accounts & buckets',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  BudgetAccountsSheet.showAddEdit(
                    context,
                    journalId: journalId,
                    currencySymbol: currencySymbol,
                  );
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: summary.accountSummaries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final item = summary.accountSummaries[i];
                final acct = item.account;
                final kindDef = BudgetConstants.accountKindFor(acct.kind);
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => BudgetAccountsSheet.showAddEdit(
                    context,
                    journalId: journalId,
                    accountToEdit: acct,
                    currencySymbol: currencySymbol,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: kindDef.color
                                .withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            kindDef.icon,
                            size: 18,
                            color: kindDef.color,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                acct.name,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: textPrimary,
                                ),
                              ),
                              Text(
                                acct.includeInTotal
                                    ? kindDef.label
                                    : '${kindDef.label} · excluded from total',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          BudgetConstants.formatMinor(
                            item.balanceMinor,
                            symbol: currencySymbol,
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: item.balanceMinor < 0
                                ? const Color(0xFFEF4444)
                                : primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
