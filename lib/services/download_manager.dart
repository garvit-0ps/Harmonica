import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'download_store.dart';
import 'youtube_service.dart' show Track;

/// A started process. Tests replace it with a fake.
abstract class RunningProcess {
  Stream<List<int>> get stdout;
  Stream<List<int>> get stderr;
  Future<int> get exitCode;

  /// Asks the process and its children to end. [exitCode] reports when.
  Future<void> kill();
}

abstract class ProcessRunner {
  Future<RunningProcess> start(String executable, List<String> arguments,
      {required String workingDirectory});
}

class SystemProcessRunner implements ProcessRunner {
  const SystemProcessRunner();

  @override
  Future<RunningProcess> start(String executable, List<String> arguments,
          {required String workingDirectory}) async =>
      _SystemProcess(await Process.start(executable, arguments,
          workingDirectory: workingDirectory, runInShell: false));
}

class _SystemProcess implements RunningProcess {
  _SystemProcess(this._process);
  final Process _process;

  @override
  Stream<List<int>> get stdout => _process.stdout;
  @override
  Stream<List<int>> get stderr => _process.stderr;
  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  Future<void> kill() async {
    try {
      final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      // /T also ends the Deno child process.
      await Process.run('$root\\System32\\taskkill.exe', ['/PID', '${_process.pid}', '/T', '/F']);
    } on ProcessException {
      // Fall through to the direct kill below.
    }
    _process.kill();
  }
}

enum DownloadStatus { downloading, completed, failed, cancelled }

@immutable
class DownloadState {
  const DownloadState(this.videoId, this.status, {this.progress, this.error});
  final String videoId;
  final DownloadStatus status;

  /// 0 to 1, or null while the size is unknown.
  final double? progress;
  final String? error;
}

const _marker = 'HARMONICA';

/// Reads one line of our yt-dlp progress template. Null if it is not one.
double? parseProgress(String line) {
  final parts = line.trim().split(' ');
  if (parts.length != 4 || parts[0] != _marker) return null;
  final done = num.tryParse(parts[1]);
  final total = num.tryParse(parts[2]) ?? num.tryParse(parts[3]); // Exact, else estimate.
  if (done == null || total == null || !done.isFinite || !total.isFinite || total <= 0) {
    return null;
  }
  return (done / total).clamp(0.0, 1.0).toDouble();
}

class _Task {
  final done = Completer<DownloadState>();
  RunningProcess? process;
  Future<void>? killing;
  bool cancelled = false;
  bool committing = false;
  String? timedOut;

  /// Completes if the process ignores being killed.
  final abandoned = Completer<int>();
}

class DownloadManager {
  DownloadManager(this.store,
      {this.runner = const SystemProcessRunner(),
      String? binFolder,
      this.stallTimeout = const Duration(minutes: 2),
      this.overallTimeout = const Duration(hours: 2),
      this.killGrace = const Duration(seconds: 10)})
      : binFolder = binFolder ??
            '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}bin';

  final DownloadStore store;
  final ProcessRunner runner;
  final String binFolder;

  /// No new output for this long, or running this long in all, ends yt-dlp.
  final Duration stallTimeout, overallTimeout, killGrace;
  bool _closing = false;

  final _tasks = <String, _Task>{};
  final _states = <String, DownloadState>{};
  final _changes = StreamController<DownloadState>.broadcast();

  Stream<DownloadState> get changes => _changes.stream;

  /// The latest state from this session. For files saved earlier, ask the store.
  DownloadState? status(String videoId) => _states[videoId];

  /// Completes when the download ends. Failures are returned, not thrown.
  /// A second call for a running download returns the same result.
  Future<DownloadState> start(Track track) {
    final id = track.videoId;
    if (!isValidVideoId(id)) {
      return Future.value(
          DownloadState(id, DownloadStatus.failed, error: 'Invalid video ID.'));
    }
    if (_closing) return Future.value(DownloadState(id, DownloadStatus.cancelled));
    final active = _tasks[id];
    if (active != null) {
      if (!active.cancelled) return active.done.future;
      return active.done.future.then((_) => start(track)); // Retry after cleanup.
    }
    final task = _tasks[id] = _Task();
    _emit(DownloadState(id, DownloadStatus.downloading));
    unawaited(_run(task, track));
    return task.done.future;
  }

