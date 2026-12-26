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

class NoCompatibleStream implements Exception {}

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
  if (e is NoCompatibleStream) return 'No compatible audio-only stream for this video.';
  if (e is VideoUnplayableException || e is VideoUnavailableException) {
    return 'This video is unavailable or restricted (region, age, private or paid).';
  }
  if (e is RequestLimitExceededException) return 'YouTube is limiting requests. Wait, then retry.';
  if (e is TimeoutException || e is SocketException || '$e'.contains('ClientException')) {
    return 'Network problem. Check your connection and retry.';
  }
  return 'YouTube request or playback failed. Retry. Some streams need a JavaScript runtime, '
      'which Harmonia does not include.';
}

class YoutubeService {
  final YoutubeExplode _yt = YoutubeExplode();

  Future<List<Track>> search(String words) async {
    if (words.trim().isEmpty) return [];
    final found = await _yt.search.search(words.trim()).timeout(const Duration(seconds: 20));
    return [
      for (final v in found)
        if (!v.isLive)
          Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
    ];
  }

  Future<Uri> audioUrl(String videoId) async {
    final manifest = await _yt.videos.streams.getManifest(videoId).timeout(const Duration(seconds: 30));
    final best = pickBest(manifest.audioOnly, (s) => s.container.name, (s) => s.bitrate.bitsPerSecond);
    if (best == null) throw NoCompatibleStream();
    return best.url;
  }

  void close() => _yt.close();
}
