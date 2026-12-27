import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/mediakit_player.dart';

import 'eq_graph.dart';
import 'services/equalizer.dart';
import 'settings.dart';

class EqualizerSection extends ConsumerStatefulWidget {
  const EqualizerSection({super.key});
  @override
  ConsumerState<EqualizerSection> createState() => _EqualizerSectionState();
}

class _EqualizerSectionState extends ConsumerState<EqualizerSection> {
  /// Values while dragging. They are saved on release.
  List<double>? dragBands;
  double? dragPreamp;

  void preview({List<double>? bands, double? preamp}) {
    final s = ref.read(settingsProvider);
    setState(() {
      dragBands = bands ?? dragBands;
      dragPreamp = preamp ?? dragPreamp;
    });
    ref
        .read(settingsProvider.notifier)
        .previewEq(dragPreamp ?? s.eqPreamp, dragBands ?? eqSanitize(s.eqBands));
  }

  void commit() {
    final bands = dragBands, preamp = dragPreamp;
    if (bands == null && preamp == null) return;
    final s = ref.read(settingsProvider);
    final changed = (bands != null && !listEquals(bands, eqSanitize(s.eqBands))) ||
        (preamp != null && preamp != s.eqPreamp);
    ref.read(settingsProvider.notifier).change(s.copyWith(
        eqPreset: changed ? eqCustom : s.eqPreset, eqPreamp: preamp, eqBands: bands));
    setState(() {
      dragBands = null;
      dragPreamp = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);
    final gains = dragBands ?? eqSanitize(s.eqBands);
    final preamp = dragPreamp ?? s.eqPreamp;
    final dragging = dragBands != null || dragPreamp != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Equalizer', style: theme.textTheme.titleMedium),
          subtitle: Text(s.eqEnabled ? 'On' : 'Off: changes are saved but not heard'),
          value: s.eqEnabled,
          onChanged: (on) => controller.change(s.copyWith(eqEnabled: on))),
      ValueListenableBuilder<bool>(
          valueListenable: MediaKitPlayer.equalizerFailed,
          builder: (_, failed, __) => failed
              ? Text(
                  'The audio engine rejected the equalizer, so it is off. '
                  'Play the song again.',
                  style: TextStyle(color: theme.colorScheme.error))
              : const SizedBox.shrink()),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
              isExpanded: true,
              menuMaxHeight: 360,
              borderRadius: BorderRadius.circular(12),
              value: dragging ? eqCustom : s.eqPreset,
              items: [
                for (final preset in eqPresets.entries)
                  DropdownMenuItem(value: preset.key, child: Text(preset.value.name)),
                const DropdownMenuItem(value: eqCustom, child: Text('Custom')),
              ],
              onChanged: (id) {
                if (id == null) return;
                final preset = eqPresets[id];
                controller.change(s.copyWith(
                    eqPreset: id, eqPreamp: preset?.preamp, eqBands: preset?.gains));
              }),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        const Text('Preamp'),
        Expanded(
            child: Slider(
                min: -eqMaxGain,
                max: eqMaxGain,
                divisions: 48,
                value: preamp,
                onChanged: (v) => preview(preamp: v),
                onChangeEnd: (_) => commit())),
        SizedBox(width: 60, child: Text(eqDb(preamp), textAlign: TextAlign.end)),
      ]),
      Opacity(
        opacity: s.eqEnabled ? 1 : 0.5,
        child: EqGraph(
            gains: gains,
            onChanged: (band, gain) =>
                preview(bands: [...(dragBands ?? eqSanitize(s.eqBands))]..[band] = gain),
            onDone: commit),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
            icon: const Icon(Icons.restart_alt),
            label: const Text('Reset'),
            onPressed: () => controller.change(s.copyWith(
                eqPreset: 'flat', eqPreamp: 0, eqBands: eqPresets['flat']!.gains))),
      ),
    ]);
  }
}
