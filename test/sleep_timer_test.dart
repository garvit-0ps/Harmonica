import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/sleep_timer.dart';

void main() {
  test('volume ramps down over the last ten seconds', () {
    expect(sleepGain(const Duration(minutes: 1)), 1);
    expect(sleepGain(const Duration(seconds: 5)), 0.5);
    expect(sleepGain(Duration.zero), 0);
  });

  test('countdown rounds up to whole seconds', () {
    expect(sleepClock(const Duration(minutes: 15)), '15:00');
    expect(sleepClock(const Duration(milliseconds: 8200)), '0:09');
  });
}
