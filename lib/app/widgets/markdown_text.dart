import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';

/// Markdown written by a user. Links open in the browser.
class MarkdownText extends StatelessWidget {
  const MarkdownText(this.source, {super.key, this.isSmall = false});

  final String source;

  /// Whether to take little space, as in a comment.
  final bool isSmall;

  @override
  Widget build(BuildContext context) {
    final text = isSmall
        ? TextStyle(fontSize: 14, height: 19 / 14, color: context.colors.ink)
        : TextStyle(fontSize: 16, height: 1.5, color: context.colors.ink);
    TextStyle heading(double size) =>
        text.copyWith(fontSize: size, height: 1.3, fontWeight: FontWeight.w700);
    return MarkdownBody(
      data: source,
      blockSyntaxes: const [_HtmlAsText()],
      inlineSyntaxes: [
        _Hidden(_comment),
        _BitbucketEmoji(),
        _Hidden(_attributes),
        md.EmojiSyntax(),
      ],
      onTapLink: (_, href, _) => unawaited(_open(context, href)),
      // Images on Bitbucket need the user's sign-in, so only their description
      // is shown.
      imageBuilder: (_, _, alt) => Text(
        alt == null || alt.isEmpty ? '[image]' : '[image: $alt]',
        style: text.copyWith(color: context.colors.mutedInk),
      ),
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: text,
        listBullet: text,
        // Room for two digits.
        listIndent: MediaQuery.textScalerOf(context).scale(28),
        tableHead: text.copyWith(
          fontSize: isSmall ? 13 : 14,
          fontWeight: FontWeight.w600,
        ),
        tableBody: text.copyWith(fontSize: isSmall ? 13 : 14),
        tableBorder: TableBorder.all(color: context.colors.divider),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        // Wide tables scroll sideways.
        tableColumnWidth: const IntrinsicColumnWidth(),
        h1: heading(isSmall ? 17 : 21),
        h2: heading(isSmall ? 16 : 18),
        h3: heading(isSmall ? 15 : 16),
        a: TextStyle(
          color: context.colors.link,
          decoration: TextDecoration.underline,
        ),
        code: TextStyle(
          fontFamily: AppFonts.code,
          fontFeatures: AppFonts.codeFeatures,
          fontSize: isSmall ? 12 : 13,
          color: context.colors.ink,
          backgroundColor: context.colors.ground,
        ),
        codeblockPadding: EdgeInsets.all(isSmall ? 6 : 10),
        codeblockDecoration: BoxDecoration(
          color: context.colors.ground,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        blockquotePadding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
        blockquoteDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: context.colors.outline, width: 3),
          ),
        ),
        blockSpacing: isSmall ? 5 : 8,
      ),
    );
  }

  Future<void> _open(BuildContext context, String? href) async {
    final messenger = ScaffoldMessenger.of(context);
    final link = Uri.tryParse(href ?? '');
    try {
      // Anyone can write a description, so it must not start other apps.
      if (link != null &&
          (link.isScheme('https') || link.isScheme('http')) &&
          await launchUrl(link, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on Exception {
      // Told to the user below.
    }
    messenger.showSnackBar(
      const SnackBar(content: Text('This link could not be opened.')),
    );
  }
}

/// Shows blocks of HTML as they were typed, because the Markdown package leaves
/// them out. Comments stay hidden, as on a website.
class _HtmlAsText extends md.HtmlBlockSyntax {
  const _HtmlAsText();

  @override
  md.Node parse(md.BlockParser parser) {
    final html = [
      for (final line in parseChildLines(parser)) line.content,
    ].join('\n').replaceAll(RegExp(_comment), '').trim();
    if (html.isEmpty) return md.Text('');
    return md.Element('p', [
      for (final (index, line) in html.split('\n').indexed) ...[
        if (index > 0) md.Element.empty('br'),
        md.Text(line),
      ],
    ]);
  }
}

const _comment = r'<!--[\s\S]*?-->';

/// Bitbucket adds these to emoji, images and links, such as
/// `![](logo.png){: data-layout='center' }`.
const _attributes = r'\{: ?data-[^}]*\}';

/// Shows `:fingers_crossed:{: data-emoji-id='1f91e' data-emoji-text='🤞' }` as
/// 🤞. Bitbucket also writes just the code, which [md.EmojiSyntax] shows.
class _BitbucketEmoji extends md.InlineSyntax {
  _BitbucketEmoji()
    : super(r":[^\s:]+:\{:[^}]*data-emoji-text='([^'}]*)'[^}]*\}");

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Text(match[1]!));
    return true;
  }
}

/// Leaves out something in the middle of a text.
class _Hidden extends md.InlineSyntax {
  _Hidden(super.pattern);

  @override
  bool onMatch(md.InlineParser parser, Match match) => true;
}