  /// Completes after yt-dlp has exited and partial files are gone. Safe to
  /// repeat. A download that is already being saved finishes instead.
  Future<void> cancel(String videoId) async {
    final task = _tasks[videoId];
    if (task == null) return;
    if (!task.committing) {
      task.cancelled = true;
      await _kill(task);
    }
    await task.done.future;
  }

  /// Cancels if running, then forgets the download and deletes its file.
  Future<void> remove(String videoId) async {
    if (!isValidVideoId(videoId)) return;
    await cancel(videoId);
    await store.remove(videoId);
    await store.deleteAudio(videoId);
    _states.remove(videoId);
  }

  /// Stops every download and its processes, and accepts no more.
  Future<void> dispose() async {
    _closing = true;
    await Future.wait([for (final id in _tasks.keys.toList()) cancel(id)]);
    await _changes.close();
  }

  Future<void> _kill(_Task task) {
    final process = task.process;
    if (process == null) return Future.value(); // _download kills it once started.
    return task.killing ??= Future(() async {
      try {
        await process.kill();
        await process.exitCode.timeout(killGrace);
      } catch (e) {
        debugPrint('Could not stop yt-dlp: $e');
        if (!task.abandoned.isCompleted) task.abandoned.complete(-1);
      }
    });
  }

  void _emit(DownloadState state) {
    _states[state.videoId] = state;
    if (!_changes.isClosed) _changes.add(state);
  }

  Future<void> _run(_Task task, Track track) async {
    final id = track.videoId;
    DownloadState result;
    try {
      await store.settled; // Startup cleanup must not meet a new download.
      if (await store.validFile(id) != null) {
        result = DownloadState(id, DownloadStatus.completed, progress: 1);
      } else if (store.readOnly) {
        result = DownloadState(id, DownloadStatus.failed,
            error: 'The download index cannot be written.');
      } else {
        result = await _download(task, track);
      }
    } on ProcessException catch (e) {
      result = DownloadState(id, DownloadStatus.failed,
          error: 'Could not start yt-dlp: ${e.message}');
    } on FileSystemException catch (e) {
      result = DownloadState(id, DownloadStatus.failed, error: 'File error: ${e.message}');
    } catch (e) {
      result = DownloadState(id, DownloadStatus.failed, error: 'Download failed: ${e.runtimeType}');
    }
    await _deletePartials(id);
    if (task.cancelled && result.status != DownloadStatus.completed) {
      result = DownloadState(id, DownloadStatus.cancelled);
    }
    _tasks.remove(id);
    _emit(result);
    task.done.complete(result);
  }

