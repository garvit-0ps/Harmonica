import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'ambient.dart';
import 'best_part_button.dart';
import 'comments_sheet.dart';
import 'services/library_store.dart';
import 'services/lrc.dart';
import 'services/lyrics_service.dart';
import 'services/output_device.dart';
import 'services/sleep_timer.dart';
import 'services/youtube_service.dart';
import 'theme.dart';
import 'widgets.dart';

enum NowView { art, lyrics, queue }

/// The right-hand panel: artwork, live lyrics or Up Next.
class NowPlayingPanel extends ConsumerWidget {
  const NowPlayingPanel(
      {super.key,
      required this.track,
      required this.player,
      required this.view,
      required this.queueView,
      required this.onView,
      required this.onCollapse,
      required this.onSeek,
      this.sleep});
  final Track track;
  final AudioPlayer player;
  final NowView view;
  final Widget queueView;
  final ValueChanged<NowView> onView;
  final VoidCallback onCollapse;
  final ValueChanged<Duration> onSeek;
  final SleepTimer? sleep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Always dark, so white text reads well on the artwork's colour.
    final current = ref.watch(themeProvider);
    final theme = (current.light ? themeById('black') : current).data;
    final scheme = theme.colorScheme;
    final art = ref.watch(artColorProvider(track.thumbnail)).valueOrNull;
    var target = scheme.surface;
    if (art != null) {
      final hsl = HSLColor.fromColor(art);
      target = hsl.withSaturation(min(hsl.saturation, 0.6)).withLightness(0.16).toColor();
    }
    final lyrics = ref.watch(trackLyricsProvider(track));
    final available = lyrics.valueOrNull != null || lyrics.hasError;
    final favorite = ref.watch(libraryProvider).isFavorite(track.videoId);
    final showLyrics = view == NowView.lyrics;
    final showQueue = view == NowView.queue;

    final collapse = IconButton(
        tooltip: 'Close panel',
        style: IconButton.styleFrom(
            backgroundColor: Colors.black45,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        icon: const Icon(Icons.chevron_right),
        onPressed: onCollapse);

    Widget body(Color color) {
      if (view == NowView.art) {
        return Stack(fit: StackFit.expand, children: [
          // The large image does not exist for every video.
          Image.network('https://i.ytimg.com/vi/${track.videoId}/maxresdefault.jpg',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Art(track.thumbnail, radius: 0)),
          DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.5, 0.8, 1],
                      colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.6), color]))),
          Positioned(top: 8, left: 8, child: collapse),
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.all(8),
            child: Align(alignment: Alignment.centerLeft, child: collapse)),
        Expanded(
            child: showQueue
                ? queueView
                : lyrics.when(
                    loading: () => const Center(child: CircularProgressIndicator()),
                    error: (_, __) => Center(
                        child: TextButton(
                            onPressed: () => ref.invalidate(trackLyricsProvider(track)),
                            child: const Text('Could not load lyrics. Retry'))),
                    data: (data) => data == null
                        ? const Center(child: Text('No lyrics found'))
                        : LyricsBody(
                            key: ValueKey(track.videoId),
                            lyrics: data,
                            player: player,
                            onSeek: onSeek))),
      ]);
    }

    return Theme(
      data: theme,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: target),
        duration: const Duration(milliseconds: 600),
        builder: (context, value, _) {
          final color = value ?? target;
          return Material(
            color: color,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: body(color)),
              if (!showQueue)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
                  child: Row(children: [
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(track.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text(track.channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70)),
                    ])),
                    IconButton(
                        tooltip: 'Add to playlist',
                        icon: const Icon(Icons.add),
                        onPressed: () => addToPlaylist(context, ref, track)),
                    IconButton(
                        tooltip: favorite ? 'Remove from Favorites' : 'Add to Favorites',
                        color: favorite ? scheme.primary : null,
                        icon: Icon(favorite ? Icons.favorite : Icons.favorite_border),
                        onPressed: () =>
                            ref.read(libraryProvider.notifier).toggleFavorite(track)),
                    TrackMenu(track, extra: {'Comments': () => showComments(context, track)}),
                  ]),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  BestPartButton(track: track, player: player, onSeek: onSeek, compact: true),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(24)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Tooltip(
                          message: 'Audio output',
                          child: Padding(
                              padding: EdgeInsets.all(10),
                              child: Icon(Icons.headphones, size: 20))),
                      if (sleep != null) _SleepButton(sleep!),
                      IconButton(
                          tooltip: available ? 'Lyrics' : 'Lyrics not available',
                          color: showLyrics
                              ? scheme.primary
                              : available
                                  ? null
                                  : Colors.white38,
                          icon: const Icon(Icons.lyrics_outlined, size: 20),
                          onPressed: () =>
                              onView(showLyrics ? NowView.art : NowView.lyrics)),
                    ]),
                  ),
                  IconButton(
                      tooltip: 'Up Next',
                      color: showQueue ? scheme.primary : null,
                      icon: const Icon(Icons.queue_music),
                      onPressed: () => onView(showQueue ? NowView.art : NowView.queue)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: FutureBuilder<String>(
                    future: outputDeviceName(player),
                    builder: (_, snapshot) => Text(snapshot.data ?? 'System default',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: Colors.white60))),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// Sleep timer presets, with a countdown while it runs.
