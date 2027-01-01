import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:remixicon/remixicon.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../data/database/database.dart';
import '../../data/repository/budget_repository.dart';
import '../../domain/budget/budget_constants.dart';

/// Calm first-time setup (and reusable settings) screen for Budget Journal.
/// Lets the user choose their currency, initial balance, and free-to-spend window.
class BudgetJournalSetupScreen extends ConsumerStatefulWidget {
  final String journalId;
  final BudgetSettingsEntity? initialSettings;
  final bool isFirstTime;

  const BudgetJournalSetupScreen({
    super.key,
    this.journalId = BudgetConstants.pinId,
    this.initialSettings,
    this.isFirstTime = false,
  });

  static Future<bool?> show(
    BuildContext context, {
    String journalId = BudgetConstants.pinId,
    BudgetSettingsEntity? initialSettings,
    bool isFirstTime = false,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => BudgetJournalSetupScreen(
          journalId: journalId,
          initialSettings: initialSettings,
          isFirstTime: isFirstTime,
        ),
      ),
    );
  }

  @override
  ConsumerState<BudgetJournalSetupScreen> createState() =>
      _BudgetJournalSetupScreenState();
}

class _BudgetJournalSetupScreenState
    extends ConsumerState<BudgetJournalSetupScreen> {
  late String _currencyCode;
  late String _currencySymbol;
  final _balanceController = TextEditingController();
  late String _fallbackWindow;
  DateTime? _nextIncomeDate;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.initialSettings;
    _currencyCode = s?.currencyCode ?? BudgetConstants.defaultCurrencyCode;
    _currencySymbol = s?.currencySymbol ?? BudgetConstants.defaultCurrencySymbol;
    _fallbackWindow = s?.fallbackWindow ?? 'week';
    _nextIncomeDate = s?.nextIncomeDate;
    if (s != null && s.startingBalanceMinor != 0) {
      _balanceController.text = (s.startingBalanceMinor / 100).toStringAsFixed(
        s.startingBalanceMinor % 100 == 0 ? 0 : 2,
      );
    }
  }

  @override
  void dispose() {
    _balanceController.dispose();
    super.dispose();
  }

  Future<void> _pickPayday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextIncomeDate ?? now.add(const Duration(days: 14)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() => _nextIncomeDate = picked);
    }
  }

  Future<void> _saveAndContinue() async {
    setState(() => _isSaving = true);
    HapticFeedback.lightImpact();

    final raw = _balanceController.text.trim();
    final startingMinor = raw.isEmpty || raw == '0'
        ? 0
        : (BudgetConstants.parseToMinor(raw) ??
            widget.initialSettings?.startingBalanceMinor ??
            0);

    await ref.read(budgetRepositoryProvider).updateSettings(
          journalId: widget.journalId,
          currencyCode: _currencyCode,
          currencySymbol: _currencySymbol,
          startingBalanceMinor: startingMinor,
          fallbackWindow: _fallbackWindow,
          nextIncomeDate: _nextIncomeDate,
          clearNextIncomeDate: _nextIncomeDate == null,
        );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(
      '${BudgetConstants.setupCompletePrefKey}_${widget.journalId}',
      true,
    );

    if (mounted) Navigator.of(context).pop(true);
  }

  void _showCurrencyPicker() {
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
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.72,
        ),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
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
              'Choose currency',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: BudgetConstants.supportedCurrencies.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (ctx, index) {
                  final c = BudgetConstants.supportedCurrencies[index];
                  final selected = c.code == _currencyCode;
                  return ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tileColor: selected
                        ? primary.withValues(alpha: isDark ? 0.18 : 0.08)
                        : Colors.transparent,
                    leading: Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: (selected ? primary : textSecondary)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        c.symbol,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: selected ? primary : textPrimary,
                        ),
                      ),
                    ),
                    title: Text(
                      c.name,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      c.code,
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    trailing: selected
                        ? Icon(Icons.check_circle_rounded, color: primary, size: 20)
                        : null,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _currencyCode = c.code;
                        _currencySymbol = c.symbol;
                      });
                      Navigator.of(ctx).pop();
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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

    final heroTop = Color.lerp(primary, const Color(0xFF0A1D6E), 0.12)!;
    final heroMid = Color.lerp(primary, const Color(0xFF091338), 0.58)!;

    final currentCurrency = BudgetConstants.currencyFor(_currencyCode);

    return Scaffold(
      backgroundColor: bgApp,
      body: Column(
        children: [
          // Gradient header matching the reference pocket-ledger style
          Container(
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
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (!widget.isFirstTime)
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                            ),
                          )
                        else
                          const SizedBox(width: 48),
                        const Text(
                          'Budget Setup',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Starting balance',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: _showCurrencyPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _currencySymbol,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        IntrinsicWidth(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 90),
                            child: TextField(
                              controller: _balanceController,
                              autofocus: widget.isFirstTime,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.text,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 40,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -1,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                              cursorColor: Colors.white,
                              decoration: InputDecoration(
                                filled: false,
                                fillColor: Colors.transparent,
                                hintText: '0',
                                hintStyle: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  fontSize: 40,
                                  fontWeight: FontWeight.w700,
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
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'How much you have right now (supports 50k, 120,000)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.68),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Settings cards
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                // Currency card
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _showCurrencyPicker,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: surfaceCard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: isDark ? 0.2 : 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            currentCurrency.symbol,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Currency',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '${currentCurrency.name} (${currentCurrency.code})',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Free-to-spend window card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Free to spend window',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Planned spendings due in this window are subtracted from your balance to show what’s safe to spend.',
                        style: TextStyle(fontSize: 12.5, color: textSecondary),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final opt in const [
                            ('week', 'This week'),
                            ('next7days', 'Next 7 days'),
                            ('month', 'This month'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2),
                              side: BorderSide.none,
                              showCheckmark: false,
                              backgroundColor: isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : const Color(0xFFF1F3F7),
                              selectedColor:
                                  primary.withValues(alpha: isDark ? 0.25 : 0.14),
                              labelStyle: TextStyle(
                                fontSize: 13,
                                fontWeight: (_fallbackWindow == opt.$1 &&
                                        _nextIncomeDate == null)
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: (_fallbackWindow == opt.$1 &&
                                        _nextIncomeDate == null)
                                    ? primary
                                    : textPrimary,
                              ),
                              selected:
                                  _fallbackWindow == opt.$1 &&
                                  _nextIncomeDate == null,
                              onSelected: (_) => setState(() {
                                _fallbackWindow = opt.$1;
                                _nextIncomeDate = null;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: _pickPayday,
                              style: TextButton.styleFrom(
                                backgroundColor: primary.withValues(
                                    alpha: isDark ? 0.16 : 0.08),
                                foregroundColor: primary,
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12, horizontal: 14),
                                shape: const StadiumBorder(),
                                side: BorderSide.none,
                              ),
                              icon: const Icon(
                                Remix.calendar_check_line,
                                size: 16,
                              ),
                              label: Text(
                                _nextIncomeDate == null
                                    ? 'Or set next payday'
                                    : 'Payday: ${_nextIncomeDate!.day}/${_nextIncomeDate!.month}/${_nextIncomeDate!.year}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                          if (_nextIncomeDate != null)
                            IconButton(
                              onPressed: () =>
                                  setState(() => _nextIncomeDate = null),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _isSaving ? null : _saveAndContinue,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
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
                            widget.isFirstTime
                                ? 'Start journaling'
                                : 'Save changes',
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
        ],
      ),
    );
  }
}
