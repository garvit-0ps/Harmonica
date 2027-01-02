import 'dart:async';
import 'dart:math';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'analytics_page.dart';
import 'artist_page.dart';
import 'ambient.dart';
import 'command_palette.dart';
import 'dock.dart';
import 'downloads_page.dart';
import 'genre_page.dart';
import 'home_page.dart';
import 'mini_player.dart';
import 'mobile_layout.dart';
import 'now_playing.dart';
import 'playlist_page.dart';
import 'popups.dart';
import 'search.dart';
import 'search_results.dart';
import 'services/analytics_store.dart';
import 'services/crossfade.dart';
import 'services/download_providers.dart';
import 'services/download_store.dart';
import 'services/fast_stream.dart';
import 'services/fuzzy.dart';
import 'services/library_store.dart';
import 'services/media_controls.dart';
import 'services/media_controls_windows.dart';
import 'services/mix_service.dart';
import 'services/platform_support.dart';
import 'services/play_queue.dart';
import 'services/artists.dart';
import 'services/recommendations.dart';
import 'services/sleep_timer.dart';
import 'services/smart_search.dart';
import 'services/stream_resolver.dart';
import 'services/window.dart';
import 'services/youtube_service.dart';
import 'services/youtube_sync.dart';
import 'settings.dart';
import 'shortcuts.dart';
import 'sidebar.dart';
import 'song_menu.dart';
import 'startup.dart';
import 'theme.dart';
import 'widgets.dart';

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
  // Loads libmpv after the splash is on screen. Players are only created
  // by Home, which appears after the splash.
  WidgetsBinding.instance
      .addPostFrameCallback((_) => JustAudioMediaKit.ensureInitialized());
  // Read together. The theme still follows the old logo choice.
  final (theme, history, settings, library, listenHistory) = await (
    loadLogo().then((logo) => loadTheme(lightLogo: logo == Logo.light)),
    loadHistory(),
    loadSettings(),
    loadLibrary(),
    loadListenHistory(),
  ).wait;
  final downloads = DownloadStore.localData();
  // Not awaited: the window opens at once, and new downloads wait for this.
  unawaited(downloads.reconcile().then((_) {},
      onError: (Object e) => debugPrint('Could not check the downloads: $e')));
  runApp(ProviderScope(overrides: [
    downloadStoreProvider.overrideWith((ref) => downloads),
    themeProvider.overrideWith((ref) => theme),
    historyProvider.overrideWith((ref) => SearchHistory(history)),
    settingsProvider.overrideWith((ref) => SettingsController(settings)),
    libraryProvider.overrideWith((ref) => LibraryController(library)),
    listenHistoryProvider.overrideWith((ref) => ListenHistoryController(listenHistory)),
    logoProvider.overrideWith((ref) {
      final choice = ref.watch(settingsProvider.select((s) => s.logo));
      final light = choice == 'auto' ? ref.watch(themeProvider).light : choice == 'light';
      return light ? Logo.light : Logo.dark;
    }),
  ], child: const HarmonicaApp()));
}

