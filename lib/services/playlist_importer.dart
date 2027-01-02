import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show PlaylistId, YoutubeExplode;

import 'youtube_service.dart';

class ImportError implements Exception {
  ImportError(this.message);
  final String message;
}

class ImportResult {
  ImportResult(this.name, this.tracks, this.skipped, {this.limited = false});
  final String name;
  final List<Track> tracks;
  final List<String> skipped;
  final bool limited;
}

typedef Progress = void Function(int done, int? total);

Future<ImportResult> importPlaylist(String text,
    {required Progress progress, required bool Function() cancelled}) async {
  var link = text.trim();
  if (!link.contains('://')) link = 'https://$link';
  final uri = Uri.tryParse(link);
  final host = uri?.host.toLowerCase() ?? '';
  if (uri != null && (host == 'youtu.be' || host == 'youtube.com' || host.endsWith('.youtube.com'))) {
    final list = uri.queryParameters['list'];
    if (list != null && list.isNotEmpty) return _youtube(list, progress, cancelled);
  }
  if (uri != null && host == 'open.spotify.com') {
    final parts = uri.pathSegments;
    final i = parts.indexOf('playlist');
    if (i >= 0 && i + 1 < parts.length && RegExp(r'^[A-Za-z0-9]+$').hasMatch(parts[i + 1])) {
      return _spotify(parts[i + 1], progress, cancelled);
    }
  }
  throw ImportError('Paste a YouTube, YouTube Music or Spotify playlist link.');
}

Future<ImportResult> _youtube(String list, Progress progress, bool Function() cancelled) async {
  final client = YoutubeExplode();
  try {
    final id = PlaylistId(list);
    final info = await client.playlists.get(id).timeout(const Duration(seconds: 20));
    final tracks = <String, Track>{};
    final skipped = <String>[];
    var done = 0;
    await for (final v in client.playlists.getVideos(id).timeout(const Duration(seconds: 30))) {
      if (cancelled()) break;
      if (v.isLive) {
        skipped.add('${v.title} (live)');
      } else {
        tracks[v.id.value] =
            Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl);
      }
      progress(++done, info.videoCount);
    }
    if (tracks.isEmpty) throw ImportError('No songs found. The playlist may be private or empty.');
    return ImportResult(info.title, tracks.values.toList(), skipped);
  } on ImportError {
    rethrow;
  } catch (_) {
    throw ImportError('The playlist is private or unavailable, or YouTube could not be reached.');
  } finally {
    client.close();
  }
}

Future<ImportResult> _spotify(String id, Progress progress, bool Function() cancelled) async {
  String name;
  List<dynamic> items;
  final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30)));
  try {
    final page = await dio.get<String>('https://open.spotify.com/embed/playlist/$id',
        options: Options(
            responseType: ResponseType.plain, headers: {'User-Agent': 'Mozilla/5.0'}));
    final match = RegExp(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', dotAll: true)
        .firstMatch(page.data ?? '');
    final entity = jsonDecode(match![1]!)['props']['pageProps']['state']['data']['entity'];
    name = '${entity['name'] ?? entity['title'] ?? 'Spotify playlist'}';
    items = entity['trackList'] as List<dynamic>;
  } catch (_) {
    throw ImportError('Could not read that Spotify playlist. It may be private or unavailable.');
  } finally {
    dio.close();
  }

  final youtube = YoutubeService();
  final tracks = <String, Track>{};
  final skipped = <String>[];
  try {
    for (var i = 0; i < items.length && !cancelled(); i++) {
      final item = items[i] as Map;
      final words = '${item['title']} ${item['subtitle'] ?? ''}'.trim();
      final ms = item['duration'] is int ? item['duration'] as int : 0;
      try {
        final found = await youtube.search(words);
        if (found.isEmpty) {
          skipped.add(words);
        } else {
          // Prefer a result whose length is close to Spotify's.
          final best = found.take(5).firstWhere(
              (t) =>
                  ms > 0 &&
                  t.duration != null &&
                  (t.duration!.inMilliseconds - ms).abs() < 5000,
              orElse: () => found.first);
          tracks[best.videoId] = best;
        }
      } catch (_) {
        skipped.add(words);
      }
      progress(i + 1, items.length);
    }
  } finally {
    youtube.close();
  }
  if (tracks.isEmpty && !cancelled()) {
    throw ImportError('No songs could be matched. Check your connection.');
  }
  return ImportResult(name, tracks.values.toList(), skipped, limited: items.length >= 100);
}
