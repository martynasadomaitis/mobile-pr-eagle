const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// How long ago something happened, such as `25 min` or `2 days`. Older than a
/// month, it is the date.
String formatAge(DateTime time, {DateTime? now}) {
  final age = (now ?? DateTime.now()).difference(time);
  if (age.inMinutes < 1) return 'Just now';
  if (age.inHours < 1) return '${age.inMinutes} min';
  if (age.inDays < 1) return '${age.inHours} h';
  if (age.inDays < 2) return '1 day';
  if (age.inDays <= 30) return '${age.inDays} days';
  final date = time.toLocal();
  return '${date.day} ${_months[date.month - 1]} ${date.year}';
}

/// The same for use in a sentence, such as `25 min ago` or `on 3 Nov 2026`.
String formatAgeInSentence(DateTime time, {DateTime? now}) {
  final age = formatAge(time, now: now);
  if (age == 'Just now') return 'just now';
  final days = (now ?? DateTime.now()).difference(time).inDays;
  return days > 30 ? 'on $age' : '$age ago';
}
