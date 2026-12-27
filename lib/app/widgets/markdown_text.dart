import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../core/markdown.dart';
import '../theme.dart';

/// Markdown written by a user. Links open in the browser.
class MarkdownText extends StatefulWidget {
  const MarkdownText(String this._source, {super.key, this.isSmall = false})
    : _nodes = null,
      color = null,
      imageBuilder = null;

  /// Text that [parseMarkdown] has read already.
  const MarkdownText.parsed(
    List<md.Node> this._nodes, {
    super.key,
    this.color,
    this.imageBuilder,
  }) : _source = null,
       isSmall = false;

  final String? _source;
  final List<md.Node>? _nodes;

  /// Whether to take little space, as in a comment.
  final bool isSmall;

  /// Instead of the usual one.
  final Color? color;

  /// Draws an image, given where it is and its description. Without this, only
  /// the description shows. Used once for a text, so a builder that draws other
  /// images needs a new [key].
  final Widget Function(String source, String description)? imageBuilder;

  @override
  State<MarkdownText> createState() => _MarkdownTextState();
}

class _MarkdownTextState extends State<MarkdownText>
    implements MarkdownBuilderDelegate {
  late List<md.Node> _nodes;
  List<Widget> _children = const [];
  final _links = <GestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _buildChildren();
  }

  @override
  void didUpdateWidget(MarkdownText old) {
    super.didUpdateWidget(old);
    final isSame = old._source == widget._source && old._nodes == widget._nodes;
    if (!isSame) _parse();
    if (!isSame || old.isSmall != widget.isSmall || old.color != widget.color) {
      _buildChildren();
    }
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  void _parse() => _nodes = widget._nodes ?? parseMarkdown(widget._source!);

  void _disposeLinks() {
    for (final link in _links) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  GestureRecognizer createLink(String text, String? href, String title) {
    final link = TapGestureRecognizer()
      ..onTap = () => unawaited(_open(context, href));
    _links.add(link);
    return link;
  }

  @override
  TextSpan formatText(MarkdownStyleSheet styleSheet, String code) => TextSpan(
    style: styleSheet.code,
    text: code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: _children,
  );

  void _buildChildren() {
    _disposeLinks();
    final isSmall = widget.isSmall;
    final ink = widget.color ?? context.colors.ink;
    final text = isSmall
        ? TextStyle(fontSize: 14, height: 19 / 14, color: ink)
        : TextStyle(fontSize: 16, height: 1.5, color: ink);
    TextStyle heading(double size) =>
        text.copyWith(fontSize: size, height: 1.3, fontWeight: FontWeight.w700);
    final base = MarkdownStyleSheet.fromTheme(
      Theme.of(context),
    ).copyWith(textScaler: MediaQuery.textScalerOf(context));
    _children = MarkdownBuilder(
      delegate: this,
      selectable: false,
      fitContent: true,
      imageDirectory: null,
      checkboxBuilder: null,
      bulletBuilder: null,
      builders: const {},
      paddingBuilders: const {},
      listItemCrossAxisAlignment: MarkdownListItemCrossAxisAlignment.baseline,
      imageBuilder: (source, _, alt) => DefaultTextStyle.merge(
        style: text,
        child:
            widget.imageBuilder?.call('$source', alt ?? '') ??
            ImageNote('image', alt ?? ''),
      ),
      styleSheet: base.merge(
        MarkdownStyleSheet(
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
          h4: heading(isSmall ? 14 : 15),
          h5: heading(14),
          h6: heading(14),
          blockquote: TextStyle(color: ink),
          a: TextStyle(
            color: context.colors.link,
            decoration: TextDecoration.underline,
          ),
          code: TextStyle(
            fontFamily: AppFonts.code,
            fontFeatures: AppFonts.codeFeatures,
            fontSize: isSmall ? 12 : 13,
            color: ink,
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
      ),
    ).build(_nodes);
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

/// Takes the place of an image in a text.
class ImageNote extends StatelessWidget {
  const ImageNote(this.note, this.description, {super.key});

  final String note;
  final String description;

  @override
  Widget build(BuildContext context) => Text(
    description.isEmpty ? '[$note]' : '[$note: $description]',
    style: TextStyle(color: context.colors.mutedInk),
  );
}
