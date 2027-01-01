import 'package:flutter/material.dart';
import '../theme.dart';

/// Obsidian-style "Live Preview" [TextEditingController].
///
/// Formats Markdown in real time as the user types:
/// - **Non-active tokens / lines**: Markdown delimiters (`# `, `**`, `*`, `~~`,
///   `==`, `<u>`/`</u>`, `++`, `` ` ``) are visually collapsed while preserving
///   exact string offsets so cursor positioning & selection stay 100% accurate.
/// - **Active token where the cursor sits**: Delimiters gently appear dimmed so
///   the user can edit formatting effortlessly.
///
/// Supports: Headings (`#`–`######`), Bold (`**text**`), Italic (`*text*`),
/// Underline (`<u>text</u>` or `++text++`), Highlight (`==text==`),
/// Strikethrough (`~~text~~`), Inline Code (`` `code` ``), Links (`[label](url)`),
/// Bullets (`-`, `*`, `+`), Numbered lists (`1.`), Checklists (`[ ]`, `[x]`),
/// and Blockquotes (`>`).
class MarkdownTextEditingController extends TextEditingController {
  MarkdownTextEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseStyle = style ??
        TextStyle(
          fontSize: 16,
          height: 1.7,
          color: isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight,
        );

    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;
    final syntaxColor = (baseStyle.color ?? Colors.grey).withValues(alpha: 0.32);
    final hiddenSyntaxStyle = baseStyle.copyWith(
      color: Colors.transparent,
      fontSize: 0.01,
      letterSpacing: 0,
    );
    final highlightBg = isDark
        ? const Color(0xFFFACC15).withValues(alpha: 0.30)
        : const Color(0xFFFDE047).withValues(alpha: 0.55);
    final codeBg = isDark
        ? EpicordiaColors.surfaceCardDark
        : EpicordiaColors.surfaceSunkenLight;

    if (text.isEmpty) {
      return TextSpan(style: baseStyle, text: '');
    }

    final selStart = selection.isValid ? selection.start : -1;
    final selEnd = selection.isValid ? selection.end : -1;

    final lines = text.split('\n');
    final lineSpans = <TextSpan>[];
    int offset = 0;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineStart = offset;
      final lineEnd = offset + line.length;
      final isCursorOnLine =
          selStart != -1 && selEnd >= lineStart && selStart <= lineEnd;

      lineSpans.add(
        _formatLine(
          line: line,
          lineStart: lineStart,
          selStart: selStart,
          selEnd: selEnd,
          isCursorOnLine: isCursorOnLine,
          baseStyle: baseStyle,
          activeBlue: activeBlue,
          syntaxColor: syntaxColor,
          hiddenSyntaxStyle: hiddenSyntaxStyle,
          highlightBg: highlightBg,
          codeBg: codeBg,
        ),
      );

