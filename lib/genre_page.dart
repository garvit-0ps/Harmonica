import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'search.dart' show suggestionClientProvider;
import 'services/genres.dart';
import 'services/youtube_service.dart';
import 'widgets.dart';

final genreSongsProvider = FutureProvider.family<List<Track>, String>((ref, id) {
  final genre = genreById(id);
  if (genre == null) return Future.value(const []);
  return genreSongs(ref.watch(suggestionClientProvider), genre);
});

class GenrePage extends ConsumerWidget {
  const GenrePage(
      {super.key, required this.id, required this.onPlay, required this.bottom});
  final String id;
  final ValueChanged<Track> onPlay;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genre = genreById(id);
    if (genre == null) return const Center(child: Text('That genre was not found.'));
    final songs = ref.watch(genreSongsProvider(id));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Text(genre.name, style: Theme.of(context).textTheme.headlineMedium),
      ),
      Expanded(
        child: songs.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
              child: TextButton(
                  onPressed: () => ref.invalidate(genreSongsProvider(id)),
                  child: const Text('Could not load songs. Retry'))),
          data: (list) => list.isEmpty
              ? const Center(child: Text('No songs found for this genre right now.'))
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, bottom),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final t = list[i];
                    return ListTile(
                      leading: Art(t.thumbnail, size: 48),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(t.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: TrackMenu(t),
                      onTap: () => onPlay(t),
                    );
                  }),
        ),
      ),
    ]);
  }
}
