import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/download_manager.dart';
import 'package:harmonia/services/download_store.dart';
import 'package:harmonia/services/youtube_service.dart' show Track;

const id = 'abcdefghijk';
const track = Track(id, 'Song: /\\ *?', 'Channel', Duration(minutes: 3), '');

class FakeProcess implements RunningProcess {
  FakeProcess(this.folder, this.arguments);
  final String folder;
  final List<String> arguments;
  final out = StreamController<List<int>>();
  final err = StreamController<List<int>>();
  final _exit = Completer<int>();
  int kills = 0;

  @override
  Stream<List<int>> get stdout => out.stream;
  @override
  Stream<List<int>> get stderr => err.stream;
  @override
  Future<int> get exitCode => _exit.future;

  void write(String name) =>
      File('$folder${Platform.pathSeparator}$name').writeAsBytesSync([1, 2, 3]);

  void finish(int code) {
    if (_exit.isCompleted) return;
    unawaited(out.close());
    unawaited(err.close());
    _exit.complete(code);
  }

  @override
  Future<void> kill() async {
    kills++;
    finish(1);
  }
}

class FakeRunner implements ProcessRunner {
  final processes = <FakeProcess>[];
  final _first = Completer<FakeProcess>();
  Future<FakeProcess> get first => _first.future;

  @override
  Future<RunningProcess> start(String executable, List<String> arguments,
      {required String workingDirectory}) async {
    final process = FakeProcess(workingDirectory, arguments);
    processes.add(process);
    if (!_first.isCompleted) _first.complete(process);
    return process;
  }
}

void main() {
  late Directory root;
  late DownloadStore store;
  late FakeRunner runner;
  late DownloadManager manager;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('manager_test');
    for (final name in ['yt-dlp.exe', 'deno.exe']) {
      await File('${root.path}${Platform.pathSeparator}$name').create();
    }
    store = DownloadStore(root);
    runner = FakeRunner();
    manager = DownloadManager(store, runner: runner, binFolder: root.path);
  });
  tearDown(() async {
    await manager.dispose();
    await root.delete(recursive: true);
  });

  test('parses exact, estimated and unknown totals', () {
    expect(parseProgress('HARMONICA 50 100 NA'), 0.5);
    expect(parseProgress('HARMONICA 25 NA 100.0'), 0.25);
    expect(parseProgress('HARMONICA 25 NA NA'), isNull);
    expect(parseProgress('[download] 50%'), isNull);
  });

  test('success saves the file under the video ID and reports progress', () async {
    final seen = <double>[];
    manager.changes.listen((s) {
      if (s.status == DownloadStatus.downloading && s.progress != null) seen.add(s.progress!);
    });
    final result = manager.start(track);
    final process = await runner.first;
    process.out.add(utf8.encode('HARMONICA 50 100 NA\n'));
    process.write('$id.partial.m4a');
    process.finish(0);

    expect((await result).status, DownloadStatus.completed);
    await pumpEventQueue();
    expect(seen, [0.5]);
    expect((await store.validFile(id))!.uri.pathSegments.last, '$id.m4a');
    expect(process.arguments.last, 'https://www.youtube.com/watch?v=$id');
  });

  test('remove forgets the record and deletes the file', () async {
    final result = manager.start(track);
    final process = await runner.first;
    process.write('$id.partial.m4a');
    process.finish(0);
    await result;

    await manager.remove(id);
    expect(store.record(id), isNull);
    expect(await store.fileFor(id).exists(), isFalse);
    expect(manager.status(id), isNull);
  });

  test('a marked file is kept when downloaded again', () async {
    await store.audioFolder.create(recursive: true);
    await store.fileFor(id).writeAsBytes([1, 2, 3]);
    await store.deleteMarker(id).create();

    expect((await manager.start(track)).status, DownloadStatus.completed);
    expect(runner.processes, isEmpty);
    expect(await store.deleteMarker(id).exists(), isFalse);
  });

  DownloadManager timed({Duration? stall, Duration? overall}) => DownloadManager(store,
      runner: runner,
      binFolder: root.path,
      stallTimeout: stall ?? const Duration(minutes: 1),
      overallTimeout: overall ?? const Duration(minutes: 1));

  for (final (name, message, watched) in [
    ('stalled', 'stalled', () => timed(stall: const Duration(milliseconds: 50))),
    ('endless', 'too long', () => timed(overall: const Duration(milliseconds: 50))),
  ]) {
    test('a $name download is killed and cleaned up', () async {
      final slow = watched();
      final result = slow.start(track);
      final process = await runner.first;
      process.write('$id.partial.m4a.part');

      final state = await result;
      expect(state.status, DownloadStatus.failed);
      expect(state.error, contains(message));
      expect(process.kills, 1);
      expect(await store.audioFolder.list().toList(), isEmpty);
      await slow.dispose();
    });
  }

  test('dispose kills the running download and refuses new ones', () async {
    final result = manager.start(track);
    final process = await runner.first;
    await manager.dispose();

    expect((await result).status, DownloadStatus.cancelled);
    expect(process.kills, 1);
    expect((await manager.start(track)).status, DownloadStatus.cancelled);
    expect(runner.processes, hasLength(1));
  });

  test('duplicate starts share one process', () async {
    final one = manager.start(track);
    final two = manager.start(track);
    expect(identical(one, two), isTrue);
    (await runner.first).finish(1);
    await one;
    expect(runner.processes, hasLength(1));
  });

  test('cancel and repeated cancel kill once and remove partial files', () async {
    final result = manager.start(track);
    final process = await runner.first;
    process.write('$id.partial.m4a.part');
    await Future.wait([manager.cancel(id), manager.cancel(id)]);
    await manager.cancel(id);

    expect((await result).status, DownloadStatus.cancelled);
    expect(process.kills, 1);
    expect(await store.audioFolder.list().toList(), isEmpty);
    expect(store.records, isEmpty);
  });

  test('cancel before the process starts', () async {
    final result = manager.start(track);
    await manager.cancel(id);
    expect((await result).status, DownloadStatus.cancelled);
    expect(runner.processes.every((p) => p.kills == 1), isTrue);
  });

  test('failure reports the error without the URL and cleans up', () async {
    final result = manager.start(track);
    final process = await runner.first;
    process.write('$id.partial.m4a.part');
    process.err.add(utf8.encode('ERROR: blocked https://example.com/?sig=secret\n'));
    process.finish(1);

    final state = await result;
    expect(state.status, DownloadStatus.failed);
    expect(state.error, contains('<url>'));
    expect(state.error, isNot(contains('secret')));
    expect(await store.audioFolder.list().toList(), isEmpty);
  });

  test('exit code 0 without a file is a failure', () async {
    final result = manager.start(track);
    (await runner.first).finish(0);
    expect((await result).status, DownloadStatus.failed);
  });

  test('an invalid ID never starts a process', () async {
    const bad = Track('../x', 't', 'c', null, '');
    expect((await manager.start(bad)).status, DownloadStatus.failed);
    expect(runner.processes, isEmpty);
  });
}
