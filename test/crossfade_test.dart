import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/crossfade.dart';

void main() {
  test('crossfade starts on the old song and ends on the new one', () {
    final (oldStart, newStart) = crossfadeLevels(0);
    expect(oldStart, 1);
    expect(newStart, 0);
    final (oldEnd, newEnd) = crossfadeLevels(1);
    expect(oldEnd, closeTo(0, 0.001));
    expect(newEnd, 1);
  });

  test('loudness stays even through the middle', () {
    final (a, b) = crossfadeLevels(0.5);
    // The engine cubes the volume, so power is the sixth power.
    expect(pow(a, 6) + pow(b, 6), closeTo(1, 0.001));
  });
}
