import 'package:flutter/material.dart';

import '../theme/oled_theme.dart';

/// Lightweight, dependency-free Markdown renderer designed for GitHub release
/// notes and changelogs.
///
/// Supports `#`/`##`/`###` headings, `**bold**`, `*italic*`, `` `inline code` ``,
/// `~~strikethrough~~`, `[label](url)` links, unordered (`-`, `*`, `•`) and
/// ordered (`1.`) lists, blockquotes (`>`), horizontal rules (`---`), and
/// fenced code blocks (```` ``` ````).
class SimpleMarkdownBody extends StatelessWidget {
  final String data;
  final TextStyle? baseStyle;

  const SimpleMarkdownBody({
    super.key,
    required this.data,
    this.baseStyle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bodyStyle = (baseStyle ??
            theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              height: 1.48,
              color: OledTheme.cardTitleColor(scheme, theme.brightness),
            ) ??
            TextStyle(
              fontSize: 13,
              height: 1.48,
              color: scheme.onSurface,
            ));

    final blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    final children = <Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final isFirst = i == 0;
      if (!isFirst) {
        children.add(
          SizedBox(
            height: switch (block.type) {
              _MdBlockType.heading1 || _MdBlockType.heading2 => 12,
              _MdBlockType.heading3 => 10,
              _MdBlockType.listItem || _MdBlockType.orderedItem =>
                (blocks[i - 1].type == _MdBlockType.listItem ||
                        blocks[i - 1].type == _MdBlockType.orderedItem)
                    ? 5
                    : 8,
              _MdBlockType.divider => 10,
              _ => 8,
            },
          ),
        );
      }
      children.add(_buildBlock(block, theme, scheme, isDark, bodyStyle));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildBlock(
    _MdBlock block,
    ThemeData theme,
    ColorScheme scheme,
    bool isDark,
    TextStyle bodyStyle,
  ) {
    final titleColor = OledTheme.cardTitleColor(scheme, theme.brightness);
    final mutedColor = OledTheme.mutedMetadataColor(scheme, theme.brightness);
    final codeBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    switch (block.type) {
      case _MdBlockType.heading1:
        return Text.rich(
          TextSpan(
            children: _parseInline(
              block.text,
              bodyStyle.copyWith(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                height: 1.25,
                letterSpacing: -0.25,
                color: titleColor,
              ),
              scheme,
              codeBg,
            ),
          ),
        );
      case _MdBlockType.heading2:
        return Text.rich(
          TextSpan(
            children: _parseInline(
              block.text,
              bodyStyle.copyWith(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                height: 1.28,
                letterSpacing: -0.2,
                color: titleColor,
              ),
              scheme,
              codeBg,
            ),
          ),
        );
      case _MdBlockType.heading3:
        return Text.rich(
          TextSpan(
            children: _parseInline(
              block.text,
              bodyStyle.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                height: 1.32,
                color: scheme.primary,
              ),
              scheme,
              codeBg,
            ),
          ),
        );
      case _MdBlockType.divider:
        return Divider(
          height: 1,
          thickness: 1,
          color: scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.08),
        );
      case _MdBlockType.codeBlock:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              block.text,
              style: bodyStyle.copyWith(
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.45,
                color: titleColor,
              ),
            ),
          ),
        );
      case _MdBlockType.blockquote:
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: scheme.primary.withValues(alpha: 0.65),
                width: 3,
              ),
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: _parseInline(
                block.text,
                bodyStyle.copyWith(
                  color: mutedColor,
                  fontStyle: FontStyle.italic,
                ),
                scheme,
                codeBg,
              ),
            ),
          ),
        );
      case _MdBlockType.listItem:
        final leftIndent = (block.indentLevel * 12.0).clamp(0.0, 24.0);
        return Padding(
          padding: EdgeInsets.only(left: leftIndent),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6.5, right: 9, left: 2),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.85),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: _parseInline(block.text, bodyStyle, scheme, codeBg),
                  ),
                ),
              ),
            ],
          ),
        );
      case _MdBlockType.orderedItem:
        final leftIndent = (block.indentLevel * 12.0).clamp(0.0, 24.0);
        return Padding(
          padding: EdgeInsets.only(left: leftIndent),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  '${block.orderNumber}.',
                  style: bodyStyle.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: _parseInline(block.text, bodyStyle, scheme, codeBg),
                  ),
                ),
              ),
            ],
          ),
        );
      case _MdBlockType.paragraph:
        return Text.rich(
          TextSpan(
            children: _parseInline(block.text, bodyStyle, scheme, codeBg),
          ),
        );
    }
  }

  static List<_MdBlock> _parseBlocks(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final blocks = <_MdBlock>[];

    bool inCodeFence = false;
    final codeLines = <String>[];
    final paragraphLines = <String>[];

    void flushParagraph() {
      if (paragraphLines.isEmpty) return;
      final joined = paragraphLines.join(' ').trim();
      if (joined.isNotEmpty) {
        blocks.add(_MdBlock(type: _MdBlockType.paragraph, text: joined));
      }
      paragraphLines.clear();
    }

    final headingRe = RegExp(r'^(#{1,6})\s+(.*)$');
    final bulletRe = RegExp(r'^(\s*)[-*•+]\s+(.*)$');
    final orderedRe = RegExp(r'^(\s*)(\d+)[.)]\s+(.*)$');
    final dividerRe = RegExp(r'^\s*([-*_])\1{2,}\s*$');

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        flushParagraph();
        if (!inCodeFence) {
          inCodeFence = true;
          codeLines.clear();
        } else {
          blocks.add(
            _MdBlock(
              type: _MdBlockType.codeBlock,
              text: codeLines.join('\n'),
            ),
          );
          codeLines.clear();
          inCodeFence = false;
        }
        continue;
      }

      if (inCodeFence) {
        codeLines.add(line);
        continue;
      }

      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }

      if (dividerRe.hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const _MdBlock(type: _MdBlockType.divider, text: ''));
        continue;
      }

      final headingMatch = headingRe.firstMatch(trimmed);
      if (headingMatch != null) {
        flushParagraph();
        final level = headingMatch.group(1)!.length;
        final text = headingMatch.group(2)!.trim();
        if (text.isNotEmpty) {
          blocks.add(
            _MdBlock(
              type: level == 1
                  ? _MdBlockType.heading1
                  : (level == 2 ? _MdBlockType.heading2 : _MdBlockType.heading3),
              text: text,
            ),
          );
        }
        continue;
      }

      if (trimmed.startsWith('>')) {
        flushParagraph();
        final quoteText = trimmed.replaceFirst(RegExp(r'^>\s*'), '').trim();
        if (quoteText.isNotEmpty) {
          blocks.add(_MdBlock(type: _MdBlockType.blockquote, text: quoteText));
        }
        continue;
      }

      final bulletMatch = bulletRe.firstMatch(line);
      if (bulletMatch != null) {
        flushParagraph();
        final indent = bulletMatch.group(1)!.length ~/ 2;
        final text = bulletMatch.group(2)!.trim();
        if (text.isNotEmpty) {
          blocks.add(
            _MdBlock(
              type: _MdBlockType.listItem,
              text: text,
              indentLevel: indent,
            ),
          );
        }
        continue;
      }

      final orderedMatch = orderedRe.firstMatch(line);
      if (orderedMatch != null) {
        flushParagraph();
        final indent = orderedMatch.group(1)!.length ~/ 2;
        final orderNum = int.tryParse(orderedMatch.group(2)!) ?? 1;
        final text = orderedMatch.group(3)!.trim();
        if (text.isNotEmpty) {
          blocks.add(
            _MdBlock(
              type: _MdBlockType.orderedItem,
              text: text,
              indentLevel: indent,
              orderNumber: orderNum,
            ),
          );
        }
        continue;
      }

      paragraphLines.add(trimmed);
    }

    if (inCodeFence && codeLines.isNotEmpty) {
      blocks.add(
        _MdBlock(type: _MdBlockType.codeBlock, text: codeLines.join('\n')),
      );
    }
    flushParagraph();
    return blocks;
  }

  static final RegExp _inlineTokenRe = RegExp(
    r'(`[^`]+`|\*\*[^*]+\*\*|__[^_]+__|~~[^~]+~~|\*[^*\n]+\*|(?<!\w)_[^_\n]+_(?!\w)|\[[^\]]+\]\([^)]+\))',
  );

  static List<InlineSpan> _parseInline(
    String text,
    TextStyle style,
    ColorScheme scheme,
    Color codeBg,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _inlineTokenRe.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, match.start), style: style),
        );
      }
      final token = match.group(0)!;
      if (token.startsWith('`') && token.endsWith('`') && token.length >= 2) {
        final code = token.substring(1, token.length - 1);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: codeBg,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                code,
                style: style.copyWith(
                  fontFamily: 'monospace',
                  fontSize: (style.fontSize ?? 13) - 1.0,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        );
      } else if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        final inner = token.substring(2, token.length - 2);
        spans.addAll(
          _parseInline(
            inner,
            style.copyWith(fontWeight: FontWeight.w800),
            scheme,
            codeBg,
          ),
        );
      } else if (token.startsWith('~~') && token.endsWith('~~')) {
        final inner = token.substring(2, token.length - 2);
        spans.addAll(
          _parseInline(
            inner,
            style.copyWith(decoration: TextDecoration.lineThrough),
            scheme,
            codeBg,
          ),
        );
      } else if ((token.startsWith('*') && token.endsWith('*')) ||
          (token.startsWith('_') && token.endsWith('_'))) {
        final inner = token.substring(1, token.length - 1);
        spans.addAll(
          _parseInline(
            inner,
            style.copyWith(fontStyle: FontStyle.italic),
            scheme,
            codeBg,
          ),
        );
      } else if (token.startsWith('[')) {
        final closeBracket = token.indexOf('](');
        if (closeBracket > 1) {
          final label = token.substring(1, closeBracket);
          spans.add(
            TextSpan(
              text: label,
              style: style.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
                decorationColor: scheme.primary.withValues(alpha: 0.65),
              ),
            ),
          );
        } else {
          spans.add(TextSpan(text: token, style: style));
        }
      } else {
        spans.add(TextSpan(text: token, style: style));
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: style));
    }
    return spans;
  }
}

enum _MdBlockType {
  heading1,
  heading2,
  heading3,
  paragraph,
  listItem,
  orderedItem,
  blockquote,
  codeBlock,
  divider,
}

class _MdBlock {
  final _MdBlockType type;
  final String text;
  final int indentLevel;
  final int orderNumber;

  const _MdBlock({
    required this.type,
    required this.text,
    this.indentLevel = 0,
    this.orderNumber = 1,
  });
}
