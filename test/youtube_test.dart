import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/play_queue.dart';
import 'package:harmonia/services/youtube_service.dart';

void main() {
  test('picks the highest compatible bitrate', () {
    final streams = [('mp4', 128), ('webm', 160), ('other', 999)];
    expect(pickBest(streams, (s) => s.$1, (s) => s.$2), ('webm', 160));
    expect(pickBest([('other', 1)], (s) => s.$1, (s) => s.$2), isNull);
  });

  test('queue handles the end and repeat modes', () {
    final queue = PlayQueue()..start(2, 1);
    expect(queue.next, isNull);
    queue.cycleRepeat();
    expect(queue.next, 0);
    queue.cycleRepeat();
    expect(queue.afterEnd, 1);
  });

  test('formats long durations', () {
    expect(formatTime(const Duration(hours: 1, seconds: 5)), '1:00:05');
  });
}
