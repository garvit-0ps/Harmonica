import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'services/play_queue.dart';
import 'services/youtube_service.dart';
import 'startup.dart';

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
  runApp(ProviderScope(
      overrides: [logoProvider.overrideWith((ref) => logo)],
      child: MaterialApp(
        title: 'Harmonia',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            brightness: Brightness.dark,
            colorSchemeSeed: const Color(0xFF7C9CF5),
            scaffoldBackgroundColor: const Color(0xFF0E0F13)),
        home: const Startup(child: Home()),
      )));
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
  bool searching = false, resolving = false, ready = false, retried = false;
  int searchRequest = 0, playRequest = 0;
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
    setState(() {
      searching = true;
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
        setState(() => message = '${describeError(e)}\nPress Enter to retry.');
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
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                  child: TextField(
                      onSubmitted: search,
                      decoration: const InputDecoration(
                          hintText: 'Search YouTube, then press Enter',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              const LogoSelector(),
            ]),
          ),
          if (searching) const LinearProgressIndicator(),
          Expanded(
              child: Row(children: [
            Expanded(
                flex: 3,
                child: message.isNotEmpty
                    ? Center(child: Text(message, textAlign: TextAlign.center))
                    : ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (_, i) {
                          final t = results[i];
                          final length = t.duration == null ? '' : ' • ${formatTime(t.duration!)}';
                          return ListTile(
                              leading: Image.network(t.thumbnail,
                                  width: 80,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.music_video)),
                              title: Text(t.title),
                              subtitle: Text('Channel: ${t.channel}$length'),
                              onTap: () {
                                tracks = List.of(results);
                                queue.start(tracks.length, i);
                                load(i);
                              },
                              trailing: IconButton(
                                  tooltip: 'Open on YouTube',
                                  icon: const Icon(Icons.open_in_new),
                                  onPressed: () async {
                                    if (!await launchUrl(Uri.parse(t.page))) {
                                      say('Could not open ${t.page}');
                                    }
                                  }));
                        })),
            if (tracks.isNotEmpty)
              Expanded(
                  flex: 2,
                  child: ListView.builder(
                      itemCount: tracks.length,
                      itemBuilder: (_, i) => ListTile(
                          selected: i == queue.index,
                          title: Text(tracks[i].title),
                          subtitle: Text('Channel: ${tracks[i].channel}'),
                          onTap: () => load(i)))),
          ])),
          playerBar(),
        ]),
      );

  Widget playerBar() => Material(
        color: const Color(0xFF181A21),
        child: StreamBuilder<Duration>(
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
                  final has = tracks.isNotEmpty;
                  return Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      IconButton(
                          tooltip: 'Shuffle',
                          isSelected: queue.shuffle,
                          icon: const Icon(Icons.shuffle),
                          onPressed: () => setState(queue.toggleShuffle)),
                      IconButton(
                          tooltip: 'Previous',
                          icon: const Icon(Icons.skip_previous),
                          onPressed: queue.previous == null ? null : () => load(queue.previous)),
                      busy
                          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator())
                          : IconButton(
                              tooltip: 'Play or pause',
                              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                              onPressed: has ? togglePlay : null),
                      IconButton(
                          tooltip: 'Next',
                          icon: const Icon(Icons.skip_next),
                          onPressed: queue.next == null ? null : () => load(queue.next)),
                      IconButton(
                          tooltip: 'Repeat: ${queue.repeat.name}',
                          isSelected: queue.repeat != Repeat.off,
                          icon: Icon(queue.repeat == Repeat.one ? Icons.repeat_one : Icons.repeat),
                          onPressed: () => setState(queue.cycleRepeat)),
                      Text(formatTime(position)),
                      Expanded(
                          child: Slider(
                              max: total.inMilliseconds.toDouble(),
                              value: position.inMilliseconds.toDouble(),
                              onChanged: total == Duration.zero
                                  ? null
                                  : (v) => player.seek(Duration(milliseconds: v.round())))),
                      Text(formatTime(total)),
                      const SizedBox(width: 12),
                      const Icon(Icons.volume_up),
                      SizedBox(
                          width: 120,
                          child: StreamBuilder<double>(
                              stream: player.volumeStream,
                              builder: (_, v) =>
                                  Slider(value: v.data ?? 1, onChanged: player.setVolume))),
                    ]),
                  );
                })),
      );
}
