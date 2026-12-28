import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/lrc.dart';

void main() {
  test('reads timestamps, repeats and sorts lines', () {
    final lines = parseLrc('[ar:Someone]\n[00:10.5]second\n[00:05.00][00:20.250]first');
    expect([for (final l in lines) l.text], ['first', 'second', 'first']);
    expect(lines[1].time, const Duration(seconds: 10, milliseconds: 500));
    expect(lines.last.time, const Duration(seconds: 20, milliseconds: 250));
  });

  test('finds the line being sung', () {
    final lines = parseLrc('[00:05.00]a\n[00:10.00]b');
    expect(activeLine(lines, Duration.zero), -1);
    expect(activeLine(lines, const Duration(seconds: 5)), 0);
    expect(activeLine(lines, const Duration(minutes: 1)), 1);
    expect(activeLine(const [], Duration.zero), -1);
  });

  test('plain text has no timed lines', () {
    expect(parseLrc('just words'), isEmpty);
  });
}
