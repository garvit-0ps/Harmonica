import 'dart:math';

import 'youtube_service.dart';

const _lifetime = Duration(hours: 4);
const _margin = Duration(minutes: 5);
const _capacity = 60;

/// Turns a video ID into a stream URL as fast as possible.
///
/// [direct] is the quick in-app lookup. [fallback] runs yt-dlp, which is slower
/// but handles videos the quick way cannot. Resolved URLs are kept in memory.
class StreamResolver {
  StreamResolver(
      {required this.direct, required this.fallback, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final Future<AudioStream> Function(String videoId) direct;

  /// [background] lookups must not cancel the one the user is waiting for.
  final Future<AudioStream> Function(String videoId, bool background) fallback;
  final DateTime Function() _now;

  final Map<String, (AudioStream, DateTime)> _cache = {};
  final Map<String, Future<AudioStream>> _pending = {};
  final Set<String> _avoidDirect = {};
  final Expando<bool> _opened = Expando();
  int _directFailures = 0;

  /// [safe] ignores the cache and the quick lookup.
  Future<AudioStream> resolve(String videoId,
      {bool background = false, bool safe = false}) async {
    if (!safe) {
      final cached = _cache[videoId];
      if (cached != null && _now().isBefore(cached.$2)) return cached.$1;
      final running = _pending[videoId];
      if (running != null) {
        try {
          return await running;
        } catch (_) {
          // It was cancelled or failed. Try again below.
        }
      }
    }
    final request = _fetch(videoId, background, safe);
    _pending[videoId] = request;
    try {
      return await request;
    } finally {
      if (identical(_pending[videoId], request)) _pending.remove(videoId);
    }
  }

  Future<AudioStream> _fetch(String videoId, bool background, bool safe) async {
    AudioStream? stream;
    // Three failures in a row mean the quick way is not working right now.
    if (!safe && _directFailures < 3 && !_avoidDirect.contains(videoId)) {
      try {
        stream = await direct(videoId);
      } catch (_) {
        // yt-dlp reports the real problem if there is one.
      }
    }
    stream ??= await fallback(videoId, background);
    _store(videoId, stream);
    return stream;
  }

  void _store(String videoId, AudioStream stream) {
    var expires = _now().add(_lifetime);
    // YouTube puts the URL's own expiry time, in seconds, in the address.
    final seconds = int.tryParse(stream.url.queryParameters['expire'] ?? '');
    if (seconds != null) {
      final limit = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).subtract(_margin);
      expires = DateTime.fromMillisecondsSinceEpoch(
          min(expires.millisecondsSinceEpoch, limit.millisecondsSinceEpoch));
    }
    _cache.remove(videoId);
    _cache[videoId] = (stream, expires);
    if (_cache.length > _capacity) _cache.remove(_cache.keys.first);
  }

  /// Call before handing [stream] to a player. True if it was opened before.
  bool markOpened(AudioStream stream) {
    final before = _opened[stream] ?? false;
    _opened[stream] = true;
    return before;
  }

  /// A quick stream played fine.
  void succeeded(AudioStream stream) {
    if (stream.direct) _directFailures = 0;
  }

  /// The player could not use [stream]. A reused URL may simply be stale, so
  /// only a first-time failure counts against the quick lookup.
  void failed(String videoId, AudioStream stream, {required bool reused}) {
    _cache.remove(videoId);
    if (stream.direct && !reused) {
      _avoidDirect.add(videoId);
      _directFailures++;
    }
  }
}
