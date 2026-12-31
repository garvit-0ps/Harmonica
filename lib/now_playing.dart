import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'ambient.dart';
import 'best_part_button.dart';
import 'comments_sheet.dart';
import 'download_button.dart';
import 'services/library_store.dart';
import 'services/output_device.dart';
import 'services/lrc.dart';
import 'services/lyrics_service.dart';
import 'services/youtube_service.dart';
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
      required this.onSeek});
  final Track track;
  final AudioPlayer player;
  final NowView view;
  final Widget queueView;
  final ValueChanged<NowView> onView;
  final VoidCallback onCollapse;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final lyrics = ref.watch(trackLyricsProvider(track));
    final found = lyrics.valueOrNull;
    // Looks dimmed while searching and when there is nothing to show.
    final available = found != null || lyrics.hasError;
    final favorite = ref.watch(libraryProvider).isFavorite(track.videoId);
    final showLyrics = view == NowView.lyrics;

    final Widget body;
    if (view == NowView.queue) {
      body = queueView;
    } else if (showLyrics) {
      body = lyrics.when(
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
                  onSeek: onSeek));
    } else {
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              // The large image does not exist for every video.
              child: Image.network(
                  'https://i.ytimg.com/vi/${track.videoId}/maxresdefault.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Art(track.thumbnail, radius: 0)),
            ),
          ),
        ),
      );
    }

    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant)),
      child: Ambient(
        url: track.thumbnail,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: IconButton.outlined(
                tooltip: 'Close panel',
                icon: const Icon(Icons.chevron_right),
                onPressed: onCollapse),
          ),
        ),
        Expanded(child: body),
        if (view != NowView.queue)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
            child: Row(children: [
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(track.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                Text(track.channel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ])),
              DownloadButton(track),
              IconButton(
                  tooltip: 'Add to playlist',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => addToPlaylist(context, ref, track)),
              IconButton(
                  tooltip: favorite ? 'Remove from Favorites' : 'Add to Favorites',
                  color: favorite ? scheme.primary : null,
                  icon: Icon(favorite ? Icons.favorite : Icons.favorite_border),
                  onPressed: () => ref.read(libraryProvider.notifier).toggleFavorite(track)),
              TrackMenu(track),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            const Icon(Icons.headphones, size: 18),
            const SizedBox(width: 6),
            Expanded(
                child: FutureBuilder<String>(
                    future: outputDeviceName(player),
                    builder: (_, snapshot) => Text(snapshot.data ?? 'System default',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)))),
            BestPartButton(track: track, player: player, onSeek: onSeek),
            IconButton(
                tooltip: available ? 'Lyrics' : 'Lyrics not available',
                isSelected: showLyrics,
                color: showLyrics
                    ? scheme.primary
                    : available
                        ? null
                        : scheme.onSurface.withValues(alpha: 0.38),
                icon: const Icon(Icons.lyrics_outlined),
                onPressed: () => onView(showLyrics ? NowView.art : NowView.lyrics)),
            IconButton(
                tooltip: 'Comments',
                icon: const Icon(Icons.comment_outlined),
                onPressed: () => showComments(context, track)),
            IconButton(
                tooltip: 'Up Next',
                isSelected: view == NowView.queue,
                color: view == NowView.queue ? scheme.primary : null,
                icon: const Icon(Icons.queue_music),
                onPressed: () => onView(view == NowView.queue ? NowView.art : NowView.queue)),
          ]),
        ),
      ])),
    );
  }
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
