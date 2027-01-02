import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_section.dart';
import 'eq_section.dart';
import 'services/equalizer.dart';
import 'services/library_store.dart';
import 'services/platform_support.dart';
import 'services/playlist_importer.dart';

class AppSettings {
  const AppSettings(
      {this.glass = true,
      this.tinted = true,
      this.endless = true,
      this.crossfade = false,
      this.logo = 'auto',
      this.eqEnabled = true,
      this.eqPreset = 'flat',
      this.eqPreamp = 0,
      this.eqBands = const []});
  final bool glass, tinted, endless, crossfade;

  /// 'auto' (follow the theme), 'dark' or 'light'.
  final String logo;
  final bool eqEnabled;
  final String eqPreset;
  final double eqPreamp;

  /// The ten gains in use, whichever preset they came from.
  final List<double> eqBands;

  AppSettings copyWith(
          {bool? glass,
          bool? tinted,
          bool? endless,
          bool? crossfade,
          String? logo,
          bool? eqEnabled,
          String? eqPreset,
          double? eqPreamp,
          List<double>? eqBands}) =>
      AppSettings(
          glass: glass ?? this.glass,
          tinted: tinted ?? this.tinted,
          endless: endless ?? this.endless,
          crossfade: crossfade ?? this.crossfade,
          logo: logo ?? this.logo,
          eqEnabled: eqEnabled ?? this.eqEnabled,
          eqPreset: eqPreset ?? this.eqPreset,
          eqPreamp: eqPreamp ?? this.eqPreamp,
          eqBands: eqBands ?? this.eqBands);
}

Future<AppSettings> loadSettings() async {
  try {
    final p = await SharedPreferences.getInstance();
    final logo = p.get('logo_override');
    final eq = restoreEq(p.get('eq_enabled'), p.get('eq_preset'), p.get('eq_preamp'),
        p.get('eq_bands'));
    return AppSettings(
        glass: p.get('glass_enabled') != false,
        tinted: p.get('glass_style') != 'clear',
        endless: p.get('endless_queue') != false,
        crossfade: p.get('crossfade_enabled') == true,
        logo: logo == 'dark' || logo == 'light' ? logo as String : 'auto',
        eqEnabled: eq.enabled,
        eqPreset: eq.preset,
        eqPreamp: eq.preamp,
        eqBands: eq.bands);
  } catch (e) {
    debugPrint('Could not read settings: $e');
    return const AppSettings();
  }
}

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController([super.initial = const AppSettings()]) {
    applyEqualizer(state.eqEnabled, state.eqPreamp, state.eqBands);
  }
  Future<void> _saving = Future.value();
  Timer? _throttle;
  (double, List<double>)? _pending;
  bool _previewing = false;

  /// Lets a drag be heard without saving it or flooding the engine.
  void previewEq(double preamp, List<double> bands) {
    _previewing = true;
    _pending = (preamp, bands);
    if (_throttle == null) _sendPending();
  }

  void _sendPending() {
    final next = _pending;
    _pending = null;
    if (next == null) {
      _throttle = null;
      return;
    }
    applyEqualizer(state.eqEnabled, next.$1, next.$2);
    _throttle = Timer(const Duration(milliseconds: 120), _sendPending);
  }

  @override
  void dispose() {
    _throttle?.cancel();
    super.dispose();
  }

  void change(AppSettings next) {
    final old = state;
    state = next;
    if (_previewing ||
        next.eqEnabled != old.eqEnabled ||
        next.eqPreamp != old.eqPreamp ||
        next.eqBands != old.eqBands) {
      // The final value always reaches the engine.
      _throttle?.cancel();
      _throttle = null;
      _pending = null;
      _previewing = false;
      applyEqualizer(next.eqEnabled, next.eqPreamp, next.eqBands);
    }
    // Writes run in order, so older values cannot overwrite newer ones.
    _saving = _saving.then((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setBool('glass_enabled', next.glass);
        await p.setString('glass_style', next.tinted ? 'tinted' : 'clear');
        await p.setBool('endless_queue', next.endless);
        await p.setBool('crossfade_enabled', next.crossfade);
        await p.setString('logo_override', next.logo);
        await p.setBool('eq_enabled', next.eqEnabled);
        await p.setString('eq_preset', next.eqPreset);
        await p.setDouble('eq_preamp', next.eqPreamp);
        await p.setStringList('eq_bands', [for (final b in next.eqBands) '$b']);
      } catch (e) {
        debugPrint('Could not save settings: $e');
      }
    });
  }
}

final settingsProvider =
    StateNotifierProvider<SettingsController, AppSettings>((ref) => SettingsController());

