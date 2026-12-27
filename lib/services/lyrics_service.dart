import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'metadata.dart';
import 'youtube_service.dart';

class Lyrics {
  const Lyrics(this.text, this.match);
  final String text, match;
}

final lyricsProvider = Provider((ref) {
  final service = LyricsService();
  ref.onDispose(service.close);
  return service;
});

class LyricsService {
  final Dio _dio = Dio(BaseOptions(
      baseUrl: 'https://lrclib.net/api',
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: {'User-Agent': 'Harmonia (https://github.com/garvit-0ps/Harmonica)'}));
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

  Future<Lyrics?> _search(Map<String, String> query, Duration? length) async {
    final response = await _dio.get<List<dynamic>>('/search', queryParameters: query);
    for (final item in (response.data ?? []).whereType<Map>()) {
      final seconds = item['duration'];
      if (length != null && (seconds is! num || (seconds - length.inSeconds).abs() > 12)) {
        continue;
      }
      var text = item['plainLyrics'];
      if (text is! String || text.trim().isEmpty) {
        final synced = item['syncedLyrics'];
        text = synced is String
            ? synced.replaceAll(RegExp(r'^\[[^\]]*\] ?', multiLine: true), '')
            : '';
      }
      if (item['instrumental'] == true) text = 'This track is marked as instrumental.';
      if ((text as String).trim().isEmpty) continue;
      return Lyrics(text.trim(), '${item['trackName']} • ${item['artistName']}');
    }
    return null;
  }

  void close() => _dio.close(force: true);
}
