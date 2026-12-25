import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';

/// Markdown written by a user. Links open in the browser.
class MarkdownText extends StatelessWidget {
  const MarkdownText(this.source, {super.key});

  final String source;

  @override
  Widget build(BuildContext context) {
    const text = TextStyle(fontSize: 16, height: 1.5, color: AppColors.ink);
    TextStyle heading(double size) =>
        text.copyWith(fontSize: size, height: 1.3, fontWeight: FontWeight.w700);
    return MarkdownBody(
      data: source,
      blockSyntaxes: const [_HtmlAsText()],
      inlineSyntaxes: [_HiddenComment()],
      onTapLink: (_, href, _) => unawaited(_open(context, href)),
      // Images on Bitbucket need the user's sign-in, so only their description
      // is shown.
      imageBuilder: (_, _, alt) => Text(
        alt == null || alt.isEmpty ? '[image]' : '[image: $alt]',
        style: text.copyWith(color: AppColors.mutedInk),
      ),
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: text,
        listBullet: text,
        // Room for two digits.
        listIndent: MediaQuery.textScalerOf(context).scale(28),
        tableHead: text.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        tableBody: text.copyWith(fontSize: 14),
        tableBorder: TableBorder.all(color: AppColors.divider),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        // Wide tables scroll sideways.
        tableColumnWidth: const IntrinsicColumnWidth(),
        h1: heading(21),
        h2: heading(18),
        h3: heading(16),
        a: const TextStyle(
          color: AppColors.link,
          decoration: TextDecoration.underline,
        ),
        code: const TextStyle(
          fontFamily: AppFonts.code,
          fontFeatures: AppFonts.codeFeatures,
          fontSize: 13,
          color: AppColors.ink,
          backgroundColor: AppColors.ground,
        ),
        codeblockPadding: const EdgeInsets.all(10),
        codeblockDecoration: const BoxDecoration(
          color: AppColors.ground,
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
        blockquotePadding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
        blockquoteDecoration: const BoxDecoration(
          border: Border(left: BorderSide(color: AppColors.outline, width: 3)),
        ),
        blockSpacing: 8,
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

/// Leaves out comments in the middle of a text.
class _HiddenComment extends md.InlineSyntax {
  _HiddenComment() : super(_comment);

  @override
  bool onMatch(md.InlineParser parser, Match match) => true;
}
