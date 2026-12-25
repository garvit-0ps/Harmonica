import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:url_launcher/url_launcher.dart';
import 'services/internet_archive.dart';

final archiveProvider = Provider((_) => InternetArchive());
final playerProvider = Provider((ref) {
  final p = AudioPlayer();
  ref.onDispose(p.dispose);
  return p;
});

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  JustAudioMediaKit.ensureInitialized();
  runApp(ProviderScope(
      child: MaterialApp(
    title: 'Harmonia',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF7C9CF5),
        scaffoldBackgroundColor: const Color(0xFF0E0F13)),
    home: const Home(),
  )));
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> {
  List<Item> results = [];
  List<Track> queue = [];
  bool loading = false;
  String message = 'Search for openly licensed music to begin.';
  int request = 0;
  AudioPlayer get player => ref.read(playerProvider);

  @override
  void initState() {
    super.initState();
    player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace s) {
      say('This track could not be played. Check your connection or try another.');
    });
  }

  void say(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> search(String words) async {
    final mine = ++request;
    setState(() { loading = true; message = ''; results = []; });
    try {
      final found = await ref.read(archiveProvider).search(words);
      if (!mounted || mine != request) return;
      setState(() {
        results = found;
        message = found.isEmpty ? 'No licensed results. Try different words.' : '';
      });
    } catch (e) {
      debugPrint('$e');
      if (mounted && mine == request) setState(() => message = 'Search failed. Check your internet and press Enter to retry.');
    } finally {
      if (mounted && mine == request) setState(() => loading = false);
    }
  }

  Future<void> open(Item item) async {
    try {
      final tracks = await ref.read(archiveProvider).tracks(item.id);
      if (tracks.isEmpty) return say('No playable, licensed audio in this item.');
      if (!mounted) return;
      setState(() => queue = tracks);
      await player.setAudioSource(ConcatenatingAudioSource(
          children: [for (final t in tracks) AudioSource.uri(t.url)]));
      player.play();
    } catch (e) {
      debugPrint('$e');
      say('Could not load this item. Click it to retry.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                onSubmitted: search,
                decoration: const InputDecoration(
                    hintText: 'Search Harmonia, then press Enter',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder())),
          ),
          if (loading) const LinearProgressIndicator(),
          Expanded(
              child: Row(children: [
            Expanded(
                flex: 3,
                child: message.isNotEmpty
                    ? Center(child: Text(message))
                    : ListView(children: [
                        for (final i in results)
                          ListTile(
                              leading: Image.network(i.artwork, width: 48, errorBuilder: (_, __, ___) => const Icon(Icons.album)),
                              title: Text(i.title),
                              subtitle: Text('${i.artist}\n${i.license}'),
                              isThreeLine: true,
                              onTap: () => open(i),
                              trailing: IconButton(
                                  tooltip: 'Open source page',
                                  icon: const Icon(Icons.open_in_new),
                                  onPressed: () async {
                                    if (!await launchUrl(Uri.parse(i.page))) say('Could not open ${i.page}');
                                  }))
                      ])),
            if (queue.isNotEmpty)
              Expanded(
                  flex: 2,
                  child: StreamBuilder<int?>(
                      stream: player.currentIndexStream,
                      builder: (_, s) => ListView(children: [
                            for (var n = 0; n < queue.length; n++)
                              ListTile(
                                  selected: n == s.data,
                                  title: Text(queue[n].title),
                                  subtitle: Text(queue[n].item.artist),
                                  onTap: () {
                                    player.seek(Duration.zero, index: n);
                                    player.play();
                                  })
                          ]))),
          ])),
          PlayerBar(player),
        ]),
      );
}

class PlayerBar extends StatelessWidget {
  const PlayerBar(this.player, {super.key});
  final AudioPlayer player;
  String time(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF181A21),
        // The position stream redraws the bar as the song moves.
        child: StreamBuilder<Duration>(
            stream: player.positionStream,
            builder: (_, __) => StreamBuilder<PlayerState>(
                stream: player.playerStateStream,
                builder: (_, ___) {
                  final total = player.duration ?? Duration.zero;
                  final pos = player.position > total ? total : player.position;
                  final state = player.processingState;
                  final busy = state == ProcessingState.loading || state == ProcessingState.buffering;
                  final ready = player.audioSource != null;
                  final done = state == ProcessingState.completed;
                  return Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      IconButton(
                          tooltip: 'Shuffle',
                          isSelected: player.shuffleModeEnabled,
                          icon: const Icon(Icons.shuffle),
                          onPressed: () async {
                            final on = !player.shuffleModeEnabled;
                            if (on && ready) await player.shuffle();
                            await player.setShuffleModeEnabled(on);
                          }),
                      IconButton(tooltip: 'Previous', icon: const Icon(Icons.skip_previous), onPressed: player.hasPrevious ? player.seekToPrevious : null),
                      busy
                          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator())
                          : IconButton(
                              tooltip: 'Play or pause',
                              icon: Icon(player.playing && !done ? Icons.pause : Icons.play_arrow),
                              onPressed: !ready
                                  ? null
                                  : () async {
                                      if (done) {
                                        await player.seek(Duration.zero);
                                        player.play();
                                      } else {
                                        player.playing ? player.pause() : player.play();
                                      }
                                    }),
                      IconButton(tooltip: 'Next', icon: const Icon(Icons.skip_next), onPressed: player.hasNext ? player.seekToNext : null),
                      IconButton(
                          tooltip: 'Repeat: ${player.loopMode.name}',
                          isSelected: player.loopMode != LoopMode.off,
                          icon: Icon(player.loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat),
                          onPressed: () => player.setLoopMode(LoopMode.values[(player.loopMode.index + 1) % 3])),
                      Text(time(pos)),
                      Expanded(
                          child: Slider(
                              max: total.inMilliseconds.toDouble(),
                              value: pos.inMilliseconds.toDouble(),
                              onChanged: total == Duration.zero ? null : (v) => player.seek(Duration(milliseconds: v.round())))),
                      Text(time(total)),
                      const SizedBox(width: 12),
                      const Icon(Icons.volume_up),
                      SizedBox(
                          width: 120,
                          child: StreamBuilder<double>(
                              stream: player.volumeStream,
                              builder: (_, v) => Slider(value: v.data ?? 1, onChanged: player.setVolume))),
                    ]),
                  );
                })),
      );
}
