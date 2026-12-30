import 'package:flutter/services.dart';

import 'media_controls.dart';

/// Talks to windows/runner/media_controls.cpp.
class WindowsMediaBackend implements MediaBackend {
  static const channel = MethodChannel('harmonia/media_controls');

  @override
  Future<void> start(void Function(MediaCommand) onCommand) async {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'command') return;
      for (final command in MediaCommand.values) {
        if (command.name == call.arguments) onCommand(command);
      }
    });
    if (await channel.invokeMethod<bool>('init') != true) {
      throw StateError('Windows media controls did not start.');
    }
  }

  @override
  Future<void> update(MediaState state) => channel.invokeMethod('update', {
        'status': state.status.name,
        'title': state.title,
        'artist': state.artist,
        'artwork': state.artwork,
        'canNext': state.canNext,
        'canPrevious': state.canPrevious,
      });

  @override
  Future<void> dispose() async {
    channel.setMethodCallHandler(null);
    await channel.invokeMethod('dispose');
  }
}