class _SleepButton extends StatelessWidget {
  const _SleepButton(this.sleep);
  final SleepTimer sleep;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: sleep,
      builder: (context, _) => MenuAnchor(
            menuChildren: [
              for (final (label, time) in sleepPresets)
                MenuItemButton(onPressed: () => sleep.start(time), child: Text(label)),
              if (sleep.active)
                MenuItemButton(
                    leadingIcon: const Icon(Icons.close, size: 18),
                    onPressed: sleep.cancel,
                    child: const Text('Cancel sleep timer')),
            ],
            builder: (context, menu, _) {
              void toggle() => menu.isOpen ? menu.close() : menu.open();
              if (!sleep.active) {
                return IconButton(
                    tooltip: 'Sleep timer',
                    icon: const Icon(Icons.bedtime_outlined, size: 20),
                    onPressed: toggle);
              }
              return TextButton.icon(
                  icon: const Icon(Icons.bedtime, size: 16),
                  label: Text(sleep.label, style: const TextStyle(fontSize: 12)),
                  onPressed: toggle);
            },
          ));
}

/// Synced lyrics follow the song. Plain lyrics just scroll.
class LyricsBody extends StatefulWidget {
  const LyricsBody(
      {super.key, required this.lyrics, required this.player, required this.onSeek});
  final Lyrics lyrics;
  final AudioPlayer player;
  final ValueChanged<Duration> onSeek;
  @override
  State<LyricsBody> createState() => _LyricsBodyState();
}

class _LyricsBodyState extends State<LyricsBody> {
  final keys = <int, GlobalKey>{};
  int shown = -2;

  void follow(int line) {
    if (line == shown) return;
    shown = line;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = keys[line]?.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(target,
          alignment: 0.4,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = widget.lyrics.lines;
    final credit = Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text('LRCLIB match: ${widget.lyrics.match}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)));
    if (lines.isEmpty) {
      return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SelectableText(widget.lyrics.text,
                style: const TextStyle(fontSize: 16, height: 1.6)),
            credit,
          ]));
    }
    return StreamBuilder<Duration>(
        stream: widget.player.positionStream,
        builder: (_, __) {
          final line = activeLine(lines, widget.player.position);
          follow(line);
          return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < lines.length; i++)
                  InkWell(
                    key: keys.putIfAbsent(i, GlobalKey.new),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => widget.onSeek(lines[i].time),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                      child: Text(lines[i].text.isEmpty ? '♪' : lines[i].text,
                          style: TextStyle(
                              fontSize: i == line ? 20 : 16,
                              fontWeight: i == line ? FontWeight.w700 : FontWeight.w500,
                              color: i == line ? scheme.primary : scheme.onSurfaceVariant)),
                    ),
                  ),
                credit,
              ]));
        });
  }
}
