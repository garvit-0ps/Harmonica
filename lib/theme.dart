import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppTheme {
  const AppTheme(this.id, this.name, this.light, this.swatch, this.background, this.surface,
      this.elevated, this.accent);
  final String id, name;
  final bool light;
  final Color swatch, background, surface, elevated, accent;

  ThemeData get data {
    final brightness = light ? Brightness.light : Brightness.dark;
    final text = light ? const Color(0xFF1C1D22) : const Color(0xFFF2F2F6);
    final muted = light ? const Color(0xFF50525C) : const Color(0xFFBCBDC8);
    final border = Color.alphaBlend(text.withValues(alpha: 0.14), surface);
    final tint = Color.alphaBlend(accent.withValues(alpha: light ? 0.14 : 0.24), surface);
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness).copyWith(
      primary: accent,
      onPrimary: light ? Colors.white : const Color(0xFF101014),
      primaryContainer: tint,
      onPrimaryContainer: text,
      secondaryContainer: tint,
      onSecondaryContainer: text,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: muted,
      surfaceContainerLowest: background,
      surfaceContainerLow: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: elevated,
      surfaceContainerHighest: elevated,
      outline: muted,
      outlineVariant: border,
      surfaceTint: Colors.transparent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      dividerTheme: DividerThemeData(color: border, space: 1, thickness: 1),
      sliderTheme: const SliderThemeData(
          trackHeight: 3, thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6)),
    );
  }
}

const appThemes = <AppTheme>[
  AppTheme('white', 'White', true, Color(0xFFFFFFFF), Color(0xFFF5F6FA), Color(0xFFFFFFFF),
      Color(0xFFF0F1F5), Color(0xFF4355C7)),
  AppTheme('lavender', 'Lavender', true, Color(0xFFCBB7F2), Color(0xFFF3EEFC), Color(0xFFFBF9FF),
      Color(0xFFEDE5FA), Color(0xFF6A45B8)),
  AppTheme('ocean', 'Ocean', true, Color(0xFF5BA8E0), Color(0xFFEAF4FB), Color(0xFFF8FCFF),
      Color(0xFFDFEFF9), Color(0xFF12619F)),
  AppTheme('mint', 'Mint', true, Color(0xFF8FE0C0), Color(0xFFEAF7F1), Color(0xFFF8FDFB),
      Color(0xFFDEF2E9), Color(0xFF0B6E4F)),
  AppTheme('rose', 'Rose', true, Color(0xFFF4B6C8), Color(0xFFFCEEF2), Color(0xFFFFF9FA),
      Color(0xFFF9E2E8), Color(0xFFA92F5B)),
  AppTheme('sand', 'Sand', true, Color(0xFFDDC59B), Color(0xFFF7F1E6), Color(0xFFFDFAF4),
      Color(0xFFF0E7D6), Color(0xFF825410)),
  AppTheme('black', 'Black', false, Color(0xFF08080A), Color(0xFF0A0A0C), Color(0xFF131316),
      Color(0xFF1D1D22), Color(0xFF9DAEFF)),
  AppTheme('midnight', 'Midnight', false, Color(0xFF172554), Color(0xFF0A1024), Color(0xFF111A35),
      Color(0xFF1A2647), Color(0xFF6FC3FF)),
  AppTheme('amethyst', 'Amethyst', false, Color(0xFF4C2375), Color(0xFF140C20), Color(0xFF1E1330),
      Color(0xFF2A1C42), Color(0xFFC29BFF)),
  AppTheme('forest', 'Forest', false, Color(0xFF14532D), Color(0xFF08150F), Color(0xFF0E2118),
      Color(0xFF163023), Color(0xFF55D69A)),
  AppTheme('crimson', 'Crimson', false, Color(0xFF6B1020), Color(0xFF17080C), Color(0xFF230D13),
      Color(0xFF32141C), Color(0xFFFF8793)),
  AppTheme('sunset', 'Sunset', false, Color(0xFFB4532F), Color(0xFF1A0F12), Color(0xFF27161A),
      Color(0xFF382023), Color(0xFFFFA36C)),
];

const _key = 'app_theme';

AppTheme themeById(String? id) => appThemes.firstWhere((t) => t.id == id,
    orElse: () => appThemes.firstWhere((t) => t.id == 'black'));

final themeProvider = StateProvider<AppTheme>((ref) => themeById('black'));

/// [lightLogo] carries over the old logo choice when no theme is saved yet.
Future<AppTheme> loadTheme({required bool lightLogo}) async {
  try {
    final saved = (await SharedPreferences.getInstance()).get(_key);
    if (saved == null) return themeById(lightLogo ? 'white' : 'black');
    return themeById(saved is String ? saved : null);
  } catch (e) {
    debugPrint('Could not read theme: $e');
    return themeById('black');
  }
}

Future<void> _selectTheme(StateController<AppTheme> notifier, AppTheme choice) async {
  notifier.state = choice;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, choice.id);
  } catch (e) {
    debugPrint('Could not save theme: $e');
  }
}

/// All twelve themes. A click applies the theme at once.
class ThemeGrid extends ConsumerWidget {
  const ThemeGrid({super.key, this.onPicked});
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final light in [true, false]) ...[
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(light ? 'Light' : 'Dark', style: Theme.of(context).textTheme.titleSmall)),
        Wrap(children: [
          for (final t in appThemes.where((t) => t.light == light))
            _Swatch(t, t.id == current.id, () {
              _selectTheme(ref.read(themeProvider.notifier), t);
              onPicked?.call();
            }),
        ]),
      ],
    ]);
  }
}

class ThemeButton extends ConsumerWidget {
  const ThemeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
        tooltip: 'Choose theme',
        icon: Icon(ref.watch(themeProvider).light
            ? Icons.light_mode_outlined
            : Icons.dark_mode_outlined),
        onPressed: () {
          FocusManager.instance.primaryFocus?.unfocus();
          showDialog<void>(
              context: context,
              barrierColor: Colors.black26,
              builder: (context) => Dialog(
                    alignment: Alignment.topRight,
                    insetPadding: const EdgeInsets.fromLTRB(16, 64, 16, 16),
                    child: SizedBox(
                      width: 320,
                      child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: ThemeGrid(onPicked: () => Navigator.pop(context))),
                    ),
                  ));
        },
      );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.theme, this.selected, this.onTap);
  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 96,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                    color: theme.swatch,
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: selected ? scheme.onSurface : scheme.outline,
                        width: selected ? 3 : 1)),
                child: selected
                    ? Icon(Icons.check, color: theme.light ? Colors.black : Colors.white)
                    : null,
              ),
              const SizedBox(height: 4),
              Text(theme.name, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      ),
    );
  }
}
