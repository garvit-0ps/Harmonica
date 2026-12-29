import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'search.dart';
import 'services/artists.dart';
import 'services/discovery.dart';
import 'services/genres.dart';
import 'services/library.dart';
import 'services/library_store.dart';
import 'services/recommendations.dart';
import 'services/youtube_service.dart';
import 'services/youtube_sync.dart';
import 'sidebar.dart';
import 'widgets.dart';

/// Fetched once, and again when the first history appears or on Refresh.
final homePicksProvider = FutureProvider<List<Track>>((ref) {
  ref.watch(libraryProvider.select((l) => l.history.isEmpty));
  return homePicks(ref.read(suggestionClientProvider), ref.read(libraryProvider).history);
});

final trendingProvider = FutureProvider<(List<Track>, bool)>(
    (ref) => trendingSongs(ref.read(youtubeSyncProvider.notifier).account, ref.read(suggestionClientProvider)));

final newReleasesProvider = FutureProvider<List<Track>>(
    (ref) => newReleases(ref.read(suggestionClientProvider), allGenres[DateTime.now().day % allGenres.length].query));

final mixesProvider = FutureProvider<List<Track>>((ref) {
  ref.watch(libraryProvider.select((l) => l.history.isEmpty));
  return mixesForYou(ref.read(libraryProvider).history);
});

final topArtistsProvider =
    FutureProvider<List<Artist>>((ref) => topArtists(ref.read(suggestionClientProvider)));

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

class AsyncShelf<T> extends ConsumerWidget {
  const AsyncShelf(
      {super.key,
      required this.title,
      required this.provider,
      required this.height,
      required this.empty,
      required this.builder});
  final String title;
  final ProviderListenable<AsyncValue<T>> provider;
  final double height;
  final String empty;
  final List<Widget> Function(T data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(provider);
    return Shelf(
      title: title,
      height: height,
      action: value.isLoading
          ? null
          : IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(provider)),
      children: value.when(
        skipLoadingOnRefresh: false,
        loading: () => const [SizedBox(width: 72, child: Center(child: CircularProgressIndicator()))],
        error: (_, __) => [
          SizedBox(
              width: 160,
              child: Center(
                  child: TextButton(
                      onPressed: () => ref.invalidate(provider), child: const Text('Could not load. Retry'))))
        ],
        data: (data) {
          final children = builder(data);
          return children.isEmpty
              ? [SizedBox(width: 220, child: Center(child: Text(empty)))]
              : children;
        },
      ),
    );
  }
}

/// A compact rounded card with a colored accent stripe, as used for moods
/// and genres.
class GenreCard extends StatelessWidget {
  const GenreCard(this.genre, {super.key, required this.onTap});
  final Genre genre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: genre.color, width: 4))),
            alignment: Alignment.centerLeft,
            child: Text(genre.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
      );
}

/// Rank, circular avatar and subscriber count, as on an artist's own chart.
class ArtistTile extends StatelessWidget {
  const ArtistTile(this.artist, this.rank, {super.key, required this.onTap});
  final Artist artist;
  final int rank;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(width: 28, child: Text('$rank', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          const SizedBox(width: 12),
          CircleAvatar(radius: 24, backgroundImage: artist.avatar.isEmpty ? null : NetworkImage(artist.avatar)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(artist.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (artist.subtitle.isNotEmpty) Text(artist.subtitle, style: TextStyle(fontSize: 12, color: muted)),
          ])),
        ]),
      ),
    );
  }
}

class Footer extends StatelessWidget {
  const Footer({super.key});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final style = TextStyle(fontSize: 11, color: muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('\u00a92026 Harmonica v1.0', style: style),
          const SizedBox(height: 2),
          InkWell(
            onTap: () => launchUrl(Uri.parse('https://github.com/garvit-0ps')),
            child: Text('garvit-0ps', style: style.copyWith(decoration: TextDecoration.underline)),
          ),
        ]),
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

    final again = library.history.take(historyShown).toList();
    final forgotten = forgottenFavorites(library.history);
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
      AsyncShelf<(List<Track>, bool)>(
          title: 'Trending Now',
          provider: trendingProvider,
          height: 216,
          empty: 'Nothing trending right now.',
          builder: (data) => [for (final t in data.$1) SongCard(t, onPlay: () => onPlay(t))]),
      AsyncShelf<List<Track>>(
          title: 'New Releases',
          provider: newReleasesProvider,
          height: 216,
          empty: 'Nothing new to show right now.',
          builder: (songs) => [for (final t in songs) SongCard(t, onPlay: () => onPlay(t))]),
      AsyncShelf<List<Track>>(
          title: 'Mixes For You',
          provider: mixesProvider,
          height: 216,
          empty: 'Play a song, then check back for a mix.',
          builder: (songs) => [for (final t in songs) SongCard(t, onPlay: () => onPlay(t))]),
      if (forgotten.isNotEmpty)
        Shelf(
            title: 'Forgotten Favourites',
            height: 216,
            children: [for (final t in forgotten) SongCard(t, onPlay: () => onPlay(t))]),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: Text('Moods & Genres', style: Theme.of(context).textTheme.headlineSmall),
      ),
      moodGrid(context, 'For you', forYou),
      moodGrid(context, 'Moods & moments', moods),
      moodGrid(context, 'Genres', genres),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
        child: Text('Top Artists', style: Theme.of(context).textTheme.headlineSmall),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Consumer(builder: (context, ref, __) {
          final artists = ref.watch(topArtistsProvider);
          return artists.when(
            loading: () => const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
            error: (_, __) => TextButton(
                onPressed: () => ref.invalidate(topArtistsProvider), child: const Text('Could not load artists. Retry')),
            data: (list) => list.isEmpty
                ? const Text('No artists to show right now.')
                : GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 4,
                    children: [
                      for (var i = 0; i < list.length; i++)
                        ArtistTile(list[i], i + 1, onTap: () => onGo(PageKind.artist, '${list[i].channelId}|${list[i].name}|${list[i].subscribers}|${list[i].avatar}'))
                    ],
                  ),
          );
        }),
      ),
      const Footer(),
    ]);
  }

  Widget moodGrid(BuildContext context, String heading, List<Genre> items) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Text(heading, style: Theme.of(context).textTheme.titleMedium)),
          GridView.count(
            crossAxisCount: 4,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 2.6,
            children: [for (final g in items) GenreCard(g, onTap: () => onGo(PageKind.genre, g.id))],
          ),
        ]),
      );
}
