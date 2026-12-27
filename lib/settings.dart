import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/mediakit_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/equalizer.dart';
import 'theme.dart';

class AppSettings {
  const AppSettings(
      {this.glass = true,
      this.tinted = true,
      this.endless = false,
      this.logo = 'auto',
      this.eqPreset = 'off',
      this.eqBands = const []});
  final bool glass, tinted, endless;

  /// 'auto' (follow the theme), 'dark' or 'light'.
  final String logo;
  final String eqPreset;

  /// Gains for the Custom preset.
  final List<double> eqBands;

  AppSettings copyWith(
          {bool? glass,
          bool? tinted,
          bool? endless,
          String? logo,
          String? eqPreset,
          List<double>? eqBands}) =>
      AppSettings(
          glass: glass ?? this.glass,
          tinted: tinted ?? this.tinted,
          endless: endless ?? this.endless,
          logo: logo ?? this.logo,
          eqPreset: eqPreset ?? this.eqPreset,
          eqBands: eqBands ?? this.eqBands);
}

Future<AppSettings> loadSettings() async {
  try {
    final p = await SharedPreferences.getInstance();
    final logo = p.get('logo_override');
    final preset = p.get('eq_preset');
    final bands = p.get('eq_bands');
    return AppSettings(
        glass: p.get('glass_enabled') != false,
        tinted: p.get('glass_style') != 'clear',
        endless: p.get('endless_queue') == true,
        logo: logo == 'dark' || logo == 'light' ? logo as String : 'auto',
        eqPreset: preset is String && eqNames.containsKey(preset) ? preset : 'off',
        eqBands: eqSanitize(bands is List
            ? bands.map((b) => double.tryParse('$b') ?? 0)
            : const <double>[]));
  } catch (e) {
    debugPrint('Could not read settings: $e');
    return const AppSettings();
  }
}

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController([super.initial = const AppSettings()]) {
    applyEqualizer(state.eqPreset, state.eqBands);
  }
  Future<void> _saving = Future.value();

  void change(AppSettings next) {
    final old = state;
    state = next;
    if (next.eqPreset != old.eqPreset || next.eqBands != old.eqBands) {
      applyEqualizer(next.eqPreset, next.eqBands);
    }
    // Writes run in order, so older values cannot overwrite newer ones.
    _saving = _saving.then((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setBool('glass_enabled', next.glass);
        await p.setString('glass_style', next.tinted ? 'tinted' : 'clear');
        await p.setBool('endless_queue', next.endless);
        await p.setString('logo_override', next.logo);
        await p.setString('eq_preset', next.eqPreset);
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
  const GlassSurface({super.key, required this.child, this.popup = false});
  final Widget child;
  final bool popup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(20);
    final base = settings.tinted
        ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.18), scheme.surfaceContainerHigh)
        : scheme.surfaceContainerHigh;
    // Popups stay more opaque so long text remains readable.
    final alpha = popup ? 0.9 : (settings.tinted ? 0.72 : 0.45);
    final material = Material(
      color: settings.glass ? base.withValues(alpha: alpha) : scheme.surfaceContainerHigh,
      elevation: settings.glass ? 0 : 3,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
              color: settings.glass
                  ? scheme.onSurface.withValues(alpha: 0.18)
                  : scheme.outlineVariant)),
      child: child,
    );
    if (!settings.glass) return material;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: material),
    );
  }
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
      heading('Appearance'),
      const ThemeGrid(),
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
      heading('Equalizer'),
      const EqualizerSection(),
      const Divider(),
      heading('Crossfade'),
      const SwitchListTile(title: Text('Crossfade'), value: false, onChanged: null),
      const Text('Not built yet. It is the next upgrade.'),
    ]);
  }
}

class EqualizerSection extends ConsumerStatefulWidget {
  const EqualizerSection({super.key});
  @override
  ConsumerState<EqualizerSection> createState() => _EqualizerSectionState();
}

class _EqualizerSectionState extends ConsumerState<EqualizerSection> {
  /// Holds slider positions while dragging; applied on release.
  List<double>? drag;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final gains = drag ?? eqSanitize(s.eqBands);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final preset in eqNames.entries)
          ChoiceChip(
              label: Text(preset.value),
              selected: s.eqPreset == preset.key,
              onSelected: (_) => controller.change(s.copyWith(eqPreset: preset.key))),
      ]),
      ValueListenableBuilder<bool>(
          valueListenable: MediaKitPlayer.equalizerFailed,
          builder: (_, failed, __) => failed
              ? Text(
                  'The audio engine rejected the equalizer, so it is off. '
                  'Play the song again.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error))
              : const SizedBox.shrink()),
      if (s.eqPreset == 'custom') ...[
        for (var i = 0; i < eqFrequencies.length; i++)
          Row(children: [
            SizedBox(
                width: 52,
                child: Text(eqFrequencies[i] < 1000
                    ? '${eqFrequencies[i]} Hz'
                    : '${eqFrequencies[i] ~/ 1000} kHz')),
            Expanded(
                child: Slider(
                    min: -eqMaxGain,
                    max: eqMaxGain,
                    divisions: 24,
                    value: gains[i],
                    onChanged: (v) => setState(() => drag = [...gains]..[i] = v),
                    onChangeEnd: (v) {
                      final next = [...gains]..[i] = v;
                      setState(() => drag = null);
                      controller.change(ref.read(settingsProvider).copyWith(eqBands: next));
                    })),
            SizedBox(width: 52, child: Text('${gains[i].round()} dB')),
          ]),
        TextButton(
            onPressed: () {
              setState(() => drag = null);
              controller.change(s.copyWith(eqBands: eqSanitize(const [])));
            },
            child: const Text('Reset to flat')),
      ],
    ]);
  }
}
