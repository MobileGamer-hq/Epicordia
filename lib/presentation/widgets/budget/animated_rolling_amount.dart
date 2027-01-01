import 'package:flutter/material.dart';
import '../../../domain/budget/budget_constants.dart';

/// Displays a monetary amount in integer minor units with a smooth rolling
/// numeric transition and tabular figures so digits never jitter horizontally.
class AnimatedRollingAmount extends StatelessWidget {
  final int amountMinor;
  final String symbol;
  final TextStyle style;
  final bool showPlus;
  final Duration duration;
  final Curve curve;

  const AnimatedRollingAmount({
    super.key,
    required this.amountMinor,
    required this.style,
    this.symbol = BudgetConstants.defaultCurrencySymbol,
    this.showPlus = false,
    this.duration = const Duration(milliseconds: 520),
    this.curve = Curves.easeOutExpo,
  });

  @override
  Widget build(BuildContext context) {
    final tabularStyle = style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: amountMinor.toDouble()),
      duration: duration,
      curve: curve,
      builder: (context, value, _) {
        final formatted = BudgetConstants.formatMinor(
          value.round(),
          symbol: symbol,
          showPlus: showPlus,
        );
        return Text(
          formatted,
          style: tabularStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// Hero balance readout inspired by clean ledger typography:
/// smaller currency symbol, bold whole amount, and subtle superscript decimals.
class AnimatedHeroAmount extends StatelessWidget {
  final int amountMinor;
  final String symbol;
  final Color color;
  final double fontSize;
  final Duration duration;

  const AnimatedHeroAmount({
    super.key,
    required this.amountMinor,
    required this.symbol,
    this.color = Colors.white,
    this.fontSize = 46,
    this.duration = const Duration(milliseconds: 560),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: amountMinor.toDouble()),
      duration: duration,
      curve: Curves.easeOutExpo,
      builder: (context, value, _) {
        final rounded = value.round();
        final isNeg = rounded < 0;
        final absMinor = rounded.abs();
        final whole = absMinor ~/ 100;
        final frac = absMinor % 100;

        final s = whole.toString();
        final buf = StringBuffer();
        for (var i = 0; i < s.length; i++) {
          final posFromEnd = s.length - i;
          buf.write(s[i]);
          if (posFromEnd > 1 && posFromEnd % 3 == 1) {
            buf.write(',');
          }
        }
        final wholeStr = buf.toString();
        final fracStr = '.${frac.toString().padLeft(2, '0')}';

        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isNeg)
              Padding(
                padding: EdgeInsets.only(top: fontSize * 0.12, right: 2),
                child: Text(
                  '−',
                  style: TextStyle(
                    fontSize: fontSize * 0.56,
                    fontWeight: FontWeight.w700,
                    color: color.withValues(alpha: 0.92),
                    height: 1,
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(top: fontSize * 0.14, right: 2),
              child: Text(
                symbol,
                style: TextStyle(
                  fontSize: fontSize * 0.48,
                  fontWeight: FontWeight.w700,
                  color: color.withValues(alpha: 0.88),
                  height: 1,
                ),
              ),
            ),
            Text(
              wholeStr,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: color,
                letterSpacing: -1.4,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: fontSize * 0.12, left: 1),
              child: Text(
                fracStr,
                style: TextStyle(
                  fontSize: fontSize * 0.42,
                  fontWeight: FontWeight.w700,
                  color: color.withValues(alpha: 0.8),
                  height: 1,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Interactive 20px circular Ring matching Epicordia's Digital Zen design spec.
/// Animates smoothly from empty ring to filled primary circle with check icon.
class BudgetCheckRing extends StatelessWidget {
  final bool isChecked;
  final Color activeColor;
  final Color borderColor;
  final double size;

  const BudgetCheckRing({
    super.key,
    required this.isChecked,
    required this.activeColor,
    required this.borderColor,
    this.size = 22,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isChecked ? activeColor : Colors.transparent,
        border: Border.all(
          color: isChecked ? activeColor : borderColor,
          width: isChecked ? 1.5 : 1.6,
        ),
      ),
      child: Center(
        child: AnimatedScale(
          scale: isChecked ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutBack,
          child: Icon(
            Icons.check_rounded,
            size: size * 0.65,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
