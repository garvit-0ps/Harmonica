import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/download_store.dart';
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

  group('local first', () {
    const id = 'abcdefghijk';
    late Directory root;
    late DownloadStore store;
    var calls = 0;
    late StreamResolver resolver;

    setUp(() async {
      calls = 0;
      root = await Directory.systemTemp.createTemp('local_first');
      store = DownloadStore(root);
      await store.audioFolder.create(recursive: true);
      await store.fileFor(id).writeAsBytes([1, 2, 3]);
      await store.add(DownloadRecord(
          videoId: id,
          title: 't',
          channel: 'c',
          thumbnail: '',
          duration: null,
          sizeBytes: 3,
          downloadedAt: DateTime.utc(2026)));
      resolver = StreamResolver(
          local: store.localUri,
          direct: (id) async {
            calls++;
            return stream('quick', direct: true);
          },
          fallback: (id, _) async => stream('slow'));
    });
    tearDown(() => root.delete(recursive: true));

    test('a downloaded song needs no network', () async {
      final found = await resolver.resolve(id);
      expect(found.url, Uri.file(store.fileFor(id).path));
      expect(found.headers, isEmpty);
      expect(calls, 0);
    });

    test('a missing file drops the record and goes online', () async {
      await store.fileFor(id).delete();
      expect((await resolver.resolve(id)).url.scheme, 'https');
      expect(store.record(id), isNull);
      expect(calls, 1);
    });

    test('a song that is not downloaded goes online', () async {
      expect((await resolver.resolve('zzzzzzzzzzz')).url.scheme, 'https');
      expect(calls, 1);
    });

    test('the safe retry skips the local file', () async {
      expect((await resolver.resolve(id, safe: true)).url.scheme, 'https');
      expect(store.record(id), isNotNull);
    });
  });
}
