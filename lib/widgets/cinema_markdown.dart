import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/cinema_theme.dart';

/// Zero-dependency cinema-themed GitHub Release Markdown renderer.
/// Supports headings, bullet/numbered lists, bold, italic, inline code,
/// fenced code blocks, links, blockquotes, and horizontal rules.
class CinemaMarkdown extends StatelessWidget {
  const CinemaMarkdown({
    super.key,
    required this.data,
    this.accentColor = CinemaColors.crimson,
    this.onTapLink,
  });

  final String data;
  final Color accentColor;
  final ValueChanged<String>? onTapLink;

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return const Text(
        'No release notes published.',
        style: TextStyle(fontSize: 13.5, color: CinemaColors.textDim),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          _buildBlock(blocks[i]),
          if (i < blocks.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildBlock(_MdBlock block) {
    switch (block.kind) {
      case _MdKind.heading:
        final size = block.level == 1
            ? 18.0
            : block.level == 2
                ? 15.5
                : 14.0;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(
            _parseInline(
              block.text,
              baseStyle: TextStyle(
                fontSize: size,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: CinemaColors.text,
                height: 1.3,
              ),
            ),
          ),
        );

      case _MdKind.codeBlock:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: const Color(0xFF07070D),
            border: Border.all(color: CinemaColors.border),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              block.text,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: Color(0xFFE2E8F0),
                height: 1.48,
              ),
            ),
          ),
        );

      case _MdKind.quote:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: accentColor.withValues(alpha: 0.7), width: 3)),
            color: Colors.white.withValues(alpha: 0.03),
          ),
          child: Text.rich(
            _parseInline(
              block.text,
              baseStyle: const TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: CinemaColors.textMuted,
                height: 1.5,
              ),
            ),
          ),
        );

      case _MdKind.divider:
        return const Divider(height: 8, color: CinemaColors.border);

      case _MdKind.listItem:
        return Padding(
          padding: EdgeInsets.only(left: (block.indent * 12.0).clamp(0, 36)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 9),
                child: block.marker != null
                    ? Text(
                        block.marker!,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      )
                    : Container(
                        width: 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accentColor,
                        ),
                      ),
              ),
              Expanded(
                child: Text.rich(
                  _parseInline(
                    block.text,
                    baseStyle: const TextStyle(
                      fontSize: 13.5,
                      color: CinemaColors.textMuted,
                      height: 1.52,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

      case _MdKind.paragraph:
        return Text.rich(
          _parseInline(
            block.text,
            baseStyle: const TextStyle(
              fontSize: 13.5,
              color: CinemaColors.textMuted,
              height: 1.55,
            ),
          ),
        );
    }
  }

  TextSpan _parseInline(String text, {required TextStyle baseStyle}) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'(`[^`]+`)|(\*\*[^*]+\*\*)|(__[^_]+__)|(\[[^\]]+\]\([^)]+\))|(\*[^*\s][^*]*\*)',
    );
    var cursor = 0;

    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: baseStyle));
      }
      final token = m.group(0)!;
      if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: CinemaColors.border),
              ),
              child: Text(
                token.substring(1, token.length - 1),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  color: Color(0xFFFDE68A),
                ),
              ),
            ),
          ),
        );
      } else if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w700,
              color: CinemaColors.text,
            ),
          ),
        );
      } else if (token.startsWith('[') && token.contains('](')) {
        final split = token.indexOf('](');
        final label = token.substring(1, split);
        final url = token.substring(split + 2, token.length - 1).trim();
        spans.add(
          TextSpan(
            text: label,
            style: baseStyle.copyWith(
              color: CinemaColors.sky,
              decoration: TextDecoration.underline,
              decorationColor: CinemaColors.sky.withValues(alpha: 0.6),
              fontWeight: FontWeight.w600,
            ),
            recognizer: onTapLink != null
                ? (TapGestureRecognizer()..onTap = () => onTapLink!(url))
                : null,
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else {
        spans.add(TextSpan(text: token, style: baseStyle));
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }

    return TextSpan(children: spans, style: baseStyle);
  }

  static List<_MdBlock> _parseBlocks(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final out = <_MdBlock>[];
    final paraBuf = <String>[];

    void flushParagraph() {
      if (paraBuf.isEmpty) return;
      final joined = paraBuf.join('\n').trim();
      if (joined.isNotEmpty) {
        out.add(_MdBlock(_MdKind.paragraph, joined));
      }
      paraBuf.clear();
    }

    var inCode = false;
    final codeBuf = <String>[];

    for (final line in lines) {
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        if (!inCode) {
          flushParagraph();
          inCode = true;
          codeBuf.clear();
        } else {
          out.add(_MdBlock(_MdKind.codeBlock, codeBuf.join('\n').trimRight()));
          inCode = false;
          codeBuf.clear();
        }
        continue;
      }

      if (inCode) {
        codeBuf.add(line);
        continue;
      }

      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }

      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        flushParagraph();
        out.add(const _MdBlock(_MdKind.divider, ''));
        continue;
      }

      final heading = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (heading != null) {
        flushParagraph();
        out.add(_MdBlock(
          _MdKind.heading,
          heading.group(2)!.trim(),
          level: heading.group(1)!.length,
        ));
        continue;
      }

      if (trimmed.startsWith('>')) {
        flushParagraph();
        out.add(_MdBlock(_MdKind.quote, trimmed.replaceFirst(RegExp(r'^>\s*'), '')));
        continue;
      }

      final bullet = RegExp(r'^(\s*)[-*+]\s+(.+)$').firstMatch(line);
      if (bullet != null) {
        flushParagraph();
        final indent = (bullet.group(1)?.length ?? 0) ~/ 2;
        out.add(_MdBlock(_MdKind.listItem, bullet.group(2)!.trim(), indent: indent));
        continue;
      }

      final numbered = RegExp(r'^(\s*)(\d+\.)\s+(.+)$').firstMatch(line);
      if (numbered != null) {
        flushParagraph();
        final indent = (numbered.group(1)?.length ?? 0) ~/ 2;
        out.add(_MdBlock(
          _MdKind.listItem,
          numbered.group(3)!.trim(),
          indent: indent,
          marker: numbered.group(2),
        ));
        continue;
      }

      paraBuf.add(trimmed);
    }

    if (inCode && codeBuf.isNotEmpty) {
      out.add(_MdBlock(_MdKind.codeBlock, codeBuf.join('\n').trimRight()));
    }
    flushParagraph();
    return out;
  }
}

enum _MdKind { heading, paragraph, listItem, codeBlock, quote, divider }

class _MdBlock {
  const _MdBlock(
    this.kind,
    this.text, {
    this.level = 1,
    this.indent = 0,
    this.marker,
  });

  final _MdKind kind;
  final String text;
  final int level;
  final int indent;
  final String? marker;
}
