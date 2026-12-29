import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_audio/just_audio.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

/// Best-effort only: mpv's device list is a free-form dump, not strict JSON,
/// so this falls back to "System default" whenever the format does not
/// match what is expected.
Future<String> outputDeviceName(AudioPlayer player) async {
  try {
    final native = player.platform as NativePlayer;
    final current = await native.getProperty('audio-device');
    if (current.isEmpty || current == 'auto') return 'System default';
    final list = await native.getProperty('audio-device-list');
    final entries = RegExp(r'name:\s*"([^"]*)"\s*,\s*description:\s*"([^"]*)"')
        .allMatches(list);
    for (final m in entries) {
      if (m.group(1) == current) return m.group(2) ?? current;
    }
    return current;
  } catch (e) {
    debugPrint('Output device: $e');
    return 'System default';
  }
}
