import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme.dart';

/// Tactile, animated folder illustration drawn with [CustomPainter].
///
/// Renders distinct visual states for:
/// - **Empty folder** (`noteCount == 0`): Recessed empty pocket, no peeking sheets.
/// - **Populated folder** (`noteCount > 0`): 1–3 fanned note sheets peeking out
///   with subtle text-line markings.
/// - **Open / hovered folder** (`isOpen == true`): Front flap tilts open and
///   peeking sheets lift upward smoothly.
class EpicordiaFolderArtwork extends StatelessWidget {
  final int noteCount;
  final int subfolderCount;
  final bool isOpen;
  final bool hasLockedNotes;
  final bool isSynced;
  final Color? accentColor;
  final double width;
  final double height;

  const EpicordiaFolderArtwork({
    super.key,
    required this.noteCount,
    this.subfolderCount = 0,
    this.isOpen = false,
    this.hasLockedNotes = false,
    this.isSynced = false,
    this.accentColor,
    this.width = 118,
    this.height = 104,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = accentColor ??
        (isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: isOpen ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, openProgress, _) {
        return SizedBox(
          width: width,
          height: height,
          child: CustomPaint(
            painter: _FolderArtworkPainter(
              noteCount: noteCount,
              subfolderCount: subfolderCount,
              openProgress: openProgress,
              hasLockedNotes: hasLockedNotes,
              isSynced: isSynced,
              isDark: isDark,
              accentColor: primary,
            ),
          ),
        );
      },
    );
  }
}

/// Crisp, lightweight 3-color Google Drive triangle icon for synced folders.
class GoogleDriveMiniIcon extends StatelessWidget {
  final double size;

  const GoogleDriveMiniIcon({super.key, this.size = 14});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GoogleDriveMiniPainter(),
      ),
    );
  }
}

class _GoogleDriveMiniPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    _paintGoogleDriveLogo(
      canvas,
      Offset(size.width / 2, size.height / 2),
      math.min(size.width, size.height),
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleDriveMiniPainter oldDelegate) => false;
}

/// Draws a clean 3-bar Google Drive triangle centered at [center] with diameter [s].
void _paintGoogleDriveLogo(Canvas canvas, Offset center, double s) {
  final r = s * 0.46;
  final top = Offset(center.dx, center.dy - r * 0.88);
  final bl = Offset(center.dx - r * 0.92, center.dy + r * 0.72);
  final br = Offset(center.dx + r * 0.92, center.dy + r * 0.72);
  final strokeW = math.max(1.8, s * 0.22);

  // Left edge (Green)
  canvas.drawLine(
    top,
    bl,
    Paint()
      ..color = const Color(0xFF0F9D58)
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round,
  );
  // Right edge (Yellow)
  canvas.drawLine(
    top,
    br,
    Paint()
      ..color = const Color(0xFFF4B400)
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round,
  );
  // Bottom edge (Blue)
  canvas.drawLine(
    bl,
    br,
    Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round,
  );
}

class _FolderArtworkPainter extends CustomPainter {
  final int noteCount;
  final int subfolderCount;
  final double openProgress;
  final bool hasLockedNotes;
  final bool isSynced;
  final bool isDark;
  final Color accentColor;

