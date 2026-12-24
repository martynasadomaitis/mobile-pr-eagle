import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../code_document.dart';
import '../code_toolbar.dart';
import '../code_view.dart';
import 'prototype_code.dart';

/// Tries out zoom, selection and scrolling on a 5,000-line file (plan step 2).
/// Reachable only in development builds, and removed in step 4.
class CodeViewerPrototypeScreen extends StatefulWidget {
  const CodeViewerPrototypeScreen({super.key});

  @override
  State<CodeViewerPrototypeScreen> createState() =>
      _CodeViewerPrototypeScreenState();
}

class _CodeViewerPrototypeScreenState extends State<CodeViewerPrototypeScreen> {
  final _controller = CodeViewController();
  List<CodeLine>? _lines;
  late final StreamSubscription<void> _loading;

  @override
  void initState() {
    super.initState();
    _loading = loadPrototypeLines(
      5000,
    ).listen((lines) => setState(() => _lines = lines));
  }

  @override
  void dispose() {
    unawaited(_loading.cancel());
    _controller.dispose();
    super.dispose();
  }

  void _comment(int first, int last) {
    final from = _lines![first].number, to = _lines![last].number;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          from == to ? 'Comment on line $from' : 'Comment on lines $from–$to',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        // Shows behind the status bar, which stays when the toolbar hides.
        backgroundColor: AppColors.ink,
        body: SafeArea(
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: AppColors.surface,
                    child: lines == null
                        ? const Center(child: CircularProgressIndicator())
                        : CodeView(
                            lines: lines,
                            controller: _controller,
                            topInset: CodeToolbar.height,
                            insets: const {21: _PrototypeComment()},
                            onComment: _comment,
                          ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: CodeToolbar(
                    title: 'deliver.ts',
                    controller: _controller,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrototypeComment extends StatelessWidget {
  const _PrototypeComment();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFFFFF1CC),
    child: Padding(
      padding: EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Jonas L.', style: TextStyle(fontWeight: FontWeight.w600)),
          Text(
            'This also waits 16 s after the last attempt. '
            'Can we skip the final sleep?',
          ),
        ],
      ),
    ),
  );
}
