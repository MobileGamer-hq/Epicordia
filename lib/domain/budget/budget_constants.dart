import 'package:flutter/material.dart';
import 'package:remixicon/remixicon.dart';

/// Deterministic IDs so every device shares a single built-in Budget Journal
/// board, pin, and settings row without creating sync duplicates.
class BudgetConstants {
  BudgetConstants._();

  static const String boardId = 'system_budget_journal_board';
  static const String boardTitle = 'Budget Journal';
  static const String pinId = 'system_budget_journal_pin';
  static const String pinType = 'budget_journal';
  static const String settingsId = 'budget_journal_settings';
  static const String defaultAccountId = 'system_budget_default_account';
  static const String defaultAccountName = 'Main Account';

  static const List<String> quickTags = [
    'Savings',
    'Investment',
    'Bills',
    'Essential',
    'Business',
    'Emergency',
  ];

  static const List<AccountKindDef> accountKinds = [
    AccountKindDef(
      kind: 'bank',
      label: 'Bank',
      icon: Remix.bank_line,
      color: Color(0xFF2563EB),
    ),
    AccountKindDef(
      kind: 'savings',
      label: 'Savings',
      icon: Remix.safe_2_line,
      color: Color(0xFF10B981),
    ),
    AccountKindDef(
      kind: 'investment',
      label: 'Investment',
      icon: Remix.line_chart_line,
      color: Color(0xFF8B5CF6),
    ),
    AccountKindDef(
      kind: 'cash',
      label: 'Cash',
      icon: Remix.money_dollar_circle_line,
      color: Color(0xFFF59E0B),
    ),
    AccountKindDef(
      kind: 'other',
      label: 'Other',
      icon: Remix.wallet_3_line,
      color: Color(0xFF64748B),
    ),
  ];

  static AccountKindDef accountKindFor(String kind) {
    for (final k in accountKinds) {
      if (k.kind.toLowerCase() == kind.toLowerCase()) return k;
    }
    return accountKinds.first;
  }

  static const String defaultCurrencyCode = 'NGN';
  static const String defaultCurrencySymbol = '₦';
  static const String setupCompletePrefKey = 'budget_journal_setup_complete';

  static const List<CurrencyOption> supportedCurrencies = [
    CurrencyOption(code: 'NGN', symbol: '₦', name: 'Nigerian Naira'),
    CurrencyOption(code: 'USD', symbol: '\$', name: 'US Dollar'),
    CurrencyOption(code: 'GBP', symbol: '£', name: 'British Pound'),
    CurrencyOption(code: 'EUR', symbol: '€', name: 'Euro'),
    CurrencyOption(code: 'GHS', symbol: '₵', name: 'Ghanaian Cedi'),
    CurrencyOption(code: 'KES', symbol: 'KSh', name: 'Kenyan Shilling'),
    CurrencyOption(code: 'ZAR', symbol: 'R', name: 'South African Rand'),
    CurrencyOption(code: 'CAD', symbol: 'C\$', name: 'Canadian Dollar'),
    CurrencyOption(code: 'AUD', symbol: 'A\$', name: 'Australian Dollar'),
    CurrencyOption(code: 'INR', symbol: '₹', name: 'Indian Rupee'),
    CurrencyOption(code: 'JPY', symbol: '¥', name: 'Japanese Yen'),
  ];

  static CurrencyOption currencyFor(String code) {
    for (final c in supportedCurrencies) {
      if (c.code.toUpperCase() == code.toUpperCase()) return c;
    }
    return supportedCurrencies.first;
  }

  static const List<BudgetCategoryDef> expenseCategories = [
    BudgetCategoryDef(
      name: 'Food',
      icon: Remix.restaurant_2_line,
      color: Color(0xFFD97706),
    ),
    BudgetCategoryDef(
      name: 'Transport',
      icon: Remix.bus_2_line,
      color: Color(0xFF2563EB),
    ),
    BudgetCategoryDef(
      name: 'Data',
      icon: Remix.wifi_line,
      color: Color(0xFF0D9488),
    ),
    BudgetCategoryDef(
      name: 'Bills',
      icon: Remix.flashlight_line,
      color: Color(0xFF7C3AED),
    ),
    BudgetCategoryDef(
      name: 'Shopping',
      icon: Remix.shopping_bag_3_line,
      color: Color(0xFFDB2777),
    ),
    BudgetCategoryDef(
      name: 'Fun',
      icon: Remix.gamepad_line,
      color: Color(0xFF059669),
    ),
    BudgetCategoryDef(
      name: 'Health',
      icon: Remix.heart_pulse_line,
      color: Color(0xFFDC2626),
    ),
    BudgetCategoryDef(
      name: 'Other',
      icon: Remix.price_tag_3_line,
      color: Color(0xFF64748B),
    ),
  ];

