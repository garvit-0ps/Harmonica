import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'youtube_service.dart';

const _key = 'play_analytics_v1';
const _keepDays = 370;

class TrackStat {
  const TrackStat(this.videoId, this.title, this.channel, this.thumbnail,
      {this.plays = 0, this.seconds = 0});
  final String videoId, title, channel, thumbnail;
  final int plays, seconds;

  TrackStat copyWith({String? title, String? channel, String? thumbnail, int? plays, int? seconds}) =>
      TrackStat(videoId, title ?? this.title, channel ?? this.channel, thumbnail ?? this.thumbnail,
          plays: plays ?? this.plays, seconds: seconds ?? this.seconds);

  Map<String, Object?> _toJson() =>
      {'v': videoId, 't': title, 'c': channel, 'i': thumbnail, 'p': plays, 's': seconds};

  static TrackStat? _fromJson(Object? json) {
    if (json is! Map) return null;
    final videoId = json['v'];
    if (videoId is! String) return null;
    return TrackStat(videoId, '${json['t'] ?? ''}', '${json['c'] ?? ''}', '${json['i'] ?? ''}',
        plays: json['p'] is int ? json['p'] as int : 0,
        seconds: json['s'] is int ? json['s'] as int : 0);
  }
}

/// Total seconds listened per calendar day, and per-song totals.
class ListenHistory {
  const ListenHistory({this.dailySeconds = const {}, this.tracks = const {}});
  final Map<String, int> dailySeconds; // 'YYYY-MM-DD' -> seconds
  final Map<String, TrackStat> tracks; // videoId -> stats

  ListenHistory addSecond(Track track) {
    final day = _today();
    final stat =
        tracks[track.videoId] ?? TrackStat(track.videoId, track.title, track.channel, track.thumbnail);
    return ListenHistory(
      dailySeconds: {...dailySeconds, day: (dailySeconds[day] ?? 0) + 1},
      tracks: {
        ...tracks,
        track.videoId: stat.copyWith(
            title: track.title, channel: track.channel, thumbnail: track.thumbnail,
            seconds: stat.seconds + 1),
      },
    );
  }

  ListenHistory addPlay(Track track) {
    final stat =
        tracks[track.videoId] ?? TrackStat(track.videoId, track.title, track.channel, track.thumbnail);
    return ListenHistory(dailySeconds: dailySeconds, tracks: {
      ...tracks,
      track.videoId: stat.copyWith(plays: stat.plays + 1),
    });
  }

  /// Drops days past [_keepDays] and keeps only the 400 most-listened songs,
  /// so this cannot grow forever.
  ListenHistory pruned() {
    final cutoff = DateTime.now().subtract(const Duration(days: _keepDays));
    final keptDays = {
      for (final e in dailySeconds.entries)
        if (!DateTime.parse(e.key).isBefore(cutoff)) e.key: e.value,
    };
    final ranked = tracks.values.toList()
      ..sort((a, b) => (b.plays * 100 + b.seconds).compareTo(a.plays * 100 + a.seconds));
    return ListenHistory(dailySeconds: keptDays, tracks: {for (final t in ranked.take(400)) t.videoId: t});
  }

  /// One entry per day for the last [days] days, oldest first.
  List<(DateTime, int)> series(int days) {
    final now = DateTime.now();
    return [
      for (var i = days - 1; i >= 0; i--)
        (now.subtract(Duration(days: i)), dailySeconds[_fmt(now.subtract(Duration(days: i)))] ?? 0),
    ];
  }

  /// Most-played songs first.
  List<TrackStat> topSongs({int limit = 20}) {
    final list = tracks.values.where((t) => t.plays > 0).toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));
    return list.take(limit).toList();
  }

  String encode() =>
      jsonEncode({'d': dailySeconds, 't': [for (final t in tracks.values) t._toJson()]});

  static ListenHistory decode(String text) {
    final json = jsonDecode(text);
    if (json is! Map) return const ListenHistory();
    final days = json['d'];
    final list = json['t'];
    return ListenHistory(
      dailySeconds: days is Map
          ? {for (final e in days.entries) '${e.key}': e.value is int ? e.value as int : 0}
          : const {},
      tracks: list is List
          ? {for (final stat in list.map(TrackStat._fromJson).whereType<TrackStat>()) stat.videoId: stat}
          : const {},
    );
  }
}

String _fmt(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _today() => _fmt(DateTime.now());

Future<ListenHistory> loadListenHistory() async {
  try {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    return saved == null ? const ListenHistory() : ListenHistory.decode(saved);
  } catch (e) {
    debugPrint('Could not read listening history: $e');
    return const ListenHistory();
  }
}

class ListenHistoryController extends StateNotifier<ListenHistory> {
  ListenHistoryController([super.initial = const ListenHistory()]);
  Timer? _throttle;

  void _save() {
    // Coalesces the once-a-second updates into one write every few seconds.
    _throttle ??= Timer(const Duration(seconds: 5), () async {
      _throttle = null;
      try {
        await (await SharedPreferences.getInstance()).setString(_key, state.pruned().encode());
      } catch (e) {
        debugPrint('Could not save listening history: $e');
      }
    });
  }

  void addSecond(Track track) {
    state = state.addSecond(track);
    _save();
  }

  void addPlay(Track track) {
    state = state.addPlay(track);
    _save();
  }

  @override
  void dispose() {
    _throttle?.cancel();
    super.dispose();
  }
}

final listenHistoryProvider =
    StateNotifierProvider<ListenHistoryController, ListenHistory>((ref) => ListenHistoryController());
