import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lrc.dart';
import 'lyrics_service.dart';
import 'youtube_service.dart';

enum BestPartSource { chapter, heatmap, lyrics, estimate }

class BestPart {
  const BestPart(this.at, this.source);
  final Duration at;
  final BestPartSource source;
}

final bestPartProvider = Provider((ref) {
  // A separate instance, so this lookup never cancels the one for playback.
  final youtube = YoutubeService();
  ref.onDispose(youtube.close);
  return BestPartFinder(youtube, ref.read(lyricsProvider));
});

/// Finds the chorus or most replayed part of a song. Best source first:
/// a chorus chapter, the replay heatmap, repeated lyrics, then a guess.
class BestPartFinder {
  BestPartFinder(this.youtube, this.lyrics);
  final YoutubeService youtube;
  final LyricsService lyrics;

  /// Successful yt-dlp answers. Null means the video has no usable data.
  final Map<String, BestPart?> _marks = {};
  final Map<String, Future<BestPart?>> _pending = {};

  /// Null only when there is no data and the length is unknown.
  Future<BestPart?> find(Track track, Duration? length) async {
    final marked = await _marked(track.videoId);
    if (marked != null) return marked;
    try {
      final found = await lyrics.find(track).timeout(const Duration(seconds: 10));
      final at = found == null ? null : chorusFromLyrics(found.lines);
      if (at != null) return BestPart(at, BestPartSource.lyrics);
    } catch (_) {
      // Lyrics are only a bonus here.
    }
    // A chorus often arrives about a third of the way in.
    return length == null ? null : BestPart(length * 0.33, BestPartSource.estimate);
  }

  Future<BestPart?> _marked(String videoId) async {
    if (_marks.containsKey(videoId)) return _marks[videoId];
    final request = _pending[videoId] ??= _fetch(videoId);
    try {
      return await request;
    } finally {
      _pending.remove(videoId);
    }
  }

  Future<BestPart?> _fetch(String videoId) async {
    try {
      final data = await youtube.info(videoId).timeout(const Duration(seconds: 25));
      final chapter = chorusChapter(data['chapters']);
      if (chapter != null) return _marks[videoId] = BestPart(chapter, BestPartSource.chapter);
      final peak = mostReplayed(data['heatmap'], data['duration']);
      return _marks[videoId] = peak == null ? null : BestPart(peak, BestPartSource.heatmap);
    } catch (_) {
      // Offline, cancelled or timed out. Not cached, so it is tried again.
      return null;
    }
  }
}

Duration _seconds(num value) => Duration(milliseconds: (value * 1000).round());

/// The start of the first chapter named like a chorus.
Duration? chorusChapter(Object? chapters) {
  if (chapters is! List) return null;
  final wanted = RegExp(r'\b(chorus|hook|refrain|drop)\b', caseSensitive: false);
  final unwanted = RegExp(r'\b(pre|post)[\s-]*(chorus|hook|drop)', caseSensitive: false);
  for (final chapter in chapters.whereType<Map>()) {
    final title = '${chapter['title']}';
    final start = chapter['start_time'];
    if (start is num && wanted.hasMatch(title) && !unwanted.hasMatch(title)) {
      return _seconds(start);
    }
  }
  return null;
}

/// Where the most replayed stretch begins. The intro and the ending are
/// ignored: every viewer plays the first seconds, so they always rank high.
Duration? mostReplayed(Object? heatmap, Object? duration) {
  if (heatmap is! List) return null;
  final points = <(double, double)>[];
  var end = 0.0;
  for (final p in heatmap.whereType<Map>()) {
    final start = p['start_time'], stop = p['end_time'], value = p['value'];
    if (start is! num || value is! num) continue;
    points.add((start.toDouble(), value.toDouble()));
    if (stop is num) end = max(end, stop.toDouble());
  }
  final total = duration is num ? duration.toDouble() : end;
  final from = max(10.0, total * 0.05), to = total * 0.9;
  final usable = [
    for (final p in points)
      if (p.$1 >= from && p.$1 <= to) p
  ];
  if (usable.isEmpty) return null;

  // Averaged with its neighbours, so one odd spike does not win.
  double smooth(int i) {
    final near = usable.sublist(max(0, i - 1), min(usable.length, i + 2));
    return near.fold(0.0, (sum, p) => sum + p.$2) / near.length;
  }

  var best = 0;
  for (var i = 1; i < usable.length; i++) {
    if (smooth(i) > smooth(best)) best = i;
  }
  if (smooth(best) <= 0) return null;
  // Step back to where the peak starts rising, at most 12 seconds.
  var first = best;
  while (first > 0 &&
      usable[first - 1].$2 >= usable[best].$2 * 0.75 &&
      usable[best].$1 - usable[first - 1].$1 <= 12) {
    first--;
  }
  return _seconds(usable[first].$1);
}

/// The first time the most repeated block of two or more lines is sung.
Duration? chorusFromLyrics(List<LyricLine> lines) {
  // Marks are kept, so that scripts such as Devanagari stay intact.
  final noise = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
  final sung = [
    for (final line in lines)
      if (line.text.trim().isNotEmpty) line
  ];
  final keys = [for (final line in sung) line.text.toLowerCase().replaceAll(noise, '')];
  final counts = <String, int>{};
  for (final key in keys) {
    counts[key] = (counts[key] ?? 0) + 1;
  }
  bool repeated(int i) => keys[i].length >= 6 && counts[keys[i]]! > 1;

  Duration? at;
  var best = 0;
  var i = 0;
  while (i < sung.length) {
    var j = i;
    var score = 0;
    while (j < sung.length && repeated(j)) {
      if (j - i < 4) score += counts[keys[j]]!;
      j++;
    }
    if (j - i >= 2 && score > best) {
      best = score;
      at = sung[i].time;
    }
    i = j > i ? j : i + 1;
  }
  return at;
}
