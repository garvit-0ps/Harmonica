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
