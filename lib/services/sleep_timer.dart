import 'dart:async';

import 'package:flutter/foundation.dart';

const sleepFade = Duration(seconds: 10);

/// A null time means "stop when the current song ends".
const sleepPresets = <(String, Duration?)>[
  ('15 min', Duration(minutes: 15)),
  ('30 min', Duration(minutes: 30)),
  ('45 min', Duration(minutes: 45)),
  ('1 hour', Duration(hours: 1)),
  ('End of current track', null),
];

/// Fraction of the user's volume with [left] still to go.
double sleepGain(Duration left) =>
    (left.inMilliseconds / sleepFade.inMilliseconds).clamp(0.0, 1.0);

String sleepClock(Duration left) {
  final seconds = (left.inMilliseconds / 1000).ceil();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class SleepTimer extends ChangeNotifier {
  SleepTimer({required this.trackLeft, required this.onGain, required this.onExpire});

  /// Time left in the current song, or null when unknown.
  final Duration? Function() trackLeft;
  final ValueChanged<double> onGain;

  /// Pauses playback. The volume is restored after this completes.
  final Future<void> Function() onExpire;

  Timer? _ticker;
  DateTime? _deadline;
  bool _endOfTrack = false;
  String _label = '';

  bool get endOfTrack => _endOfTrack;
  bool get active => _endOfTrack || _deadline != null;

  /// The countdown, or "End of track".
  String get label => _label;

  void start(Duration? time) {
    _clear();
    _endOfTrack = time == null;
    _deadline = time == null ? null : DateTime.now().add(time);
    _label = time == null ? 'End of track' : sleepClock(time);
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
    notifyListeners();
  }

  void cancel() {
    if (!active) return;
    _clear();
    notifyListeners();
  }

  /// Pauses now, then puts the volume back.
  Future<void> finish() async {
    _ticker?.cancel();
    final ticker = _ticker;
    try {
      await onExpire();
    } finally {
      // A new timer may have been set while pausing.
      if (identical(ticker, _ticker)) cancel();
    }
  }

  void _clear() {
    _ticker?.cancel();
    _ticker = null;
    _deadline = null;
    _endOfTrack = false;
    onGain(1);
  }

  void _tick() {
    final left = _endOfTrack ? trackLeft() : _deadline!.difference(DateTime.now());
    if (left == null) return;
    // The end of a song is reported by the player instead.
    if (!_endOfTrack && left <= Duration.zero) {
      finish();
      return;
    }
    onGain(sleepGain(left));
    if (!_endOfTrack && _label != sleepClock(left)) {
      _label = sleepClock(left);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
