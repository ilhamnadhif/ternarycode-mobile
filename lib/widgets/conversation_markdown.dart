import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:highlight/highlight.dart' as syntax;
import 'package:intl/intl.dart' show Bidi;
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';

final _plain = RegExp(r'^[\p{L}\p{N}][\p{L}\p{M}\p{N} ,!?]*$', unicode: true);
final _firstLetter = RegExp(r'\p{L}', unicode: true);

/// Pick a direction per paragraph. Emoji, numbers and Markdown punctuation
/// before the first word have no bearing on the reading direction.
TextDirection messageDirection(String text) {
  final first = _firstLetter.stringMatch(text);
  return first != null && Bidi.startsWithRtl(first)
      ? TextDirection.rtl
      : TextDirection.ltr;
}

class ConversationMarkdown extends StatelessWidget {
  const ConversationMarkdown(
    this.text, {
    super.key,
    this.compact = false,
    this.fitContent = false,
    this.onFileLink,
  });

  final String text;
  final bool compact;
  final bool fitContent;
  final bool Function(String)? onFileLink;

  static TextDirection _paragraphDirection(InlineSpan span) =>
      messageDirection(span.toPlainText(includeSemanticsLabels: false));

  static Future<void> _open(BuildContext context, String? target) async {
    final uri = Uri.tryParse(target ?? '');
    if (uri == null ||
        !const ['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Open shared files from the attachment list.'),
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open link?'),
        content: SingleChildScrollView(
          child: SelectableText(
            uri.toString(),
            textDirection: TextDirection.ltr,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // A paired device may have no handler for external URLs.
    }
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Unable to open link.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final prose = TextStyle(
      fontFamily: SlateTypography.sans,
      fontFamilyFallback: SlateTypography.fallback,
      color: c.text,
      fontSize: compact ? 14 : 16,
      height: 1.44,
      letterSpacing: 0,
    );
    // Short, unformatted messages are common in long histories. Avoid the
    // Markdown parser for plain lines while preserving native text selection.
    if (_plain.hasMatch(text)) {
      return SelectableText(
        text,
        style: prose,
        textDirection: messageDirection(text),
      );
    }
    final mono = SlateTypography.data(
      c,
      size: compact ? 12 : 13,
      color: c.text,
    ).copyWith(height: 1.5, letterSpacing: 0);
    return Directionality(
      textDirection: messageDirection(text),
      child: MarkdownBody(
        data: text,
        selectable: true,
        fitContent: fitContent,
        softLineBreak: true,
        paragraphDirectionBuilder: _paragraphDirection,
        builders: {'pre': _CodeBuilder()},
        // Remote Markdown never fetches arbitrary images. Published attachments
        // are resolved by message ID through the authenticated Companion API.
        imageBuilder: (uri, title, alt) => Text(
          (alt ?? '').isEmpty ? title ?? 'Image' : alt!,
          style: prose.copyWith(color: c.text2),
        ),
        onTapLink: (_, url, _) {
          if (url != null && onFileLink?.call(url) == true) return;
          _open(context, url);
        },
        styleSheet: MarkdownStyleSheet(
          p: prose,
          h1: SlateTypography.title(c, size: compact ? 17 : 21),
          h2: SlateTypography.title(c, size: compact ? 16 : 18),
          h3: SlateTypography.title(c, size: compact ? 15 : 16),
          h4: prose.copyWith(fontWeight: FontWeight.w600),
          h5: prose.copyWith(fontWeight: FontWeight.w600),
          h6: prose.copyWith(fontWeight: FontWeight.w600, color: c.text2),
          strong: const TextStyle(fontWeight: FontWeight.w600),
          blockSpacing: 6,
          listIndent: 18,
          listBulletPadding: const EdgeInsets.only(right: 3),
          listBullet: prose.copyWith(color: c.text2),
          a: TextStyle(
            color: c.accentText,
            decoration: TextDecoration.underline,
          ),
          code: mono.copyWith(backgroundColor: c.inset),
          codeblockPadding: EdgeInsets.zero,
          codeblockDecoration: BoxDecoration(
            color: c.inset,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.lineSubtle),
          ),
          blockquoteDecoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: c.lineStrong, width: 3),
            ),
          ),
          blockquote: prose.copyWith(color: c.text2),
          tableHead: prose.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          tableBody: prose.copyWith(fontSize: 13),
          tableHeadAlign: TextAlign.start,
          tableBorder: TableBorder.all(color: c.line),
          tableColumnWidth: const IntrinsicColumnWidth(),
          tableCellsPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          tableHeadCellsDecoration: BoxDecoration(color: c.raised),
        ),
      ),
    );
  }
}

class _CodeBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = element.children?.whereType<md.Element>().firstOrNull;
    final lang =
        code?.attributes['class']
            ?.replaceFirst('language-', '')
            .trim()
            .toLowerCase() ??
        '';
    final source = element.textContent;
    return _CodeBlock(
      language: lang,
      source: source.endsWith('\n')
          ? source.substring(0, source.length - 1)
          : source,
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.language, required this.source});
  final String language;
  final String source;

  TextSpan _highlight(SlateColors c) {
    final style = SlateTypography.data(
      c,
      size: 13,
      color: c.termFg,
    ).copyWith(height: 1.55, letterSpacing: 0);
    TextSpan part(syntax.Node node) {
      final color = switch (node.className) {
        'keyword' || 'built_in' || 'selector-tag' || 'tag' => c.termMag,
        'string' || 'addition' || 'regexp' => c.termGreen,
        'number' || 'literal' || 'type' => c.termYellow,
        'attr' || 'attribute' || 'name' || 'title' => c.termBlue,
        'params' || 'symbol' || 'meta' => c.termCyan,
        'deletion' => c.termRed,
        'comment' || 'quote' => c.text3,
        _ => null,
      };
      return TextSpan(
        text: node.value,
        style: color == null ? null : TextStyle(color: color),
        children: node.children?.map(part).toList(),
      );
    }

    if (language.isNotEmpty && source.length <= 12288) {
      try {
        final nodes = syntax.highlight.parse(source, language: language).nodes;
        final span = TextSpan(
          style: style,
          children: nodes?.map(part).toList(),
        );
        if (span.toPlainText() == source) return span;
      } catch (_) {
        // A partial code fence must remain readable while a response streams.
      }
    }
    return TextSpan(text: source, style: style);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    language.isEmpty ? 'Code' : language,
                    style: SlateTypography.data(c, color: c.text2),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Copy code',
                  icon: const Icon(Icons.content_copy, size: 16),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: source));
                    if (context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('Code copied'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.lineSubtle),
          ScrollableCodeText(_highlight(c), padding: const EdgeInsets.all(10)),
        ],
      ),
    );
  }
}

/// Keep selection outside the scroll view. On Android a selectable child
/// otherwise claims horizontal swipes before the scroll view sees them.
class ScrollableCodeText extends StatelessWidget {
  const ScrollableCodeText(this.text, {super.key, this.padding});

  final TextSpan text;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Text.rich(text, textDirection: TextDirection.ltr),
    ),
  );
}
