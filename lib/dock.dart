import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'services/crossfade.dart';
import 'services/library_store.dart';
import 'services/play_queue.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'widgets.dart';

const dockHeight = 76.0;

/// The floating player pill.
class PlayerDock extends ConsumerStatefulWidget {
  const PlayerDock(
      {super.key,
      required this.track,
      required this.queue,
      required this.fader,
      required this.ready,
      required this.resolving,
      required this.onShuffle,
      required this.onPrevious,
      required this.onPlay,
      required this.onNext,
      required this.onRepeat,
      required this.onSeek,
      required this.onOpen,
      required this.onQueue,
      required this.onClose,
      required this.onMini});
  final Track track;
  final PlayQueue queue;
  final Crossfader fader;
  final bool ready, resolving;
  final VoidCallback onShuffle, onPlay, onRepeat, onOpen, onQueue, onClose, onMini;
  final VoidCallback? onPrevious, onNext;
  final ValueChanged<Duration> onSeek;

  @override
  ConsumerState<PlayerDock> createState() => _PlayerDockState();
}

class _PlayerDockState extends ConsumerState<PlayerDock> {
  double lastVolume = 1;

  Widget button(String tip, IconData icon, VoidCallback? onPressed, {bool on = false}) =>
      IconButton(
          tooltip: tip,
          isSelected: on,
          color: on ? Theme.of(context).colorScheme.primary : null,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: Icon(icon, size: 22),
          onPressed: onPressed);

  Widget divider() => Container(
      width: 1,
      height: 32,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.18));

  Widget volume() => MenuAnchor(
        menuChildren: [
          ValueListenableBuilder<double>(
              valueListenable: widget.fader.volume,
              builder: (_, value, __) => SizedBox(
                    width: 220,
                    child: Row(children: [
                      button(value == 0 ? 'Unmute' : 'Mute',
                          value == 0 ? Icons.volume_off : Icons.volume_up, () {
                        if (value > 0) {
                          lastVolume = value;
                          widget.fader.setVolume(0);
                        } else {
                          widget.fader.setVolume(lastVolume);
                        }
                      }),
                      Expanded(child: Slider(value: value, onChanged: widget.fader.setVolume)),
                    ]),
                  )),
        ],
        builder: (_, menu, __) => ValueListenableBuilder<double>(
            valueListenable: widget.fader.volume,
            builder: (_, value, __) => button(
                'Volume',
                value == 0 ? Icons.volume_off : Icons.volume_up,
                () => menu.isOpen ? menu.close() : menu.open())),
      );

  /// Play state and the seek line both follow the current player.
  Widget live(Widget Function(AudioPlayer player) build) {
    final player = widget.fader.active;
    return StreamBuilder<Duration>(
        stream: player.positionStream,
        builder: (_, __) => StreamBuilder<PlayerState>(
            stream: player.playerStateStream, builder: (_, ___) => build(player)));
  }

  Widget playButton() => live((player) {
        final state = player.processingState;
        final busy =
            widget.resolving || (widget.ready && state == ProcessingState.buffering);
        final playing = widget.ready && player.playing && state != ProcessingState.completed;
        return SizedBox(
            width: 44,
            height: 44,
            child: busy
                ? const Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator())
                : IconButton.filled(
                    tooltip: 'Play or pause',
                    padding: EdgeInsets.zero,
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: widget.onPlay));
      });

  Widget seekLine() => live((player) {
        final total = widget.ready
            ? player.duration ?? widget.track.duration ?? Duration.zero
            : Duration.zero;
        final position = player.position > total ? total : player.position;
        return Tooltip(
          message: '${formatTime(position)} / ${formatTime(total)}',
          child: SizedBox(
            height: 14,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                  overlayShape: SliderComponentShape.noOverlay),
              child: Slider(
                  max: total.inMilliseconds.toDouble(),
                  value: position.inMilliseconds.toDouble(),
                  onChanged: total == Duration.zero
                      ? null
                      : (v) => widget.onSeek(Duration(milliseconds: v.round()))),
            ),
          ),
        );
      });

  Widget info(Color muted) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Tooltip(
          message: 'Now Playing',
          child: InkWell(
            onTap: widget.onOpen,
            borderRadius: BorderRadius.circular(8),
            child: LayoutBuilder(
              builder: (_, box) => Row(children: [
                if (box.maxWidth > 110) ...[
                  Art(widget.track.thumbnail, size: 40),
                  const SizedBox(width: 10),
                ],
                Expanded(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  Text(widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(widget.track.channel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 12)),
                ])),
              ]),
            ),
          ),
        ),
        seekLine(),
      ]);

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final favorite = library.isFavorite(widget.track.videoId);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final repeat = widget.queue.repeat;
    void like() => ref.read(libraryProvider.notifier).toggleFavorite(widget.track);
    return GlassSurface(
      corner: dockHeight / 2,
      child: LayoutBuilder(builder: (_, box) {
        // Narrow docks move the less used buttons into the menu.
        final full = box.maxWidth >= 640;
        final roomy = box.maxWidth >= 480;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            if (full)
              button('Shuffle', Icons.shuffle, widget.onShuffle, on: widget.queue.shuffle),
            button('Previous', Icons.skip_previous, widget.onPrevious),
            playButton(),
            button('Next', Icons.skip_next, widget.onNext),
            if (full)
              button('Repeat: ${repeat.name}',
                  repeat == Repeat.one ? Icons.repeat_one : Icons.repeat, widget.onRepeat,
                  on: repeat != Repeat.off),
            divider(),
            Expanded(child: info(muted)),
            divider(),
            if (roomy) ...[
              button(favorite ? 'Remove from Favorites' : 'Add to Favorites',
                  favorite ? Icons.favorite : Icons.favorite_border, like,
                  on: favorite),
              button('Up Next', Icons.queue_music, widget.onQueue),
            ],
            volume(),
            if (!full)
              TrackMenu(widget.track, extra: {
                if (widget.queue.shuffle)
                  'Turn shuffle off': widget.onShuffle
                else
                  'Turn shuffle on': widget.onShuffle,
                'Change repeat (${repeat.name})': widget.onRepeat,
                if (!roomy) 'Up Next': widget.onQueue,
                'Mini player': widget.onMini,
              }),
            if (full) button('Mini player', Icons.picture_in_picture_alt, widget.onMini),
            button('Stop and clear', Icons.close, widget.onClose),
          ]),
        );
      }),
    );
  }
}
