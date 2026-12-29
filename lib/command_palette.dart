import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'eq_section.dart';
import 'home_page.dart' show topArtistsProvider;
import 'services/genres.dart';
import 'services/library.dart';
import 'services/library_store.dart';
import 'services/sleep_timer.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'sidebar.dart';

/// True when every word of [query] appears in [text].
bool paletteMatch(String query, String text) {
  final lower = text.toLowerCase();
  return query.toLowerCase().split(' ').every(lower.contains);
}

/// Opens the Ctrl+K overlay, then runs whatever was chosen.
Future<void> showCommandPalette(BuildContext context,
    {required List<Track> queued,
    required ValueChanged<Track> onSong,
    required ValueChanged<Track> onArtist,
    required void Function(PageKind, [String?]) onGo,
    required ValueChanged<String> onSearch,
    required SleepTimer? sleep,
    required VoidCallback? onClearQueue}) async {
  final run = await showDialog<VoidCallback>(
      context: context,
      barrierColor: Colors.black38,
      builder: (_) => _Palette(
          queued: queued,
          onSong: onSong,
          onArtist: onArtist,
          onGo: onGo,
          onSearch: onSearch,
          onEqualizer: () => _showEqualizer(context),
          sleep: sleep,
          onClearQueue: onClearQueue));
  run?.call();
}

void _showEqualizer(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const Dialog(
        child: SizedBox(
            width: 460,
            child: SingleChildScrollView(
                padding: EdgeInsets.all(16), child: EqualizerSection()))));

class _Item {
  const _Item(this.icon, this.title, this.kind, this.run, {this.stay = false});
  final IconData icon;
  final String title, kind;
  final VoidCallback run;

  /// Runs inside the palette instead of closing it.
  final bool stay;
}

class _Palette extends ConsumerStatefulWidget {
  const _Palette(
      {required this.queued,
      required this.onSong,
      required this.onArtist,
      required this.onGo,
      required this.onSearch,
      required this.onEqualizer,
      required this.sleep,
      required this.onClearQueue});
  final List<Track> queued;
  final ValueChanged<Track> onSong, onArtist;
  final void Function(PageKind, [String?]) onGo;
  final ValueChanged<String> onSearch;
  final VoidCallback onEqualizer;
  final SleepTimer? sleep;
  final VoidCallback? onClearQueue;

  @override
  ConsumerState<_Palette> createState() => _PaletteState();
}

class _PaletteState extends ConsumerState<_Palette> {
  static const rowHeight = 52.0;
  final text = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  int highlight = 0;
  bool pickingSleep = false;

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// Matches for [query], those starting with it first.
  List<T> best<T>(Iterable<T> all, String query, String Function(T) name,
      {String Function(T)? extra, int limit = 4}) {
    final found = [
      for (final x in all)
        if (paletteMatch(query, '${name(x)} ${extra?.call(x) ?? ''}')) x
    ];
    bool starts(T x) => name(x).toLowerCase().startsWith(query.toLowerCase());
    return [...found.where(starts), ...found.where((x) => !starts(x))].take(limit).toList();
  }

