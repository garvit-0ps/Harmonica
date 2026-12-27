import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'popups.dart';
import 'search.dart';
import 'services/crossfade.dart';
import 'services/play_queue.dart';
import 'services/recommendations.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'startup.dart';
import 'theme.dart';

final youtubeProvider = Provider((ref) {
  final service = YoutubeService();
  ref.onDispose(service.close);
  return service;
});
final playerProvider = Provider((ref) {
  final player = AudioPlayer();
  ref.onDispose(player.dispose);
  return player;
});
/// The hidden second player, used only for crossfading.
final sparePlayerProvider = Provider((ref) {
  final player = AudioPlayer();
  ref.onDispose(player.dispose);
  return player;
});

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();
  final logo = await loadLogo();
  final theme = await loadTheme(lightLogo: logo == Logo.light);
  final history = await loadHistory();
  final settings = await loadSettings();
  runApp(ProviderScope(overrides: [
    themeProvider.overrideWith((ref) => theme),
    historyProvider.overrideWith((ref) => SearchHistory(history)),
    settingsProvider.overrideWith((ref) => SettingsController(settings)),
    logoProvider.overrideWith((ref) {
      final choice = ref.watch(settingsProvider.select((s) => s.logo));
      final light = choice == 'auto' ? ref.watch(themeProvider).light : choice == 'light';
      return light ? Logo.light : Logo.dark;
    }),
  ], child: const HarmoniaApp()));
}

class HarmoniaApp extends ConsumerWidget {
  const HarmoniaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    return MaterialApp(
      title: 'Harmonia',
      debugShowCheckedModeBanner: false,
      theme: theme.data,
      themeAnimationDuration: const Duration(milliseconds: 200),
      home: const Startup(child: Home()),
    );
  }
}

