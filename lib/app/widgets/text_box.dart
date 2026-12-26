import 'package:flutter/material.dart';

import '../theme.dart';

/// The look of every field for longer text.
InputDecoration textBox(BuildContext context, {String? hint}) =>
    InputDecoration(
      isDense: true,
      hintText: hint,
      hintMaxLines: 1,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      enabledBorder: _border(context.colors.outline),
      disabledBorder: _border(context.colors.divider),
      focusedBorder: _border(context.colors.ink),
    );

/// A field with its name above it, which a screen reader reads as one.
class LabeledField extends StatelessWidget {
  const LabeledField(
    this.label, {
    super.key,
    this.note,
    this.labelStyle = const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
    ),
    required this.field,
  });

  final String label;

  /// Shown at the end of the line with the label.
  final String? note;
  final TextStyle labelStyle;
  final Widget field;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          Flexible(
            child: ExcludeSemantics(child: Text(label, style: labelStyle)),
          ),
          if (note case final note?)
            Flexible(
              child: Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: context.colors.mutedInk),
              ),
            ),
        ],
      ),
      MergeSemantics(
        child: Semantics(label: label, child: field),
      ),
    ],
  );
}

OutlineInputBorder _border(Color color) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(10),
  borderSide: BorderSide(color: color, width: 1.5),
);
