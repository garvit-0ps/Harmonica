import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import 'services/music_filter.dart';
import 'services/youtube_service.dart';
import 'widgets.dart';

const _key = 'search_history';

/// Newest first, no case-insensitive duplicates, at most 15.
List<String> addToHistory(List<String> history, String query) {
  final q = query.trim();
  if (q.isEmpty) return history;
  return [q, ...history.where((h) => h.toLowerCase() != q.toLowerCase())].take(15).toList();
}

Future<List<String>> loadHistory() async {
  try {
    final saved = (await SharedPreferences.getInstance()).get(_key);
    if (saved is! List) return [];
    return saved.whereType<String>().toList().reversed.fold<List<String>>([], addToHistory);
  } catch (e) {
    debugPrint('Could not read search history: $e');
    return [];
  }
}

class SearchHistory extends StateNotifier<List<String>> {
  SearchHistory([super.initial = const []]);
  Future<void> _saving = Future.value();

  void add(String query) => _set(addToHistory(state, query));
  void remove(String query) => _set(state.where((h) => h != query).toList());
  void clear() => _set([]);

  void _set(List<String> next) {
    state = next;
    // Writes run one after another, so an older list cannot overwrite a newer one.
    _saving = _saving.then((_) async {
      try {
        await (await SharedPreferences.getInstance()).setStringList(_key, next);
      } catch (e) {
        debugPrint('Could not save search history: $e');
      }
    });
  }
}

final historyProvider =
    StateNotifierProvider<SearchHistory, List<String>>((ref) => SearchHistory());

/// Separate client, so playback is never touched.
final suggestionClientProvider = Provider((ref) {
  final client = YoutubeExplode();
  ref.onDispose(client.close);
  return client;
});

class SearchBox extends ConsumerStatefulWidget {
  const SearchBox(
      {super.key, required this.onSearch, required this.onPlay, this.focusNode});
  final ValueChanged<Track> onPlay;
  final ValueChanged<String> onSearch;

  /// Lets the sidebar put the cursor in the box.
  final FocusNode? focusNode;
  @override
  ConsumerState<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends ConsumerState<SearchBox> {
  final text = TextEditingController();
  late final FocusNode focus = widget.focusNode ?? FocusNode();
  final link = LayerLink();
  final overlay = OverlayPortalController();
  final highlightKey = GlobalKey();
  List<String> suggestions = [];
  Timer? debounce, songDebounce;
  List<Track> songs = [];
  int request = 0, highlight = -1;
  bool open = false;

  @override
  void initState() {
    super.initState();
    overlay.show();
    focus.addListener(() {
      if (!focus.hasFocus) {
        dismiss();
      } else if (!open) {
        changed(text.text);
      }
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    songDebounce?.cancel();
    request++;
    text.dispose();
    if (widget.focusNode == null) focus.dispose();
    super.dispose();
  }

  List<String> items(List<String> history) {
    final q = text.text.trim();
    if (q.isEmpty) return history;
    return q.length < 2 ? const [] : suggestions;
  }

  /// Called for typing only. Setting the text from code does not trigger it.
  void changed(String value) {
    debounce?.cancel();
    songDebounce?.cancel();
    final mine = ++request;
    setState(() {
      open = true;
      highlight = -1;
      suggestions = [];
      songs = [];
    });
    final q = value.trim();
    if (q.length < 2) return;
    songDebounce = Timer(const Duration(milliseconds: 400), () => findSongs(q, mine));
    debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = await ref
            .read(suggestionClientProvider)
            .search
            .getQuerySuggestions(q)
            .timeout(const Duration(seconds: 5));
        if (!mounted || mine != request) return;
        setState(() => suggestions =
            found.where((s) => s.trim().isNotEmpty).toSet().take(8).toList());
      } catch (e) {
        debugPrint('No suggestions: ${e.runtimeType}');
      }
    });
  }

  Future<void> findSongs(String q, int mine) async {
    try {
      final found = await ref
          .read(suggestionClientProvider)
          .search
          .search(q)
          .timeout(const Duration(seconds: 10));
      if (!mounted || mine != request) return;
      setState(() {
        highlight = -1;
        songs = [
          for (final v in found)
            if (!v.isLive && isSong(v.title, v.duration))
              Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
        ].take(4).toList();
      });
    } catch (e) {
      debugPrint('No song matches: ${e.runtimeType}');
    }
  }

