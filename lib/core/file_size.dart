/// A number of bytes in words, such as `12.4 KB`.
String fileSizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  var size = bytes / 1024, unit = 0;
  const units = ['KB', 'MB', 'GB'];
  // Anything more would be written as 1024.
  while (size >= 1023.5 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  return '${_short(size)} ${units[unit]}';
}

/// How much larger or smaller a file has become, such as `+3.2 KB (+6.6%)`.
String sizeChangeLabel(int old, int now) {
  if (old == now) return 'Same size';
  final sign = now > old ? '+' : '−';
  final difference = (now - old).abs();
  final share = old == 0 ? '0' : _short(difference / old * 100);
  return '$sign${fileSizeLabel(difference)}'
      '${share == '0' ? '' : ' ($sign$share%)'}';
}

/// One digit after the point for small numbers, unless it is 0.
String _short(double number) {
  final text = number.toStringAsFixed(number < 99.95 ? 1 : 0);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}
