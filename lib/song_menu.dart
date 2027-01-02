import 'dart:ui' show ImageByteFormat;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/download_providers.dart';
import 'services/platform_support.dart';
import 'services/library_store.dart';
import 'services/metadata.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Player actions, filled in by the home screen.
class SongActions {
  ValueChanged<Track>? playNext, addToQueue, startRadio, openArtist;
  VoidCallback? blocked;
  bool Function() isRadio = () => false;
}

final songActionsProvider = Provider((ref) => SongActions());

const _blockKey = 'blocked';

String _artistKey(Track t) => 'a:${cleanArtist(t.channel).toLowerCase()}';

bool isBlocked(Set<String> blocked, Track t) =>
    blocked.contains('v:${t.videoId}') || blocked.contains(_artistKey(t));

class BlockList extends StateNotifier<Set<String>> {
  BlockList() : super(const {}) {
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(_blockKey);
      if (mounted && saved != null) state = {...state, ...saved};
    } catch (e) {
      debugPrint('Could not read the block list: $e');
    }
  }

  Future<void> set(Set<String> next) async {
    state = next;
    try {
      await (await SharedPreferences.getInstance()).setStringList(_blockKey, next.toList());
    } catch (e) {
      debugPrint('Could not save the block list: $e');
    }
  }
}

final blockProvider = StateNotifierProvider<BlockList, Set<String>>((ref) => BlockList());

Future<void> showSongMenu(BuildContext context, WidgetRef ref, Track track,
    Map<String, VoidCallback> extra) async {
  final actions = ref.read(songActionsProvider);
  final favorite = ref.read(libraryProvider).isFavorite(track.videoId);
  final saved = ref.read(downloadStoreProvider).record(track.videoId) != null;

  VoidCallback? on(ValueChanged<Track>? action) =>
      action == null ? null : () => action(track);

  Future<void> download() async {
    final manager = ref.read(downloadManagerProvider);
    try {
      if (saved) {
        await manager.remove(track.videoId);
        return;
      }
      showMessage(context, 'Downloading ${track.title}');
      final error = (await manager.start(track)).error;
      if (error != null && context.mounted) showMessage(context, error);
    } catch (e) {
      debugPrint('Download action failed: $e');
      if (context.mounted) showMessage(context, 'Could not change the download.');
    }
  }

  Future<void> block() async {
    final key = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(title: const Text('Block'), children: [
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, 'v:${track.videoId}'),
                  child: const Text('This song')),
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, _artistKey(track)),
                  child: Text('Artist: ${cleanArtist(track.channel)}')),
            ]));
    if (key == null || !context.mounted) return;
    final list = ref.read(blockProvider.notifier);
    final before = ref.read(blockProvider);
    list.set({...before, key});
    actions.blocked?.call();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Blocked'),
        action: SnackBarAction(label: 'Undo', onPressed: () => list.set(before))));
  }

  Future<void> share() async {
    await Clipboard.setData(ClipboardData(text: track.page));
    if (context.mounted) showMessage(context, 'Link copied.');
  }

  final entries = <(IconData, String, VoidCallback?)>[
    (
      favorite ? Icons.favorite : Icons.favorite_border,
      favorite ? 'Unlike' : 'Like',
      () => ref.read(libraryProvider.notifier).toggleFavorite(track)
    ),
    if (!isAndroid)
      (
        saved ? Icons.download_done : Icons.download_outlined,
        saved ? 'Remove download' : 'Download',
        download
      ),
    (Icons.playlist_add, 'Add to a playlist', () => addToPlaylist(context, ref, track)),
    (Icons.playlist_play, 'Play next', on(actions.playNext)),
    (Icons.queue_music, 'Add to queue', actions.isRadio() ? null : on(actions.addToQueue)),
    (Icons.person_outline, 'Artists', on(actions.openArtist)),
    (Icons.album_outlined, 'No album', null),
    (Icons.radio, 'Start radio', on(actions.startRadio)),
    (Icons.block, 'Block song or artist', block),
    (Icons.share_outlined, 'Share', share),
    (
      Icons.image_outlined,
      'Share as image',
      () => showDialog<void>(context: context, builder: (_) => _ShareCard(track))
    ),
    for (final e in extra.entries) (Icons.chevron_right, e.key, e.value),
  ];

  final chosen = await showDialog<VoidCallback>(
      context: context,
      barrierColor: Colors.black45,
      builder: (_) => _SongSheet(track, entries));
  if (chosen != null && context.mounted) chosen();
}

class _SongSheet extends ConsumerWidget {
  const _SongSheet(this.track, this.entries);
  final Track track;
  final List<(IconData, String, VoidCallback?)> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeProvider);
    return Theme(
      data: (current.light ? themeById('black') : current).data,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: GlassSurface(
            corner: 24,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) > 200) Navigator.pop(context);
                },
                child: Column(children: [
                  Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: Colors.white38, borderRadius: BorderRadius.circular(2))),
                  ListTile(
                      leading: Art(track.thumbnail, size: 48),
                      title: Text(track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle:
                          Text(track.channel, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ]),
              ),
              const Divider(),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    for (final (icon, label, action) in entries)
                      ListTile(
                          dense: true,
                          enabled: action != null,
                          leading: Icon(icon),
                          title: Text(label),
                          onTap: () => Navigator.pop(context, action)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ShareCard extends StatefulWidget {
  const _ShareCard(this.track);
  final Track track;
  @override
  State<_ShareCard> createState() => _ShareCardState();
}

class _ShareCardState extends State<_ShareCard> {
  final card = GlobalKey();

  Future<void> save() async {
    try {
      final box = card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ImageByteFormat.png);
      image.dispose();
      final place = await getSaveLocation(
          suggestedName: 'harmonica-${widget.track.videoId}.png',
          acceptedTypeGroups: const [
            XTypeGroup(label: 'PNG', extensions: ['png'])
          ]);
      if (place == null || data == null) return;
      await XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')
          .saveTo(place.path);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('Could not save the image: $e');
      if (mounted) showMessage(context, 'Could not save the image.');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        content: RepaintBoundary(
          key: card,
          child: Container(
            width: 280,
            color: const Color(0xFF131316),
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Art(widget.track.thumbnail, size: 240, radius: 16),
              const SizedBox(height: 12),
              Text(widget.track.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              Text(widget.track.channel,
                  maxLines: 1, style: const TextStyle(color: Colors.white70)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: save, child: const Text('Save image')),
        ],
      );
}
