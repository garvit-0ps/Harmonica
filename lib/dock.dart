import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'best_part_button.dart';
import 'services/crossfade.dart';
import 'services/library_store.dart';
import 'services/play_queue.dart';
import 'services/sleep_timer.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'widgets.dart';

const dockHeight = 64.0;

/// The floating player pill.
class PlayerDock extends ConsumerStatefulWidget {
  const PlayerDock(
      {super.key,
      required this.track,
      required this.queue,
      required this.fader,
      required this.sleep,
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
  final SleepTimer sleep;
  final bool ready, resolving;
  final VoidCallback onShuffle, onPlay, onRepeat, onOpen, onQueue, onClose, onMini;
  final VoidCallback? onPrevious, onNext;
  final ValueChanged<Duration> onSeek;

  @override
  ConsumerState<PlayerDock> createState() => _PlayerDockState();
}

class _PlayerDockState extends ConsumerState<PlayerDock> {
  Widget button(String tip, IconData icon, VoidCallback? onPressed, {bool on = false}) {
    final glass = ref.watch(settingsProvider).glass;
    // On the frosted surface every icon is a crisp white, dimmed a little when unselected.
    final color =
        glass ? Colors.white.withValues(alpha: on ? 1 : 0.85) : (on ? Theme.of(context).colorScheme.primary : null);
    return IconButton(
        tooltip: tip,
        isSelected: on,
        color: color,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 36, height: 36),
        icon: Icon(icon, size: 20),
        onPressed: onPressed);
  }

  Widget divider() => Container(
      width: 1,
      height: 26,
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
                          value == 0 ? Icons.volume_off : Icons.volume_up,
                          widget.fader.toggleMute),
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

  /// The sleep timer: a countdown while it runs, with presets and Cancel.
  Widget sleepControl({required bool full, required bool roomy}) => AnimatedBuilder(
        animation: widget.sleep,
        builder: (_, __) {
          final sleep = widget.sleep;
          if (!roomy && !sleep.active) return const SizedBox.shrink();
          return MenuAnchor(
            menuChildren: [
              for (final (label, time) in sleepPresets)
                MenuItemButton(onPressed: () => sleep.start(time), child: Text(label)),
              if (sleep.active)
                MenuItemButton(
                    leadingIcon: const Icon(Icons.close, size: 18),
                    onPressed: sleep.cancel,
                    child: const Text('Cancel sleep timer')),
            ],
            builder: (_, menu, __) {
              void toggle() => menu.isOpen ? menu.close() : menu.open();
              if (!sleep.active || !full) {
                return button(sleep.active ? 'Sleep: ${sleep.label}' : 'Sleep timer',
                    Icons.bedtime_outlined, toggle,
                    on: sleep.active);
              }
              return TextButton.icon(
                  style: TextButton.styleFrom(
                      foregroundColor: ref.watch(settingsProvider).glass ? Colors.white : null,
                      padding: const EdgeInsets.symmetric(horizontal: 6)),
                  icon: const Icon(Icons.bedtime, size: 16),
                  label: Text(sleep.label, style: const TextStyle(fontSize: 12)),
                  onPressed: toggle);
            },
          );
        },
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

  Widget info(Color muted, Color? titleColor) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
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
                  Marquee(widget.track.title,
                      style: TextStyle(
                          color: titleColor, fontWeight: FontWeight.w700, fontSize: 13)),
                  Marquee(widget.track.channel, style: TextStyle(color: muted, fontSize: 12)),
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
    final settings = ref.watch(settingsProvider);
    final favorite = library.isFavorite(widget.track.videoId);
    // On the solid (non-glass) fallback, text stays theme-coloured for contrast.
    final muted = settings.glass
        ? Colors.white.withValues(alpha: 0.75)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final repeat = widget.queue.repeat;
    void like() => ref.read(libraryProvider.notifier).toggleFavorite(widget.track);
    return DockGlass(
      child: LayoutBuilder(builder: (_, box) {
        // Narrow docks move the less used buttons into the menu.
        final full = box.maxWidth >= 640;
        final roomy = box.maxWidth >= 480;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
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
            Expanded(child: info(muted, settings.glass ? Colors.white : null)),
            divider(),
            if (roomy) ...[
              BestPartButton(
                  track: widget.track,
                  player: widget.fader.active,
                  onSeek: widget.onSeek,
                  enabled: widget.ready,
                  color: settings.glass ? Colors.white.withValues(alpha: 0.85) : null,
                  compact: true),
              button(favorite ? 'Remove from Favorites' : 'Add to Favorites',
                  favorite ? Icons.favorite : Icons.favorite_border, like,
                  on: favorite),
              button('Up Next', Icons.queue_music, widget.onQueue),
            ],
            sleepControl(full: full, roomy: roomy),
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

/// The dock's own frosted pill: tied to the existing Liquid Glass on/off
/// and Clear/Tinted settings (there is no separate transparency slider).
class DockGlass extends ConsumerWidget {
  const DockGlass({super.key, required this.child});
  final Widget child;
  static const corner = dockHeight / 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(corner);
    if (!settings.glass) {
      return Material(
        color: scheme.surfaceContainerHigh,
        elevation: 3,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: scheme.outlineVariant)),
        child: child,
      );
    }
    // Tinted leans on the theme's own dark fill; Clear stays closer to transparent
    // and blurs a touch more so the controls stay readable over busy artwork.
    final fillAlpha = settings.tinted ? 0.55 : 0.22;
    final blurSigma = settings.tinted ? 16.0 : 24.0;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: Colors.black.withValues(alpha: fillAlpha),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 1),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Plain ellipsis text, or a slow one-way scroll when it does not fit.
class Marquee extends StatefulWidget {
  const Marquee(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;
  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this, duration: const Duration(seconds: 8))
    ..repeat();

  @override
  void didUpdateWidget(Marquee old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) controller.reset();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          textDirection: TextDirection.ltr,
          maxLines: 1)
        ..layout();
      if (painter.width <= box.maxWidth) {
        return Text(widget.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);
      }
      const gap = 48.0;
      final span = painter.width + gap;
      return ClipRect(
        child: SizedBox(
          height: painter.height,
          child: AnimatedBuilder(
            animation: controller,
            builder: (_, __) {
              final offset = -controller.value * span;
              return Stack(children: [
                for (final shift in [offset, offset + span])
                  if (shift > -span && shift < box.maxWidth)
                    Positioned(
                        left: shift,
                        child: Text(widget.text, maxLines: 1, softWrap: false, style: widget.style)),
              ]);
            },
          ),
        ),
      );
    });
  }
}
