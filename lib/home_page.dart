import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show SortFilters;

import 'search.dart';
import 'services/artists.dart';
import 'services/discovery.dart';
import 'services/genres.dart';
import 'services/library.dart';
import 'services/library_store.dart';
import 'services/mix_service.dart';
import 'services/platform_support.dart';
import 'services/recommendations.dart';
import 'services/song_feed.dart';
import 'services/youtube_service.dart';
import 'services/youtube_sync.dart';
import 'sidebar.dart';
import 'widgets.dart';

/// Each row keeps loading until refreshed.
final homePicksProvider = ChangeNotifierProvider<SongFeed>((ref) {
  ref.watch(libraryProvider.select((l) => l.history.isEmpty));
  final client = ref.read(suggestionClientProvider);
  final history = ref.read(libraryProvider).history;
  return SongFeed([onceSource(() => homePicks(client, history))]);
});

final trendingProvider = ChangeNotifierProvider<SongFeed>((ref) {
  final account = ref.read(youtubeSyncProvider.notifier).account;
  final client = ref.read(suggestionClientProvider);
  return SongFeed([
    onceSource(() async => (await trendingSongs(account, client)).$1),
    searchSource(() => client.search.search('trending songs this week')),
    searchSource(() => client.search.search('top hits ${DateTime.now().year}')),
  ]);
});

final newReleasesProvider = ChangeNotifierProvider<SongFeed>((ref) {
  final client = ref.read(suggestionClientProvider);
  final genre = allGenres[DateTime.now().day % allGenres.length].query;
  return SongFeed([
    searchSource(
        () => client.search.search('$genre new release', filter: SortFilters.uploadDate)),
    searchSource(() => client.search.search('new songs ${DateTime.now().year}')),
    searchSource(() => client.search.search('latest $genre')),
  ]);
});

final mixesProvider = ChangeNotifierProvider<SongFeed>((ref) {
  ref.watch(libraryProvider.select((l) => l.history.isEmpty));
  final history = ref.read(libraryProvider).history;
  return SongFeed([
    for (final seed in history.take(3)) onceSource(() => youtubeMix(seed.videoId)),
  ]);
});

/// Older local plays first, then songs related to them.
final forgottenProvider = ChangeNotifierProvider<SongFeed>((ref) {
  ref.watch(libraryProvider.select((l) => l.history.length > historyShown));
  final history = ref.read(libraryProvider).history;
  return SongFeed([], initial: forgottenFavorites(history));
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
      this.action,
      this.onNearEnd});
  final String title;
  final double height;
  final List<Widget> children;
  final Widget? action;

  /// Called when the row is close to running out.
  final VoidCallback? onNearEnd;
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final controller = ScrollController();

  @override
  void initState() {
    super.initState();
    controller.addListener(nearEnd);
  }

  void nearEnd() {
    if (!mounted || !controller.hasClients) return;
    if (controller.position.extentAfter < 600) widget.onNearEnd?.call();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(double direction) {
    if (!controller.hasClients) return;
    if (direction > 0) nearEnd();
    final position = controller.position;
    final target = position.pixels + direction * position.viewportDimension * 0.8;
    controller.animateTo(target.clamp(0.0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    // Also fills a row too short to scroll.
    if (widget.onNearEnd != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => nearEnd());
    }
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
    if (isAndroid) {
      return SizedBox(
        width: 160,
        child: InkWell(
          onTap: onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(color: scheme.surfaceContainerHigh, child: art)),
              if (menu != null) Positioned(right: 0, top: 0, child: menu),
            ]),
            const SizedBox(height: 8),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ]),
        ),
      );
    }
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

