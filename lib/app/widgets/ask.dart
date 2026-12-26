import 'package:flutter/material.dart';

import '../theme.dart';

/// Asks something with two answers. Gives null when it was closed without one.
Future<bool?> ask(
  BuildContext context, {
  required String title,
  required String text,
  required String no,
  required String yes,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(text),
    actions: [
      for (final (label, answer) in [(no, false), (yes, true)])
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.colors.link),
          onPressed: () => Navigator.pop(context, answer),
          child: Text(label),
        ),
    ],
  ),
);
