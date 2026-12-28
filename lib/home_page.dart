import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'search.dart';
import 'services/library.dart';
import 'services/library_store.dart';
import 'services/recommendations.dart';
import 'services/youtube_service.dart';
import 'sidebar.dart';
import 'widgets.dart';

/// Fetched once, and again when the first history appears or on Refresh.
final homePicksProvider = FutureProvider<List<Track>>((ref) {
  ref.watch(libraryProvider.select((l) => l.history.isEmpty));
  return homePicks(ref.read(suggestionClientProvider), ref.read(libraryProvider).history);
});

/// A title and one row that scrolls sideways.
class Shelf extends StatefulWidget {
  const Shelf(
      {super.key,
      required this.title,
      required this.height,
      required this.children,
      this.action});
  final String title;
  final double height;
  final List<Widget> children;
  final Widget? action;
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final controller = ScrollController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(double direction) {
    if (!controller.hasClients) return;
    final position = controller.position;
    final target = position.pixels + direction * position.viewportDimension * 0.8;
    controller.animateTo(target.clamp(0.0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
        child: Row(children: [
          Expanded(
              child: Text(widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700))),
          if (action != null) action,
          IconButton(
              tooltip: 'Scroll left',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => move(-1)),
          IconButton(
              tooltip: 'Scroll right',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => move(1)),
        ]),
      ),
      SizedBox(
        height: widget.height,
        // Lets the row be dragged with a mouse. The wheel scrolls the page.
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context)
              .copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
          child: ListView.separated(
              controller: controller,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: widget.children.length,
              separatorBuilder: (_, __) => const SizedBox(width: 16),
              itemBuilder: (_, i) => widget.children[i]),
        ),
      ),
    ]);
  }
}

/// Square artwork with the title under it.
class SongCard extends StatelessWidget {
  const SongCard(this.track, {super.key, required this.onPlay});
  final Track track;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      width: 160,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onPlay,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            Art(track.thumbnail, size: 160, radius: 12),
            Positioned(
              right: 4,
              top: 4,
              child: Material(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8),
                shape: const CircleBorder(),
                child: TrackMenu(track),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Text(track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(track.channel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted)),
        ]),
      ),
    );
  }
}

/// A wide card with artwork on the left.
class WideCard extends StatelessWidget {
  const WideCard(
      {super.key,
      required this.art,
      required this.title,
      required this.subtitle,
      required this.onTap,
      this.trailing});
  final Widget art;
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final menu = trailing;
    return SizedBox(
      width: 260,
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(children: [
            art,
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ])),
            if (menu != null) menu,
          ]),
        ),
      ),
    );
  }
}

class HomePage extends ConsumerWidget {
  const HomePage(
      {super.key,
      required this.onPlay,
      required this.onGo,
      required this.onSearch,
      required this.bottom});
  final ValueChanged<Track> onPlay;
  final void Function(PageKind kind, [String? id]) onGo;
  final VoidCallback onSearch;

  /// Room for the floating dock.
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final picks = ref.watch(homePicksProvider);
    const artSize = 72.0;
    Widget starter(IconData icon, String title, String subtitle, VoidCallback onTap) => WideCard(
        art: SizedBox(
            width: artSize,
            height: artSize,
            child: Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary)),
        title: title,
        subtitle: subtitle,
        onTap: onTap);
    Widget playlistCard(Playlist p) => WideCard(
        art: PlaylistArt(p, size: artSize, radius: 0),
        title: p.name,
        subtitle: 'Playlist • ${songCount(p.tracks.length)}',
        onTap: () => onGo(PageKind.collection, p.id));
    Widget newPlaylist() =>
        starter(Icons.add, 'Create a playlist', 'Name it and add a cover', () async {
          final id = await createPlaylist(context, ref);
          if (id != null) onGo(PageKind.collection, id);
        });

    final again = library.history;
    return ListView(padding: EdgeInsets.only(bottom: bottom), children: [
      if (again.isEmpty)
        Shelf(title: 'Listen Again', height: artSize, children: [
          starter(Icons.search, 'Find your first song', 'Songs you play appear here', onSearch),
        ])
      else
        Shelf(
            title: 'Listen Again',
            height: 216,
            children: [for (final t in again) SongCard(t, onPlay: () => onPlay(t))]),
      Shelf(title: 'From Your Library', height: artSize, children: [
        playlistCard(library.collection(favoritesId)!),
        playlistCard(library.collection(mostPlayedId)!),
        for (final p in library.playlists) playlistCard(p),
        newPlaylist(),
      ]),
      Shelf(
          title: again.isEmpty ? 'Popular Picks' : 'Recommended for You',
          height: artSize,
          action: IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(homePicksProvider)),
          children: picks.when(
              skipLoadingOnRefresh: false,
              skipLoadingOnReload: false,
              loading: () => const [
                    SizedBox(width: 72, child: Center(child: CircularProgressIndicator()))
                  ],
              error: (_, __) => [
                    starter(Icons.refresh, 'Could not load songs', 'Click to try again',
                        () => ref.invalidate(homePicksProvider))
                  ],
              data: (songs) => songs.isEmpty
                  ? [starter(Icons.search, 'Nothing to suggest yet', 'Try a search', onSearch)]
                  : [
                      for (final t in songs)
                        WideCard(
                            art: Art(t.thumbnail, size: artSize, radius: 0),
                            title: t.title,
                            subtitle: t.channel,
                            trailing: TrackMenu(t),
                            onTap: () => onPlay(t))
                    ])),
    ]);
  }
}
