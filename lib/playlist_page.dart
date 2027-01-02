import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'download_button.dart';
import 'services/library.dart';
import 'services/library_store.dart';
import 'services/youtube_service.dart';
import 'sidebar.dart';
import 'widgets.dart';
import 'services/platform_support.dart';

/// Every user playlist, plus the two built-in ones.
class PlaylistsPage extends ConsumerWidget {
  const PlaylistsPage({super.key, required this.onGo, required this.bottom});
  final void Function(PageKind kind, [String? id]) onGo;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final all = [
      library.collection(favoritesId)!,
      library.collection(mostPlayedId)!,
      ...library.playlists
    ];
    return ListView(padding: EdgeInsets.fromLTRB(20, 16, 20, bottom), children: [
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text('Playlists', style: Theme.of(context).textTheme.headlineSmall),
            FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('New playlist'),
                onPressed: () async {
                  final id = await createPlaylist(context, ref);
                  if (id != null) onGo(PageKind.collection, id);
                }),
          ]),
      const SizedBox(height: 16),
      Wrap(spacing: 16, runSpacing: 16, children: [
        for (final p in all)
          SizedBox(
            width: 160,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onGo(PageKind.collection, p.id),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PlaylistArt(p, size: 160, radius: 12),
                const SizedBox(height: 8),
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(songCount(p.tracks.length)),
              ]),
            ),
          ),
      ]),
    ]);
  }
}

class CollectionPage extends ConsumerWidget {
  const CollectionPage(
      {super.key,
      required this.id,
      required this.onPlayOne,
      required this.onPlayAll,
      required this.onGo,
      required this.playingId,
      required this.player,
      required this.bottom});
  final String id;
  final ValueChanged<Track> onPlayOne;
  final void Function(List<Track> songs, {required bool shuffle}) onPlayAll;
  final void Function(PageKind kind, [String? id]) onGo;
  final String? playingId;
  final AudioPlayer player;
  final double bottom;

  Future<void> changeCover(BuildContext context, WidgetRef ref) async {
    final library = ref.read(libraryProvider.notifier);
    final image = await pickImage(context);
    if (image == null) return;
    try {
      await library.setCover(id, image);
    } catch (e) {
      debugPrint('Could not change the cover: $e');
      if (context.mounted) showMessage(context, 'Could not use that image. Try another one.');
    }
  }

  Future<void> delete(BuildContext context, WidgetRef ref, Playlist p) async {
    final library = ref.read(libraryProvider.notifier);
    final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: Text('Delete ${p.name}?'),
              content: const Text('The songs stay on YouTube and in other playlists.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, true), child: const Text('Delete')),
              ],
            ));
    if (yes != true) return;
    onGo(PageKind.playlists);
    await library.delete(p.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final p = library.collection(id);
    if (p == null) return const Center(child: Text('This playlist no longer exists.'));
    final custom = id != favoritesId && id != mostPlayedId;
    final theme = Theme.of(context);
    final songs = p.tracks;
    return ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottom),
        itemCount: songs.length + 1,
        itemBuilder: (_, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Wrap(
                  spacing: 24,
                  runSpacing: 16,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    PlaylistArt(p, size: 200, radius: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineMedium),
                        Text('Playlist • ${songCount(songs.length)}'),
                        const SizedBox(height: 16),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          FilledButton.icon(
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('Play'),
                              onPressed:
                                  songs.isEmpty ? null : () => onPlayAll(songs, shuffle: false)),
                          OutlinedButton.icon(
                              icon: const Icon(Icons.shuffle),
                              label: const Text('Shuffle'),
                              onPressed:
                                  songs.isEmpty ? null : () => onPlayAll(songs, shuffle: true)),
                          if (custom)
                            PopupMenuButton<VoidCallback>(
                              tooltip: 'Manage playlist',
                              onSelected: (action) => action(),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                    value: () => renamePlaylist(context, ref, p),
                                    child: const Text('Rename')),
                                if (!isAndroid)
                                  PopupMenuItem(
                                    value: () => changeCover(context, ref),
                                    child: const Text('Change cover')),
                                if (p.cover != null)
                                  PopupMenuItem(
                                      value: () =>
                                          ref.read(libraryProvider.notifier).setCover(id, null),
                                      child: const Text('Remove cover')),
                                PopupMenuItem(
                                    value: () => delete(context, ref, p),
                                    child: const Text('Delete playlist')),
                              ],
                            ),
                        ]),
                        if (songs.isEmpty)
                          const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: Text('No songs yet. Use the ⋮ menu on any song to add it.')),
                      ]),
                    ),
                  ]),
            );
          }
          final t = songs[i - 1];
          final active = t.videoId == playingId;
          return ListTile(
            key: ValueKey(t.videoId),
            selected: active,
            leading: active
                ? PlayingArt(t.thumbnail, player: player, size: 48)
                : Art(t.thumbnail, size: 48),
            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(t.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => onPlayOne(t),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              DownloadedBadge(t.videoId),
              TrackMenu(t, extra: {
                if (custom)
                  'Remove from this playlist': () =>
                      ref.read(libraryProvider.notifier).remove(id, t.videoId),
              }),
            ]),
          );
        });
  }
}