      offset = lineEnd + 1; // +1 for '\n'
      if (i < lines.length - 1) {
        lineSpans.add(const TextSpan(text: '\n'));
      }
    }

    return TextSpan(style: baseStyle, children: lineSpans);
  }

  TextSpan _formatLine({
    required String line,
    required int lineStart,
    required int selStart,
    required int selEnd,
    required bool isCursorOnLine,
    required TextStyle baseStyle,
    required Color activeBlue,
    required Color syntaxColor,
    required TextStyle hiddenSyntaxStyle,
    required Color highlightBg,
    required Color codeBg,
  }) {
    if (line.isEmpty) {
      return TextSpan(text: '', style: baseStyle);
    }

    // 1. Headings (# Heading .. ###### Heading)
    final headingMatch = RegExp(r'^(#{1,6})(\s+)(.*)$').firstMatch(line);
    if (headingMatch != null) {
      final hashes = headingMatch.group(1)!;
      final space = headingMatch.group(2)!;
      final content = headingMatch.group(3)!;
      final prefixLen = hashes.length + space.length;

      final double scale = switch (hashes.length) {
        1 => 1.48,
        2 => 1.32,
        3 => 1.18,
        _ => 1.10,
      };

      final headingStyle = baseStyle.copyWith(
        fontSize: (baseStyle.fontSize ?? 16) * scale,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.35,
      );

      final prefixStyle = isCursorOnLine
          ? headingStyle.copyWith(color: syntaxColor, fontWeight: FontWeight.w500)
          : hiddenSyntaxStyle;

      return TextSpan(
        style: headingStyle,
        children: [
          TextSpan(text: '$hashes$space', style: prefixStyle),
          ..._formatInline(
            text: content,
            contentStart: lineStart + prefixLen,
            selStart: selStart,
            selEnd: selEnd,
            baseStyle: headingStyle,
            activeBlue: activeBlue,
            syntaxColor: syntaxColor,
            hiddenSyntaxStyle: hiddenSyntaxStyle,
            highlightBg: highlightBg,
            codeBg: codeBg,
          ),
        ],
      );
    }

    // 2. Checklist items ([ ] todo, [x] done)
    final checkMatch = RegExp(r'^(\[([ xX])\])(\s+)(.*)$').firstMatch(line);
    if (checkMatch != null) {
      final isDone = checkMatch.group(2)!.toLowerCase() == 'x';
      final prefix = checkMatch.group(1)!;
      final space = checkMatch.group(3)!;
      final content = checkMatch.group(4)!;
      final prefixLen = prefix.length + space.length;

      final checkStyle = isDone
          ? baseStyle.copyWith(
              decoration: TextDecoration.lineThrough,
              color: baseStyle.color?.withValues(alpha: 0.52),
            )
          : baseStyle;

      return TextSpan(
        style: checkStyle,
        children: [
          TextSpan(
            text: prefix,
            style: baseStyle.copyWith(
              color: isDone ? activeBlue : syntaxColor,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(text: space, style: checkStyle),
          ..._formatInline(
            text: content,
            contentStart: lineStart + prefixLen,
            selStart: selStart,
            selEnd: selEnd,
            baseStyle: checkStyle,
            activeBlue: activeBlue,
            syntaxColor: syntaxColor,
            hiddenSyntaxStyle: hiddenSyntaxStyle,
            highlightBg: highlightBg,
            codeBg: codeBg,
          ),
        ],
      );
    }

    // 3. Bullet list items (- item, * item, + item)
    final bulletMatch = RegExp(r'^([\*\-\+])(\s+)(.*)$').firstMatch(line);
    if (bulletMatch != null) {
      final bullet = bulletMatch.group(1)!;
      final space = bulletMatch.group(2)!;
      final content = bulletMatch.group(3)!;
      final prefixLen = bullet.length + space.length;

      return TextSpan(
        style: baseStyle,
        children: [
          TextSpan(
            text: bullet,
            style: baseStyle.copyWith(
              color: activeBlue,
              fontWeight: FontWeight.w900,
            ),
          ),
          TextSpan(text: space, style: baseStyle),
          ..._formatInline(
            text: content,
            contentStart: lineStart + prefixLen,
            selStart: selStart,
            selEnd: selEnd,
            baseStyle: baseStyle,
            activeBlue: activeBlue,
            syntaxColor: syntaxColor,
            hiddenSyntaxStyle: hiddenSyntaxStyle,
            highlightBg: highlightBg,
            codeBg: codeBg,
          ),
        ],
      );
    }

    // 4. Numbered list items (1. item)
    final numberMatch = RegExp(r'^(\d+\.)(\s+)(.*)$').firstMatch(line);
    if (numberMatch != null) {
      final numPrefix = numberMatch.group(1)!;
      final space = numberMatch.group(2)!;
      final content = numberMatch.group(3)!;
      final prefixLen = numPrefix.length + space.length;

      return TextSpan(
        style: baseStyle,
        children: [
          TextSpan(
            text: numPrefix,
            style: baseStyle.copyWith(
              color: activeBlue,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(text: space, style: baseStyle),
          ..._formatInline(
            text: content,
            contentStart: lineStart + prefixLen,
            selStart: selStart,
            selEnd: selEnd,
            baseStyle: baseStyle,
            activeBlue: activeBlue,
            syntaxColor: syntaxColor,
            hiddenSyntaxStyle: hiddenSyntaxStyle,
            highlightBg: highlightBg,
            codeBg: codeBg,
          ),
        ],
      );
    }

    // 5. Blockquote (> quote)
    final quoteMatch = RegExp(r'^(>)(\s*)(.*)$').firstMatch(line);
    if (quoteMatch != null) {
      final quoteSymbol = quoteMatch.group(1)!;
      final space = quoteMatch.group(2)!;
      final content = quoteMatch.group(3)!;
      final prefixLen = quoteSymbol.length + space.length;

      final quoteStyle = baseStyle.copyWith(
        fontStyle: FontStyle.italic,
        color: baseStyle.color?.withValues(alpha: 0.78),
      );

      return TextSpan(
        style: quoteStyle,
        children: [
          TextSpan(
            text: quoteSymbol,
            style: quoteStyle.copyWith(color: activeBlue, fontWeight: FontWeight.w900),
          ),
          TextSpan(text: space, style: quoteStyle),
          ..._formatInline(
            text: content,
            contentStart: lineStart + prefixLen,
            selStart: selStart,
            selEnd: selEnd,
            baseStyle: quoteStyle,
            activeBlue: activeBlue,
            syntaxColor: syntaxColor,
            hiddenSyntaxStyle: hiddenSyntaxStyle,
            highlightBg: highlightBg,
            codeBg: codeBg,
          ),
        ],
      );
    }

    // Default paragraph line with live inline formatting
    return TextSpan(
      style: baseStyle,
      children: _formatInline(
        text: line,
        contentStart: lineStart,
        selStart: selStart,
        selEnd: selEnd,
        baseStyle: baseStyle,
        activeBlue: activeBlue,
        syntaxColor: syntaxColor,
        hiddenSyntaxStyle: hiddenSyntaxStyle,
        highlightBg: highlightBg,
        codeBg: codeBg,
      ),
    );
  }

  List<TextSpan> _formatInline({
    required String text,
    required int contentStart,
    required int selStart,
    required int selEnd,
    required TextStyle baseStyle,
    required Color activeBlue,
    required Color syntaxColor,
    required TextStyle hiddenSyntaxStyle,
    required Color highlightBg,
    required Color codeBg,
  }) {
    if (text.isEmpty) return [TextSpan(text: '', style: baseStyle)];

    final spans = <TextSpan>[];
    final inlineRegex = RegExp(
      r'(\*\*[^\n]+?\*\*)|(==[^\n]+?==)|(\+\+[^\n]+?\+\+)|(<u>[^\n]+?</u>)|(\*[^\*\n]+?\*)|(~~[^\n]+?~~)|(`[^\n`]+?`)|(\[[^\]\n]+?\]\([^\)\n]+?\))',
    );

    int lastIndex = 0;

    for (final match in inlineRegex.allMatches(text)) {
      if (match.start > lastIndex) {
        spans.add(TextSpan(
          text: text.substring(lastIndex, match.start),
          style: baseStyle,
        ));
      }

      final matchedStr = match.group(0)!;
      final tokenAbsStart = contentStart + match.start;
      final tokenAbsEnd = contentStart + match.end;
      final isCursorInsideToken =
          selStart != -1 && selEnd >= tokenAbsStart && selStart <= tokenAbsEnd;
      final delimStyle = isCursorInsideToken
          ? baseStyle.copyWith(color: syntaxColor)
          : hiddenSyntaxStyle;

      if (matchedStr.startsWith('**') && matchedStr.endsWith('**') && matchedStr.length >= 4) {
        final inner = matchedStr.substring(2, matchedStr.length - 2);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '**', style: delimStyle),
            TextSpan(text: inner, style: baseStyle.copyWith(fontWeight: FontWeight.w800)),
            TextSpan(text: '**', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('==') && matchedStr.endsWith('==') && matchedStr.length >= 4) {
        // Highlight
        final inner = matchedStr.substring(2, matchedStr.length - 2);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '==', style: delimStyle),
            TextSpan(
              text: inner,
              style: baseStyle.copyWith(backgroundColor: highlightBg),
            ),
            TextSpan(text: '==', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('++') && matchedStr.endsWith('++') && matchedStr.length >= 4) {
        // Underline (short syntax)
        final inner = matchedStr.substring(2, matchedStr.length - 2);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '++', style: delimStyle),
            TextSpan(
              text: inner,
              style: baseStyle.copyWith(
                decoration: TextDecoration.underline,
                decorationThickness: 1.5,
              ),
            ),
            TextSpan(text: '++', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('<u>') && matchedStr.endsWith('</u>') && matchedStr.length >= 7) {
        // Underline (HTML markdown syntax)
        final inner = matchedStr.substring(3, matchedStr.length - 4);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '<u>', style: delimStyle),
            TextSpan(
              text: inner,
              style: baseStyle.copyWith(
                decoration: TextDecoration.underline,
                decorationThickness: 1.5,
              ),
            ),
            TextSpan(text: '</u>', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('*') && matchedStr.endsWith('*') && matchedStr.length >= 2) {
        final inner = matchedStr.substring(1, matchedStr.length - 1);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '*', style: delimStyle),
            TextSpan(text: inner, style: baseStyle.copyWith(fontStyle: FontStyle.italic)),
            TextSpan(text: '*', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('~~') && matchedStr.endsWith('~~') && matchedStr.length >= 4) {
        final inner = matchedStr.substring(2, matchedStr.length - 2);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '~~', style: delimStyle),
            TextSpan(text: inner, style: baseStyle.copyWith(decoration: TextDecoration.lineThrough)),
            TextSpan(text: '~~', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('`') && matchedStr.endsWith('`') && matchedStr.length >= 2) {
        final inner = matchedStr.substring(1, matchedStr.length - 1);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '`', style: delimStyle),
            TextSpan(
              text: inner,
              style: baseStyle.copyWith(
                fontFamily: 'monospace',
                fontSize: (baseStyle.fontSize ?? 16) * 0.9,
                backgroundColor: codeBg,
                color: activeBlue,
              ),
            ),
            TextSpan(text: '`', style: delimStyle),
          ],
        ));
      } else if (matchedStr.startsWith('[') && matchedStr.contains('](') && matchedStr.endsWith(')')) {
        final closeBracket = matchedStr.indexOf(']');
        final label = matchedStr.substring(1, closeBracket);
        final urlPart = matchedStr.substring(closeBracket + 1);
        spans.add(TextSpan(
          children: [
            TextSpan(text: '[', style: delimStyle),
            TextSpan(
              text: label,
              style: baseStyle.copyWith(
                color: activeBlue,
                decoration: TextDecoration.underline,
                fontWeight: FontWeight.w500,
              ),
            ),
            TextSpan(text: ']$urlPart', style: delimStyle),
          ],
        ));
      } else {
        spans.add(TextSpan(text: matchedStr, style: baseStyle));
      }

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      spans.add(TextSpan(
        text: text.substring(lastIndex),
        style: baseStyle,
      ));
    }

    return spans;
  }
}
