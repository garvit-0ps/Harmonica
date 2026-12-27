import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/equalizer.dart';

void main() {
  test('flat or disabled settings send no filter', () {
    expect(eqFilter(true, 0, const []), '');
    expect(eqFilter(false, 6, const [6]), '');
  });

  test('gains are limited and only changed bands are sent', () {
    expect(eqFilter(true, 0, const [20]), 'lavfi=[equalizer=f=31:t=o:w=1:g=12.0]');
    expect(eqFilter(true, -3, const []), 'lavfi=[equalizer=f=1000:t=q:w=0.001:g=-3.0]');
  });

  test('every preset has ten gains in range', () {
    for (final preset in eqPresets.values) {
      expect(preset.gains.length, eqFrequencies.length);
      expect(eqSanitize(preset.gains), preset.gains);
      expect(eqClamp(preset.preamp), preset.preamp);
    }
  });

  test('older and damaged settings are handled', () {
    expect(restoreEq(null, 'bass', null, null).preset, 'bass_booster');
    final off = restoreEq(null, 'off', null, const ['3']);
    expect(off.enabled, isFalse);
    expect(off.bands.first, 3);
    final bad = restoreEq('yes', 7, 'loud', const ['x', '99']);
    expect(bad.preset, eqCustom);
    expect(bad.preamp, 0);
    expect(bad.bands.take(2), [0, 12]);
  });
}
