import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/equalizer.dart';

void main() {
  test('flat settings send no filter', () {
    expect(eqFilter('off', const []), '');
    expect(eqFilter('custom', const [0, 0]), '');
  });

  test('custom gains are limited and only changed bands are sent', () {
    expect(eqFilter('custom', const [20]), 'lavfi=[equalizer=f=31:t=o:w=1:g=12.0]');
  });
}