  const _FolderArtworkPainter({
    required this.noteCount,
    required this.subfolderCount,
    required this.openProgress,
    required this.hasLockedNotes,
    required this.isSynced,
    required this.isDark,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final isEmpty = noteCount == 0 && subfolderCount == 0;

    // Match the app's card color directly (clean slate-navy in dark, crisp card white in light)
    final cardColor = isDark
        ? EpicordiaColors.surfaceCardDark
        : EpicordiaColors.surfaceCardLight;
    final sunkenColor = isDark
        ? EpicordiaColors.surfaceSunkenDark
        : EpicordiaColors.surfaceSunkenLight;
    final subtleBorder = isDark
        ? EpicordiaColors.borderSubtleDark
        : EpicordiaColors.borderSubtleLight;

    final backTopColor = isDark
        ? Color.lerp(cardColor, sunkenColor, 0.35)!
        : Color.lerp(sunkenColor, subtleBorder, 0.45)!;
    final backBottomColor = isDark
        ? Color.lerp(cardColor, sunkenColor, 0.65)!
        : Color.lerp(sunkenColor, subtleBorder, 0.70)!;

    final frontTopColor = isDark
        ? Color.lerp(cardColor, Colors.white, 0.04)!
        : cardColor;
    final frontBottomColor = isDark
        ? cardColor
        : Color.lerp(cardColor, sunkenColor, 0.45)!;

    final isHoveredOrOpen = openProgress > 0.1;
    final borderColor = isDark
        ? (isHoveredOrOpen
            ? EpicordiaColors.borderStrongDark
            : EpicordiaColors.borderSubtleDark)
        : (isHoveredOrOpen
            ? EpicordiaColors.borderStrongLight
            : EpicordiaColors.borderSubtleLight);

    // 1. Soft ground shadow
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.35 : 0.10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.07, h * 0.84, w * 0.86, h * 0.11),
        const Radius.circular(10),
      ),
      shadowPaint,
    );

    // 2. Back plate with folder tab
    final backPath = _buildBackFolderPath(w, h);
    final backPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [backTopColor, backBottomColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(backPath, backPaint);

    // Subtle rim on back plate
    canvas.drawPath(
      backPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = borderColor,
    );

    // 3. Interior: either empty pocket cue OR peeking note sheets
    if (isEmpty) {
      _paintEmptyPocket(canvas, w, h);
    } else {
      _paintPeekingSheets(canvas, w, h);
    }

    // 4. Front flap (tilts open smoothly with openProgress)
    final frontPath = _buildFrontFlapPath(w, h, openProgress);

    // Drop shadow cast by front flap onto papers
    canvas.save();
    canvas.translate(0, -1.5);
    canvas.drawPath(
      frontPath,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.28 : 0.08)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.restore();

    final frontPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [frontTopColor, frontBottomColor],
      ).createShader(Rect.fromLTWH(0, h * 0.25, w, h * 0.7));
    canvas.drawPath(frontPath, frontPaint);

    // Crisp top bevel highlight on front flap
    final bevelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.20 : 0.75),
          borderColor,
        ],
      ).createShader(Rect.fromLTWH(0, h * 0.25, w, h * 0.65));
    canvas.drawPath(frontPath, bevelPaint);

    // 5. Subtle accent mark & lock / subfolder indicator on bottom-left of front flap
    _paintFrontEmblems(canvas, w, h, isEmpty);
  }

  Path _buildBackFolderPath(double w, double h) {
    final left = w * 0.04;
    final right = w * 0.96;
    final top = h * 0.06;
    final tabBottom = h * 0.19;
    final bottom = h * 0.93;
    final r = w * 0.085;
    final tabEndX = w * 0.44;
    final slopeEndX = w * 0.54;

    return Path()
      ..moveTo(left + r, top)
      ..lineTo(tabEndX - r * 0.5, top)
      ..quadraticBezierTo(tabEndX, top, tabEndX + (slopeEndX - tabEndX) * 0.45, (top + tabBottom) * 0.5)
      ..quadraticBezierTo(slopeEndX - r * 0.25, tabBottom, slopeEndX + r * 0.35, tabBottom)
      ..lineTo(right - r, tabBottom)
      ..quadraticBezierTo(right, tabBottom, right, tabBottom + r)
      ..lineTo(right, bottom - r)
      ..quadraticBezierTo(right, bottom, right - r, bottom)
      ..lineTo(left + r, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - r)
      ..lineTo(left, top + r)
      ..quadraticBezierTo(left, top, left + r, top)
      ..close();
  }

  void _paintEmptyPocket(Canvas canvas, double w, double h) {
    // Subtle dark recessed slot showing the folder is empty
    final slotRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.14, h * 0.27, w * 0.72, h * 0.18),
      Radius.circular(w * 0.04),
    );
    canvas.drawRRect(
      slotRect,
      Paint()
        ..color = isDark
            ? Colors.black.withValues(alpha: 0.22)
            : Colors.black.withValues(alpha: 0.045),
    );

    // Faint dashed outline inside when hovered/open
    if (openProgress > 0.05) {
      final dashPaint = Paint()
        ..color = accentColor.withValues(alpha: 0.30 * openProgress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            w * 0.22,
            h * (0.24 - 0.04 * openProgress),
            w * 0.56,
            h * 0.20,
          ),
          const Radius.circular(5),
        ),
        dashPaint,
      );
    }
  }

  void _paintPeekingSheets(Canvas canvas, double w, double h) {
    final totalItems = noteCount + subfolderCount;
    final sheetCount = math.min(3, math.max(1, totalItems));

    final paperBg = isDark ? const Color(0xFFF0F3F9) : const Color(0xFFFFFFFF);
    final paperBackBg = isDark ? const Color(0xFFD6DFEE) : const Color(0xFFF3F5FA);
    final lineColor = isDark
        ? const Color(0xFF94A3B8).withValues(alpha: 0.55)
        : const Color(0xFF94A3B8).withValues(alpha: 0.45);
    final sheetBorder = Colors.black.withValues(alpha: isDark ? 0.18 : 0.09);

    // Lift papers up when folder opens
    final lift = h * 0.08 * openProgress;

    // Back-left sheet (when >= 2 items)
    if (sheetCount >= 2) {
      canvas.save();
      canvas.translate(w * 0.34, h * 0.30 - lift * 0.8);
      canvas.rotate(-0.11 - 0.04 * openProgress);
      _drawSheet(
        canvas,
        Rect.fromCenter(center: Offset.zero, width: w * 0.44, height: h * 0.40),
        paperBackBg,
        sheetBorder,
        lineColor,
        showAccentHeader: false,
      );
      canvas.restore();
    }

    // Back-right sheet (when >= 3 items)
    if (sheetCount >= 3) {
      canvas.save();
      canvas.translate(w * 0.66, h * 0.29 - lift * 0.9);
      canvas.rotate(0.10 + 0.04 * openProgress);
      _drawSheet(
        canvas,
        Rect.fromCenter(center: Offset.zero, width: w * 0.44, height: h * 0.40),
        paperBackBg,
        sheetBorder,
        lineColor,
        showAccentHeader: false,
      );
      canvas.restore();
    }

    // Primary center sheet
    canvas.save();
    canvas.translate(w * 0.50, h * 0.30 - lift * 1.15);
    canvas.rotate(sheetCount == 1 ? -0.02 : 0.02 * openProgress);
    _drawSheet(
      canvas,
      Rect.fromCenter(center: Offset.zero, width: w * 0.50, height: h * 0.42),
      paperBg,
      sheetBorder,
      lineColor,
      showAccentHeader: true,
    );
    canvas.restore();
  }

  void _drawSheet(
    Canvas canvas,
    Rect rect,
    Color fill,
    Color border,
    Color lineColor, {
    required bool showAccentHeader,
  }) {
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));

    canvas.drawRRect(
      rrect.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(rrect, Paint()..color = fill);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = border,
    );

    // Subtle simulated text lines on the peeking top portion
    final left = rect.left + rect.width * 0.14;
    final top = rect.top + rect.height * 0.18;
    final fullLineW = rect.width * 0.72;

    if (showAccentHeader) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, fullLineW * 0.55, 3.0),
          const Radius.circular(1.5),
        ),
        Paint()..color = accentColor.withValues(alpha: 0.75),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top + 6.5, fullLineW, 2.2),
          const Radius.circular(1.1),
        ),
        Paint()..color = lineColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top + 11.5, fullLineW * 0.78, 2.2),
          const Radius.circular(1.1),
        ),
        Paint()..color = lineColor,
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, fullLineW * 0.7, 2.2),
          const Radius.circular(1.1),
        ),
        Paint()..color = lineColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top + 5.5, fullLineW * 0.9, 2.2),
          const Radius.circular(1.1),
        ),
        Paint()..color = lineColor,
      );
    }
  }

  Path _buildFrontFlapPath(double w, double h, double open) {
    // When open increases, the top edge tilts slightly downward and flares outward
    final topY = h * (0.26 + 0.085 * open);
    final bottomY = h * 0.93;
    final topLeftX = w * (0.04 - 0.025 * open);
    final topRightX = w * (0.96 + 0.025 * open);
    final bottomLeftX = w * 0.04;
    final bottomRightX = w * 0.96;
    final r = w * 0.085;

    return Path()
      ..moveTo(topLeftX + r, topY)
      ..lineTo(topRightX - r, topY)
      ..quadraticBezierTo(topRightX, topY, topRightX, topY + r)
      ..lineTo(bottomRightX, bottomY - r)
      ..quadraticBezierTo(bottomRightX, bottomY, bottomRightX - r, bottomY)
      ..lineTo(bottomLeftX + r, bottomY)
      ..quadraticBezierTo(bottomLeftX, bottomY, bottomLeftX, bottomY - r)
      ..lineTo(topLeftX, topY + r)
      ..quadraticBezierTo(topLeftX, topY, topLeftX + r, topY)
      ..close();
  }

  void _paintFrontEmblems(Canvas canvas, double w, double h, bool isEmpty) {
    final badgeY = h * 0.73;
    final badgeX = w * 0.14;

    // Small clean accent dot or dual-pill emblem (inspired by Knowledge Base folder badges)
    if (!isEmpty) {
      final dotRadius = math.max(3.5, w * 0.036);
      canvas.drawCircle(
        Offset(badgeX + dotRadius, badgeY),
        dotRadius,
        Paint()..color = accentColor.withValues(alpha: isDark ? 0.90 : 0.85),
      );
      if (subfolderCount > 0) {
        canvas.drawCircle(
          Offset(badgeX + dotRadius * 2.8, badgeY),
          dotRadius * 0.82,
          Paint()..color = accentColor.withValues(alpha: 0.45),
        );
      }
    } else {
      // Subtle muted dot for empty folder
      final dotRadius = math.max(3.0, w * 0.03);
      canvas.drawCircle(
        Offset(badgeX + dotRadius, badgeY),
        dotRadius,
        Paint()
          ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.14),
      );
    }

    // Google Drive badge on bottom-right if this folder is synced with Google Drive
    if (isSynced) {
      final driveCx = hasLockedNotes ? w * 0.68 : w * 0.82;
      final driveCy = h * 0.73;
      final pillRadius = math.max(9.0, w * 0.088);

      // Soft circular backing pill so the 3-color Google Drive emblem pops cleanly
      canvas.drawCircle(
        Offset(driveCx, driveCy),
        pillRadius,
        Paint()
          ..color = isDark
              ? const Color(0xFF1E222D)
              : Colors.white.withValues(alpha: 0.94),
      );
      canvas.drawCircle(
        Offset(driveCx, driveCy),
        pillRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.14),
      );
      _paintGoogleDriveLogo(canvas, Offset(driveCx, driveCy), pillRadius * 1.18);
    }

    // Subtle lock emblem on bottom-right if folder contains locked notes
    if (hasLockedNotes) {
      final lockCx = w * 0.84;
      final lockCy = h * 0.74;
      final lockPaint = Paint()
        ..color = accentColor.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(lockCx, lockCy + 1.5), width: 9, height: 7),
          const Radius.circular(1.8),
        ),
        lockPaint,
      );
      canvas.drawArc(
        Rect.fromCenter(center: Offset(lockCx, lockCy - 2), width: 5.5, height: 6),
        math.pi,
        math.pi,
        false,
        Paint()
          ..color = accentColor.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FolderArtworkPainter oldDelegate) {
    return oldDelegate.noteCount != noteCount ||
        oldDelegate.subfolderCount != subfolderCount ||
        oldDelegate.openProgress != openProgress ||
        oldDelegate.hasLockedNotes != hasLockedNotes ||
        oldDelegate.isSynced != isSynced ||
        oldDelegate.isDark != isDark ||
        oldDelegate.accentColor != accentColor;
  }
}
