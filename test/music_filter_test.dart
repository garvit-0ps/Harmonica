import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/music_filter.dart';
import 'package:harmonia/services/youtube_service.dart';

Track song(String id, String title, [int seconds = 200]) =>
    Track(id, title, 'Charlie Puth', Duration(seconds: seconds), '');

void main() {
  test('rejects other versions, non-music and long videos', () {
    final picks = pickSongs([
      song('b', 'Charlie Puth - Attention (Lyrics)'),
      song('c', 'Attention (slowed + reverb)'),
      song('d', 'Music Podcast'),
      song('e', 'Marvin Gaye', 3600),
      song('f', 'Charlie Puth - One Call Away'),
    ], [
      song('a', 'Charlie Puth - Attention [Official Video]')
    ]);
    expect(picks.map((t) => t.videoId), ['f']);
  });
}
