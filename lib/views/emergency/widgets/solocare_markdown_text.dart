import 'package:flutter/material.dart';

/// Nhóm 30: Widget render Markdown siêu nhẹ bằng `SelectableText.rich` cho SoloCare AI 3.0.
/// Hỗ trợ **đậm**, *nghiêng*, `mã`, tiêu đề ###, danh sách gạch đầu dòng & đánh số,
/// tự thích ứng màu Light/Dark và tôn trọng textScaleFactor lớn cho người cao tuổi.
class SoloCareMarkdownText extends StatelessWidget {
  const SoloCareMarkdownText({
    super.key,
    required this.text,
    required this.baseStyle,
    this.accentColor = const Color(0xFF10B981),
    this.codeBackgroundColor,
  });

  final String text;
  final TextStyle baseStyle;
  final Color accentColor;
  final Color? codeBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final codeBg = codeBackgroundColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.06));

    final spans = _parseDocument(text, baseStyle, accentColor, codeBg);
    return SelectableText.rich(
      TextSpan(style: baseStyle, children: spans),
    );
  }

  static List<InlineSpan> _parseDocument(
    String raw,
    TextStyle baseStyle,
    Color accentColor,
    Color codeBg,
  ) {
    final normalized = raw.replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    final spans = <InlineSpan>[];

    for (var i = 0; i < lines.length; i++) {
      var line = lines[i];

      // Headings: ### Title / ## Title / # Title
      final headingMatch = RegExp(r'^\s{0,3}#{1,3}\s+(.+)$').firstMatch(line);
      if (headingMatch != null) {
        final content = headingMatch.group(1)!.trim();
        spans.addAll(
          _parseInline(
            content,
            baseStyle.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: (baseStyle.fontSize ?? 13.5) + 1.0,
            ),
            accentColor,
            codeBg,
          ),
        );
      } else {
        // Bullet list items (- item or * item)
        final bulletMatch = RegExp(r'^\s*[-*•]\s+(.+)$').firstMatch(line);
        if (bulletMatch != null) {
          spans.add(
            TextSpan(
              text: '• ',
              style: baseStyle.copyWith(
                color: accentColor,
                fontWeight: FontWeight.w900,
              ),
            ),
          );
          spans.addAll(_parseInline(bulletMatch.group(1)!, baseStyle, accentColor, codeBg));
        } else {
          // Numbered list items (1. item)
          final numMatch = RegExp(r'^\s*(\d+\.)\s+(.+)$').firstMatch(line);
          if (numMatch != null) {
            spans.add(
              TextSpan(
                text: '${numMatch.group(1)} ',
                style: baseStyle.copyWith(
                  color: accentColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
            );
            spans.addAll(_parseInline(numMatch.group(2)!, baseStyle, accentColor, codeBg));
          } else {
            spans.addAll(_parseInline(line, baseStyle, accentColor, codeBg));
          }
        }
      }

      if (i < lines.length - 1) {
        spans.add(const TextSpan(text: '\n'));
      }
    }

    return spans;
  }

  static final RegExp _inlineRegex = RegExp(
    r'(\*\*[^*\n]+?\*\*|__[^_\n]+?__|`[^`\n]+?`|\*[^*\n]+?\*)',
  );

  static List<InlineSpan> _parseInline(
    String line,
    TextStyle style,
    Color accentColor,
    Color codeBg,
  ) {
    final result = <InlineSpan>[];
    var cursor = 0;

    for (final match in _inlineRegex.allMatches(line)) {
      if (match.start > cursor) {
        final plain = _cleanDanglingTokens(line.substring(cursor, match.start));
        if (plain.isNotEmpty) {
          result.add(TextSpan(text: plain, style: style));
        }
      }

      final token = match.group(0)!;
      if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        final inner = token.substring(2, token.length - 2);
        result.add(
          TextSpan(
            text: inner,
            style: style.copyWith(fontWeight: FontWeight.w800),
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        final inner = token.substring(1, token.length - 1);
        result.add(
          TextSpan(
            text: ' $inner ',
            style: style.copyWith(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 13.5) - 0.5,
              fontWeight: FontWeight.w700,
              backgroundColor: codeBg,
            ),
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        final inner = token.substring(1, token.length - 1);
        result.add(
          TextSpan(
            text: inner,
            style: style.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      }

      cursor = match.end;
    }

    if (cursor < line.length) {
      final tail = _cleanDanglingTokens(line.substring(cursor));
      if (tail.isNotEmpty) {
        result.add(TextSpan(text: tail, style: style));
      }
    }

    return result;
  }

  /// Loại bỏ dấu `**` lẻ bị cắt giữa chừng để không bao giờ lộ ký tự Markdown thô trên UI
  static String _cleanDanglingTokens(String segment) {
    return segment.replaceAll('**', '').replaceAll('__', '');
  }
}