  void play(Track track) {
    dismiss();
    focus.unfocus();
    widget.onPlay(track);
  }

  void dismiss() {
    songDebounce?.cancel();
    debounce?.cancel();
    request++;
    if (!mounted) return;
    setState(() {
      open = false;
      highlight = -1;
    });
  }

  void submit(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    text.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    dismiss();
    focus.unfocus();
    ref.read(historyProvider.notifier).add(q);
    widget.onSearch(q);
  }

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !open) return KeyEventResult.ignored;
    final list = items(ref.read(historyProvider));
    final count = songs.length + list.length;
    if (count == 0) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      dismiss();
      return KeyEventResult.handled;
    }
    final step = key == LogicalKeyboardKey.arrowDown
        ? 1
        : key == LogicalKeyboardKey.arrowUp
            ? -1
            : 0;
    if (step == 0) return KeyEventResult.ignored;
    setState(() => highlight =
        highlight < 0 && step < 0 ? count - 1 : (highlight + step) % count);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = highlightKey.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.5);
    });
    return KeyEventResult.handled;
  }

  Widget dropdown(List<String> list, bool recent) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = (MediaQuery.sizeOf(context).height - 180).clamp(120.0, 400.0);
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (recent)
              ListTile(
                  dense: true,
                  title: const Text('Recent searches'),
                  trailing: TextButton(
                      onPressed: () => ref.read(historyProvider.notifier).clear(),
                      child: const Text('Clear all'))),
            // Playable songs first, then text suggestions. Both share the highlight.
            for (var i = 0; i < songs.length; i++)
              ListTile(
                key: i == highlight ? highlightKey : null,
                selected: i == highlight,
                selectedTileColor: scheme.primaryContainer,
                leading: Art(songs[i].thumbnail, size: 44),
                title: Text(songs[i].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(songs[i].channel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                trailing: Text(formatTime(songs[i].duration!)),
                onTap: () => play(songs[i]),
              ),
            if (songs.isNotEmpty && list.isNotEmpty) const Divider(),
            for (var i = 0; i < list.length; i++)
              ListTile(
                key: i + songs.length == highlight ? highlightKey : null,
                dense: true,
                selected: i + songs.length == highlight,
                selectedTileColor: scheme.primaryContainer,
                leading: Icon(recent ? Icons.history : Icons.search, size: 18),
                title: Text(list[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: recent
                    ? IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          setState(() => highlight = -1);
                          ref.read(historyProvider.notifier).remove(list[i]);
                        })
                    : null,
                onTap: () => submit(list[i]),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = items(ref.watch(historyProvider));
    final recent = text.text.trim().isEmpty;
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder pill(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(32), borderSide: BorderSide(color: color));
    return TextFieldTapRegion(
      onTapOutside: (_) => dismiss(),
      child: LayoutBuilder(
        builder: (_, box) => OverlayPortal(
          controller: overlay,
          overlayChildBuilder: (_) => !open || (list.isEmpty && songs.isEmpty)
              ? const SizedBox.shrink()
              : Positioned(
                  width: box.maxWidth,
                  child: CompositedTransformFollower(
                    link: link,
                    showWhenUnlinked: false,
                    targetAnchor: Alignment.bottomLeft,
                    offset: const Offset(0, 6),
                    child: TextFieldTapRegion(child: ExcludeFocus(child: dropdown(list, recent))),
                  ),
                ),
          child: CompositedTransformTarget(
            link: link,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: onKey,
              child: TextField(
                controller: text,
                focusNode: focus,
                textInputAction: TextInputAction.search,
                onChanged: changed,
                onTap: () {
                  if (!open) changed(text.text);
                },
                onSubmitted: (value) {
                  final at = open ? highlight : -1;
                  if (at >= 0 && at < songs.length) {
                    play(songs[at]);
                  } else if (at >= songs.length && at - songs.length < list.length) {
                    submit(list[at - songs.length]);
                  } else {
                    submit(value);
                  }
                },
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHigh,
                  hintText: 'Search YouTube',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: text.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            text.clear();
                            focus.requestFocus();
                            changed('');
                          }),
                  enabledBorder: pill(scheme.outlineVariant),
                  focusedBorder: pill(scheme.primary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