/// A shelf that keeps loading as it is scrolled.
class FeedShelf extends ConsumerWidget {
  const FeedShelf(
      {super.key,
      required this.title,
      required this.provider,
      required this.height,
      required this.empty,
      required this.card});
  final String title;
  final ChangeNotifierProvider<SongFeed> provider;
  final double height;
  final String empty;
  final Widget Function(Track track) card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(provider);
    return Shelf(
      title: title,
      height: height,
      action: IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(provider)),
      // After an error, only Retry loads again.
      onNearEnd: () {
        if (!feed.failed) feed.loadMore();
      },
      children: [
        for (final t in feed.songs) card(t),
        if (feed.loading)
          const SizedBox(width: 72, child: Center(child: CircularProgressIndicator()))
        else if (feed.failed)
          SizedBox(
              width: 160,
              child: Center(
                  child: TextButton(
                      onPressed: feed.loadMore, child: const Text('Could not load. Retry'))))
        else if (feed.songs.isEmpty)
          SizedBox(width: 220, child: Center(child: Text(empty))),
      ],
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
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: genre.color, width: 4))),
            alignment: Alignment.centerLeft,
            child: Text(genre.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
    final artSize = isAndroid ? 160.0 : 72.0;
    final rowHeight = isAndroid ? 216.0 : 72.0;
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
    final hasForgotten = library.history.length > historyShown;
    return ListView(padding: EdgeInsets.only(bottom: bottom), children: [
      if (again.isEmpty)
        Shelf(title: 'Listen Again', height: rowHeight, children: [
          starter(Icons.search, 'Find your first song', 'Songs you play appear here', onSearch),
        ])
      else
        Shelf(
            title: 'Listen Again',
            height: 216,
            children: [for (final t in again) SongCard(t, onPlay: () => onPlay(t))]),
      Shelf(title: 'From Your Library', height: rowHeight, children: [
        playlistCard(library.collection(favoritesId)!),
        playlistCard(library.collection(mostPlayedId)!),
        for (final p in library.playlists) playlistCard(p),
        newPlaylist(),
      ]),
      FeedShelf(
          title: again.isEmpty ? 'Popular Picks' : 'Recommended for You',
          provider: homePicksProvider,
          height: rowHeight,
          empty: 'Nothing to suggest yet.',
          card: (t) => WideCard(
              art: Art(t.thumbnail, size: artSize, radius: 0),
              title: t.title,
              subtitle: t.channel,
              trailing: TrackMenu(t),
              onTap: () => onPlay(t))),
      FeedShelf(
          title: 'Trending Now',
          provider: trendingProvider,
          height: 216,
          empty: 'Nothing trending right now.',
          card: (t) => SongCard(t, onPlay: () => onPlay(t))),
      FeedShelf(
          title: 'New Releases',
          provider: newReleasesProvider,
          height: 216,
          empty: 'Nothing new to show right now.',
          card: (t) => SongCard(t, onPlay: () => onPlay(t))),
      FeedShelf(
          title: 'Mixes For You',
          provider: mixesProvider,
          height: 216,
          empty: 'Play a song, then check back for a mix.',
          card: (t) => SongCard(t, onPlay: () => onPlay(t))),
      if (hasForgotten)
        FeedShelf(
            title: 'Forgotten Favourites',
            provider: forgottenProvider,
            height: 216,
            empty: 'Nothing here yet.',
            card: (t) => SongCard(t, onPlay: () => onPlay(t))),
      if (!isAndroid) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          child: Text('Moods & Genres', style: Theme.of(context).textTheme.headlineSmall),
        ),
        moodGrid(context, 'For you', forYou),
        moodGrid(context, 'Moods & moments', moods),
        moodGrid(context, 'Genres', genres),
      ],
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
                    crossAxisCount: isAndroid ? 1 : 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: isAndroid ? 5 : 4,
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
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Text(heading, style: Theme.of(context).textTheme.titleMedium)),
          GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisExtent: 40,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8),
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            itemBuilder: (_, i) =>
                GenreCard(items[i], onTap: () => onGo(PageKind.genre, items[i].id)),
          ),
        ]),
      );
}
