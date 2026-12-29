import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/stream_resolver.dart';
import 'package:harmonia/services/youtube_service.dart';

AudioStream stream(String path, {bool direct = false, int? expire}) => AudioStream(
    Uri.parse('https://example.com/$path${expire == null ? '' : '?expire=$expire'}'), const {},
    direct: direct);

void main() {
  test('cached until the lifetime ends', () async {
    var now = DateTime(2026);
    var calls = 0;
    final resolver = StreamResolver(
        direct: (id) async => stream('$id/${++calls}', direct: true),
        fallback: (id, _) async => stream('slow'),
        now: () => now);
    final first = await resolver.resolve('a');
    expect(identical(await resolver.resolve('a'), first), isTrue);
    expect(resolver.markOpened(first), isFalse);
    expect(resolver.markOpened(first), isTrue);
    now = now.add(const Duration(hours: 5));
    await resolver.resolve('a');
    expect(calls, 2);
  });

  test('uses the fallback when the quick way fails', () async {
    final resolver = StreamResolver(
        direct: (id) async => throw Exception('403'),
        fallback: (id, _) async => stream('slow'));
    expect((await resolver.resolve('a')).direct, isFalse);
  });

  test('a rejected quick stream is replaced by the fallback', () async {
    final resolver = StreamResolver(
        direct: (id) async => stream('quick', direct: true),
        fallback: (id, _) async => stream('slow'));
    final first = await resolver.resolve('a');
    resolver.failed('a', first, reused: false);
    expect((await resolver.resolve('a')).direct, isFalse);
  });

  test('two requests for one song share the work', () async {
    var calls = 0;
    final resolver = StreamResolver(
        direct: (id) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return stream('quick', direct: true);
        },
        fallback: (id, _) async => stream('slow'));
    await Future.wait([resolver.resolve('a', background: true), resolver.resolve('a')]);
    expect(calls, 1);
  });
}