  Future<DownloadState> _download(_Task task, Track track) async {
    final id = track.videoId;
    final sep = Platform.pathSeparator;
    final ytDlp = '$binFolder${sep}yt-dlp.exe';
    final deno = '$binFolder${sep}deno.exe';
    DownloadState failed(String error) =>
        DownloadState(id, DownloadStatus.failed, error: error);
    final cancelled = DownloadState(id, DownloadStatus.cancelled);

    for (final path in [ytDlp, deno]) {
      if (!await File(path).exists()) {
        return failed('Missing bin$sep${path.split(sep).last}. Extract the whole ZIP.');
      }
    }
    await store.audioFolder.create(recursive: true);
    await _deletePartials(id);
    if (task.cancelled) return cancelled;

    // Removed while it was playing: the whole file is still there, so keep it.
    final marker = store.deleteMarker(id);
    if (await marker.exists()) {
      await marker.delete();
      final kept = store.fileFor(id);
      final size = await kept.exists() ? await kept.length() : 0;
      if (task.cancelled) return cancelled;
      if (size > 0) {
        task.committing = true;
        await store.add(_record(track, size));
        return DownloadState(id, DownloadStatus.completed, progress: 1);
      }
    }

    final partial = File('${store.audioFolder.path}$sep$id.partial.m4a');
    final process = await runner.start(
        ytDlp,
        [
          '--ignore-config',
          '--no-playlist',
          '--encoding', 'utf-8',
          '--socket-timeout', '15',
          '--no-js-runtimes',
          '--js-runtimes', 'deno:$deno',
          '--format', 'bestaudio[ext=m4a]',
          '--fixup', 'never',
          '--no-mtime',
          '--newline',
          '--progress',
          '--progress-template',
          'download:$_marker %(progress.downloaded_bytes)s '
              '%(progress.total_bytes)s %(progress.total_bytes_estimate)s',
          // A bare name in the working folder: no path is read as a template.
          '--output', '$id.partial.m4a',
          '--',
          'https://www.youtube.com/watch?v=$id',
        ],
        workingDirectory: store.audioFolder.path);
    task.process = process;

    const decoder = Utf8Decoder(allowMalformed: true);
    var lastError = '';
    var percent = -1;

    void expire(String reason) {
      if (task.cancelled) return;
      task.timedOut ??= reason;
      unawaited(_kill(task));
    }

    final overall = Timer(overallTimeout, () => expire('Download took too long.'));
    Timer watch() => Timer(stallTimeout, () => expire('Download stalled. Try again.'));
    var stall = watch();
    var lastLine = '';
    var finished = false;
    // A repeated line (the same byte count) is not progress.
    void alive(String line) {
      if (finished || line == lastLine) return;
      lastLine = line;
      stall.cancel();
      stall = watch();
    }

    Future<void> read(Stream<List<int>> stream, void Function(String) onLine) => stream
        .transform(decoder)
        .transform(const LineSplitter())
        .forEach(onLine)
        .then((_) {}, onError: (Object _) {});
    final output = read(process.stdout, (line) {
      alive(line);
      final value = parseProgress(line);
      if (value == null || task.cancelled) return;
      final next = (value * 100).floor();
      if (next == percent) return; // At most one update per percent.
      percent = next;
      _emit(DownloadState(id, DownloadStatus.downloading, progress: value));
    });
    final errors = read(process.stderr, (line) {
      alive(line);
      if (line.startsWith('ERROR:')) lastError = line;
    });

    if (task.cancelled) await _kill(task); // Cancelled while starting.
    final int code;
    try {
      code = await Future.any([process.exitCode, task.abandoned.future]);
    } finally {
      finished = true;
      overall.cancel();
      stall.cancel();
    }
    await Future.wait([output, errors])
        .timeout(const Duration(seconds: 5), onTimeout: () => const []);
    if (task.cancelled) return cancelled;
    final expired = task.timedOut;
    if (code != 0 && expired != null) return failed(expired);
    if (code != 0) {
      final text = lastError.replaceAll(RegExp(r'https?://\S+'), '<url>');
      return failed('yt-dlp exit code $code. '
          '${text.length > 300 ? text.substring(0, 300) : text}'.trim());
    }

    final size = await partial.exists() ? await partial.length() : 0;
    if (size == 0) return failed('yt-dlp produced no audio file.');
    if (task.cancelled) return cancelled;
    task.committing = true; // No await between the check above and this line.

    final saved = await partial.rename(store.fileFor(id).path);
    try {
      await store.add(_record(track, size));
    } on FileSystemException {
      await saved.delete();
      rethrow;
    }
    return DownloadState(id, DownloadStatus.completed, progress: 1);
  }

  DownloadRecord _record(Track track, int size) => DownloadRecord(
        videoId: track.videoId,
        title: track.title,
        channel: track.channel,
        thumbnail: track.thumbnail,
        duration: track.duration,
        sizeBytes: size,
        downloadedAt: DateTime.now().toUtc(),
      );

  /// Removes VIDEO_ID.partial.* including yt-dlp's .part and .ytdl files.
  Future<void> _deletePartials(String id) async {
    // Windows can hold a file briefly after a process ends, so try again.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        if (!await store.audioFolder.exists()) return;
        await for (final entry in store.audioFolder.list(followLinks: false)) {
          if (entry is File && entry.uri.pathSegments.last.startsWith('$id.partial.')) {
            await entry.delete();
          }
        }
        return;
      } on FileSystemException catch (e) {
        debugPrint('Could not delete a partial download: ${e.message}');
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }
}
