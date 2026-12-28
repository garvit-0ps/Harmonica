import 'dart:convert';

import 'youtube_service.dart';

/// Built-in collections. User playlists never use these IDs.
const favoritesId = 'favorites', mostPlayedId = 'most_played';
const historyLimit = 30, playCountLimit = 500, mostPlayedLimit = 50;

class Playlist {
  const Playlist(this.id, this.name, this.tracks, [this.cover]);
  final String id, name;
  final List<Track> tracks;

  /// A copy of the chosen image inside the app's own data folder.
  final String? cover;

  bool contains(String videoId) => tracks.any((t) => t.videoId == videoId);
}

class Played {
  const Played(this.track, this.count);
  final Track track;
  final int count;
}

/// Everything the user keeps. Immutable: each change returns a new copy.
class LibraryData {
  const LibraryData(
      {this.playlists = const [],
      this.favorites = const [],
      this.history = const [],
      this.played = const []});
  final List<Playlist> playlists;
  final List<Track> favorites, history;
  final List<Played> played;

  bool isFavorite(String videoId) => favorites.any((t) => t.videoId == videoId);

  List<Track> get mostPlayed {
    final sorted = [...played]..sort((a, b) => b.count.compareTo(a.count));
    return [for (final p in sorted.take(mostPlayedLimit)) p.track];
  }

  Playlist? playlist(String id) {
    for (final p in playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// A built-in collection or a user playlist.
  Playlist? collection(String id) => switch (id) {
        favoritesId => Playlist(id, 'Favorites', favorites),
        mostPlayedId => Playlist(id, 'Most Played', mostPlayed),
        _ => playlist(id),
      };

  LibraryData _copy(
          {List<Playlist>? playlists,
          List<Track>? favorites,
          List<Track>? history,
          List<Played>? played}) =>
      LibraryData(
          playlists: playlists ?? this.playlists,
          favorites: favorites ?? this.favorites,
          history: history ?? this.history,
          played: played ?? this.played);

  List<Track> _without(List<Track> list, String videoId) =>
      [for (final t in list) if (t.videoId != videoId) t];

  LibraryData toggleFavorite(Track track) => _copy(
      favorites: isFavorite(track.videoId)
          ? _without(favorites, track.videoId)
          : [track, ...favorites]);

  /// Newest first, without repeats.
  LibraryData heard(Track track) => _copy(
      history: [track, ..._without(history, track.videoId)].take(historyLimit).toList());

  LibraryData countPlay(Track track) {
    var count = 1;
    final others = <Played>[];
    for (final p in played) {
      if (p.track.videoId == track.videoId) {
        count = p.count + 1;
      } else {
        others.add(p);
      }
    }
    return _copy(played: [Played(track, count), ...others].take(playCountLimit).toList());
  }

  /// Adds " (2)" and so on when another playlist already has the name.
  String uniqueName(String wanted, [String? exceptId]) {
    final base = wanted.trim().isEmpty ? 'New playlist' : wanted.trim();
    final taken = {
      'favorites',
      'most played',
      for (final p in playlists)
        if (p.id != exceptId) p.name.toLowerCase()
    };
    var name = base;
    for (var n = 2; taken.contains(name.toLowerCase()); n++) {
      name = '$base ($n)';
    }
    return name;
  }

  LibraryData create(String id, String name, [String? cover]) =>
      _copy(playlists: [...playlists, Playlist(id, uniqueName(name), const [], cover)]);

  LibraryData _change(String id, Playlist Function(Playlist) edit) =>
      _copy(playlists: [for (final p in playlists) p.id == id ? edit(p) : p]);

  LibraryData rename(String id, String name) =>
      _change(id, (p) => Playlist(id, uniqueName(name, id), p.tracks, p.cover));

  LibraryData setCover(String id, String? cover) =>
      _change(id, (p) => Playlist(id, p.name, p.tracks, cover));

  LibraryData delete(String id) =>
      _copy(playlists: [for (final p in playlists) if (p.id != id) p]);

  LibraryData add(String id, Track track) => _change(
      id,
      (p) => p.contains(track.videoId)
          ? p
          : Playlist(id, p.name, [...p.tracks, track], p.cover));

  LibraryData remove(String id, String videoId) =>
      _change(id, (p) => Playlist(id, p.name, _without(p.tracks, videoId), p.cover));

  String encode() => jsonEncode({
        'playlists': [
          for (final p in playlists)
            {
              'id': p.id,
              'name': p.name,
              'cover': p.cover,
              'tracks': p.tracks.map(_toJson).toList()
            }
        ],
        'favorites': favorites.map(_toJson).toList(),
        'history': history.map(_toJson).toList(),
        'played': [
          for (final p in played) {'track': _toJson(p.track), 'count': p.count}
        ],
      });

  /// Skips damaged entries. Throws [FormatException] if nothing is readable.
  static LibraryData decode(String text) {
    final data = jsonDecode(text);
    if (data is! Map) throw const FormatException('Not a library.');
    List<Object?> list(Object? v) => v is List ? v : const [];
    List<Track> tracks(Object? v) => list(v).map(_fromJson).whereType<Track>().toList();
    final playlists = <Playlist>[];
    for (final item in list(data['playlists'])) {
      if (item is! Map) continue;
      final id = item['id'], name = item['name'], cover = item['cover'];
      if (id is! String || name is! String) continue;
      playlists.add(Playlist(id, name, tracks(item['tracks']), cover is String ? cover : null));
    }
    final played = <Played>[];
    for (final item in list(data['played'])) {
      if (item is! Map) continue;
      final track = _fromJson(item['track']), count = item['count'];
      if (track != null && count is int) played.add(Played(track, count));
    }
    return LibraryData(
        playlists: playlists,
        favorites: tracks(data['favorites']),
        history: tracks(data['history']),
        played: played);
  }
}

/// Only the video ID and labels are stored, never a stream URL.
Map<String, Object?> _toJson(Track t) => {
      'id': t.videoId,
      'title': t.title,
      'channel': t.channel,
      'seconds': t.duration?.inSeconds,
      'thumbnail': t.thumbnail,
    };

Track? _fromJson(Object? item) {
  if (item is! Map) return null;
  final id = item['id'], title = item['title'], channel = item['channel'];
  final seconds = item['seconds'], thumbnail = item['thumbnail'];
  if (id is! String || id.isEmpty || title is! String) return null;
  return Track(
      id,
      title,
      channel is String ? channel : '',
      seconds is int ? Duration(seconds: seconds) : null,
      thumbnail is String ? thumbnail : 'https://i.ytimg.com/vi/$id/mqdefault.jpg');
}