class HarmonicaApp extends ConsumerWidget {
  const HarmonicaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    return MaterialApp(
      title: 'Harmonica',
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
  final panelFocus = FocusNode();
  final searchFocus = FocusNode();
  final nowFocus = FocusNode();
  Destination page = (kind: PageKind.home, id: null);
  bool settingsOpen = false, nowOpen = false, counted = false;
  NowView nowView = NowView.art;
  Timer? playCounter;
  List<Track> results = [];
  List<Track> tracks = [];
  String message = 'Type in the search bar above.';
  String lastQuery = '';
  bool searching = false, resolving = false, ready = false, retried = false;
  bool failed = false;

  /// The queue version being fetched for, if any.
  int? recommendingFor;
  int searchRequest = 0, playRequest = 0, queueVersion = 0;
  DateTime? lastRecommendation;
  String? corrected;
  bool mini = false;
  bool radio = false;
  final window = MiniWindow();
  late final Crossfader fader;
  late final SleepTimer sleep;
  late final MediaControls media;
  late final AppLifecycleListener lifecycle;
  late final StreamResolver resolver;

  /// The stream now playing, and whether its URL had been used before.
  AudioStream? current;
  bool reused = false;
  String? prefetched;

  /// The player in charge. It changes after each crossfade.
  AudioPlayer get player => fader.active;

  @override
  void initState() {
    super.initState();
    final actions = ref.read(songActionsProvider);
    actions.playNext = (t) => enqueue(t, next: true);
    actions.addToQueue = (t) => enqueue(t);
    actions.startRadio = startRadio;
    actions.openArtist = openArtist;
    actions.blocked = dropBlocked;
    actions.isRadio = () => radio && tracks.isNotEmpty;
    // Still created at startup, so a sync paused for quota can resume.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(youtubeSyncProvider);
    });
    final decks = [ref.read(playerProvider), ref.read(sparePlayerProvider)];
    resolver = ref.read(streamResolverProvider(ref.read(youtubeProvider)));
    fader = Crossfader(
        first: decks[0],
        second: decks[1],
        resolver: resolver,
        upNext: upNext,
        onSwap: swapped,
        fades: () => ref.read(settingsProvider).crossfade);
    sleep = SleepTimer(
        trackLeft: trackLeft, onGain: fader.setGain, onExpire: pauseForSleep);
    media = MediaControls(defaultTargetPlatform == TargetPlatform.windows
        ? WindowsMediaBackend()
        : const NoopMediaBackend());
    unawaited(media.init(onMediaCommand));
    lifecycle = AppLifecycleListener(
        onExitRequested: shutDown, onResume: () => unawaited(pruneDownloads()));
    for (final deck in decks) {
      deck.playerStateStream.listen((_) => syncMedia(), onError: (Object _) {});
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
    FocusManager.instance.addEarlyKeyEventHandler(onKey);
    playCounter = Timer.periodic(const Duration(seconds: 1), (_) {
      countPlay();
      prefetchNext();
      if (soundRunning) ref.read(listenHistoryProvider.notifier).addSecond(tracks[queue.index]);
    });
  }

  @override
  void dispose() {
    queueVersion++;
    FocusManager.instance.removeEarlyKeyEventHandler(onKey);
    playCounter?.cancel();
    sleep.dispose();
    unawaited(media.dispose());
    lifecycle.dispose();
    fader.dispose();
    panelFocus.dispose();
    searchFocus.dispose();
    nowFocus.dispose();
    super.dispose();
  }

