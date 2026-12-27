import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'search.dart';
import 'services/play_queue.dart';
import 'services/youtube_service.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();
  final logo = await loadLogo();
  final theme = await loadTheme(lightLogo: logo == Logo.light);
  final history = await loadHistory();
  runApp(ProviderScope(overrides: [
    themeProvider.overrideWith((ref) => theme),
    historyProvider.overrideWith((ref) => SearchHistory(history)),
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

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> {
  final queue = PlayQueue();
  List<Track> results = [];
  List<Track> tracks = [];
  String message = 'Search YouTube to begin.';
  String lastQuery = '';
  bool searching = false, resolving = false, ready = false, retried = false;
  bool failed = false, showQueue = false;
  int searchRequest = 0, playRequest = 0;
  double lastVolume = 1;
  AudioPlayer get player => ref.read(playerProvider);

  @override
  void initState() {
    super.initState();
    player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace s) {
      debugPrint(describeError(e));
      if (ready) recover(e);
    });
    player.processingStateStream.distinct().listen((state) {
      if (state == ProcessingState.completed) finished();
    });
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
      showQueue = false;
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
    } else {
      player.playing ? player.pause() : player.play();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: LayoutBuilder(builder: (_, box) {
          final wide = box.maxWidth >= 850;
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
                if (!wide)
                  IconButton(
                      tooltip: showQueue ? 'Show results' : 'Show queue',
                      isSelected: showQueue,
                      icon: const Icon(Icons.queue_music),
                      onPressed: () => setState(() => showQueue = !showQueue)),
                const ThemeButton(),
              ]),
            ),
            const Divider(),
            Expanded(
                child: wide
                    ? Row(children: [
                        Expanded(child: resultsPanel()),
                        const VerticalDivider(width: 1),
                        SizedBox(width: 320, child: queuePanel()),
                      ])
                    : showQueue
                        ? queuePanel()
                        : resultsPanel()),
            playerDock(box.maxWidth >= 900),
          ]);
        }),
      );

  Widget thumbnail(String url, double width) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(url,
            width: width,
            height: width * 9 / 16,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => SizedBox(
                width: width, height: width * 9 / 16, child: const Icon(Icons.music_note))),
      );

  Widget resultsPanel() {
    if (searching) return const Center(child: CircularProgressIndicator());
    if (message.isNotEmpty) {
      return Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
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
        padding: const EdgeInsets.all(12),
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
                  tracks = List.of(results);
                  queue.start(tracks.length, i);
                  load(i);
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

  Widget queuePanel() => Material(
        color: Theme.of(context).colorScheme.surface,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
              title: const Text('Up Next'),
              subtitle: Text('${tracks.length} tracks'
                  '${queue.shuffle ? ' • shuffle on, play order differs' : ''}')),
          Expanded(
              child: tracks.isEmpty
                  ? const Center(child: Text('Play a result to fill the queue.'))
                  : ListView.builder(
                      itemCount: tracks.length,
                      itemBuilder: (_, i) => ListTile(
                          dense: true,
                          selected: i == queue.index,
                          selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
                          leading: thumbnail(tracks[i].thumbnail, 56),
                          title: Text(tracks[i].title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(tracks[i].channel,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => load(i)))),
        ]),
      );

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
    final volume = StreamBuilder<double>(
        stream: player.volumeStream,
        builder: (_, snapshot) {
          final value = (snapshot.data ?? player.volume).clamp(0.0, 1.0);
          return Row(children: [
            IconButton(
                tooltip: value == 0 ? 'Unmute' : 'Mute',
                icon: Icon(value == 0 ? Icons.volume_off : Icons.volume_up),
                onPressed: () {
                  if (value > 0) {
                    lastVolume = value;
                    player.setVolume(0);
                  } else {
                    player.setVolume(lastVolume);
                  }
                }),
            Expanded(child: Slider(value: value, onChanged: player.setVolume)),
          ]);
        });
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: wide
            ? Row(children: [
                Expanded(flex: 3, child: info),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: controls()),
                const SizedBox(width: 16),
                SizedBox(width: 190, child: volume),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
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
                    onPressed: () => setState(queue.cycleRepeat)),
              ]),
              Row(children: [
                Text(formatTime(position)),
                Expanded(
                    child: Slider(
                        max: total.inMilliseconds.toDouble(),
                        value: position.inMilliseconds.toDouble(),
                        onChanged: total == Duration.zero
                            ? null
                            : (v) => player.seek(Duration(milliseconds: v.round())))),
                Text(formatTime(total)),
              ]),
            ]);
          }));
}
