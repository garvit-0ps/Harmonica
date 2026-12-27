import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/lyrics_service.dart';
import 'services/play_queue.dart';
import 'services/youtube_service.dart';
import 'settings.dart';

class QueueView extends ConsumerWidget {
  const QueueView(
      {super.key, required this.tracks, required this.queue, required this.onSelect});
  final List<Track> tracks;
  final PlayQueue queue;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final order = tracks.isEmpty ? <int>[] : [queue.index, ...queue.upcoming];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Up Next (${order.isEmpty ? 0 : order.length - 1})',
                  style: Theme.of(context).textTheme.titleMedium),
              FilterChip(
                  label: const Text('Endless Queue'),
                  selected: settings.endless,
                  onSelected: (on) => ref
                      .read(settingsProvider.notifier)
                      .change(settings.copyWith(endless: on))),
            ]),
      ),
      Expanded(
          child: order.isEmpty
              ? const Center(child: Text('Play a result to fill the queue.'))
              : ListView.builder(
                  itemCount: order.length,
                  itemBuilder: (_, n) {
                    final t = tracks[order[n]];
                    return ListTile(
                        dense: true,
                        selected: n == 0,
                        leading: Image.network(t.thumbnail,
                            width: 56, errorBuilder: (_, __, ___) => const Icon(Icons.music_note)),
                        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(n == 0 ? 'Now playing • ${t.channel}' : t.channel,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => onSelect(order[n]));
                  })),
    ]);
  }
}

/// Give this a key per track, so old lyrics are never shown for a new song.
class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({super.key, required this.track, required this.onClose});
  final Track track;
  final VoidCallback onClose;
  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  late Future<Lyrics?> lyrics = ref.read(lyricsProvider).find(widget.track);

  @override
  Widget build(BuildContext context) => Column(children: [
        ListTile(
            title: const Text('Lyrics'),
            subtitle: Text('${widget.track.title} • ${widget.track.channel}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
                tooltip: 'Close', icon: const Icon(Icons.close), onPressed: widget.onClose)),
        Expanded(
            child: FutureBuilder<Lyrics?>(
                future: lyrics,
                builder: (_, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('Could not load lyrics. Check your connection.'),
                      TextButton(
                          onPressed: () => setState(() {
                                lyrics = ref.read(lyricsProvider).find(widget.track);
                              }),
                          child: const Text('Retry')),
                    ]));
                  }
                  final found = snapshot.data;
                  if (found == null) {
                    return const Center(child: Text("Lyrics aren't available for this track."));
                  }
                  return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SizedBox(
                          width: double.infinity,
                          child: SelectableText('${found.text}\n\nLRCLIB match: ${found.match}',
                              style: const TextStyle(fontSize: 16, height: 1.6))));
                })),
      ]);
}
