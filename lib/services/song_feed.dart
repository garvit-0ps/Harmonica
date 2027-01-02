import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'mix_service.dart';
import 'music_filter.dart';
import 'youtube_service.dart';

/// Returns the next batch of songs, or null once it has nothing more.
typedef SongSource = Future<List<Track>?> Function();

/// A source that answers one time.
SongSource onceSource(Future<List<Track>> Function() load) {
  var used = false;
  return () async {
    if (used) return null;
    final songs = await load();
    used = true;
    return songs;
  };
}

/// Walks through the result pages of one YouTube search.
SongSource searchSource(Future<VideoSearchList> Function() search) {
  VideoSearchList? last;
  return () async {
    final current = last;
    final next = current == null ? await search() : await current.nextPage();
    if (next == null) return null;
    last = next;
    return [
      for (final v in next)
        if (!v.isLive)
          Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
    ];
  };
}

/// An endless list of songs without repeats. When its sources run out it
/// carries on with YouTube mixes of songs it has already shown.
class SongFeed extends ChangeNotifier {
  SongFeed(this._sources, {List<Track> initial = const []}) : songs = [...initial] {
    if (songs.isEmpty) loadMore();
  }

  final List<SongSource> _sources;
  List<Track> songs;
  bool loading = false, failed = false, done = false;
  bool _disposed = false;
  int _source = 0, _emptyPages = 0, _errors = 0, _seed = 0, _mixes = 0;

  Future<void> loadMore() async {
    if (loading || done || _disposed) return;
    loading = true;
    failed = false;
    notifyListeners();
    while (!_disposed) {
      if (_source >= _sources.length && !_addMix()) {
        done = true;
        break;
      }
      try {
        final page = await _sources[_source]().timeout(const Duration(seconds: 20));
        _errors = 0;
        if (page == null) {
          _source++;
          _emptyPages = 0;
          continue;
        }
        final fresh = pickSongs(page, songs, limit: page.length);
        if (fresh.isNotEmpty) {
          songs = [...songs, ...fresh];
          _emptyPages = 0;
          break;
        }
        // Only repeats for three pages: move on.
        if (++_emptyPages >= 3) {
          _source++;
          _emptyPages = 0;
        }
      } catch (e) {
        debugPrint('Feed source $_source failed: ${e.runtimeType}');
        // A cold start often fails once: wait a moment and try again.
        if (++_errors < 3) {
          await Future<void>.delayed(Duration(seconds: _errors == 1 ? 1 : 3));
          continue;
        }
        _errors = 0;
        _emptyPages = 0;
        _source++;
        if (_source < _sources.length) continue;
        // Everything failed. Retry starts over if there is nothing to show.
        if (songs.isEmpty) _source = 0;
        failed = true;
        break;
      }
    }
    loading = false;
    if (!_disposed) notifyListeners();
  }

  bool _addMix() {
    if (_mixes >= 10 || _seed >= songs.length) return false;
    final id = songs[_seed].videoId;
    _seed += 3;
    _mixes++;
    _sources.add(onceSource(() => youtubeMix(id)));
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