enum Panel { settings, queue, lyrics }

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> {
  final queue = PlayQueue();
  final panelFocus = FocusNode();
  Panel? panel;
  List<Track> results = [];
  List<Track> tracks = [];
  String message = 'Search YouTube to begin.';
  String lastQuery = '';
  bool searching = false, resolving = false, ready = false, retried = false;
  bool failed = false, recommending = false;
  int searchRequest = 0, playRequest = 0, queueVersion = 0;
  DateTime? lastRecommendation;
  double lastVolume = 1;
  late final Crossfader fader;

  /// The player in charge. It changes after each crossfade.
  AudioPlayer get player => fader.active;

  @override
  void initState() {
    super.initState();
    final decks = [ref.read(playerProvider), ref.read(sparePlayerProvider)];
    fader = Crossfader(first: decks[0], second: decks[1], upNext: upNext, onSwap: swapped);
    for (final deck in decks) {
      deck.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace s) {
        debugPrint(describeError(e));
        if (!identical(deck, player)) {
          fader.spareFailed();
        } else if (ready) {
          recover(e);
        }
      });
      deck.processingStateStream.distinct().listen((state) {
        if (identical(deck, player) && state == ProcessingState.completed) finished();
      });
    }
  }

  @override
  void dispose() {
    queueVersion++;
    fader.dispose();
    panelFocus.dispose();
    super.dispose();
  }

  void toggle(Panel next) {
    setState(() => panel = panel == next ? null : next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && panel != null) panelFocus.requestFocus();
    });
  }

  void closePanel() => setState(() => panel = null);

  /// Appends similar songs when the queue is nearly finished.
  Future<void> extendQueue() async {
    if (!ref.read(settingsProvider).endless || recommending || tracks.isEmpty) return;
    if (queue.repeat != Repeat.off || queue.upcoming.length > 2) return;
    final last = lastRecommendation;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 30)) return;
    recommending = true;
    lastRecommendation = DateTime.now();
    final version = queueVersion;
    final current = tracks[queue.index];
    try {
      final found =
          await similarTracks(ref.read(suggestionClientProvider), current, List.of(tracks));
      if (!mounted || version != queueVersion) return;
      if (!ref.read(settingsProvider).endless) return;
      if (tracks[queue.index].videoId != current.videoId) return;
      final ids = {for (final t in tracks) t.videoId};
      final fresh = found.where((t) => !ids.contains(t.videoId)).toList();
      if (fresh.isEmpty) return;
      setState(() {
        tracks = [...tracks, ...fresh];
        queue.extend(fresh.length);
      });
      // The last song may have ended while we were searching.
      if (ready && player.processingState == ProcessingState.completed) load(queue.next);
    } catch (e) {
      debugPrint('No recommendations: ${e.runtimeType}');
    } finally {
      recommending = false;
    }
  }

  /// The song to crossfade into, if a crossfade should happen.
  Track? upNext() {
    if (!ref.read(settingsProvider).crossfade || !ready || tracks.isEmpty) return null;
    if (queue.repeat == Repeat.one) return null;
    final i = queue.next;
    return i == null || i == queue.index ? null : tracks[i];
  }

  /// A crossfade finished: the new song is now the current one.
  void swapped(String videoId) {
    final i = tracks.indexWhere((t) => t.videoId == videoId);
    if (!mounted || i < 0) return;
    playRequest++;
    setState(() {
      queue.index = i;
      ready = true;
      resolving = false;
      retried = false;
    });
    extendQueue();
  }

  void say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(text), duration: const Duration(seconds: 20), showCloseIcon: true));
  }

  Future<void> search(String words) async {
    final mine = ++searchRequest;
    lastQuery = words;
    setState(() {
      searching = true;
      failed = false;
      panel = null;
      message = '';
      results = [];
    });
    try {
      final found = await ref.read(youtubeProvider).search(words);
      if (!mounted || mine != searchRequest) return;
      setState(() {
        results = found;
        message = found.isEmpty ? 'No results. Try different words.' : '';
      });
    } catch (e) {
      debugPrint(describeError(e));
      if (mounted && mine == searchRequest) {
        setState(() {
          failed = true;
          message = describeError(e);
        });
      }
    } finally {
      if (mounted && mine == searchRequest) setState(() => searching = false);
    }
  }

  Future<void> load(int? i, {Duration at = Duration.zero, bool retry = false}) async {
    if (i == null || !mounted) return;
    fader.reset();
    final mine = ++playRequest;
    bool stale() => !mounted || mine != playRequest;
    setState(() {
      queue.index = i;
      ready = false;
      resolving = true;
      retried = retry;
    });
    try {
      await player.stop();
      if (stale()) return;
      final stream = await ref.read(youtubeProvider).audioUrl(tracks[i].videoId);
      if (stale()) return;
      await player
          .setAudioSource(AudioSource.uri(stream.url, headers: stream.headers),
              initialPosition: at)
          .timeout(const Duration(seconds: 30));
      if (stale()) return;
      setState(() {
        ready = true;
        resolving = false;
      });
      player.play();
      extendQueue();
    } catch (e) {
      debugPrint(describeError(e));
      if (stale()) return;
      // The URL resolved but would not open: extract a fresh one once.
      if (!retry && e is! ExtractionException) {
        await load(i, at: at, retry: true);
        return;
      }
      setState(() => resolving = false);
      say(describeError(e));
    }
  }

  /// Gets a fresh URL once, in case the old one expired.
  void recover(Object e) {
    if (!retried) {
      load(queue.index, at: player.position, retry: true);
    } else {
      setState(() => ready = false);
      say(describeError(e));
    }
  }

  void finished() {
    if (!ready) return;
    // The old song ended during a fade: hand over now.
    if (fader.completeNow()) return;
    final length = tracks[queue.index].duration;
    final endedEarly = length != null && length - player.position > const Duration(seconds: 15);
    if (endedEarly && !retried) {
      load(queue.index, at: player.position, retry: true);
    } else {
      load(queue.afterEnd);
    }
  }

  void togglePlay() {
    if (!ready || player.processingState == ProcessingState.completed) {
      load(queue.index);
    } else if (player.playing) {
      fader.interrupt();
      player.pause();
    } else {
      player.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => s.endless), (_, on) {
      queueVersion++;
      lastRecommendation = null;
      if (on) extendQueue();
    });
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): closePanel},
        child: LayoutBuilder(builder: (_, box) {
          final wide = box.maxWidth >= 900;
          final dock = wide ? 124.0 : 176.0;
          return Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                const LogoSelector(),
                const SizedBox(width: 16),
                Expanded(
                    child: Center(
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: SearchBox(onSearch: search)))),
                const SizedBox(width: 8),
                const ThemeButton(),
                IconButton(
                    tooltip: 'Settings',
                    isSelected: panel == Panel.settings,
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => toggle(Panel.settings)),
              ]),
            ),
            const Divider(),
            // Results run behind the dock, so the glass has something to blur.
            Expanded(
                child: Stack(children: [
              Positioned.fill(child: resultsPanel(dock)),
              if (panel != null)
                Positioned.fill(
                    bottom: dock,
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque, onTap: closePanel)),
              Positioned(
                  top: 8,
                  right: 8,
                  bottom: dock,
                  width: box.maxWidth < 376 ? box.maxWidth - 16 : 360,
                  child: Focus(
                    focusNode: panelFocus,
                    child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        transitionBuilder: (child, animation) => SlideTransition(
                            position: Tween(begin: const Offset(0.15, 0), end: Offset.zero)
                                .animate(animation),
                            child: FadeTransition(opacity: animation, child: child)),
                        child: panelView()),
                  )),
              Positioned(
                  left: 8,
                  right: 8,
                  bottom: 8,
                  height: dock - 8,
                  child: playerDock(wide)),
            ])),
          ]);
        }),
      ),
    );
  }

  Widget panelView() {
    final Widget? content = switch (panel) {
      null => null,
      Panel.settings => const SettingsView(),
      Panel.queue => QueueView(tracks: tracks, queue: queue, onSelect: load),
      Panel.lyrics => tracks.isEmpty
          ? null
          : LyricsView(
              key: ValueKey(tracks[queue.index].videoId),
              track: tracks[queue.index],
              onClose: closePanel),
    };
    if (content == null) return const SizedBox.shrink();
    return SizedBox.expand(key: ValueKey(panel), child: GlassSurface(popup: true, child: content));
  }

  Widget thumbnail(String url, double width) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(url,
            width: width,
            height: width * 9 / 16,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => SizedBox(
                width: width, height: width * 9 / 16, child: const Icon(Icons.music_note))),
      );

  Widget resultsPanel(double bottom) {
    if (searching) return const Center(child: CircularProgressIndicator());
    if (message.isNotEmpty) {
      return Center(
          child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, 24, 24, bottom),
              child: Column(children: [
                Icon(failed ? Icons.error_outline : Icons.library_music_outlined, size: 48),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                if (failed) ...[
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => search(lastQuery), child: const Text('Retry')),
                ],
              ])));
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
        padding: EdgeInsets.fromLTRB(12, 12, 12, bottom),
        itemCount: results.length,
        itemBuilder: (_, i) {
          final t = results[i];
          final active = tracks.isNotEmpty && tracks[queue.index].videoId == t.videoId;
          final length = t.duration == null ? '' : ' • ${formatTime(t.duration!)}';
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: active ? scheme.primaryContainer : scheme.surface,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: thumbnail(t.thumbnail, 88),
                title: Text(t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle:
                    Text('${t.channel}$length', maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  queueVersion++;
                  lastRecommendation = null;
                  tracks = [t];
                  queue.start(1, 0);
                  load(0);
                },
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (active) Icon(Icons.graphic_eq, color: scheme.primary),
                  IconButton(
                      tooltip: 'Open on YouTube',
                      icon: const Icon(Icons.open_in_new, size: 18),
                      onPressed: () async {
                        if (!await launchUrl(Uri.parse(t.page))) say('Could not open ${t.page}');
                      }),
                ]),
              ),
            ),
          );
        });
  }

  Widget playerDock(bool wide) {
    final track = tracks.isEmpty ? null : tracks[queue.index];
    final info = Row(children: [
      track == null ? const Icon(Icons.music_note, size: 36) : thumbnail(track.thumbnail, 72),
      const SizedBox(width: 12),
      Expanded(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Text(track?.title ?? 'Nothing playing',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (track != null)
              Text(track.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
    ]);
    final volume = ValueListenableBuilder<double>(
        valueListenable: fader.volume,
        builder: (_, value, __) => Row(children: [
              IconButton(
                  tooltip: value == 0 ? 'Unmute' : 'Mute',
                  icon: Icon(value == 0 ? Icons.volume_off : Icons.volume_up),
                  onPressed: () {
                    if (value > 0) {
                      lastVolume = value;
                      fader.setVolume(0);
                    } else {
                      fader.setVolume(lastVolume);
                    }
                  }),
              Expanded(child: Slider(value: value, onChanged: fader.setVolume)),
            ]));
    return GlassSurface(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: wide
            ? Row(children: [
                Expanded(flex: 3, child: info),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: controls()),
                const SizedBox(width: 16),
                SizedBox(width: 190, child: volume),
              ])
            : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(children: [Expanded(child: info), SizedBox(width: 180, child: volume)]),
                controls(),
              ]),
      ),
    );
  }

  Widget controls() => StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (_, __) => StreamBuilder<PlayerState>(
          stream: player.playerStateStream,
          builder: (_, ___) {
            final total = ready
                ? player.duration ?? tracks[queue.index].duration ?? Duration.zero
                : Duration.zero;
            final position = player.position > total ? total : player.position;
            final state = player.processingState;
            final busy = resolving || (ready && state == ProcessingState.buffering);
            final playing = ready && player.playing && state != ProcessingState.completed;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip: 'Shuffle',
                    isSelected: queue.shuffle,
                    icon: const Icon(Icons.shuffle),
                    selectedIcon: const Icon(Icons.shuffle_on_outlined),
                    onPressed: () => setState(queue.toggleShuffle)),
                IconButton(
                    tooltip: 'Previous',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: queue.previous == null ? null : () => load(queue.previous)),
                SizedBox(
                    width: 48,
                    height: 48,
                    child: busy
                        ? const Padding(
                            padding: EdgeInsets.all(10), child: CircularProgressIndicator())
                        : IconButton.filled(
                            tooltip: 'Play or pause',
                            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                            onPressed: tracks.isEmpty ? null : togglePlay)),
                IconButton(
                    tooltip: 'Next',
                    icon: const Icon(Icons.skip_next),
                    onPressed: queue.next == null ? null : () => load(queue.next)),
                IconButton(
                    tooltip: 'Repeat: ${queue.repeat.name}',
                    isSelected: queue.repeat != Repeat.off,
                    icon: const Icon(Icons.repeat),
                    selectedIcon: Icon(queue.repeat == Repeat.one
                        ? Icons.repeat_one_on_outlined
                        : Icons.repeat_on_outlined),
                    onPressed: () {
                      setState(queue.cycleRepeat);
                      extendQueue();
                    }),
                IconButton(
                    tooltip: 'Lyrics',
                    isSelected: panel == Panel.lyrics,
                    icon: const Icon(Icons.lyrics_outlined),
                    onPressed: tracks.isEmpty ? null : () => toggle(Panel.lyrics)),
                IconButton(
                    tooltip: 'Up Next',
                    isSelected: panel == Panel.queue,
                    icon: const Icon(Icons.queue_music),
                    onPressed: () => toggle(Panel.queue)),
              ]),
              Row(children: [
                Text(formatTime(position)),
                Expanded(
                    child: Slider(
                        max: total.inMilliseconds.toDouble(),
                        value: position.inMilliseconds.toDouble(),
                        onChanged: total == Duration.zero
                            ? null
                            : (v) {
                                fader.interrupt();
                                player.seek(Duration(milliseconds: v.round()));
                              })),
                Text(formatTime(total)),
              ]),
            ]);
          }));
}
