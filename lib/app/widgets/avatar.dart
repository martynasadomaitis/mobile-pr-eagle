import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../theme.dart';

/// A person's initials on a colour that is always the same for that person.
class Avatar extends StatelessWidget {
  const Avatar(this.person, {super.key, required this.size});

  final Person person;
  final double size;

  static const _tints = [
    Color(0xFFFFE3A1),
    Color(0xFFCFE3F5),
    Color(0xFFDDE3D2),
    Color(0xFFF3D6CF),
    Color(0xFFD9D4EC),
  ];

  @override
  Widget build(BuildContext context) {
    final words = person.name.trim().split(RegExp(r'\s+'));
    final initials = words.take(2).map((w) => w.characters.take(1)).join();
    final tint = person.id.codeUnits.fold(0, (sum, unit) => sum + unit);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: person.isMe ? AppColors.beak : _tints[tint % _tints.length],
          shape: BoxShape.circle,
        ),
        child: Text(
          initials.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: size * 0.36,
            fontWeight: FontWeight.w700,
            color: AppColors.onBright,
          ),
        ),
      ),
    );
  }
}
