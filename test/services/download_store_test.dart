import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/download_store.dart';

const a = 'aaaaaaaaaaa';
const b = 'bbbbbbbbbbb';

DownloadRecord record(String id, {String title = 'Song', int size = 3}) => DownloadRecord(
      videoId: id,
      title: title,
      channel: 'Channel',
      thumbnail: '',
      duration: const Duration(minutes: 3),
      sizeBytes: size,
      downloadedAt: DateTime.utc(2026),
    );

void main() {
  late Directory root;
  late DownloadStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('store_test');
    store = DownloadStore(root);
  });
  tearDown(() => root.delete(recursive: true));

  Future<void> audio(String name) async {
    await store.audioFolder.create(recursive: true);
    await File('${store.audioFolder.path}${Platform.pathSeparator}$name').writeAsBytes([1, 2, 3]);
  }

  test('a missing file gives an empty, writable store', () async {
    await store.load();
    expect(store.records, isEmpty);
    expect(store.readOnly, isFalse);
  });

  test('malformed JSON is backed up', () async {
    await store.indexFile.writeAsString('{nope');
    await store.load();
    expect(store.records, isEmpty);
    expect(await File('${store.indexFile.path}.corrupt').readAsString(), '{nope');
  });

  test('a newer version is never overwritten', () async {
    const text = '{"version":2,"downloads":[]}';
    await store.indexFile.writeAsString(text);
    await expectLater(store.add(record(a)), throwsA(isA<FileSystemException>()));
    expect(await store.indexFile.readAsString(), text);
  });

  test('duplicates keep the last entry and bad entries are skipped', () async {
    await store.indexFile.writeAsString(jsonEncode({
      'version': 1,
      'downloads': [
        record(a, title: 'Old').toJson(),
        record(a, title: 'New').toJson(),
        {'videoId': '../escape'},
      ],
    }));
    await store.load();
    expect(store.records.single.title, 'New');
    expect(await File('${store.indexFile.path}.corrupt').exists(), isTrue);
  });

  test('saving replaces the index and leaves no temp file', () async {
    await Future.wait([store.add(record(a)), store.add(record(b))]);
    final reopened = DownloadStore(root);
    await reopened.load();
    expect(reopened.records.map((r) => r.videoId), [a, b]);
    expect(await File('${store.indexFile.path}.tmp').exists(), isFalse);
  });

  test('a failed write keeps the old index and memory', () async {
    await store.add(record(a));
    final before = await store.indexFile.readAsString();
    // A folder where the temp file should go makes the write fail.
    await Directory('${store.indexFile.path}.tmp').create();
    await expectLater(store.add(record(b)), throwsA(isA<FileSystemException>()));
    expect(await store.indexFile.readAsString(), before);
    expect(store.record(b), isNull);
  });

  test('reconcile drops stale records and partial files', () async {
    await audio('$a.m4a');
    await audio('$b.partial.m4a.part');
    await store.add(record(a));
    await store.add(record(b));
    expect(await store.reconcile(), 1);
    expect(store.records.single.videoId, a);
    expect(await store.audioFolder.list().length, 1);
  });

  test('a file with the wrong size is not valid', () async {
    await audio('$a.m4a');
    await store.add(record(a, size: 99));
    expect(await store.validFile(a), isNull);
  });

  test('prune notices a file deleted while the app is open', () async {
    await audio('$a.m4a');
    await store.add(record(a));
    await File('${store.audioFolder.path}${Platform.pathSeparator}$a.m4a').delete();
    await store.prune();
    expect(store.records, isEmpty);
  });
}
