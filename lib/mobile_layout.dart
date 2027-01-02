import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'services/genres.dart';
import 'services/youtube_service.dart';
import 'sidebar.dart';
import 'startup.dart';
import 'widgets.dart';

class MobileShell extends StatelessWidget {
  const MobileShell(
      {super.key,
      required this.page,
      required this.onGo,
      required this.content,
      required this.onSettings,
      required this.onBack,
      this.overlay,
      this.miniPlayer});
  final Destination page;
  final void Function(PageKind kind, [String? id]) onGo;
  final Widget Function(double bottom) content;
  final VoidCallback onSettings, onBack;
  final Widget? overlay, miniPlayer;

  Widget chip(BuildContext context, String label, bool selected, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Center(
        child: ChoiceChip(
            label: Text(label),
            selected: selected,
            showCheckmark: false,
            selectedColor: scheme.primary,
            labelStyle: TextStyle(color: selected ? scheme.onPrimary : scheme.onSurface),
            shape: StadiumBorder(side: BorderSide(color: scheme.outline)),
            onSelected: (_) => onTap()),
      ),
    );
  }

  Widget tab(BuildContext context, IconData icon, String label, PageKind kind) {
    final scheme = Theme.of(context).colorScheme;
    final color = page.kind == kind ? scheme.primary : scheme.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: () => onGo(kind),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: color),
          Text(label, style: TextStyle(fontSize: 11, color: color)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final named = {for (final g in allGenres) g.name: g}.values;
    final top = overlay;
    return PopScope(
      // The phone's Back button closes panels, then returns Home.
      canPop: top == null && page.kind == PageKind.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        top != null ? onBack() : onGo(PageKind.home);
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(children: [
            Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(children: [
                  GestureDetector(
                      onTap: () => onGo(PageKind.home),
                      child: const ClipOval(child: LogoSelector())),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        chip(context, 'All', page.kind == PageKind.home,
                            () => onGo(PageKind.home)),
                        for (final g in named)
                          chip(context, g.name, page.kind == PageKind.genre && page.id == g.id,
                              () => onGo(PageKind.genre, g.id)),
                      ]),
                    ),
                  ),
                  IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: onSettings),
                ]),
              ),
              Expanded(child: content(miniPlayer == null ? 84 : 156)),
            ]),
            Positioned(
              left: 12,
              right: 12,
              bottom: 8,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (miniPlayer != null) ...[miniPlayer!, const SizedBox(height: 8)],
                Material(
                  color: scheme.surfaceContainerHigh,
                  elevation: 6,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    height: 60,
                    child: Row(children: [
                      tab(context, Icons.home_outlined, 'Home', PageKind.home),
                      tab(context, Icons.library_music_outlined, 'Library', PageKind.playlists),
                      tab(context, Icons.search, 'Search', PageKind.search),
                    ]),
                  ),
                ),
              ]),
            ),
            if (top != null) Positioned.fill(child: Material(color: scheme.surface, child: top)),
          ]),
        ),
      ),
    );
  }
}

class MobileMiniPlayer extends StatelessWidget {
  const MobileMiniPlayer(
      {super.key,
      required this.track,
      required this.player,
      required this.busy,
      required this.onPrevious,
      required this.onPlay,
      required this.onNext,
      required this.onOpen,
      required this.menu});
  final Track track;
  final AudioPlayer player;
  final bool busy;
  final VoidCallback? onPrevious, onNext;
  final VoidCallback onPlay, onOpen;
  final Widget menu;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        elevation: 6,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: SizedBox(
            height: 64,
            child: Column(children: [
              Expanded(
                child: Row(children: [
                  const SizedBox(width: 10),
                  Art(track.thumbnail, size: 44, radius: 22),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(track.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                  IconButton(
                      icon: const Icon(Icons.skip_previous), onPressed: onPrevious),
                  StreamBuilder<PlayerState>(
                      stream: player.playerStateStream,
                      builder: (_, __) => IconButton(
                          icon: Icon(busy
                              ? Icons.hourglass_empty
                              : player.playing
                                  ? Icons.pause
                                  : Icons.play_arrow),
                          onPressed: busy ? null : onPlay)),
                  IconButton(icon: const Icon(Icons.skip_next), onPressed: onNext),
                  menu,
                ]),
              ),
              StreamBuilder<Duration>(
                  stream: player.positionStream,
                  builder: (_, __) {
                    final total = player.duration?.inMilliseconds ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: LinearProgressIndicator(
                          minHeight: 2,
                          value: total == 0
                              ? 0
                              : (player.position.inMilliseconds / total).clamp(0.0, 1.0)),
                    );
                  }),
            ]),
          ),
        ),
      );
}
