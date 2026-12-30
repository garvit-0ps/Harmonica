import 'dart:math';

import 'youtube_service.dart' show Track;

final _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Lower case, with punctuation turned into single spaces. Keeps any script.
String normalize(String text) => text.toLowerCase().replaceAll(_separators, ' ').trim();

/// Edits needed to turn [a] into [b]. Swapped neighbours count as one.
int editDistance(String a, String b) {
  var before = <int>[];
  var previous = List.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final row = List.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var best = min(min(previous[j] + 1, row[j - 1] + 1), previous[j - 1] + cost);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        best = min(best, before[j - 2] + 1);
      }
      row[j] = best;
    }
    before = previous;
    previous = row;
  }
  return previous[b.length];
}

double similarity(String a, String b) =>
    a == b ? 1 : 1 - editDistance(a, b) / max(a.length, b.length);

/// 0 to 1: how well each word of [query] is found somewhere in [text].
double matchScore(String query, String text) {
  final wanted = normalize(query).split(' ').where((w) => w.isNotEmpty).take(8).toList();
  final words = normalize(text).split(' ').where((w) => w.isNotEmpty).toList();
  if (wanted.isEmpty || words.isEmpty) return 0;
  var total = 0.0;
  for (final q in wanted) {
    var best = 0.0;
    for (final w in words) {
      final score = q == w
          ? 1.0
          : q.length < 3
              ? 0.0 // Too short to guess at.
              : w.startsWith(q)
                  ? 0.9
                  : similarity(q, w);
      best = max(best, score);
    }
    total += best;
  }
  return total / wanted.length;
}

/// Saved songs close to [query], best first, each video once.
List<Track> localMatches(String query, Iterable<Track> tracks,
    {double threshold = 0.7, int limit = 10}) {
  final seen = <String>{};
  final scored = <(double, int, Track)>[];
  for (final t in tracks) {
    if (!seen.add(t.videoId)) continue;
    final score = matchScore(query, '${t.title} ${t.channel}');
    if (score >= threshold) scored.add((score, scored.length, t));
  }
  scored.sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1.compareTo(a.$1));
  return [for (final s in scored.take(limit)) s.$3];
}

const _filler = {'official', 'video', 'audio', 'lyrics', 'lyric', 'song', 'full', 'hd'};

/// Simpler versions of a query: without filler words, then with one word left
/// out, starting from the end.
List<String> simplerQueries(String query) {
  var words = normalize(query).split(' ').where((w) => w.isNotEmpty).toList();
  final meaningful = words.where((w) => !_filler.contains(w)).toList();
  if (meaningful.isNotEmpty) words = meaningful;
  final ideas = <String>{
    words.join(' '),
    if (words.length > 1)
      for (var skip = words.length - 1; skip >= 0; skip--)
        [...words.sublist(0, skip), ...words.sublist(skip + 1)].join(' '),
  };
  return [
    for (final idea in ideas)
      if (idea.isNotEmpty && idea != query.trim().toLowerCase()) idea
  ];
}
