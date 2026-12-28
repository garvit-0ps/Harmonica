import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/sync_plan.dart';

void main() {
  test('merges changes from both sides', () {
    final plan = SyncPlan({'a', 'b'}, {'a', 'c'}, {'b', 'd'}, {});
    expect(plan.upload, {'c'});
    expect(plan.deleteRemote, {'b'});
    expect(plan.download, {'d'});
    expect(plan.deleteLocal, {'a'});
    expect(plan.inStep, {'b'});
  });

  test('a resumed upload is not repeated', () {
    final plan = SyncPlan({}, {'a'}, {'a'}, {});
    expect(plan.upload, isEmpty);
    expect(plan.inStep, {'a'});
  });

  test('reads YouTube durations', () {
    expect(isoDuration('PT3M28S'), const Duration(minutes: 3, seconds: 28));
  });
}
