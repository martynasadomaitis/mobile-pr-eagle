import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/age.dart';

void main() {
  test('is short for lists and fits into a sentence', () {
    final now = DateTime(2026, 12, 24, 12);
    for (final (age, short, sentence) in [
      (const Duration(seconds: 20), 'Just now', 'just now'),
      (const Duration(minutes: 25), '25 min', '25 min ago'),
      (const Duration(hours: 23), '23 h', '23 h ago'),
      (const Duration(hours: 26), '1 day', '1 day ago'),
      (const Duration(days: 2), '2 days', '2 days ago'),
      (const Duration(days: 30), '30 days', '30 days ago'),
      (const Duration(days: 45), '9 Nov 2026', 'on 9 Nov 2026'),
      // The phone's clock can be slightly behind.
      (const Duration(minutes: -3), 'Just now', 'just now'),
    ]) {
      expect(formatAge(now.subtract(age), now: now), short);
      expect(formatAgeInSentence(now.subtract(age), now: now), sentence);
    }
  });
}