  List<_Item> items() {
    final sleep = widget.sleep;
    if (pickingSleep && sleep != null) {
      return [
        for (final (label, time) in sleepPresets)
          _Item(Icons.bedtime_outlined, label, 'Sleep timer', () => sleep.start(time)),
        if (sleep.active)
          _Item(Icons.close, 'Cancel sleep timer', sleep.label, sleep.cancel),
      ];
    }
    final query = text.text.trim();
    final library = ref.watch(libraryProvider);
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final actions = [
      _Item(Icons.blur_on, 'Toggle Glass', 'Action',
          () => controller.change(settings.copyWith(glass: !settings.glass))),
      if (sleep != null)
        _Item(Icons.bedtime_outlined, 'Set Sleep Timer', 'Action', () {
          text.clear();
          setState(() {
            pickingSleep = true;
            highlight = 0;
          });
        }, stay: true),
      _Item(Icons.equalizer, 'Open EQ', 'Action', widget.onEqualizer),
      if (widget.onClearQueue != null)
        _Item(Icons.clear_all, 'Clear Queue', 'Action', widget.onClearQueue!),
    ];
    final playlists = [
      library.collection(favoritesId)!,
      library.collection(mostPlayedId)!,
      ...library.playlists,
    ];
    _Item playlist(Playlist p) => _Item(Icons.queue_music, p.name, 'Playlist',
        () => widget.onGo(PageKind.collection, p.id));
    if (query.isEmpty) return [...actions, ...playlists.map(playlist)];

    final songs = <String, Track>{};
    for (final t in [
      ...widget.queued,
      ...library.favorites,
      for (final p in library.playlists) ...p.tracks,
      ...library.history,
      ...library.mostPlayed,
    ]) {
      songs.putIfAbsent(t.videoId, () => t);
    }
    // Only artists already loaded on Home: typing never starts a lookup.
    final top = ref.exists(topArtistsProvider)
        ? ref.read(topArtistsProvider).valueOrNull
        : null;
    final artists = <String, _Item>{
      for (final a in top ?? const [])
        a.name.toLowerCase(): _Item(
            Icons.person,
            a.name,
            'Artist',
            () => widget.onGo(
                PageKind.artist, '${a.channelId}|${a.name}|${a.subscribers}|${a.avatar}')),
    };
    for (final t in songs.values) {
      artists.putIfAbsent(t.channel.toLowerCase(),
          () => _Item(Icons.person, t.channel, 'Artist', () => widget.onArtist(t)));
    }
    final byName = <String, Genre>{};
    for (final g in allGenres) {
      byName.putIfAbsent(g.name, () => g);
    }
    return [
      for (final t in best<Track>(songs.values, query, (t) => t.title,
          extra: (t) => t.channel, limit: 6))
        _Item(Icons.music_note, t.title, t.channel, () => widget.onSong(t)),
      ...best<_Item>(artists.values, query, (a) => a.title),
      ...best<Playlist>(playlists, query, (p) => p.name).map(playlist),
      for (final g in best<Genre>(byName.values, query, (g) => g.name))
        _Item(Icons.category_outlined, g.name, 'Genre',
            () => widget.onGo(PageKind.genre, g.id)),
      ...best<_Item>(actions, query, (a) => a.title),
      _Item(Icons.search, 'Search YouTube for "$query"', 'Search',
          () => widget.onSearch(query)),
    ];
  }

  void choose(_Item item) {
    if (item.stay) {
      item.run();
      focus.requestFocus();
    } else {
      Navigator.pop(context, item.run);
    }
  }

  void move(int by, int count) {
    if (count == 0) return;
    setState(() => highlight = (highlight + by) % count);
    if (!scroll.hasClients) return;
    final top = highlight * rowHeight;
    final view = scroll.position.viewportDimension;
    if (top < scroll.offset) {
      scroll.jumpTo(top);
    } else if (top + rowHeight > scroll.offset + view) {
      scroll.jumpTo(top + rowHeight - view);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = items();
    final selected = highlight.clamp(0, list.isEmpty ? 0 : list.length - 1);
    final scheme = Theme.of(context).colorScheme;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1, list.length),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1, list.length),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true, includeRepeats: false):
            () => Navigator.pop(context),
      },
      child: Align(
        alignment: const Alignment(0, -0.6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 420),
            child: GlassSurface(
              popup: true,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: text,
                  focusNode: focus,
                  autofocus: true,
                  decoration: InputDecoration(
                      hintText: pickingSleep
                          ? 'Choose a sleep time'
                          : 'Search songs, artists, playlists, genres or actions',
                      prefixIcon: const Icon(Icons.search),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(vertical: 16)),
                  onChanged: (_) => setState(() {
                    highlight = 0;
                    pickingSleep = false;
                    if (scroll.hasClients) scroll.jumpTo(0);
                  }),
                  // Unlike onSubmitted, this keeps the cursor in the box.
                  onEditingComplete: () {
                    if (list.isNotEmpty) choose(list[selected]);
                  },
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.builder(
                    controller: scroll,
                    shrinkWrap: true,
                    itemExtent: rowHeight,
                    itemCount: list.length,
                    itemBuilder: (_, i) => ListTile(
                      dense: true,
                      selected: i == selected,
                      selectedTileColor: scheme.primaryContainer,
                      leading: Icon(list[i].icon, size: 20),
                      title: Text(list[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle:
                          Text(list[i].kind, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => choose(list[i]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