  static const List<BudgetCategoryDef> incomeCategories = [
    BudgetCategoryDef(
      name: 'Salary',
      icon: Remix.briefcase_4_line,
      color: Color(0xFF059669),
    ),
    BudgetCategoryDef(
      name: 'Gift',
      icon: Remix.gift_line,
      color: Color(0xFFDB2777),
    ),
    BudgetCategoryDef(
      name: 'Refund',
      icon: Remix.arrow_go_back_line,
      color: Color(0xFF0D9488),
    ),
    BudgetCategoryDef(
      name: 'Freelance',
      icon: Remix.sparkling_2_line,
      color: Color(0xFF2563EB),
    ),
    BudgetCategoryDef(
      name: 'Other',
      icon: Remix.add_circle_line,
      color: Color(0xFF64748B),
    ),
  ];

  static const BudgetCategoryDef adjustmentCategory = BudgetCategoryDef(
    name: 'Adjustment',
    icon: Remix.equalizer_line,
    color: Color(0xFF64748B),
  );

  static BudgetCategoryDef categoryFor(String name, {String type = 'expense'}) {
    if (type == 'adjustment' || name == 'Adjustment') {
      return adjustmentCategory;
    }
    final all = [...expenseCategories, ...incomeCategories];
    for (final c in all) {
      if (c.name.toLowerCase() == name.toLowerCase()) return c;
    }
    return expenseCategories.last;
  }

  /// Formats integer minor units (e.g., kobo) into a crisp display string like `₦3,500` or `₦3,500.50`.
  static String formatMinor(
    int minor, {
    String symbol = defaultCurrencySymbol,
    bool showPlus = false,
    bool forceDecimals = false,
  }) {
    final isNeg = minor < 0;
    final absMinor = minor.abs();
    final whole = absMinor ~/ 100;
    final frac = absMinor % 100;

    final wholeStr = _addCommas(whole);
    final numStr = (forceDecimals || frac > 0)
        ? '$wholeStr.${frac.toString().padLeft(2, '0')}'
        : wholeStr;

    if (isNeg) return '-$symbol$numStr';
    if (showPlus && minor > 0) return '+$symbol$numStr';
    return '$symbol$numStr';
  }

  static String _addCommas(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buf.write(',');
      }
    }
    return buf.toString();
  }

  /// Parses flexible human input like `3500`, `3,500`, `3.5k`, `15k`, `1.2m` into minor units.
  /// Returns null if invalid or <= 0.
  static int? parseToMinor(String raw) {
    var cleaned = raw.trim().toLowerCase().replaceAll(',', '').replaceAll(' ', '');
    cleaned = cleaned.replaceAll('₦', '').replaceAll('\$', '').replaceAll('£', '').replaceAll('€', '');
    if (cleaned.isEmpty) return null;

    double multiplier = 1.0;
    if (cleaned.endsWith('k')) {
      multiplier = 1000.0;
      cleaned = cleaned.substring(0, cleaned.length - 1);
    } else if (cleaned.endsWith('m')) {
      multiplier = 1000000.0;
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }

    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed <= 0) return null;
    return (parsed * multiplier * 100).round();
  }

  static String recurrenceLabel(String? rule) {
    switch (rule?.toLowerCase()) {
      case 'daily':
        return 'Daily';
      case 'weekly':
        return 'Weekly';
      case 'monthly':
        return 'Monthly';
      default:
        return 'One-off';
    }
  }

  static DateTime advanceByRecurrence(DateTime date, String rule) {
    switch (rule.toLowerCase()) {
      case 'daily':
        return date.add(const Duration(days: 1));
      case 'weekly':
        return date.add(const Duration(days: 7));
      case 'monthly':
        final nextMonth = date.month == 12 ? 1 : date.month + 1;
        final nextYear = date.month == 12 ? date.year + 1 : date.year;
        final maxDay = DateTime(nextYear, nextMonth + 1, 0).day;
        final day = date.day > maxDay ? maxDay : date.day;
        return DateTime(nextYear, nextMonth, day, date.hour, date.minute);
      default:
        return date;
    }
  }
}

class BudgetCategoryDef {
  final String name;
  final IconData icon;
  final Color color;

  const BudgetCategoryDef({
    required this.name,
    required this.icon,
    required this.color,
  });
}

class CurrencyOption {
  final String code;
  final String symbol;
  final String name;

  const CurrencyOption({
    required this.code,
    required this.symbol,
    required this.name,
  });
}

class AccountKindDef {
  final String kind;
  final String label;
  final IconData icon;
  final Color color;

  const AccountKindDef({
    required this.kind,
    required this.label,
    required this.icon,
    required this.color,
  });
}
