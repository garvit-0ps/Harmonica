import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'services/genres.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final named = {for (final g in allGenres) g.name: g}.values;
    final top = overlay;
    // Content and glass run under the system navigation bar.
    final inset = MediaQuery.paddingOf(context).bottom;
    return PopScope(
      // The phone's Back button closes panels, then returns Home.
      canPop: top == null && page.kind == PageKind.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        top != null ? onBack() : onGo(PageKind.home);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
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
              Expanded(child: content(inset + (miniPlayer == null ? 88 : 160))),
            ]),
            Positioned(
              left: 12,
              right: 12,
              bottom: 8 + inset,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (miniPlayer != null) ...[miniPlayer!, const SizedBox(height: 8)],
                MobileDock(page: page.kind, onGo: onGo),
              ]),
            ),
            if (top != null)
              Positioned.fill(
                  child: Material(color: scheme.surface, child: SafeArea(top: false, child: top))),
          ]),
        ),
      ),
    );
  }
}

/// Liquid Glass for the floating controls, or a solid surface when glass is off.
class FloatingGlass extends ConsumerWidget {
  const FloatingGlass({super.key, required this.radius, required this.child});
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final scheme = Theme.of(context).colorScheme;
    final corners = BorderRadius.circular(radius);
    final shape = RoundedRectangleBorder(borderRadius: corners);
    if (!settings.glass) {
      return Material(
          color: scheme.surfaceContainerHigh,
          elevation: 6,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: child);
    }
    final dark = scheme.brightness == Brightness.dark;
    // Kept thin so the artwork scrolling underneath shows through.
    final alpha = settings.tinted ? (dark ? 0.35 : 0.55) : (dark ? 0.12 : 0.3);
    return GlassFinish(
      radius: corners,
      blurSigma: settings.tinted ? 14 : 10,
      fillColor: (dark ? Colors.black : Colors.white).withValues(alpha: alpha),
      child: Material(
          color: Colors.transparent,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: child),
    );
  }
}

/// The tab pill, with Search in its own circle beside it.
class MobileDock extends ConsumerWidget {
  const MobileDock({super.key, required this.page, required this.onGo});
  final PageKind page;
  final void Function(PageKind kind, [String? id]) onGo;
  static const height = 64.0;

  /// The active tab's bubble: brighter than the dock, never darker.
  Widget bubble(BuildContext context, bool glass, bool active, Widget child) {
    if (!active) return child;
    final radius = BorderRadius.circular(height / 2);
    if (!glass) {
      return DecoratedBox(
          decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer, borderRadius: radius),
          child: child);
    }
    return GlassFinish(
        radius: radius,
        blurSigma: 4,
        fillColor: Colors.white.withValues(alpha: 0.08),
        child: child);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = ref.watch(settingsProvider).glass;
    final scheme = Theme.of(context).colorScheme;
    final library = const [PageKind.playlists, PageKind.collection, PageKind.downloads];

    Widget tab(IconData icon, String label, PageKind kind, bool active) {
      final color = active ? scheme.primary : scheme.onSurface;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: bubble(
              context,
              glass,
              active,
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onGo(kind),
                  child: SizedBox(
                    height: height - 8,
                    width: double.infinity,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(icon, color: color),
                      Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          style: TextStyle(fontSize: 11, color: color)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final searching = page == PageKind.search;
    return Row(children: [
      Expanded(
        child: FloatingGlass(
          radius: height / 2,
          child: SizedBox(
            height: height,
            child: Row(children: [
              tab(Icons.home_rounded, 'Home', PageKind.home, page == PageKind.home),
              tab(Icons.sensors, 'Mix', PageKind.mix, page == PageKind.mix),
              tab(Icons.insights, 'Analytics', PageKind.analytics, page == PageKind.analytics),
              tab(Icons.library_music, 'Library', PageKind.playlists, library.contains(page)),
            ]),
          ),
        ),
      ),
      const SizedBox(width: 8),
      FloatingGlass(
        radius: height / 2,
        child: SizedBox.square(
          dimension: height,
          child: bubble(
            context,
            glass,
            searching,
            Center(
              child: IconButton(
                tooltip: 'Search',
                iconSize: 28,
                color: searching ? scheme.primary : scheme.onSurface,
                icon: const Icon(Icons.search),
                onPressed: () => onGo(PageKind.search)),
            ),
          ),
        ),
      ),
    ]);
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
  Widget build(BuildContext context) => FloatingGlass(
        radius: 28,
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
