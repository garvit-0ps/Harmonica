import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'search.dart' show suggestionClientProvider;
import 'services/artists.dart';
import 'services/youtube_service.dart';
import 'widgets.dart';

final artistProfileProvider =
    FutureProvider.family<ArtistProfile, Artist>((ref, artist) async {
  final client = ref.watch(suggestionClientProvider);
  final top = await topArtists(client);
  final matched = top.firstWhere((a) => a.channelId == artist.channelId, orElse: () => artist);
  return loadArtist(client, matched);
});

class ArtistPage extends ConsumerWidget {
  const ArtistPage(
      {super.key, required this.artist, required this.onPlay, required this.onPlayAll, required this.bottom});
  final Artist artist;
  final ValueChanged<Track> onPlay;
  final void Function(List<Track> songs, {bool? shuffle}) onPlayAll;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(artistProfileProvider(artist));
    final scheme = Theme.of(context).colorScheme;
    return profile.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
          child: TextButton(
              onPressed: () => ref.invalidate(artistProfileProvider(artist)),
              child: const Text('Could not load this artist. Retry'))),
      data: (data) => ListView(padding: EdgeInsets.only(bottom: bottom), children: [
        Stack(children: [
          AspectRatio(
            aspectRatio: 16 / 5,
            child: data.banner == null
                ? Container(color: scheme.surfaceContainerHigh)
                : Image.network(data.banner!,
                    fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: scheme.surfaceContainerHigh)),
          ),
          Positioned(
            left: 20,
            bottom: 16,
            right: 20,
            child: Row(children: [
              CircleAvatar(radius: 36, backgroundImage: NetworkImage(data.artist.avatar)),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(data.artist.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                if (data.artist.subtitle.isNotEmpty) Text(data.artist.subtitle),
              ])),
            ]),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            FilledButton.icon(
                onPressed: data.songs.isEmpty ? null : () => onPlayAll(data.songs, shuffle: false),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Play')),
            const SizedBox(width: 8),
            OutlinedButton.icon(
                onPressed: data.songs.isEmpty ? null : () => onPlayAll(data.songs, shuffle: true),
                icon: const Icon(Icons.shuffle),
                label: const Text('Shuffle')),
          ]),
        ),
        if (data.songs.isNotEmpty) ...[
          const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Popular', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          for (final t in data.songs)
            ListTile(
              leading: Art(t.thumbnail, size: 48),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: t.duration == null ? null : Text(formatTime(t.duration!)),
              trailing: TrackMenu(t),
              onTap: () => onPlay(t),
            ),
        ] else
          const Padding(
              padding: EdgeInsets.all(16), child: Text('No songs found for this artist right now.')),
      ]),
    );
  }
}
