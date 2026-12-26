import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/file_size.dart';

void main() {
  test('a size has at most one digit after the point', () {
    expect(
      [
        for (final size in [
          0,
          1023,
          1024,
          12700,
          102400,
          1047000,
          1048400,
          3 * 1024 * 1024 * 1024,
        ])
          fileSizeLabel(size),
      ],
      ['0 B', '1023 B', '1 KB', '12.4 KB', '100 KB', '1022 KB', '1 MB', '3 GB'],
    );
  });

  test('a change tells the difference and its share', () {
    expect(sizeChangeLabel(49356, 52633), '+3.2 KB (+6.6%)');
    expect(sizeChangeLabel(2000, 500), '−1.5 KB (−75%)');
    expect(sizeChangeLabel(700, 700), 'Same size');
    // Nothing to compare with, and too little to count.
    expect(sizeChangeLabel(0, 700), '+700 B');
    expect(sizeChangeLabel(5000000, 5000001), '+1 B');
  });
}
