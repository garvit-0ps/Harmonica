import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/library.dart';
import 'package:harmonia/services/play_queue.dart';
import 'package:harmonia/services/youtube_service.dart';

Track song(String id) => Track(id, 'Song $id', 'Artist', const Duration(minutes: 3), 'thumb');

void main() {
  test('playlists add once, remove, and survive saving', () {
    var library = const LibraryData()
        .create('p1', 'Mix', r'C:\covers\a.png')
        .add('p1', song('a'))
        .add('p1', song('a'))
        .add('p1', song('b'));
    expect(library.playlist('p1')!.tracks.length, 2);
    library = LibraryData.decode(library.remove('p1', 'a').encode());
    final saved = library.playlist('p1')!;
    expect(saved.cover, r'C:\covers\a.png');
    expect(saved.tracks.single.videoId, 'b');
    expect(saved.tracks.single.duration, const Duration(minutes: 3));
    expect(library.delete('p1').playlists, isEmpty);
  });

  test('names stay unique', () {
    final library = const LibraryData().create('1', 'Mix').create('2', 'mix');
    expect(library.playlist('2')!.name, 'mix (2)');
    expect(library.uniqueName('Favorites'), 'Favorites (2)');
    expect(library.rename('1', 'Mix').playlist('1')!.name, 'Mix');
  });

  test('history, favorites and most played', () {
    final library = const LibraryData()
        .heard(song('a'))
        .heard(song('b'))
        .heard(song('a'))
        .toggleFavorite(song('a'))
        .countPlay(song('b'))
        .countPlay(song('a'))
        .countPlay(song('a'));
    expect([for (final t in library.history) t.videoId], ['a', 'b']);
    expect(library.isFavorite('a'), isTrue);
    expect(library.toggleFavorite(song('a')).favorites, isEmpty);
    expect([for (final t in library.mostPlayed) t.videoId], ['a', 'b']);
  });

  test('empty and damaged data', () {
    expect(const LibraryData().collection(mostPlayedId)!.tracks, isEmpty);
    expect(() => LibraryData.decode('nonsense'), throwsFormatException);
    final partial = LibraryData.decode('{"favorites":[7,{"id":"a","title":"T"}],"playlists":{}}');
    expect(partial.favorites.single.videoId, 'a');
    expect(partial.playlists, isEmpty);
  });

  test('a single song has nothing queued after it', () {
    final queue = PlayQueue()..start(1, 0);
    expect(queue.upcoming, isEmpty);
    expect(queue.next, isNull);
  });

  test('removing from the queue keeps the current song', () {
    final queue = PlayQueue()..start(4, 2);
    queue.removeAt(0);
    expect(queue.index, 1);
    expect(queue.upcoming, [2]);
    queue.removeAt(queue.index);
    expect(queue.index, 1);
  });
}
