import 'dart:async';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// A queue entry. It holds the video ID, never a stream URL.
class Track {
  const Track(this.videoId, this.title, this.channel, this.duration, this.thumbnail);
  final String videoId, title, channel, thumbnail;
  final Duration? duration;
  String get page => 'https://www.youtube.com/watch?v=$videoId';
}

class NoCompatibleStream implements Exception {
  @override
  String toString() => 'Manifest had no MP4 or WebM audio-only stream';
}

/// Every client failed. Keeps each underlying exception.
class StreamResolutionFailed implements Exception {
  StreamResolutionFailed(this.failures);
  final List<(String, Object)> failures;
  @override
  String toString() => failures.map((f) => '${f.$1}: ${_summary(f.$2)}').join('\n');
}

/// Exception type and message, without URLs or secrets.
String _summary(Object e) {
  var text = '$e'
      .replaceAll(RegExp(r'https?://[^\s,)\]]+'), '<url>')
      .replaceAllMapped(
          RegExp(r'\b(key|sig|lsig|signature|token|pot|cookie|authorization)\s*[=:]\s*[^\s&,;]+',
              caseSensitive: false),
          (m) => '${m[1]}=<hidden>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.length > 180) text = '${text.substring(0, 180)}...';
  return '${e.runtimeType}: $text';
}

/// Highest bitrate among the containers the Windows backend is expected to play.
T? pickBest<T>(Iterable<T> streams, String Function(T) container, int Function(T) bitrate) {
  T? best;
  for (final s in streams) {
    if (!const ['mp4', 'webm'].contains(container(s))) continue;
    if (best == null || bitrate(s) > bitrate(best)) best = s;
  }
  return best;
}

String formatTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return d.inHours > 0
      ? '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}'
      : '${d.inMinutes}:${two(d.inSeconds % 60)}';
}

String describeError(Object e) {
  if (e is StreamResolutionFailed) return 'Stream extraction failed.\n$e';
  final String stage;
  if (e is RequestLimitExceededException) {
    stage = 'YouTube is limiting requests. Wait, then retry.';
  } else if (e is TimeoutException) {
    stage = 'The request timed out.';
  } else if (e is SocketException || '$e'.contains('ClientException')) {
    stage = 'Network problem.';
  } else if (e is YoutubeExplodeException) {
    stage = 'YouTube request failed.';
  } else if ('${e.runtimeType}'.startsWith('Player')) {
    stage = 'The player could not open the stream.';
  } else {
    stage = 'Playback failed.';
  }
  return '$stage\n${_summary(e)}';
}

class YoutubeService {
  final YoutubeExplode _yt = YoutubeExplode();

  static const _clients = [YoutubeApiClient.androidVr, YoutubeApiClient.ios];
  static const _names = ['androidVr', 'ios'];

  /// The client that last supplied a URL for each video.
  final Map<String, int> _lastClient = {};

  Future<List<Track>> search(String words) async {
    if (words.trim().isEmpty) return [];
    final found = await _yt.search.search(words.trim()).timeout(const Duration(seconds: 20));
    return [
      for (final v in found)
        if (!v.isLive)
          Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
    ];
  }

  /// Tries each client once. Asking again for the same video starts with the
  /// other client, in case the previous URL would not play.
  Future<Uri> audioUrl(String videoId) async {
    final last = _lastClient[videoId];
    final first = last == null ? 0 : (last + 1) % _clients.length;
    final failures = <(String, Object)>[];
    for (var n = 0; n < _clients.length; n++) {
      final i = (first + n) % _clients.length;
      try {
        final manifest = await _yt.videos.streams
            .getManifest(videoId, ytClients: [_clients[i]]).timeout(const Duration(seconds: 20));
        final audio = manifest.audioOnly.toList();
        // MP4 first for reliability, then WebM.
        final best = pickBest(audio.where((s) => s.container.name == 'mp4'),
                (s) => s.container.name, (s) => s.bitrate.bitsPerSecond) ??
            pickBest(audio, (s) => s.container.name, (s) => s.bitrate.bitsPerSecond);
        if (best == null) throw NoCompatibleStream();
        _lastClient[videoId] = i;
        return best.url;
      } on RequestLimitExceededException {
        rethrow;
      } catch (e) {
        failures.add((_names[i], e));
      }
    }
    throw StreamResolutionFailed(failures);
  }

  void close() => _yt.close();
}
