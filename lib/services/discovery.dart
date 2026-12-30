import 'package:flutter/foundation.dart' show debugPrint;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'mix_service.dart';
import 'music_filter.dart';
import 'youtube_account.dart';
import 'youtube_service.dart';

List<Track> _songs(Iterable<Video> videos) => [
      for (final v in videos)
        if (!v.isLive) Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
    ];

/// A real YouTube Music-category chart when signed in; a search fallback
/// otherwise. Both are filtered down to ordinary songs.
Future<(List<Track>, bool real)> trendingSongs(YoutubeAccount account, YoutubeExplode client) async {
  if (account.signedIn) {
    try {
      final body = await account
          .call('GET', 'videos', {
        'part': 'snippet,contentDetails',
        'chart': 'mostPopular',
        'videoCategoryId': '10',
        'maxResults': '50'
      });
      final items = (body['items'] as List? ?? []).whereType<Map>();
      final songs = pickSongs([
        for (final v in items)
          Track('${v['id']}', '${(v['snippet'] as Map)['title']}',
              '${(v['snippet'] as Map)['channelTitle']}', null,
              'https://i.ytimg.com/vi/${v['id']}/mqdefault.jpg')
      ], const [], limit: 50);
      if (songs.isNotEmpty) return (songs, true);
    } catch (e) {
      debugPrint('Trending chart failed: ${e.runtimeType}');
    }
  }
  final found = await client.search.search('trending songs this week').timeout(const Duration(seconds: 20));
  return (pickSongs(_songs(found), const [], limit: 50), false);
}

Future<List<Track>> newReleases(YoutubeExplode client, String genreQuery) async {
  final found = await client.search
      .search('$genreQuery new release', filter: SortFilters.uploadDate)
      .timeout(const Duration(seconds: 20));
  return pickSongs(_songs(found), const []);
}

/// YouTube's Mix for a recently played song, so this reuses the same
/// extraction Endless Queue already relies on.
Future<List<Track>> mixesForYou(List<Track> history) async {
  for (final seed in history.take(3)) {
    try {
      final picks = pickSongs(await youtubeMix(seed.videoId), [seed]);
      if (picks.isNotEmpty) return picks;
    } catch (e) {
      debugPrint('Mix failed: ${e.runtimeType}');
    }
  }
  return const [];
}

/// Older items still in local Listen Again history. This is local playback
/// history only, not an import of a YouTube watch-history feature.
List<Track> forgottenFavorites(List<Track> history) =>
    history.length > historyShown ? history.sublist(historyShown) : const [];

const historyShown = 8;
