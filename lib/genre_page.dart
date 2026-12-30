import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'home_page.dart' show SongCard;
import 'search.dart' show suggestionClientProvider;
import 'services/genres.dart';
import 'services/song_feed.dart';
import 'services/youtube_service.dart';

/// The exact query first, then broader ones, then related mixes.
final genreSongsProvider = ChangeNotifierProvider.family<SongFeed, String>((ref, id) {
  final genre = genreById(id);
  if (genre == null) return SongFeed([]);
  final client = ref.read(suggestionClientProvider);
  return SongFeed([
    for (final query in {
      genre.query,
      '${genre.name} songs',
      '${genre.name} music',
      '${genre.name} hits',
    })
      searchSource(() => client.search.search(query)),
  ]);
});

class GenrePage extends ConsumerStatefulWidget {
  const GenrePage(
      {super.key, required this.id, required this.onPlay, required this.bottom});
  final String id;
  final ValueChanged<Track> onPlay;
  final double bottom;

  @override
  ConsumerState<GenrePage> createState() => _GenrePageState();
}

class _GenrePageState extends ConsumerState<GenrePage> {
  final controller = ScrollController();

  @override
  void initState() {
    super.initState();
    controller.addListener(nearEnd);
  }

  @override
  void didUpdateWidget(GenrePage old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id && controller.hasClients) controller.jumpTo(0);
  }

  void nearEnd() {
    if (!mounted || !controller.hasClients) return;
    if (controller.position.extentAfter > 600) return;
    final feed = ref.read(genreSongsProvider(widget.id));
    if (!feed.failed) feed.loadMore();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final genre = genreById(widget.id);
    if (genre == null) return const Center(child: Text('That genre was not found.'));
    final feed = ref.watch(genreSongsProvider(widget.id));
    // Keeps filling a tall window that cannot scroll yet.
    WidgetsBinding.instance.addPostFrameCallback((_) => nearEnd());
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Row(children: [
          Expanded(
              child: Text(genre.name, style: Theme.of(context).textTheme.headlineMedium)),
          IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(genreSongsProvider(widget.id))),
        ]),
      ),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          // As many 160 px cards as fit.
          final columns = ((box.maxWidth - 40 + 16) / 176).floor().clamp(1, 20);
          return CustomScrollView(controller: controller, slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: 216,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16),
                delegate: SliverChildBuilderDelegate((_, i) {
                  final t = feed.songs[i];
                  return Align(
                    alignment: Alignment.topCenter,
                    child: SongCard(t, onPlay: () => widget.onPlay(t)),
                  );
                }, childCount: feed.songs.length),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, widget.bottom),
                child: Center(
                  child: feed.loading
                      ? const CircularProgressIndicator()
                      : feed.failed
                          ? TextButton(
                              onPressed: feed.loadMore,
                              child: const Text('Could not load songs. Retry'))
                          : feed.songs.isEmpty
                              ? const Text('No songs found for this genre right now.')
                              : const SizedBox.shrink(),
                ),
              ),
            ),
          ]);
        }),
      ),
    ]);
  }
}
