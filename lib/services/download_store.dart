import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

final _videoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _partialPattern = RegExp(r'^[A-Za-z0-9_-]{11}\.partial\.');

final _markerPattern = RegExp(r'^[A-Za-z0-9_-]{11}\.m4a\.delete$');

bool isValidVideoId(String id) => _videoIdPattern.hasMatch(id);

/// One finished download. The file name always comes from the video ID, so
/// the JSON can never point outside the download folder.
class DownloadRecord {
  const DownloadRecord({
    required this.videoId,
    required this.title,
    required this.channel,
    required this.thumbnail,
    required this.duration,
    required this.sizeBytes,
    required this.downloadedAt,
  });

  final String videoId, title, channel, thumbnail;
  final Duration? duration;
  final int sizeBytes;
  final DateTime downloadedAt;

  String get fileName => '$videoId.m4a';

  Map<String, Object?> toJson() => {
        'videoId': videoId,
        'title': title,
        'channel': channel,
        'thumbnail': thumbnail,
        'durationMs': duration?.inMilliseconds,
        'sizeBytes': sizeBytes,
        'downloadedAt': downloadedAt.toUtc().toIso8601String(),
      };

  /// Null if the entry is not usable.
  static DownloadRecord? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['videoId'];
    final title = json['title'];
    final channel = json['channel'];
    final thumbnail = json['thumbnail'];
    final ms = json['durationMs'];
    final size = json['sizeBytes'];
    final at = json['downloadedAt'];
    if (id is! String || !isValidVideoId(id)) return null;
    if (title is! String || channel is! String || thumbnail is! String) return null;
    if (ms != null && (ms is! int || ms < 0)) return null;
    if (size is! int || size <= 0) return null;
    final when = at is String ? DateTime.tryParse(at) : null;
    if (when == null) return null;
    return DownloadRecord(
      videoId: id,
      title: title,
      channel: channel,
      thumbnail: thumbnail,
      duration: ms is int ? Duration(milliseconds: ms) : null,
      sizeBytes: size,
      downloadedAt: when,
    );
  }
}

/// The index of downloaded songs, kept in downloads.json.
class DownloadStore extends ChangeNotifier {
  DownloadStore(this.root);

  /// Audio is large, so it stays on this PC rather than in the roaming profile.
  factory DownloadStore.localData() => DownloadStore(dataFolder(Platform.environment));

  static Directory dataFolder(Map<String, String> environment) {
    String? set(String name) {
      final value = environment[name];
      return value == null || value.isEmpty ? null : value;
    }

    final base = set('LOCALAPPDATA') ?? set('APPDATA') ?? Directory.systemTemp.path;
    return Directory('$base${Platform.pathSeparator}Harmonica');
  }

  static const version = 1;

  final Directory root;
  Map<String, DownloadRecord> _records = {};
  Future<void>? _loading;
  Future<void> _queue = Future.value();
  Future<int>? _reconciliation;
  bool _readOnly = false;

  File get indexFile => File('${root.path}${Platform.pathSeparator}downloads.json');
  Directory get audioFolder => Directory('${root.path}${Platform.pathSeparator}downloads');
  File fileFor(String videoId) {
    if (!isValidVideoId(videoId)) throw ArgumentError.value(videoId, 'videoId');
    return File('${audioFolder.path}${Platform.pathSeparator}$videoId.m4a');
  }

  /// True if the index could not be read, or a newer app wrote it. Nothing is
  /// saved then, so the file is not destroyed.
  bool get readOnly => _readOnly;

  List<DownloadRecord> get records => List.unmodifiable(_records.values);
  DownloadRecord? record(String videoId) => _records[videoId];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final List<int> bytes;
    try {
      if (!await indexFile.exists()) return;
      bytes = await indexFile.readAsBytes();
    } on FileSystemException catch (e) {
      debugPrint('Could not read the download index: ${e.message}');
      _readOnly = true;
      return;
    }

    Object? data;
    try {
      data = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      data = null;
    }
    final found = data is Map ? data['version'] : null;
    if (found is int && found > version) {
      _readOnly = true;
      return;
    }
    final entries = data is Map ? data['downloads'] : null;
    if (found != version || entries is! List) {
      await _backUp(bytes);
      return;
    }

