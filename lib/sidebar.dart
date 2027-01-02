import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/library.dart';
import 'services/library_store.dart';
import 'widgets.dart';
import 'services/platform_support.dart';
import 'settings.dart';

enum PageKind { home, search, playlists, collection, genre, artist, downloads, mix, analytics }

/// Where the main area is. [id] is set for a collection.
typedef Destination = ({PageKind kind, String? id});

/// Full width, or an icon rail in small windows.
class Sidebar extends ConsumerWidget {
  const Sidebar({super.key, required this.current, required this.onGo, required this.rail});
  final Destination current;
  final void Function(PageKind kind, [String? id]) onGo;
  final bool rail;

  Widget row(BuildContext context,
      {required Widget leading,
      required String title,
      String? subtitle,
      required bool selected,
      required VoidCallback onTap}) {
    final scheme = Theme.of(context).colorScheme;
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 12, vertical: 8),
      child: rail
          ? Center(child: leading)
          : Row(children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                if (subtitle != null)
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ])),
            ]),
    );
    final inkTile = Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: content),
    );
    final tile = !selected
        ? inkTile
        : Consumer(builder: (context, ref, _) {
            final glass = ref.watch(settingsProvider.select((s) => s.glass));
            return glass
                ? GlassFinish(
                    radius: BorderRadius.circular(12),
                    blurSigma: 14,
                    fillColor: scheme.primary.withValues(alpha: 0.28),
                    child: inkTile,
                  )
                : Material(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(onTap: onTap, child: content),
                  );
          });
    return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: rail ? Tooltip(message: title, child: tile) : tile);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final scheme = Theme.of(context).colorScheme;
    bool at(PageKind kind, [String? id]) => current.kind == kind && current.id == id;

    Widget collection(Playlist p) => row(context,
        leading: PlaylistArt(p, size: 40),
        title: p.name,
        subtitle: 'Playlist • ${songCount(p.tracks.length)}',
        selected: at(PageKind.collection, p.id),
        onTap: () => onGo(PageKind.collection, p.id));

    Widget icon(IconData data) => SizedBox(width: 40, height: 28, child: Icon(data));

    return SizedBox(
      width: rail ? 72 : 240,
      child: ListView(padding: const EdgeInsets.all(8), children: [
        row(context,
            leading: icon(Icons.home_filled),
            title: 'Home',
            selected: at(PageKind.home),
            onTap: () => onGo(PageKind.home)),
        row(context,
            leading: icon(Icons.search),
            title: 'Search',
            selected: at(PageKind.search),
            onTap: () => onGo(PageKind.search)),
        row(context,
            leading: icon(Icons.radio),
            title: 'Mix',
            selected: at(PageKind.mix),
            onTap: () => onGo(PageKind.mix)),
        row(context,
            leading: icon(Icons.bar_chart),
            title: 'Analytics',
            selected: at(PageKind.analytics),
            onTap: () => onGo(PageKind.analytics)),
        const Divider(height: 17),
        Material(
          color: scheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.outlineVariant)),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!rail)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
                  child: Row(children: [
                    const Icon(Icons.library_music_outlined),
                    const SizedBox(width: 12),
                    const Expanded(
                        child: Text('Your Library',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w700))),
                    IconButton(
                        tooltip: 'New playlist',
                        icon: const Icon(Icons.add),
                        onPressed: () async {
                          final id = await createPlaylist(context, ref);
                          if (id != null) onGo(PageKind.collection, id);
                        }),
                  ]),
                ),
              row(context,
                  leading: icon(Icons.queue_music),
                  title: 'Playlists',
                  selected: at(PageKind.playlists),
                  onTap: () => onGo(PageKind.playlists)),
              if (!isAndroid)
                row(context,
                  leading: icon(Icons.download_done),
                  title: 'Downloads',
                  selected: at(PageKind.downloads),
                  onTap: () => onGo(PageKind.downloads)),
              collection(library.collection(favoritesId)!),
              collection(library.collection(mostPlayedId)!),
              for (final p in library.playlists) collection(p),
            ]),
          ),
        ),
      ]),
    );
  }
}
