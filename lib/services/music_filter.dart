import 'metadata.dart';
import 'youtube_service.dart';

final _notMusic = RegExp(
    r'\b(podcast|vlog|tutorial|how to|trailer|teaser|interview|reaction|review|compilation|'
    r'jukebox|full album|mashup|non[ -]?stop|\d+ hours?|hour loop|gameplay|episode|explained|'
    r'behind the scenes|unboxing)\b',
    caseSensitive: false);
final _altVersion = RegExp(
    r'\b(slowed|reverb|nightcore|sped[ -]?up|karaoke|instrumental|8d|remix)\b|'
    r'\bcover(ed)? (by|version)\b|[(\[|][^)\]]*\b(cover|live)\b|'
    r'\blive (at|from|version|performance)\b',
    caseSensitive: false);

/// A normal-length song, not a podcast, mix or other video.
bool isSong(String title, Duration? length) =>
    length != null &&
    length.inSeconds >= 60 &&
    length.inSeconds <= 600 &&
    !_notMusic.hasMatch(title);

String _plain(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), '');

/// The same for every upload of one song.
String songKey(String title, String channel) {
  var t = cleanTitle(title)
      .replaceAll(RegExp(r'[(\[][^)\]]*[)\]]'), ' ')
      .replaceAll(RegExp(r'\|.*$'), ' ')
      .replaceAll(RegExp(r'\b(ft|feat)\b.*?(?= - |$)', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\b(lyrics?|slowed|reverb|official)\b', caseSensitive: false), ' ');
  final parts = t.split(' - ');
  if (parts.length > 1) {
    final artist = _plain(cleanArtist(channel));
    final second = _plain(parts[1]);
    t = artist.isNotEmpty && second.contains(artist) ? parts[0] : parts[1];
  }
  return _plain(t);
}

/// Songs from [found] that are not versions of anything in [avoid].
List<Track> pickSongs(Iterable<Track> found, Iterable<Track> avoid, {int limit = 5}) {
  final ids = {for (final t in avoid) t.videoId};
  final songs = {for (final t in avoid) songKey(t.title, t.channel)};
  final picks = <Track>[];
  for (final t in found) {
    if (!isSong(t.title, t.duration) || _altVersion.hasMatch(t.title)) continue;
    final key = songKey(t.title, t.channel);
    if (key.isEmpty || !ids.add(t.videoId) || !songs.add(key)) continue;
    picks.add(t);
    if (picks.length == limit) break;
  }
  return picks;
}
