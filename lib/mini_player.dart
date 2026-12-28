import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'services/youtube_service.dart';
import 'widgets.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer(
      {super.key,
      required this.track,
      required this.player,
      required this.busy,
      required this.onPrevious,
      required this.onPlay,
      required this.onNext,
      required this.onExpand});
  final Track track;
  final AudioPlayer player;
  final bool busy;
  final VoidCallback? onPrevious, onNext;
  final VoidCallback onPlay, onExpand;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(10),
          // Scrolls instead of overflowing if the window is smaller than expected.
          child: SingleChildScrollView(
            child: Column(children: [
              Row(children: [
                Art(track.thumbnail, size: 64),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(track.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
              ]),
              const SizedBox(height: 8),
              StreamBuilder<Duration>(
                  stream: player.positionStream,
                  builder: (_, __) {
                    final total = player.duration?.inMilliseconds ?? 0;
                    return LinearProgressIndicator(
                        value: total == 0
                            ? 0
                            : (player.position.inMilliseconds / total).clamp(0.0, 1.0));
                  }),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip: 'Previous',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: onPrevious),
                StreamBuilder<PlayerState>(
                    stream: player.playerStateStream,
                    builder: (_, __) => IconButton.filled(
                        tooltip: 'Play or pause',
                        icon: Icon(busy
                            ? Icons.hourglass_empty
                            : player.playing
                                ? Icons.pause
                                : Icons.play_arrow),
                        onPressed: busy ? null : onPlay)),
                IconButton(
                    tooltip: 'Next', icon: const Icon(Icons.skip_next), onPressed: onNext),
                IconButton(
                    tooltip: 'Back to full window',
                    icon: const Icon(Icons.open_in_full),
                    onPressed: onExpand),
              ]),
            ]),
          ),
        ),
      );
}
