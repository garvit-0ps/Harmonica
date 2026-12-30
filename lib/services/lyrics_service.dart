import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lrc.dart';
import 'metadata.dart';
import 'youtube_service.dart';

class Lyrics {
  const Lyrics(this.text, this.match, [this.lines = const []]);
  final String text, match;

  /// Empty when only plain text is available.
  final List<LyricLine> lines;
}

final lyricsProvider = Provider((ref) {
  final service = LyricsService();
  ref.onDispose(service.close);
  return service;
});

/// Null means there are no lyrics for this song.
final trackLyricsProvider = FutureProvider.autoDispose
    .family<Lyrics?, Track>((ref, track) => ref.watch(lyricsProvider).find(track));

class LyricsService {
  final Dio _dio = Dio(BaseOptions(
      baseUrl: 'https://lrclib.net/api',
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: {'User-Agent': 'Harmonica (https://github.com/garvit-0ps/Harmonica)'}));
  final Map<String, Lyrics> _cache = {};

  /// Null means not found. Network problems are thrown.
  Future<Lyrics?> find(Track track) async {
    final (artist, song) = artistAndSong(track.title, track.channel);
    final key = '$artist|$song'.toLowerCase();
    final cached = _cache[key];
    if (cached != null) return cached;
    final found = await _search({'track_name': song, 'artist_name': artist}, track.duration) ??
        // Without a known length, a loose search could return the wrong song.
        (track.duration == null
            ? null
            : await _search({'q': cleanTitle(track.title)}, track.duration));
    if (found != null) _cache[key] = found;
    return found;
  }

  /// Prefers synced lyrics whose length is closest to the song's.
  Future<Lyrics?> _search(Map<String, String> query, Duration? length) async {
    final response = await _dio.get<List<dynamic>>('/search', queryParameters: query);
    Lyrics? synced, plain;
    num closest = double.infinity;
    for (final item in (response.data ?? []).whereType<Map>()) {
      final seconds = item['duration'];
      if (length != null && (seconds is! num || (seconds - length.inSeconds).abs() > 12)) {
        continue;
      }
      final match = '${item['trackName']} • ${item['artistName']}';
      final timed = item['syncedLyrics'];
      final lines = timed is String ? parseLrc(timed) : const <LyricLine>[];
      final gap = length != null && seconds is num ? (seconds - length.inSeconds).abs() : 0;
      if (lines.any((l) => l.text.isNotEmpty)) {
        if (gap < closest) {
          closest = gap;
          synced = Lyrics(lines.map((l) => l.text).join('\n'), match, lines);
        }
        continue;
      }
      var text = item['plainLyrics'] is String ? item['plainLyrics'] as String : '';
      if (item['instrumental'] == true) text = 'This track is marked as instrumental.';
      if (text.trim().isNotEmpty) plain ??= Lyrics(text.trim(), match);
    }
    return synced ?? plain;
  }

  void close() => _dio.close(force: true);
}
