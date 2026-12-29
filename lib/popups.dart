import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/play_queue.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'widgets.dart';

class QueueView extends ConsumerWidget {
  const QueueView(
      {super.key,
      required this.tracks,
      required this.queue,
      required this.onSelect,
      required this.onRemove,
      required this.onClear});
  final List<Track> tracks;
  final PlayQueue queue;
  final ValueChanged<int> onSelect, onRemove;
  final VoidCallback onClear;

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
              TextButton(
                  onPressed: order.length > 1 ? onClear : null, child: const Text('Clear')),
              FilterChip(
                  label: const Text('Endless Radio'),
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
                        leading: Art(t.thumbnail, size: 44),
                        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(n == 0 ? 'Now playing • ${t.channel}' : t.channel,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => onSelect(order[n]),
                        trailing: TrackMenu(t, extra: {
                          if (n != 0) 'Remove from queue': () => onRemove(order[n]),
                        }));
                  })),
    ]);
  }
}
