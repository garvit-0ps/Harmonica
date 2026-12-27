import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

class AppSettings {
  const AppSettings(
      {this.glass = true, this.tinted = true, this.endless = false, this.logo = 'auto'});
  final bool glass, tinted, endless;

  /// 'auto' (follow the theme), 'dark' or 'light'.
  final String logo;

  AppSettings copyWith({bool? glass, bool? tinted, bool? endless, String? logo}) => AppSettings(
      glass: glass ?? this.glass,
      tinted: tinted ?? this.tinted,
      endless: endless ?? this.endless,
      logo: logo ?? this.logo);
}

Future<AppSettings> loadSettings() async {
  try {
    final p = await SharedPreferences.getInstance();
    final logo = p.get('logo_override');
    return AppSettings(
        glass: p.get('glass_enabled') != false,
        tinted: p.get('glass_style') != 'clear',
        endless: p.get('endless_queue') == true,
        logo: logo == 'dark' || logo == 'light' ? logo as String : 'auto');
  } catch (e) {
    debugPrint('Could not read settings: $e');
    return const AppSettings();
  }
}

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController([super.initial = const AppSettings()]);
  Future<void> _saving = Future.value();

  void change(AppSettings next) {
    state = next;
    // Writes run in order, so older values cannot overwrite newer ones.
    _saving = _saving.then((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setBool('glass_enabled', next.glass);
        await p.setString('glass_style', next.tinted ? 'tinted' : 'clear');
        await p.setBool('endless_queue', next.endless);
        await p.setString('logo_override', next.logo);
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
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final name in ['Off / Flat', 'Acoustic', 'Small Speakers', 'Bass Boosted', 'Custom'])
          ChoiceChip(
              label: Text(name), selected: name == 'Off / Flat', onSelected: null),
      ]),
      const Text('Unavailable: the Windows audio backend (just_audio_media_kit) '
          'has no equalizer support.'),
      const Divider(),
      heading('Crossfade'),
      const SwitchListTile(title: Text('Crossfade'), value: false, onChanged: null),
      const Slider(min: 2, max: 8, value: 3, onChanged: null),
      const Text('Unavailable: overlapping two songs needs a second player, '
          'which Harmonia does not use.'),
    ]);
  }
}
