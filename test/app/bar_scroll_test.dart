import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/widgets/toolbar.dart';

void main() {
  late BarScroll scroll;
  late bool shown;

  setUp(() {
    scroll = BarScroll();
    shown = true;
  });

  bool at(double offset, {bool byReader = true}) => shown = scroll.showsBars(
    nowShown: shown,
    offset: offset,
    start: 80,
    end: 1000,
    byReader: byReader,
  );

  test('hides after a short way down and returns after a longer one up', () {
    expect([at(0), at(90), at(100)], everyElement(isTrue));
    expect(at(104), isFalse);
    expect(at(500), isFalse);
    expect(at(429), isFalse);
    expect(at(428), isTrue);
    expect(at(451), isTrue);
    expect(at(452), isFalse);
  });

  test('small movements change nothing, however many there are', () {
    at(80);
    at(500);
    for (var i = 0; i < 20; i++) {
      expect(at(i.isEven ? 440 : 500), isFalse);
    }
    at(400);
    for (var i = 0; i < 20; i++) {
      expect(at(i.isEven ? 420 : 400), isTrue);
    }
  });

  test('counts the way of several drags together', () {
    at(80);
    at(500);
    expect([at(470), at(470, byReader: false)], everyElement(isFalse));
    expect([at(440), at(440, byReader: false)], everyElement(isFalse));
    expect(at(428), isTrue);
  });

  test('shows at both ends, and stays when it is about to', () {
    at(80);
    at(500);
    expect(at(80), isTrue);
    at(500);
    expect(at(999), isTrue);
    expect(at(900), isTrue);
    // Too close to the end to hide for a moment.
    expect(at(950), isTrue);
    expect(at(1000), isTrue);
  });

  test('stays as it is when something else moves the list', () {
    at(80);
    expect(at(700, byReader: false), isTrue);
    expect(at(710), isTrue);
    expect(at(724), isFalse);
    expect(at(300, byReader: false), isFalse);
    expect(at(290), isFalse);
  });

  test('another list starts anew', () {
    at(80);
    scroll.reset();
    expect(at(600), isTrue);
    expect(at(623), isTrue);
    expect(at(624), isFalse);
  });
}
