import 'package:flutter/foundation.dart';

enum MediaCommand { play, pause, next, previous }

enum MediaStatus { stopped, changing, playing, paused }

/// What the operating system should show.
@immutable
class MediaState {
  const MediaState(
      {required this.status,
      this.title = '',
      this.artist = '',
      this.artwork = '',
      this.canNext = false,
      this.canPrevious = false});

  static const stopped = MediaState(status: MediaStatus.stopped);

  final MediaStatus status;
  final String title, artist, artwork;
  final bool canNext, canPrevious;

  @override
  bool operator ==(Object other) =>
      other is MediaState &&
      other.status == status &&
      other.title == title &&
      other.artist == artist &&
      other.artwork == artwork &&
      other.canNext == canNext &&
      other.canPrevious == canPrevious;

  @override
  int get hashCode => Object.hash(status, title, artist, artwork, canNext, canPrevious);
}

abstract class MediaBackend {
  /// Throws if the platform has no media controls.
  Future<void> start(void Function(MediaCommand) onCommand);
  Future<void> update(MediaState state);
  Future<void> dispose();
}

class NoopMediaBackend implements MediaBackend {
  const NoopMediaBackend();
  @override
  Future<void> start(void Function(MediaCommand) onCommand) async {}
  @override
  Future<void> update(MediaState state) async {}
  @override
  Future<void> dispose() async {}
}

/// Sends changes only, and never lets a platform error reach playback.
class MediaControls {
  MediaControls(this.backend);
  final MediaBackend backend;

  Future<void>? _starting;
  bool _ready = false, _disposed = false;
  MediaState? _wanted, _sent;

  Future<void> init(void Function(MediaCommand) onCommand) =>
      _starting ??= _init(onCommand);

  Future<void> _init(void Function(MediaCommand) onCommand) async {
    try {
      await backend.start((command) {
        if (!_disposed) onCommand(command);
      });
      _ready = true;
      _flush();
    } catch (e) {
      debugPrint('Media controls are not available: $e');
    }
  }

  void update(MediaState state) {
    _wanted = state;
    _flush();
  }

  void _flush() {
    final state = _wanted;
    if (_disposed || !_ready || state == null || state == _sent) return;
    _sent = state;
    backend.update(state).then((_) {}, onError: (Object e) {
      debugPrint('Could not update the media controls: $e');
      if (identical(_sent, state)) _sent = null;
    });
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await backend.dispose();
    } catch (e) {
      debugPrint('Could not close the media controls: $e');
    }
  }
}

/// Turns an OS button into the same actions the dock and keyboard use.
/// [playing] means sound is actually running.
void handleMediaCommand(MediaCommand command,
    {required bool hasTrack,
    required bool resolving,
    required bool playing,
    required VoidCallback toggle,
    required VoidCallback next,
    required VoidCallback previous}) {
  if (!hasTrack) return;
  switch (command) {
    case MediaCommand.play:
      if (!resolving && !playing) toggle();
    case MediaCommand.pause:
      if (!resolving && playing) toggle();
    case MediaCommand.next:
      next();
    case MediaCommand.previous:
      previous();
  }
}