    var damaged = false;
    final records = <String, DownloadRecord>{};
    for (final entry in entries) {
      final record = DownloadRecord.tryParse(entry);
      if (record == null) {
        damaged = true;
      } else {
        records[record.videoId] = record; // A later duplicate wins.
      }
    }
    _records = records;
    notifyListeners();
    if (damaged) await _backUp(bytes);
  }

  /// Keeps unreadable text, so a later save does not destroy it.
  Future<void> _backUp(List<int> bytes) async {
    try {
      await File('${indexFile.path}.corrupt').writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (e) {
      debugPrint('Could not back up the download index: ${e.message}');
      _readOnly = true;
    }
  }

  /// The local file, only if it is recorded, present and the recorded size.
  Future<File?> validFile(String videoId) async {
    await load();
    final record = _records[videoId];
    if (record == null) return null;
    final file = fileFor(videoId);
    final stat = await file.stat();
    final ok = stat.type == FileSystemEntityType.file && stat.size == record.sizeBytes;
    return ok ? file : null;
  }

  /// The address of a usable local copy, or null. A stale record is dropped.
  Future<Uri?> localUri(String videoId) async {
    await load();
    final found = _records[videoId];
    if (found == null) return null;
    final file = await validFile(videoId);
    if (file != null) return Uri.file(file.path);
    if (!_readOnly) {
      await _change((next) {
        // Leave it if a new download replaced the record meanwhile.
        if (identical(next[videoId], found)) next.remove(videoId);
      });
    }
    return null;
  }

  /// Marks a removed file that Windows would not delete yet.
  File deleteMarker(String videoId) => File('${fileFor(videoId).path}.delete');

  /// Deletes the audio. A file that is in use (it may be playing) is marked
  /// and deleted at the next startup.
  Future<void> deleteAudio(String videoId) async {
    final file = fileFor(videoId);
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      await deleteMarker(videoId).writeAsString('', flush: true);
    }
  }

  Future<void> add(DownloadRecord record) =>
      _change((next) => next[record.videoId] = record);

  /// Removes the record only. The caller decides what happens to the file.
  Future<void> remove(String videoId) => _change((next) => next.remove(videoId));

  /// Call once at startup: drops records whose files are gone or changed, and
  /// deletes leftover partial and removed files. Returns the number of records
  /// dropped. Downloads wait for it (see [settled]).
  Future<int> reconcile() => _reconciliation ??= _reconcile();

  /// Completes when a started [reconcile] has finished, even if it failed.
  Future<void> get settled =>
      _reconciliation?.then((_) {}, onError: (Object _) {}) ?? Future.value();

  /// Drops records whose files were deleted or changed while the app is open.
  Future<void> prune() async {
    await settled;
    await load();
    for (final id in _records.keys.toList()) {
      await localUri(id);
    }
  }

  Future<int> _reconcile() async {
    await load();
    if (_readOnly) return 0;
    final stale = <String>[];
    for (final id in _records.keys.toList()) {
      if (await validFile(id) == null) stale.add(id);
    }
    if (stale.isNotEmpty) {
      await _change((next) => stale.forEach(next.remove));
    }
    try {
      if (await audioFolder.exists()) {
        for (final entry in await audioFolder.list(followLinks: false).toList()) {
          if (entry is! File) continue;
          final name = entry.uri.pathSegments.last;
          try {
            if (_partialPattern.hasMatch(name)) {
              await entry.delete();
            } else if (_markerPattern.hasMatch(name)) {
              final id = name.substring(0, 11);
              if (!_records.containsKey(id) && await fileFor(id).exists()) {
                await fileFor(id).delete();
              }
              await entry.delete();
            }
          } on FileSystemException catch (e) {
            debugPrint('Could not clear a leftover file: ${e.message}');
          }
        }
      }
    } on FileSystemException catch (e) {
      debugPrint('Could not clear leftover downloads: ${e.message}');
    }
    return stale.length;
  }

  /// Changes run one at a time. Memory is updated only after the disk is.
  Future<void> _change(void Function(Map<String, DownloadRecord>) edit) {
    final run = _queue.then((_) async {
      await load();
      if (_readOnly) throw const FileSystemException('The download index is read-only.');
      final next = Map<String, DownloadRecord>.of(_records);
      edit(next);
      await _write(next);
      _records = next;
      notifyListeners();
    });
    _queue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// Writes a temporary file, then renames it over the old index.
  Future<void> _write(Map<String, DownloadRecord> records) async {
    await root.create(recursive: true);
    final temp = File('${indexFile.path}.tmp');
    final text = jsonEncode({
      'version': version,
      'downloads': [for (final r in records.values) r.toJson()],
    });
    try {
      await temp.writeAsString(text, flush: true); // Also closes the file.
      await temp.rename(indexFile.path);
    } on FileSystemException {
      try {
        if (await temp.exists()) await temp.delete();
      } on FileSystemException {
        // The next save overwrites it.
      }
      rethrow;
    }
  }
}
