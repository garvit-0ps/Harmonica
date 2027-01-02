import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/analytics_store.dart';
import 'services/youtube_service.dart';
import 'settings.dart';
import 'widgets.dart';

const _ranges = {'7D': 7, '30D': 30, '90D': 90, '1Y': 365};

class AnalyticsPage extends ConsumerStatefulWidget {
  const AnalyticsPage({super.key, required this.onPlay, required this.bottom});
  final ValueChanged<Track> onPlay;
  final double bottom;
  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  String range = '7D';

  String _fmtSeconds(int seconds) {
    final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
    return h > 0 ? '${h}h ${m}m' : '${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(listenHistoryProvider);
    final settings = ref.watch(settingsProvider);
    final scheme = Theme.of(context).colorScheme;
    final days = _ranges[range]!;
    final series = history.series(days);
    final totalSeconds = series.fold(0, (sum, e) => sum + e.$2);
    final topSongs = history.topSongs();

    Widget selector() {
      final buttons = Row(mainAxisSize: MainAxisSize.min, children: [
        for (final label in _ranges.keys)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: ChoiceChip(
                label: Text(label),
                selected: range == label,
                onSelected: (_) => setState(() => range = label)),
          ),
      ]);
      if (!settings.glass) return buttons;
      return GlassFinish(
        radius: BorderRadius.circular(20),
        blurSigma: 14,
        fillColor: scheme.primary.withValues(alpha: 0.14),
        child: Padding(padding: const EdgeInsets.all(4), child: buttons),
      );
    }

    Widget chart() {
      // 90D/1Y are grouped into weeks so the bars stay wide enough to see.
      final grouped = days <= 30
          ? series
          : [
              for (var i = 0; i < series.length; i += 7)
                (series[i].$1, series.skip(i).take(7).fold(0, (s, e) => s + e.$2)),
            ];
      final maxGrouped = grouped.fold(1, (m, e) => e.$2 > m ? e.$2 : m);
      return SizedBox(
        height: 140,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final entry in grouped)
            Expanded(
              child: Tooltip(
                message: '${entry.$1.month}/${entry.$1.day}: ${_fmtSeconds(entry.$2)}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: FractionallySizedBox(
                    heightFactor: entry.$2 == 0 ? 0.02 : entry.$2 / maxGrouped,
                    alignment: Alignment.bottomCenter,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: entry.$2 == 0 ? 0.15 : 0.8),
                          borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
    }

    return ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, widget.bottom), children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Analytics', style: Theme.of(context).textTheme.headlineSmall),
        selector(),
      ]),
      const SizedBox(height: 16),
      Text(
          'Listened ${_fmtSeconds(totalSeconds)} over the last '
          '${range == '1Y' ? 'year' : range.toLowerCase()}',
          style: TextStyle(color: scheme.onSurfaceVariant)),
      const SizedBox(height: 12),
      chart(),
      const SizedBox(height: 24),
      Text('Top songs', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (topSongs.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('Play some songs to see them here.')))
      else
        for (final t in topSongs)
          ListTile(
            leading: Art(t.thumbnail, size: 48),
            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(t.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${t.plays} plays', style: const TextStyle(fontSize: 12)),
                  Text(_fmtSeconds(t.seconds),
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ]),
            onTap: () => widget.onPlay(Track(t.videoId, t.title, t.channel, null, t.thumbnail)),
          ),
    ]);
  }
}
