import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'services/library.dart';
import 'services/library_store.dart';
import 'services/youtube_service.dart';
import 'song_menu.dart';

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(text),
        // Floats above the player dock.
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 104),
        duration: const Duration(seconds: 6),
        showCloseIcon: true));
}

Widget _placeholder(BuildContext context, double? size, IconData icon, [Color? color]) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Icon(icon, color: color ?? scheme.primary, size: size == null ? 48 : size * 0.45));
}

/// A square picture. Without [size] it fills the space it is given.
class Art extends StatelessWidget {
  const Art(this.url, {super.key, this.size, this.radius = 8});
  final String url;
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(url,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (context, _, __) => _placeholder(context, size, Icons.music_note)),
      );
}

/// The chosen cover, else a collage of its songs, else an icon.
class PlaylistArt extends StatelessWidget {
  const PlaylistArt(this.playlist, {super.key, required this.size, this.radius = 8});
  final Playlist playlist;
  final double size, radius;

  Widget fallback(BuildContext context) {
    if (playlist.id == favoritesId) {
      return _placeholder(context, size, Icons.favorite, Colors.redAccent);
    }
    if (playlist.id == mostPlayedId) return _placeholder(context, size, Icons.graphic_eq);
    final songs = playlist.tracks;
    if (songs.isEmpty) return _placeholder(context, size, Icons.queue_music);
    if (songs.length < 4) return Art(songs.first.thumbnail, size: size, radius: 0);
    return SizedBox(
      width: size,
      height: size,
      child: Wrap(children: [
        for (final t in songs.take(4)) Art(t.thumbnail, size: size / 2, radius: 0),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cover = playlist.cover;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: cover == null
          ? fallback(context)
          : Image.file(File(cover),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (context, _, __) => fallback(context)),
    );
  }
}

String songCount(int n) => n == 1 ? '1 song' : '$n songs';

/// Null if the user cancels.
Future<Uint8List?> pickImage(BuildContext context) async {
  try {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Images', extensions: ['png', 'jpg', 'jpeg', 'webp'])
    ]);
    return await file?.readAsBytes();
  } catch (e) {
    debugPrint('Could not open the image: $e');
    if (context.mounted) showMessage(context, 'Could not open that image.');
    return null;
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial, required this.withCover});
  final String title, initial;
  final bool withCover;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final text = TextEditingController(text: widget.initial);
  Uint8List? image;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void save() {
    if (text.text.trim().isEmpty) return;
    Navigator.pop(context, (text.text.trim(), image));
  }

  @override
  Widget build(BuildContext context) {
    final picked = image;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: text,
              autofocus: true,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => save()),
          if (widget.withCover) ...[
            const SizedBox(height: 8),
            if (picked != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Image.memory(picked,
                    width: 120,
                    height: 120,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Text('That file is not an image.')),
              ),
            OutlinedButton.icon(
                icon: const Icon(Icons.image_outlined),
                label: const Text('Choose cover'),
                onPressed: () async {
                  final bytes = await pickImage(context);
                  if (bytes != null && mounted) setState(() => image = bytes);
                }),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
            onPressed: text.text.trim().isEmpty ? null : save, child: const Text('Save')),
      ],
    );
  }
}

/// Returns the new playlist's ID, or null if cancelled or it failed.
Future<String?> createPlaylist(BuildContext context, WidgetRef ref) async {
  final library = ref.read(libraryProvider.notifier);
  final result = await showDialog<(String, Uint8List?)>(
      context: context,
      builder: (_) => const _NameDialog(title: 'New playlist', initial: '', withCover: true));
  if (result == null) return null;
  try {
    return await library.create(result.$1, result.$2);
  } catch (e) {
    debugPrint('Could not create the playlist: $e');
    if (context.mounted) showMessage(context, 'Could not use that image. Try another one.');
    return null;
  }
}

Future<void> renamePlaylist(BuildContext context, WidgetRef ref, Playlist playlist) async {
  final library = ref.read(libraryProvider.notifier);
  final result = await showDialog<(String, Uint8List?)>(
      context: context,
      builder: (_) =>
          _NameDialog(title: 'Rename playlist', initial: playlist.name, withCover: false));
  if (result != null) library.rename(playlist.id, result.$1);
}

Future<void> addToPlaylist(BuildContext context, WidgetRef ref, Track track) async {
  const createNew = '';
  final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(title: const Text('Add to playlist'), children: [
            SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, createNew),
                child: const Row(
                    children: [Icon(Icons.add), SizedBox(width: 12), Text('New playlist')])),
            for (final p in ref.read(libraryProvider).playlists)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, p.id),
                  child: Row(children: [
                    PlaylistArt(p, size: 32),
                    const SizedBox(width: 12),
                    Expanded(child: Text(p.name, overflow: TextOverflow.ellipsis)),
                    if (p.contains(track.videoId)) const Icon(Icons.check, size: 18),
                  ])),
          ]));
  if (choice == null || !context.mounted) return;
  final id = choice == createNew ? await createPlaylist(context, ref) : choice;
  if (id == null || !context.mounted) return;
  final playlist = ref.read(libraryProvider).playlist(id);
  if (playlist == null) return;
  if (playlist.contains(track.videoId)) {
    showMessage(context, 'Already in ${playlist.name}.');
    return;
  }
  ref.read(libraryProvider.notifier).add(id, track);
  showMessage(context, 'Added to ${playlist.name}.');
}

/// The "more" button used for every song.
class TrackMenu extends ConsumerWidget {
  const TrackMenu(this.track, {super.key, this.extra = const {}, this.size = 20});
  final Track track;

  /// Extra entries: label and action.
  final Map<String, VoidCallback> extra;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
      tooltip: 'More',
      icon: Icon(Icons.more_vert, size: size),
      onPressed: () => showSongMenu(context, ref, track, extra));
}

/// Cover art of the current song, with a small equalizer on top.
class PlayingArt extends StatelessWidget {
  const PlayingArt(this.url, {super.key, required this.player, required this.size, this.radius = 8});
  final String url;
  final AudioPlayer player;
  final double size, radius;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Stack(children: [
          Art(url, size: size, radius: radius),
          Positioned.fill(
            child: DecoratedBox(
              // A light scrim keeps the white bars visible on pale covers.
              decoration: BoxDecoration(
                  color: Colors.black38, borderRadius: BorderRadius.circular(radius)),
              child: Center(
                child: StreamBuilder<bool>(
                    stream: player.playingStream,
                    builder: (_, __) => _Bars(playing: player.playing)),
              ),
            ),
          ),
        ]),
      );
}

class _Bars extends StatefulWidget {
  const _Bars({required this.playing});
  final bool playing;
  @override
  State<_Bars> createState() => _BarsState();
}

class _BarsState extends State<_Bars> with SingleTickerProviderStateMixin {
  late final move =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 500), value: 0.5);

  void sync() => widget.playing ? move.repeat(reverse: true) : move.stop();

  @override
  void initState() {
    super.initState();
    sync();
  }

  @override
  void didUpdateWidget(_Bars old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing) sync();
  }

  @override
  void dispose() {
    move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: move,
      builder: (_, __) => SizedBox(
            height: 18,
            child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final h in [move.value, 1 - move.value, 0.3 + move.value * 0.5])
                Container(
                    width: 3,
                    height: 4 + 14 * h,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    color: Colors.white),
            ]),
          ));
}
