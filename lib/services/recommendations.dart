import 'package:flutter/foundation.dart' show debugPrint;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import 'metadata.dart';
import 'youtube_service.dart';

/// Songs by the same channel that are not in the queue.
Future<List<Track>> similarTracks(YoutubeExplode client, Track current, List<Track> queued,
    {int limit = 5}) async {
  final artist = artistAndSong(current.title, current.channel).$1;
  final found =
      await client.search.search('$artist songs').timeout(const Duration(seconds: 20));
  String song(String title, String channel) => artistAndSong(title, channel).$2.toLowerCase();
  final ids = {current.videoId, for (final t in queued) t.videoId};
  final songs = {for (final t in queued) song(t.title, t.channel)};
  final picks = <Track>[];
  for (final v in found) {
    final length = v.duration;
    // Skip live streams, clips and long mixes.
    if (v.isLive || length == null || length.inSeconds < 60 || length.inMinutes > 12) continue;
    if (!ids.add(v.id.value) || !songs.add(song(v.title, v.author))) continue;
    picks.add(Track(v.id.value, v.title, v.author, length, v.thumbnails.mediumResUrl));
    if (picks.length == limit) break;
  }
  return picks;
}

/// Songs for the Home screen: based on recent artists, or popular picks
/// while there is no listening history.
Future<List<Track>> homePicks(YoutubeExplode client, List<Track> history) async {
  if (history.isEmpty) {
    final found = await client.search
        .search('popular songs official audio')
        .timeout(const Duration(seconds: 20));
    return [
      for (final v in found)
        if (!v.isLive && (v.duration?.inSeconds ?? 0) >= 60 && v.duration!.inMinutes < 10)
          Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
    ].take(12).toList();
  }
  final picks = <Track>[];
  final artists = <String>{};
  for (final seed in history) {
    if (!artists.add(artistAndSong(seed.title, seed.channel).$1.toLowerCase())) continue;
    try {
      picks.addAll(await similarTracks(client, seed, [...history, ...picks]));
    } catch (e) {
      // One failed artist should not empty the whole shelf.
      if (picks.isEmpty && artists.length == 3) rethrow;
      debugPrint('No picks: ${e.runtimeType}');
    }
    if (artists.length == 3) break;
  }
  return picks;
}
