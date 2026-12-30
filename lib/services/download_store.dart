import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

final _videoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _partialPattern = RegExp(r'^[A-Za-z0-9_-]{11}\.partial\.');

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
class DownloadStore {
  DownloadStore(this.root);

  /// The same Harmonia folder that holds playlist covers.
  factory DownloadStore.appData() {
    final appData = Platform.environment['APPDATA'];
    if (appData == null) throw const FileSystemException('APPDATA is not set.');
    return DownloadStore(Directory('$appData${Platform.pathSeparator}Harmonia'));
  }

  static const version = 1;

  final Directory root;
  Map<String, DownloadRecord> _records = {};
  Future<void>? _loading;
  Future<void> _queue = Future.value();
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

  Future<void> add(DownloadRecord record) =>
      _change((next) => next[record.videoId] = record);

  /// Removes the record only. The caller decides what happens to the file.
  Future<void> remove(String videoId) => _change((next) => next.remove(videoId));

  /// Call once at startup, before any download begins: drops records whose
  /// files are gone or changed, and deletes leftover partial files.
  /// Returns the number of records dropped.
  Future<int> reconcile() async {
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
        await for (final entry in audioFolder.list(followLinks: false)) {
          if (entry is File && _partialPattern.hasMatch(entry.uri.pathSegments.last)) {
            await entry.delete();
          }
        }
      }
    } on FileSystemException catch (e) {
      debugPrint('Could not clear partial downloads: ${e.message}');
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
