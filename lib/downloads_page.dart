import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/download_providers.dart';
import 'services/download_store.dart';
import 'services/youtube_service.dart';
import 'widgets.dart';

/// Every song saved for offline listening, newest first.
class DownloadsPage extends ConsumerWidget {
  const DownloadsPage(
      {super.key, required this.onPlayAll, required this.playingId, required this.bottom});
  final void Function(List<Track> songs, {bool? shuffle}) onPlayAll;
  final String? playingId;
  final double bottom;

  static Track _track(DownloadRecord r) =>
      Track(r.videoId, r.title, r.channel, r.duration, r.thumbnail);

  /// Starts at [first] and queues the other downloads after it.
  void playFrom(List<Track> songs, int first) =>
      onPlayAll([...songs.sublist(first), ...songs.sublist(0, first)], shuffle: false);

  Future<void> remove(BuildContext context, WidgetRef ref, Track track) async {
    final manager = ref.read(downloadManagerProvider);
    final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Remove download?'),
              content: Text('${track.title} will no longer play offline.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, true), child: const Text('Remove')),
              ],
            ));
    if (yes != true) return;
    try {
      await manager.remove(track.videoId);
    } catch (e) {
      debugPrint('Could not remove a download: $e');
      if (context.mounted) showMessage(context, 'Could not remove the download.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = [...ref.watch(downloadStoreProvider).records]
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    final songs = records.map(_track).toList();
    final size = records.fold<int>(0, (sum, r) => sum + r.sizeBytes) / (1024 * 1024);
    final theme = Theme.of(context);

    return ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottom),
        itemCount: songs.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Downloads', style: theme.textTheme.headlineSmall),
                Text(songs.isEmpty
                    ? 'No downloads yet. Use the download button on a playing song.'
                    : '${songCount(songs.length)} • ${size.toStringAsFixed(1)} MB'),
                if (songs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Play'),
                        onPressed: () => onPlayAll(songs, shuffle: false)),
                    OutlinedButton.icon(
                        icon: const Icon(Icons.shuffle),
                        label: const Text('Shuffle'),
                        onPressed: () => onPlayAll(songs, shuffle: true)),
                  ]),
                ],
              ]),
            );
          }
          final t = songs[i - 1];
          return ListTile(
            key: ValueKey(t.videoId),
            selected: t.videoId == playingId,
            leading: Art(t.thumbnail, size: 48),
            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(t.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => playFrom(songs, i - 1),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: 'Play',
                  icon: const Icon(Icons.play_arrow),
                  onPressed: () => playFrom(songs, i - 1)),
              IconButton(
                  tooltip: 'Remove download',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => remove(context, ref, t)),
            ]),
          );
        });
  }
}
