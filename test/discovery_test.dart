import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/discovery.dart';
import 'package:harmonia/services/genres.dart';
import 'package:harmonia/services/youtube_service.dart';

Track t(String id) => Track(id, 'Song $id', 'Artist', const Duration(minutes: 3), '');

void main() {
  test('forgotten favourites are the history beyond the shown shelf', () {
    final history = [for (var i = 0; i < 12; i++) t('$i')];
    expect(forgottenFavorites(history).length, 4);
    expect(forgottenFavorites(history.take(5).toList()), isEmpty);
  });

  test('every genre, mood and chip has a unique id', () {
    final ids = allGenres.map((g) => g.id).toSet();
    expect(ids.length, allGenres.length);
  });

  test('a genre id looks itself up', () {
    expect(genreById(allGenres.first.id)?.name, allGenres.first.name);
    expect(genreById('missing'), isNull);
  });
}
