import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'stream_resolver.dart';
import 'youtube_service.dart';

const crossfadeDuration = Duration(seconds: 6);

/// The next stream is fetched this early, because extraction takes a while.
const _prepareAhead = Duration(seconds: 40);
const _shortestFade = Duration(milliseconds: 1500);
const _shortestTrack = Duration(seconds: 20);
const _settle = Duration(milliseconds: 1500);

/// The next song is loaded once this much of the current one has played.
const _preloadAt = 0.8;

/// Without a fade, the next song starts this close to the end.
const _gaplessLead = Duration(milliseconds: 150);

bool _always() => true;

/// Volumes of the old and new song at [t] (0 to 1), as fractions of the
/// user's volume. The engine (mpv) cubes the volume, so cube roots give an
/// equal-power mix.
(double, double) crossfadeLevels(double t) {
  final angle = t.clamp(0.0, 1.0) * pi / 2;
  return (pow(cos(angle), 1 / 3).toDouble(), pow(sin(angle), 1 / 3).toDouble());
}

enum _Stage { idle, preparing, ready, fading }

/// Owns two players. [active] is the one the app controls; the other is hidden
/// and only used to bring in the next song. They trade places after a fade.
class Crossfader {
  Crossfader(
      {required AudioPlayer first,
      required AudioPlayer second,
      required this.resolver,
      required this.upNext,
      required this.onSwap,
      this.fades = _always})
      : _active = first,
        _spare = second {
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  /// False for a gapless hand-over with no overlap.
  final bool Function() fades;

  /// The song to preload, or null when nothing should follow on.
  final Track? Function() upNext;

  /// Called with the new song's ID once it has taken over.
  final ValueChanged<String> onSwap;

  /// The volume the user chose. Fades never change it.
  final volume = ValueNotifier<double>(1);

  /// A temporary fade on top of [volume], used by the sleep timer.
  double _gain = 1;
  double get _level => volume.value * _gain;

  void setGain(double value) {
    if (value == _gain) return;
    _gain = value;
    if (_stage != _Stage.fading) _active.setVolume(_level);
  }

  AudioPlayer _active, _spare;
  AudioPlayer get active => _active;

  final StreamResolver resolver;

  /// The hidden player's stream, and after a swap the one now playing.
  AudioStream? _stream, swapped;
  bool _reused = false, swappedReused = false;
  late final Timer _timer;
  _Stage _stage = _Stage.idle;
  String? _videoId, _failedId;
  int _generation = 0;
  DateTime _holdUntil = DateTime(0);
  final _clock = Stopwatch();
  Duration _length = crossfadeDuration;

  void setVolume(double value) {
    volume.value = value;
    if (value == 0) interrupt();
    // During a fade, the next step picks up the new value.
    if (_stage != _Stage.fading) _active.setVolume(_level);
  }

  double _unmuted = 1;

  /// Shared by the dock and the keyboard, so both restore the same level.
  void toggleMute() {
    if (volume.value > 0) {
      _unmuted = volume.value;
      setVolume(0);
    } else {
      setVolume(_unmuted);
    }
  }

  /// The user paused, sought or muted: stop any overlap and keep this song.
  void interrupt() {
    _holdUntil = DateTime.now().add(_settle);
    if (_stage != _Stage.fading) return;
    _stage = _Stage.ready;
    _clock.stop();
    _active.setVolume(_level);
    _spare.setVolume(0);
    _spare.pause();
    _spare.seek(Duration.zero);
  }

  /// Throws away whatever was prepared or fading.
  void reset() {
    final old = _stage;
    _generation++;
    _stage = _Stage.idle;
    _videoId = null;
    _failedId = null;
    _clock.stop();
    if (old == _Stage.idle) return;
    if (old == _Stage.fading) _active.setVolume(_level);
    // A lookup still running is left to finish: it fills the cache.
    _spare.setVolume(0);
    _spare.stop();
  }

  /// The hidden player could not use its stream.
  void spareFailed() {
    if (_stage == _Stage.idle) return;
    final stream = _stream;
    if (stream != null && _videoId != null) {
      resolver.failed(_videoId!, stream, reused: _reused);
    }
    _giveUp();
  }

  /// Finishes a running fade at once. Returns false if none was running.
  bool completeNow() {
    if (_stage != _Stage.fading) return false;
    _handOver();
    return true;
  }

  /// Switches to [videoId] at once if it is already loaded.
  bool take(String videoId) {
    if (_videoId != videoId || (_stage != _Stage.ready && _stage != _Stage.fading)) {
      return false;
    }
    final state = _spare.processingState;
    if (state != ProcessingState.ready && state != ProcessingState.buffering) return false;
    _handOver();
    return true;
  }

  void _handOver() {
    final id = _videoId!;
    _generation++;
    _stage = _Stage.idle;
    _videoId = null;
    _failedId = null;
    _clock.stop();
    final old = _active;
    _active = _spare;
    _spare = old;
    _active.setVolume(_level);
    _active.play();
    old.setVolume(0);
    old.stop();
    swapped = _stream;
    swappedReused = _reused;
    onSwap(id);
  }

  void dispose() {
    _timer.cancel();
    _generation++;
    volume.dispose();
  }

  /// Skips this song's crossfade, so a failure is not retried in a loop.
  void _giveUp() {
    final id = _videoId;
    reset();
    _failedId = id;
  }

  void _tick() {
    final next = upNext();
    if (next == null) {
      reset();
      return;
    }
    // Shuffle, repeat or a new queue may have changed what comes next.
    if (_stage != _Stage.idle && next.videoId != _videoId) reset();

    final total = _active.duration;
    if (total == null || total <= Duration.zero) return;
    final position = _active.position;
    final remaining = total - position;
    final state = _active.processingState;

    switch (_stage) {
      case _Stage.idle:
        if (_active.playing &&
            state != ProcessingState.completed &&
            (position >= total * _preloadAt || remaining <= _prepareAhead) &&
            next.videoId != _failedId) {
          _prepare(next);
        }
      case _Stage.preparing:
        break;
      case _Stage.ready:
        if (!_active.playing) return;
        if (remaining <= _gaplessLead) {
          take(next.videoId);
        } else if (fades() &&
            total >= _shortestTrack &&
            state == ProcessingState.ready &&
            volume.value > 0 &&
            remaining <= crossfadeDuration &&
            remaining >= _shortestFade &&
            DateTime.now().isAfter(_holdUntil)) {
          _start(remaining);
        }
      case _Stage.fading:
        _active.playing ? _step() : interrupt();
    }
  }

  Future<void> _prepare(Track next) async {
    final mine = ++_generation;
    bool stale() => mine != _generation;
    _stage = _Stage.preparing;
    _videoId = next.videoId;
    final deck = _spare;
    _stream = null;
    AudioStream? stream;
    var usedBefore = false;
    try {
      stream = await resolver.resolve(next.videoId, background: true);
      if (stale()) return;
      await deck.stop();
      if (stale()) return;
      await deck.setVolume(0);
      if (stale()) return;
      _stream = stream;
      usedBefore = _reused = resolver.markOpened(stream);
      await deck
          .setAudioSource(AudioSource.uri(stream.url, headers: stream.headers))
          .timeout(const Duration(seconds: 30));
      if (stale()) return;
      _stage = _Stage.ready;
    } catch (e) {
      if (stale()) return;
      if (stream != null && e is! ExtractionException) {
        resolver.failed(next.videoId, stream, reused: usedBefore);
      }
      debugPrint('Crossfade skipped. ${describeError(e)}');
      _giveUp();
    }
  }

  void _start(Duration remaining) {
    _stage = _Stage.fading;
    _length = remaining < crossfadeDuration ? remaining : crossfadeDuration;
    _clock
      ..reset()
      ..start();
    _spare.setVolume(0);
    _spare.play();
  }

  void _step() {
    final t = _clock.elapsedMicroseconds / _length.inMicroseconds;
    if (t >= 1) {
      completeNow();
      return;
    }
    final (out, into) = crossfadeLevels(t);
    _active.setVolume(out * _level);
    _spare.setVolume(into * _level);
  }
}