  /// Every change of song or queue goes through setState.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    syncMedia();
  }

  bool get soundRunning =>
      ready && player.playing && player.processingState != ProcessingState.completed;

  /// The only place that tells the operating system what is playing.
  void syncMedia() {
    if (!mounted) return;
    if (tracks.isEmpty || queue.index < 0 || queue.index >= tracks.length) {
      media.update(MediaState.stopped);
      return;
    }
    final track = tracks[queue.index];
    media.update(MediaState(
        status: resolving
            ? MediaStatus.changing
            : soundRunning
                ? MediaStatus.playing
                : MediaStatus.paused,
        title: track.title,
        artist: track.channel,
        artwork: track.thumbnail,
        canNext: queue.next != null,
        canPrevious: queue.previous != null));
  }

  void onMediaCommand(MediaCommand command) {
    if (!mounted) return;
    handleMediaCommand(command,
        hasTrack: tracks.isNotEmpty,
        resolving: resolving,
        playing: soundRunning,
        toggle: togglePlay,
        next: () => load(queue.next),
        previous: () => load(queue.previous));
  }

  void focusPanel() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (settingsOpen) {
        panelFocus.requestFocus();
      } else if (nowOpen) {
        nowFocus.requestFocus();
      }
    });
  }

  void toggleSettings() {
    setState(() => settingsOpen = !settingsOpen);
    focusPanel();
  }

  void openNow(NowView view) {
    setState(() {
      // A second click on the same button closes the panel.
      nowOpen = !(nowOpen && nowView == view);
      nowView = view;
      settingsOpen = false;
    });
    focusPanel();
  }

  void closePanel() => setState(() {
        if (settingsOpen) {
          settingsOpen = false;
        } else {
          nowOpen = false;
        }
      });

  /// Ends yt-dlp before the window closes, without ever blocking the close.
  Future<AppExitResponse> shutDown() async {
    try {
      await Future.wait([
        YoutubeService.stopAll(),
        ref.read(downloadManagerProvider).dispose(),
      ]).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Could not stop everything before closing: $e');
    }
    return AppExitResponse.exit;
  }

  /// Notices downloads deleted outside the app.
  Future<void> pruneDownloads() async {
    try {
      await ref.read(downloadStoreProvider).prune();
    } catch (e) {
      debugPrint('Could not check the downloads: $e');
    }
  }

  /// Saved songs that look like what was typed.
  List<Track> savedMatches(String words) {
    final library = ref.read(libraryProvider);
    return localMatches(words, [
      for (final r in ref.read(downloadStoreProvider).records)
        Track(r.videoId, r.title, r.channel, r.duration, r.thumbnail),
      ...library.favorites,
      for (final p in library.playlists) ...p.tracks,
      ...library.history,
      ...library.mostPlayed,
    ]);
  }

  void go(PageKind kind, [String? id]) {
    if (kind == PageKind.downloads) unawaited(pruneDownloads());
    setState(() {
      page = (kind: kind, id: id);
      settingsOpen = false;
    });
    if (kind == PageKind.search) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) searchFocus.requestFocus();
      });
    }
  }

  /// Replaces the queue with [songs] and starts it.
  void playAll(List<Track> songs, {bool? shuffle}) {
    if (songs.isEmpty) return;
    queueVersion++;
    radio = false;
    lastRecommendation = null;
    if (shuffle != null) queue.shuffle = shuffle;
    final first = shuffle == true ? Random().nextInt(songs.length) : 0;
    tracks = List.of(songs);
    queue.start(tracks.length, first);
    load(first);
  }

  /// A single song gets a queue of its own.
  void playOne(Track track) => playAll([track]);

  void enqueue(Track track, {bool next = false}) {
    if (tracks.isEmpty) {
      playOne(track);
      return;
    }
    if (tracks[queue.index].videoId == track.videoId) {
      showMessage(context, 'Already playing.');
      return;
    }
    // Moved rather than duplicated.
    final old = tracks.indexWhere((t) => t.videoId == track.videoId);
    if (old >= 0) removeFromQueue(old);
    setState(() {
      tracks = [...tracks, track];
      if (next) {
        queue.insertNext();
      } else {
        queue.extend(1);
      }
    });
    showMessage(context, next ? 'Playing next.' : 'Added to queue.');
  }

  Future<void> startRadio(Track track) async {
    playOne(track);
    radio = true;
    final version = queueVersion;
    try {
      final found = await youtubeMix(track.videoId);
      if (!mounted || version != queueVersion) return;
      final ids = {for (final t in tracks) t.videoId};
      final blocked = ref.read(blockProvider);
      final fresh = [
        for (final t in found)
          if (!ids.contains(t.videoId) && !isBlocked(blocked, t)) t
      ];
      setState(() {
        tracks = [...tracks, ...fresh];
        queue.extend(fresh.length);
      });
    } catch (e) {
      debugPrint('No radio: ${e.runtimeType}');
      if (mounted) showMessage(context, 'Could not start the radio.');
    }
  }

  /// Takes blocked songs out of the queue, skipping the current one if needed.
  void dropBlocked() {
    final blocked = ref.read(blockProvider);
    for (var i = tracks.length - 1; i >= 0; i--) {
      if (isBlocked(blocked, tracks[i])) removeFromQueue(i);
    }
    if (tracks.isNotEmpty && isBlocked(blocked, tracks[queue.index])) {
      queue.next == null || queue.next == queue.index ? stopAll() : load(queue.next);
    }
  }

  void removeFromQueue(int i) {
    if (i == queue.index || i >= tracks.length) return;
    setState(() {
      tracks = [...tracks]..removeAt(i);
      queue.removeAt(i);
    });
  }

  /// Keeps only the current song.
  void clearQueue() {
    if (tracks.isEmpty) return;
    queueVersion++;
    setState(() {
      tracks = [tracks[queue.index]];
      queue.start(1, 0);
    });
  }

  /// Stops playback and hides the dock.
  void stopAll() {
    sleep.cancel();
    fader.reset();
    playRequest++;
    queueVersion++;
    player.stop();
    setState(() {
      tracks = [];
      queue.start(0, -1);
      ready = false;
      resolving = false;
      nowOpen = false;
    });
  }

  /// A play counts after 30 seconds, or half of a short song.
  void countPlay() {
    if (!ready || counted || tracks.isEmpty || !player.playing) return;
    final total = player.duration;
    final needed = total != null && total < const Duration(minutes: 1)
        ? total ~/ 2
        : const Duration(seconds: 30);
    if (player.position < needed) return;
    counted = true;
    ref.read(libraryProvider.notifier).countPlay(tracks[queue.index]);
    ref.read(listenHistoryProvider.notifier).addPlay(tracks[queue.index]);
  }

  /// Looks up the next song a few seconds in, so that it starts at once.
  void prefetchNext() {
    if (!ready || !player.playing || player.position < const Duration(seconds: 5)) return;
    if (queue.repeat == Repeat.one) return;
    final next = queue.next;
    if (next == null || next == queue.index) return;
    final id = tracks[next].videoId;
    if (id == prefetched) return;
    prefetched = id;
    resolver.resolve(id, background: true).then((_) {},
        onError: (Object e) => debugPrint('Prefetch skipped. ${describeError(e)}'));
  }

  void seek(Duration to) {
    fader.interrupt();
    player.seek(to);
  }

  void toggleShuffle() => setState(queue.toggleShuffle);

  void cycleRepeat() {
    setState(queue.cycleRepeat);
    extendQueue();
  }

  Duration? trackLeft() {
    final total = player.duration;
    return ready && total != null ? total - player.position : null;
  }

  Future<void> pauseForSleep() async {
    if (resolving) {
      // Stop a song that is still loading from starting afterwards.
      playRequest++;
      setState(() => resolving = false);
    }
    fader.interrupt();
    await player.pause();
  }

  Future<void> openPalette() async {
    if (mini) {
      // The mini player is too small for the overlay.
      window.restore(View.of(context).devicePixelRatio);
      setState(() => mini = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final playing = tracks.isNotEmpty;
    await showCommandPalette(context,
        queued: tracks,
        onSong: jumpTo,
        onArtist: openArtist,
        onGo: go,
        onSearch: search,
        sleep: playing ? sleep : null,
        onClearQueue: playing ? clearQueue : null);
  }

  /// Jumps within the queue if the song is there, else plays it alone.
  void jumpTo(Track track) {
    final i = tracks.indexWhere((t) => t.videoId == track.videoId);
    if (i < 0) {
      playOne(track);
    } else if (i != queue.index || !ready) {
      load(i);
    } else if (!player.playing) {
      togglePlay();
    }
  }

  /// Saved songs have no channel ID, so it is looked up from the video.
  Future<void> openArtist(Track track) async {
    final from = page;
    try {
      final video = await ref
          .read(suggestionClientProvider)
          .videos
          .get(track.videoId)
          .timeout(const Duration(seconds: 15));
      if (!mounted || page != from) return;
      go(PageKind.artist, '${video.channelId.value}|${track.channel.replaceAll('|', ' ')}|0|');
    } catch (e) {
      debugPrint(describeError(e));
      if (mounted && page == from) search(track.channel);
    }
  }

  /// Player shortcuts. They stay out of the way of typing and open dialogs.
  KeyEventResult onKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent != true) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    // Ctrl+K works even while typing. AltGr reports Ctrl+Alt, so Alt is excluded.
    if (event.logicalKey == LogicalKeyboardKey.keyK &&
        keyboard.isControlPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed) {
      if (event is KeyDownEvent) openPalette();
      return KeyEventResult.handled;
    }
    if (typingInTextField()) return KeyEventResult.ignored;
    if (keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = playerKey(event, shift: keyboard.isShiftPressed);
    if (key == null) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent && !repeats(key)) return KeyEventResult.handled;
    switch (key) {
      case PlayerKey.help:
        // The mini player is too small for the dialog.
        if (!mini) showShortcutHelp(context);
      case PlayerKey.louder:
        fader.setVolume((fader.volume.value + 0.05).clamp(0.0, 1.0));
      case PlayerKey.quieter:
        fader.setVolume((fader.volume.value - 0.05).clamp(0.0, 1.0));
      case PlayerKey.mute:
        fader.toggleMute();
      case PlayerKey.playPause:
      case PlayerKey.back:
      case PlayerKey.forward:
      case PlayerKey.like:
      case PlayerKey.next:
      case PlayerKey.previous:
        if (tracks.isEmpty) return KeyEventResult.ignored;
        if (key == PlayerKey.like) {
          ref.read(libraryProvider.notifier).toggleFavorite(tracks[queue.index]);
        } else if (key == PlayerKey.next) {
          load(queue.next);
        } else if (key == PlayerKey.previous) {
          load(queue.previous);
        } else if (key == PlayerKey.playPause) {
          if (!resolving) togglePlay();
        } else if (ready) {
          seekBy(Duration(seconds: key == PlayerKey.back ? -5 : 5));
        }
    }
    return KeyEventResult.handled;
  }

  void seekBy(Duration change) {
    final total = player.duration;
    if (total == null) return;
    var to = player.position + change;
    if (to < Duration.zero) to = Duration.zero;
    if (to > total) to = total;
    seek(to);
  }

  /// Appends similar songs when the queue is nearly finished.
  Future<void> extendQueue() async {
    if (!ref.read(settingsProvider).endless || tracks.isEmpty) return;
    if (recommendingFor == queueVersion) return;
    if (queue.repeat != Repeat.off || queue.upcoming.length > 2) return;
    final last = lastRecommendation;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 30)) return;
    lastRecommendation = DateTime.now();
    final version = queueVersion;
    recommendingFor = version;
    final current = tracks[queue.index];
    try {
      final client = ref.read(suggestionClientProvider);
      final avoid = [...tracks, ...ref.read(libraryProvider).history];
      final found = await autoplaySongs(
          current, avoid, () => similarTracks(client, current, avoid, limit: radioBatch));
      if (!mounted || version != queueVersion) return;
      // Repeat may have been switched on while we were searching.
      if (!ref.read(settingsProvider).endless || queue.repeat != Repeat.off) return;
      if (tracks[queue.index].videoId != current.videoId) return;
      final ids = {for (final t in tracks) t.videoId};
      final blocked = ref.read(blockProvider);
      final fresh = found
          .where((t) => !ids.contains(t.videoId) && !isBlocked(blocked, t))
          .toList();
      if (fresh.isEmpty) return;
      setState(() {
        tracks = [...tracks, ...fresh];
        queue.extend(fresh.length);
      });
      // The last song may have ended while we were searching.
      if (ready && player.playing && player.processingState == ProcessingState.completed) {
        load(queue.next);
      }
    } catch (e) {
      debugPrint('No recommendations: ${e.runtimeType}');
    } finally {
      if (recommendingFor == version) recommendingFor = null;
    }
  }

  /// The song to preload and follow on with, if there is one.
  Track? upNext() {
    if (!ready || tracks.isEmpty) return null;
    if (sleep.endOfTrack) return null;
    if (queue.repeat == Repeat.one) return null;
    final i = queue.next;
    return i == null || i == queue.index ? null : tracks[i];
  }

  /// A crossfade finished: the new song is now the current one.
  void swapped(String videoId) {
    final i = tracks.indexWhere((t) => t.videoId == videoId);
    if (!mounted || i < 0) return;
    playRequest++;
    current = fader.swapped;
    reused = fader.swappedReused;
    setState(() {
      queue.index = i;
      ready = true;
      resolving = false;
      retried = false;
      counted = false;
    });
    ref.read(libraryProvider.notifier).heard(tracks[i]);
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
      settingsOpen = false;
      page = (kind: PageKind.search, id: null);
      message = '';
      results = [];
      corrected = null;
    });
    try {
      final (found, fixed) = await smartSearch(words, ref.read(youtubeProvider).search,
          ref.read(suggestionClientProvider).search.getQuerySuggestions,
          recent: ref.read(historyProvider));
      if (!mounted || mine != searchRequest) return;
      // Saved songs are mixed in only when the exact search found nothing.
      final exact = found.isNotEmpty && fixed == null;
      final saved = exact ? const <Track>[] : savedMatches(words);
      final ids = {for (final t in saved) t.videoId};
      setState(() {
        results = [...saved, ...found.where((t) => !ids.contains(t.videoId))];
        corrected = exact || results.isEmpty
            ? null
            : "Showing closest results for '$words'"
                "${fixed == null ? ' from your saved songs' : " (searched '$fixed')"}";
        message = results.isEmpty ? "Nothing close to '$words' was found. Try fewer words." : '';
      });
    } catch (e) {
      debugPrint(describeError(e));
      if (mounted && mine == searchRequest) {
        final saved = savedMatches(words);
        setState(() {
          failed = isConnectionError(e);
          results = saved;
          corrected = saved.isEmpty
              ? null
              : "Online search failed. Showing closest results for '$words' from your saved songs";
          message = saved.isEmpty ? describeError(e) : '';
        });
      }
    } finally {
      if (mounted && mine == searchRequest) setState(() => searching = false);
    }
  }

  Future<void> load(int? i,
      {Duration at = Duration.zero, bool retry = false, bool safe = false}) async {
    if (i == null || !mounted) return;
    // An early skip or a finished song can use the preloaded player.
    if (at == Duration.zero && !retry && !safe && fader.take(tracks[i].videoId)) return;
    fader.reset();
    final mine = ++playRequest;
    final videoId = tracks[i].videoId;
    bool stale() => !mounted || mine != playRequest;
    setState(() {
      queue.index = i;
      ready = false;
      resolving = true;
      retried = retry;
      if (!retry) counted = false;
    });
    current = null;
    AudioStream? stream;
    var usedBefore = false;
    try {
      // The lookup runs while the player resets.
      final lookup = resolver.resolve(videoId, safe: safe)..ignore();
      await player.stop();
      if (stale()) return;
      stream = await lookup;
      if (stale()) return;
      usedBefore = resolver.markOpened(stream);
      await player
          .setAudioSource(AudioSource.uri(stream.url, headers: stream.headers),
              initialPosition: at)
          .timeout(const Duration(seconds: 30));
      if (stale()) return;
      resolver.succeeded(stream);
      current = stream;
      reused = usedBefore;
      setState(() {
        ready = true;
        resolving = false;
      });
      player.play();
      if (!retry) ref.read(libraryProvider.notifier).heard(tracks[queue.index]);
      extendQueue();
    } catch (e) {
      debugPrint(describeError(e));
      if (stale()) return;
      // The URL resolved but would not open. A stale reused URL gets a fresh
      // quick lookup; anything else goes to yt-dlp.
      if (!safe && e is! ExtractionException) {
        if (stream != null) resolver.failed(videoId, stream, reused: usedBefore);
        await load(queue.index, at: at, retry: true, safe: !usedBefore);
        return;
      }
      setState(() => resolving = false);
      say(describeError(e));
    }
  }

  /// Gets a fresh URL once, in case the old one expired.
  void recover(Object e) {
    if (!retried) {
      refetch();
    } else {
      setState(() => ready = false);
      say(describeError(e));
    }
  }

  /// The stream broke while playing: get another and carry on from here.
  void refetch() {
    final stream = current;
    if (stream != null) {
      resolver.failed(tracks[queue.index].videoId, stream, reused: reused);
    }
    load(queue.index, at: player.position, retry: true, safe: !reused);
  }

  void finished() {
    if (!ready) return;
    // The old song ended during a fade: hand over now.
    if (fader.completeNow()) return;
    final length = tracks[queue.index].duration;
    final endedEarly = length != null && length - player.position > const Duration(seconds: 15);
    if (endedEarly && !retried) {
      refetch();
    } else if (sleep.endOfTrack) {
      sleep.finish();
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
    final track = tracks.isEmpty ? null : tracks[queue.index];
    if (mini && track != null) {
      return MiniPlayer(
          track: track,
          player: player,
          busy: resolving,
          onPrevious: queue.previous == null ? null : () => load(queue.previous),
          onPlay: togglePlay,
          onNext: queue.next == null ? null : () => load(queue.next),
          onExpand: () {
            window.restore(View.of(context).devicePixelRatio);
            setState(() => mini = false);
          });
    }
    if (isAndroid) {
      return MobileShell(
        page: page,
        onGo: go,
        onSettings: toggleSettings,
        onBack: closePanel,
        content: (bottom) => page.kind == PageKind.search
            ? Column(children: [
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: SearchBox(
                        onSearch: search, onPlay: playOne, focusNode: searchFocus)),
                Expanded(child: resultsPanel(bottom)),
              ])
            : pageView(bottom),
        overlay: settingsOpen
            ? Column(children: [
                Row(children: [
                  BackButton(onPressed: closePanel),
                  const Expanded(child: Text('Settings')),
                  const ThemeButton(),
                ]),
                const Expanded(child: SettingsView()),
              ])
            : nowOpen && track != null
                ? nowPanel(track)
                : null,
        miniPlayer: track == null
            ? null
            : MobileMiniPlayer(
                track: track,
                player: player,
                busy: resolving,
                onPrevious: queue.previous == null ? null : () => load(queue.previous),
                onPlay: togglePlay,
                onNext: queue.next == null ? null : () => load(queue.next),
                onOpen: () => openNow(NowView.art),
                menu: TrackMenu(track, extra: {
                  'Queue': () => openNow(NowView.queue),
                  'Shuffle on / off': toggleShuffle,
                  'Change repeat': cycleRepeat,
                  'Stop and clear': stopAll,
                }),
              ),
      );
    }
    return Scaffold(
      // Keeps clear of the phone's status and navigation bars; no effect on Windows.
      body: SafeArea(child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): closePanel},
        child: LayoutBuilder(builder: (_, box) {
          final rail = box.maxWidth < 1000;
          // Small windows show the panel over the page instead of beside it.
          final beside = box.maxWidth >= 1100;
          final showNow = nowOpen && track != null;
          final bottom = track == null ? 16.0 : dockHeight + 32;
          final panelWidth = box.maxWidth < 356 ? box.maxWidth - 16 : 340.0;
          return Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                const LogoSelector(),
                const SizedBox(width: 16),
                Expanded(
                    child: SearchBox(
                        onSearch: search, onPlay: playOne, focusNode: searchFocus)),
                const SizedBox(width: 8),
                const ThemeButton(),
                IconButton(
                    tooltip: 'Settings',
                    isSelected: settingsOpen,
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: toggleSettings),
              ]),
            ),
            const Divider(),
            Expanded(
                child: Stack(children: [
              Positioned.fill(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Sidebar(current: page, onGo: go, rail: rail),
                const VerticalDivider(width: 1),
                // Pages run behind the dock, so the glass has something to blur.
                Expanded(
                    child: Stack(children: [
                  Positioned.fill(child: pageView(bottom)),
                  if (track != null)
                    Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        height: dockHeight,
                        child: Center(
                            child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 780),
                                child: SizedBox.expand(child: dock(track))))),
                ])),
                if (showNow && beside)
                  Padding(
                      padding: const EdgeInsets.all(8),
                      child: SizedBox(width: 340, child: nowPanel(track))),
              ])),
              if (showNow && !beside)
                Positioned(
                    top: 8,
                    right: 8,
                    bottom: bottom,
                    width: panelWidth,
                    child: nowPanel(track)),
              if (settingsOpen)
                Positioned.fill(
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => settingsOpen = false))),
              Positioned(
                  top: 8,
                  right: 8,
                  bottom: 8,
                  width: box.maxWidth < 376 ? box.maxWidth - 16 : 360,
                  // Lets clicks through while the settings are closed.
                  child: IgnorePointer(
                    ignoring: !settingsOpen,
                    child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        transitionBuilder: (child, animation) => SlideTransition(
                            position: Tween(begin: const Offset(0.15, 0), end: Offset.zero)
                                .animate(animation),
                            child: FadeTransition(opacity: animation, child: child)),
                        child: settingsOpen
                            ? SizedBox.expand(
                                key: const ValueKey('settings'),
                                child: Focus(
                                    focusNode: panelFocus,
                                    child: const GlassSurface(
                                        popup: true, child: SettingsView())))
                            : const SizedBox.shrink()),
                  )),
            ])),
          ]);
        }),
      )),
    );
  }

  Widget dock(Track track) => PlayerDock(
      track: track,
      queue: queue,
      fader: fader,
      sleep: sleep,
      ready: ready,
      resolving: resolving,
      onShuffle: toggleShuffle,
      onPrevious: queue.previous == null ? null : () => load(queue.previous),
      onPlay: togglePlay,
      onNext: queue.next == null ? null : () => load(queue.next),
      onRepeat: cycleRepeat,
      onSeek: seek,
      onOpen: () => openNow(NowView.art),
      onQueue: () => openNow(NowView.queue),
      onClose: stopAll,
      onMini: () {
        if (window.shrink(View.of(context))) {
          setState(() => mini = true);
        } else {
          say('The mini player could not be opened.');
        }
      });

  Widget nowPanel(Track track) => Focus(
      focusNode: nowFocus,
      child: NowPlayingPanel(
      track: track,
      player: player,
      view: nowView,
      queueView: QueueView(
          tracks: tracks,
          queue: queue,
          onSelect: load,
          onRemove: removeFromQueue,
          onClear: clearQueue),
      onView: (view) => setState(() => nowView = view),
      onCollapse: () => setState(() => nowOpen = false),
      onSeek: seek,
      sleep: sleep));

  Widget pageView(double bottom) {
    final playing = tracks.isEmpty ? null : tracks[queue.index].videoId;
    return switch (page.kind) {
      PageKind.home => Ambient(
          url: tracks.isEmpty ? null : tracks[queue.index].thumbnail,
          height: 280,
          child: HomePage(
              onPlay: playOne, onGo: go, onSearch: () => go(PageKind.search), bottom: bottom)),
      PageKind.search => resultsPanel(bottom),
      PageKind.playlists => PlaylistsPage(onGo: go, bottom: bottom),
      PageKind.downloads =>
        DownloadsPage(onPlayAll: playAll, playingId: playing, bottom: bottom),
      PageKind.collection => CollectionPage(
          key: ValueKey(page.id),
          id: page.id!,
          onPlayOne: playOne,
          onPlayAll: (songs, {required shuffle}) => playAll(songs, shuffle: shuffle),
          onGo: go,
          playingId: playing,
          player: player,
          bottom: bottom),
      PageKind.genre =>
        GenrePage(key: ValueKey(page.id), id: page.id!, onPlay: playOne, bottom: bottom),
      PageKind.artist => ArtistPage(
          key: ValueKey(page.id),
          artist: artistFromId(page.id!),
          onPlay: playOne,
          onPlayAll: (songs, {shuffle}) => playAll(songs, shuffle: shuffle),
          bottom: bottom),
      PageKind.analytics => AnalyticsPage(onPlay: playOne, bottom: bottom),
      PageKind.mix => const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                  "The Mix page's content hasn't been designed yet — "
                  'tell me what it should show and I\'ll build it.',
                  textAlign: TextAlign.center))),
    };
  }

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
    return SearchResults(
        query: lastQuery,
        results: results,
        activeId: tracks.isEmpty ? null : tracks[queue.index].videoId,
        player: player,
        bottom: bottom,
        onPlay: playOne,
        onArtist: openArtist,
        header: corrected == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(children: [
                  Expanded(
                      child: Text(corrected!,
                          style: TextStyle(color: scheme.onSurfaceVariant))),
                  if (failed)
                    TextButton(onPressed: () => search(lastQuery), child: const Text('Retry')),
                ])));
  }
}
