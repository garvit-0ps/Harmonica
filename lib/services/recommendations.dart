import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import 'metadata.dart';
import 'youtube_service.dart';

/// Up to five songs by the same channel that are not in the queue.
Future<List<Track>> similarTracks(
    YoutubeExplode client, Track current, List<Track> queued) async {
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
    if (picks.length == 5) break;
  }
  return picks;
}