/// Frosted surface, or a solid one when Liquid Glass is off.
class GlassSurface extends ConsumerWidget {
  const GlassSurface({super.key, required this.child, this.popup = false, this.corner = 20});
  final double corner;
  final Widget child;
  final bool popup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(corner);
    final base = settings.tinted
        ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.18), scheme.surfaceContainerHigh)
        : scheme.surfaceContainerHigh;
    // Popups stay more opaque so long text remains readable.
    final alpha = popup ? 0.9 : (settings.tinted ? 0.72 : 0.45);
    if (!settings.glass) {
      return Material(
        color: scheme.surfaceContainerHigh,
        elevation: 3,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            borderRadius: radius, side: BorderSide(color: scheme.outlineVariant)),
        child: child,
      );
    }
    return GlassFinish(
      radius: radius,
      blurSigma: 18,
      fillColor: base.withValues(alpha: alpha),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: child,
      ),
    );
  }
}

/// The shared liquid-glass finish: a blurred, tinted backdrop with a faint
/// all-round border and a soft highlight along the top, as if light were
/// glancing off curved glass. Used by GlassSurface, DockGlass and any
/// selected/active pill that should look like glass instead of a flat fill.
class GlassFinish extends StatelessWidget {
  const GlassFinish(
      {super.key,
      required this.radius,
      required this.blurSigma,
      required this.fillColor,
      required this.child});
  final BorderRadius radius;
  final double blurSigma;
  final Color fillColor;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Stack(children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fillColor,
                  borderRadius: radius,
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 1,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: 0.16),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55],
                  ),
                ),
              ),
            ),
            child,
          ]),
        ),
      );
}

class SettingsView extends ConsumerWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    Widget heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium));
    return ListView(padding: const EdgeInsets.all(16), children: [
      const AccountSection(),
      const Divider(),
      ListTile(
          leading: const Icon(Icons.playlist_add),
          title: const Text('Import Playlist'),
          subtitle: const Text('YouTube, YouTube Music, EchoMusic or Spotify link'),
          onTap: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => const _ImportDialog())),
      const Divider(),
      heading('Liquid Glass'),
      SwitchListTile(
          title: const Text('Liquid Glass'),
          value: s.glass,
          onChanged: (on) => controller.change(s.copyWith(glass: on))),
      if (s.glass)
        SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Clear')),
              ButtonSegment(value: true, label: Text('Tinted')),
            ],
            selected: {s.tinted},
            onSelectionChanged: (v) => controller.change(s.copyWith(tinted: v.first))),
      const Divider(),
      heading('In-app logo'),
      SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'auto', label: Text('Auto')),
            ButtonSegment(value: 'dark', label: Text('Dark')),
            ButtonSegment(value: 'light', label: Text('Light')),
          ],
          selected: {s.logo},
          onSelectionChanged: (v) => controller.change(s.copyWith(logo: v.first))),
      const Text('This does not change the Windows or taskbar icon.'),
      const Divider(),
      if (!isAndroid) const EqualizerSection(),
      const Divider(),
      heading('Crossfade'),
      SwitchListTile(
          title: const Text('Crossfade'),
          subtitle: const Text('Blends the last 6 seconds into the next song in Up Next.'),
          value: s.crossfade,
          onChanged: (on) => controller.change(s.copyWith(crossfade: on))),
    ]);
  }
}

class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog();
  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  final url = TextEditingController();
  bool busy = false, closed = false;
  String status = '';
  String? error, summary;

  @override
  void dispose() {
    closed = true;
    url.dispose();
    super.dispose();
  }

  Future<void> start() async {
    if (busy) return;
    final library = ref.read(libraryProvider.notifier);
    setState(() {
      busy = true;
      error = null;
      status = 'Reading playlist...';
    });
    try {
      final result = await importPlaylist(url.text,
          cancelled: () => closed,
          progress: (done, total) {
            if (closed) return;
            setState(() => status =
                total == null ? 'Importing $done...' : 'Importing $done / $total...');
          });
      if (closed) return;
      final id = await library.create(result.name);
      await library.apply((d) => result.tracks.fold(d, (next, t) => next.add(id, t)));
      if (closed) return;
      setState(() => summary = [
            'Imported ${result.tracks.length} songs from "${result.name}".',
            if (result.limited)
              'Spotify only shows about 100 songs this way, so some may be missing.',
            if (result.skipped.isNotEmpty)
              'Skipped ${result.skipped.length}:\n${result.skipped.join('\n')}',
          ].join('\n\n'));
    } catch (e) {
      if (!closed) {
        setState(() => error = e is ImportError ? e.message : 'Import failed. Try again.');
      }
    } finally {
      if (!closed) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) closed = true;
        },
        child: AlertDialog(
          title: const Text('Import Playlist'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (summary != null)
                ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(child: Text(summary!)))
              else ...[
                TextField(
                    controller: url,
                    enabled: !busy,
                    autofocus: true,
                    onSubmitted: (_) => start(),
                    decoration:
                        InputDecoration(labelText: 'Playlist link', errorText: error, errorMaxLines: 3)),
                if (busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(status),
                ],
              ],
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(summary == null ? 'Cancel' : 'Close')),
            if (summary == null)
              FilledButton(onPressed: busy ? null : start, child: const Text('Import')),
          ],
        ),
      );
}
