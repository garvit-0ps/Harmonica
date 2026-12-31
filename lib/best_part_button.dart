import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'services/best_part.dart';
import 'services/youtube_service.dart';

/// Jumps to the chorus or most replayed part of the current song.
class BestPartButton extends ConsumerStatefulWidget {
  const BestPartButton(
      {super.key,
      required this.track,
      required this.player,
      required this.onSeek,
      this.enabled = true,
      this.color,
      this.compact = false});
  final Track track;
  final AudioPlayer player;
  final ValueChanged<Duration> onSeek;
  final bool enabled, compact;
  final Color? color;

  @override
  ConsumerState<BestPartButton> createState() => _BestPartButtonState();
}

class _BestPartButtonState extends ConsumerState<BestPartButton> {
  /// The video being looked up, so another song does not show as busy.
  String? searching;

  Future<void> jump() async {
    final track = widget.track;
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

    setState(() => searching = track.videoId);
    final part = await ref
        .read(bestPartProvider)
        .find(track, widget.player.duration ?? track.duration);
    // The song may have changed, or the button gone, while searching.
    if (!mounted) return;
    setState(() => searching = null);
    if (widget.track.videoId != track.videoId || !widget.enabled) return;
    final total = widget.player.duration;
    if (part == null || total == null) {
      say('The best part is not available yet. Try again in a moment.');
      return;
    }
    var to = part.at;
    if (to >= total) to = total * 0.33;
    widget.onSeek(to);
    final source = switch (part.source) {
      BestPartSource.chapter => 'chorus chapter',
      BestPartSource.heatmap => 'most replayed',
      BestPartSource.lyrics => 'chorus, from the lyrics',
      BestPartSource.estimate => 'estimate, no replay data',
    };
    say('Jumped to ${formatTime(to)} ($source)');
  }

  @override
  Widget build(BuildContext context) {
    final busy = searching == widget.track.videoId;
    return IconButton(
        tooltip: busy ? 'Finding the best part…' : 'Best part',
        color: widget.color,
        padding: widget.compact ? EdgeInsets.zero : null,
        constraints: widget.compact ? const BoxConstraints.tightFor(width: 36, height: 36) : null,
        icon: busy
            ? const SizedBox.square(
                dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(Icons.auto_awesome, size: widget.compact ? 20 : null),
        onPressed: widget.enabled && !busy ? jump : null);
  }
}
