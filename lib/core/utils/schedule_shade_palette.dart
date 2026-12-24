import 'package:flutter/material.dart';
import '../theme.dart';

/// Represents one of the 6 curated schedule tag colors with balanced light/dark
/// surfaces, a crisp left-accent bar, and high-contrast typography.
class ScheduleShade {
  final String key;
  final String label;
  final Color swatch;
  final Color accentBar;
  final Color bodyBg;
  final Color hoverBg;
  final Color borderColor;
  final Color titleColor;
  final Color subtitleColor;

  const ScheduleShade({
    required this.key,
    required this.label,
    required this.swatch,
    required this.accentBar,
    required this.bodyBg,
    required this.hoverBg,
    required this.borderColor,
    required this.titleColor,
    required this.subtitleColor,
  });
}

/// 6 curated, harmonious calendar tag colors (max 6) designed for instant visual
/// scanning without clashing with Epicordia's warm light or slate-navy dark theme.
class ScheduleShadePalette {
  ScheduleShadePalette._();

  static const List<String> shadeKeys = [
    'shade_1', // Cobalt Blue
    'shade_2', // Emerald
    'shade_3', // Amber
    'shade_4', // Violet
    'shade_5', // Rose
    'shade_6', // Teal
  ];

  static const List<_ColorSpec> _specs = [
    _ColorSpec(
      key: 'shade_1',
      label: 'Cobalt',
      lightAccent: Color(0xFF2563EB),
      darkAccent: Color(0xFF60A5FA),
      lightTitle: Color(0xFF1E3A8A),
      darkTitle: Color(0xFFDBEAFE),
    ),
    _ColorSpec(
      key: 'shade_2',
      label: 'Emerald',
      lightAccent: Color(0xFF059669),
      darkAccent: Color(0xFF34D399),
      lightTitle: Color(0xFF065F46),
      darkTitle: Color(0xFFD1FAE5),
    ),
    _ColorSpec(
      key: 'shade_3',
      label: 'Amber',
      lightAccent: Color(0xFFD97706),
      darkAccent: Color(0xFFFBBF24),
      lightTitle: Color(0xFF92400E),
      darkTitle: Color(0xFFFEF3C7),
    ),
    _ColorSpec(
      key: 'shade_4',
      label: 'Violet',
      lightAccent: Color(0xFF7C3AED),
      darkAccent: Color(0xFFA78BFA),
      lightTitle: Color(0xFF4C1D95),
      darkTitle: Color(0xFFEDE9FE),
    ),
    _ColorSpec(
      key: 'shade_5',
      label: 'Rose',
      lightAccent: Color(0xFFE11D48),
      darkAccent: Color(0xFFFB7185),
      lightTitle: Color(0xFF881337),
      darkTitle: Color(0xFFFFE4E6),
    ),
    _ColorSpec(
      key: 'shade_6',
      label: 'Teal',
      lightAccent: Color(0xFF0891B2),
      darkAccent: Color(0xFF22D3EE),
      lightTitle: Color(0xFF164E63),
      darkTitle: Color(0xFFCFFAFE),
    ),
  ];

  static List<ScheduleShade> shades({required bool isDark}) {
    return _specs.map((spec) {
      final accent = isDark ? spec.darkAccent : spec.lightAccent;
      final title = isDark ? spec.darkTitle : spec.lightTitle;
      final subtitle = isDark
          ? spec.darkTitle.withValues(alpha: 0.72)
          : spec.lightTitle.withValues(alpha: 0.72);

      if (isDark) {
        return ScheduleShade(
          key: spec.key,
          label: spec.label,
          swatch: accent,
          accentBar: accent,
          bodyBg: Color.lerp(EpicordiaColors.surfaceCardDark, accent, 0.17)!,
          hoverBg: Color.lerp(EpicordiaColors.surfaceCardDark, accent, 0.26)!,
          borderColor: accent.withValues(alpha: 0.34),
          titleColor: title,
          subtitleColor: subtitle,
        );
      } else {
        return ScheduleShade(
          key: spec.key,
          label: spec.label,
          swatch: accent,
          accentBar: accent,
          bodyBg: Color.lerp(Colors.white, accent, 0.12)!,
          hoverBg: Color.lerp(Colors.white, accent, 0.20)!,
          borderColor: accent.withValues(alpha: 0.28),
          titleColor: title,
          subtitleColor: subtitle,
        );
      }
    }).toList();
  }

  /// Resolves any stored [colorTag] (`shade_1`..`shade_6`, legacy hex, or null)
  /// into one of the 6 curated [ScheduleShade] entries.
  static ScheduleShade resolve(
    String? colorTag, {
    required bool isDark,
    String? fallbackSeed,
  }) {
    final all = shades(isDark: isDark);
    if (colorTag != null && colorTag.isNotEmpty) {
      final idx = shadeKeys.indexOf(colorTag);
      if (idx != -1) return all[idx];

      // Map legacy hex presets cleanly onto the 6 curated colors
      const legacyHexOrder = [
        '#0137c3', // Cobalt
        '#00543f', // Emerald
        '#785a00', // Amber
        '#6E96FF', // Violet
        '#ba1a1a', // Rose
        '#89f1ca', // Teal
      ];
      final legacyIdx = legacyHexOrder.indexWhere(
        (h) => h.toLowerCase() == colorTag.toLowerCase(),
      );
      if (legacyIdx != -1) return all[legacyIdx % all.length];

      int hash = 0;
      for (int i = 0; i < colorTag.length; i++) {
        hash = (hash * 31 + colorTag.codeUnitAt(i)) & 0x7fffffff;
      }
      return all[hash % all.length];
    }

    if (fallbackSeed != null && fallbackSeed.isNotEmpty) {
      int hash = 0;
      for (int i = 0; i < fallbackSeed.length; i++) {
        hash = (hash * 31 + fallbackSeed.codeUnitAt(i)) & 0x7fffffff;
      }
      return all[hash % all.length];
    }

    return all[0];
  }
}

class _ColorSpec {
  final String key;
  final String label;
  final Color lightAccent;
  final Color darkAccent;
  final Color lightTitle;
  final Color darkTitle;

  const _ColorSpec({
    required this.key,
    required this.label,
    required this.lightAccent,
    required this.darkAccent,
    required this.lightTitle,
    required this.darkTitle,
  });
}
