import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/fuzzy.dart';
import 'package:harmonia/services/smart_search.dart';
import 'package:harmonia/services/youtube_service.dart' show Track;

const queen = Track('aaaaaaaaaaa', 'Bohemian Rhapsody', 'Queen', null, '');
const hindi = Track('bbbbbbbbbbb', 'Tum Hi Ho (Lyrics)', 'Arijit Singh', null, '');

void main() {
  test('typos still match saved songs', () {
    expect(localMatches('bohemain rapsody', [hindi, queen]), [queen]);
    expect(localMatches('arjit tum hi', [hindi, queen]), [hindi]);
    expect(localMatches('zzzzqqq', [hindi, queen]), isEmpty);
    expect(localMatches('', [queen]), isEmpty);
    expect(localMatches('queen', [queen, queen]), [queen]);
  });

  test('swapped letters count as one edit', () {
    expect(editDistance('bohemain', 'bohemian'), 1);
  });

  test('simpler queries drop filler, then one word', () {
    expect(simplerQueries('Tum Hi Ho qqq official video').take(2), ['tum hi ho qqq', 'tum hi ho']);
  });

  Future<List<Track>> only(String known, String query) async =>
      query == known ? [queen] : [];

  test('an empty result retries with a simpler query', () async {
    final (found, used) = await smartSearch(
        'bohemian rhapsody xqzt', (q) => only('bohemian rhapsody', q), (_) async => []);
    expect(found, [queen]);
    expect(used, 'bohemian rhapsody');
  });

  test('a similar recent search is tried first', () async {
    final asked = <String>[];
    final (_, used) = await smartSearch('bohemain rhapsody', (q) {
      asked.add(q);
      return only('bohemian rhapsody', q);
    }, (_) async => [], recent: ['bohemian rhapsody']);
    expect(used, 'bohemian rhapsody');
    expect(asked, hasLength(2));
  });

  test('a hopeless query stops after a few tries', () async {
    var calls = 0;
    final (found, used) = await smartSearch('a b c d e f', (_) async {
      calls++;
      return [];
    }, (_) async => []);
    expect(found, isEmpty);
    expect(used, isNull);
    expect(calls, 5);
  });
}
