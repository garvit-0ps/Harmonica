import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'services/metadata.dart';
import 'services/music_filter.dart';
import 'services/youtube_service.dart';
import 'song_menu.dart';
import 'widgets.dart';

const _filters = [
  'All', 'Songs', 'Videos', 'Albums', 'Artists', 'Playlists', 'Featured Playlists', 'Podcasts'
];

class SearchResults extends ConsumerStatefulWidget {
  const SearchResults(
      {super.key,
      required this.query,
      required this.results,
      required this.activeId,
      required this.player,
      required this.bottom,
      required this.onPlay,
      required this.onArtist,
      this.header});
  final String query;
  final List<Track> results;
  final String? activeId;
  final AudioPlayer player;
  final double bottom;
  final ValueChanged<Track> onPlay, onArtist;
  final Widget? header;

  @override
  ConsumerState<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends ConsumerState<SearchResults> {
  String filter = 'All';

  Widget song(Track t) {
    final scheme = Theme.of(context).colorScheme;
    final active = t.videoId == widget.activeId;
    return ListTile(
      leading: Art(t.thumbnail, size: 52, radius: 10),
      title: Text(t.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontWeight: FontWeight.w600, color: active ? scheme.primary : null)),
      subtitle: Text(t.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => widget.onPlay(t),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (active)
          StreamBuilder<bool>(
              stream: widget.player.playingStream,
              builder: (_, __) => _Bars(playing: widget.player.playing)),
        TrackMenu(t),
      ]),
    );
  }

  Widget artist(Track t) => ListTile(
        leading: ClipOval(child: Art(t.thumbnail, size: 52, radius: 0)),
        title: Text(cleanArtist(t.channel), maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: const Text('Artists'),
        onTap: () => widget.onArtist(t),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blocked = ref.watch(blockProvider);
    final found = [
      for (final t in widget.results)
        if (!isBlocked(blocked, t)) t
    ];
    final artists = <String, Track>{};
    for (final t in found) {
      artists.putIfAbsent(cleanArtist(t.channel).toLowerCase(), () => t);
    }
    final query = widget.query.trim().toLowerCase();
    final rows = switch (filter) {
      'All' => [
          for (final e in artists.entries
              .where((e) => e.key.contains(query) || query.contains(e.key))
              .take(2))
            artist(e.value),
          for (final t in found) song(t),
        ],
      'Songs' => [
          for (final t in found)
            if (isSong(t.title, t.duration)) song(t)
        ],
      'Videos' => [
          for (final t in found)
            if (!t.channel.endsWith('- Topic')) song(t)
        ],
      'Artists' => [for (final t in artists.values) artist(t)],
      _ => <Widget>[],
    };
    final supported = const ['All', 'Songs', 'Videos', 'Artists'].contains(filter);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(children: [
            for (final name in _filters)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                    label: Text(name),
                    selected: filter == name,
                    showCheckmark: false,
                    shape: const StadiumBorder(),
                    selectedColor: scheme.primary,
                    labelStyle: TextStyle(color: filter == name ? scheme.onPrimary : null),
                    onSelected: (_) => setState(() => filter = name)),
              ),
          ]),
        ),
      ),
      if (widget.header != null) widget.header!,
      Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(supported ? 'No matches' : '$filter are not supported yet'))
              : ListView(
                  key: ValueKey(filter),
                  padding: EdgeInsets.fromLTRB(8, 0, 8, widget.bottom),
                  children: rows)),
    ]);
  }
}

/// Three bouncing bars, still while paused.
class _Bars extends StatefulWidget {
  const _Bars({required this.playing});
  final bool playing;
  @override
  State<_Bars> createState() => _BarsState();
}

class _BarsState extends State<_Bars> with SingleTickerProviderStateMixin {
  late final move =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 500), value: 0.5);

  void sync() => widget.playing ? move.repeat(reverse: true) : move.stop();

  @override
  void initState() {
    super.initState();
    sync();
  }

  @override
  void didUpdateWidget(_Bars old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing) sync();
  }

  @override
  void dispose() {
    move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: move,
      builder: (_, __) => SizedBox(
            height: 18,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final h in [move.value, 1 - move.value, 0.3 + move.value * 0.5])
                Container(
                    width: 3,
                    height: 4 + 14 * h,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    color: Theme.of(context).colorScheme.primary),
            ]),
          ));
}
