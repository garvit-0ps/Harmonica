import 'package:just_audio_media_kit/mediakit_player.dart';

const eqFrequencies = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const eqMaxGain = 12.0;
const eqCustom = 'custom';

class EqPreset {
  const EqPreset(this.name, this.preamp, this.gains);
  final String name;
  final double preamp;
  final List<double> gains;
}

/// Negative preamps leave headroom for the boosted bands.
const eqPresets = <String, EqPreset>{
  'flat': EqPreset('Flat', 0, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  'acoustic': EqPreset('Acoustic', -3, [4, 4, 3, 1, 1.5, 1.5, 3, 3, 2.5, 2]),
  'bass_booster': EqPreset('Bass Booster', -5, [6, 5, 4, 2.5, 1, 0, 0, 0, 0, 0]),
  'bass_reducer': EqPreset('Bass Reducer', 0, [-6, -5, -4, -2.5, -1, 0, 0, 0, 0, 0]),
  'classical': EqPreset('Classical', -3, [4, 3, 2.5, 2, -1, -1, 0, 2, 3, 3.5]),
  'dance': EqPreset('Dance', -4.5, [3.5, 6, 4.5, 0, 1.5, 3.5, 5, 4, 3.5, 0]),
  'deep': EqPreset('Deep', -3, [4.5, 3.5, 1.5, 1, 2.5, 2, 1, -2, -3.5, -4.5]),
  'electronic': EqPreset('Electronic', -4, [4, 3.5, 1, 0, -2, 2, 1, 1, 4, 4.5]),
  'hip_hop': EqPreset('Hip Hop', -4, [5, 4, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3]),
  'jazz': EqPreset('Jazz', -3, [4, 3, 1.5, 2, -1.5, -1.5, 0, 1.5, 3, 3.5]),
  'latin': EqPreset('Latin', -3.5, [4, 3, 0, 0, -1.5, -1.5, -1.5, 0, 3, 4.5]),
  'loudness': EqPreset('Loudness', -5, [6, 4, 0, 0, -2, 0, -1, -4, 5, 1]),
  'lounge': EqPreset('Lounge', -2, [-3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1]),
  'piano': EqPreset('Piano', -3, [3, 2, 0, 2.5, 3, 1.5, 3.5, 4.5, 3, 3.5]),
  'pop': EqPreset('Pop', -3, [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5]),
  'rnb': EqPreset('RnB', -5, [2.5, 7, 5.5, 1.5, -2, -1.5, 2, 2.5, 3, 3.5]),
  'rock': EqPreset('Rock', -4, [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5]),
};

double eqClamp(double v) => v.isFinite ? v.clamp(-eqMaxGain, eqMaxGain).toDouble() : 0;

/// Exactly ten gains within range, whatever was stored.
List<double> eqSanitize(Iterable<double> values) {
  final list = values.toList();
  return List.generate(eqFrequencies.length, (i) => i < list.length ? eqClamp(list[i]) : 0.0);
}

typedef SavedEq = ({bool enabled, String preset, double preamp, List<double> bands});

/// Reads stored values, including those written by the older preset chips.
SavedEq restoreEq(Object? enabled, Object? preset, Object? preamp, Object? bands) {
  final gains = eqSanitize(
      bands is List ? bands.map((b) => double.tryParse('$b') ?? 0) : const <double>[]);
  final on = enabled != false;
  SavedEq named(String id) =>
      (enabled: on, preset: id, preamp: eqPresets[id]!.preamp, bands: eqPresets[id]!.gains);
  // Older versions saved no preamp.
  if (preamp == null) {
    switch (preset) {
      case 'acoustic':
        return named('acoustic');
      case 'bass':
        return named('bass_booster');
      case 'small':
        return (
          enabled: on,
          preset: eqCustom,
          preamp: 0,
          bands: const [-6, -2, 4, 4, 2, 0, 1, 2, 2, 1]
        );
      case 'custom':
        return (enabled: on, preset: eqCustom, preamp: 0, bands: gains);
      case 'off' when gains.any((g) => g != 0):
        // Keep the old custom sliders, switched off.
        return (enabled: false, preset: eqCustom, preamp: 0, bands: gains);
      default:
        return named('flat');
    }
  }
  final id = preset is String && (eqPresets.containsKey(preset) || preset == eqCustom)
      ? preset
      : eqCustom;
  return (
    enabled: on,
    preset: id,
    preamp: preamp is num ? eqClamp(preamp.toDouble()) : 0,
    bands: gains
  );
}

/// The bundled FFmpeg has the `equalizer` filter only, so nothing else is used.
/// The preamp is one extremely wide band, which changes every frequency evenly.
String eqFilter(bool enabled, double preamp, List<double> custom) {
  if (!enabled) return '';
  final gains = eqSanitize(custom);
  final level = eqClamp(preamp);
  final filters = [
    if (level != 0) 'equalizer=f=1000:t=q:w=0.001:g=${level.toStringAsFixed(1)}',
    for (var i = 0; i < gains.length; i++)
      if (gains[i] != 0)
        'equalizer=f=${eqFrequencies[i]}:t=o:w=1:g=${gains[i].toStringAsFixed(1)}'
  ];
  return filters.isEmpty ? '' : 'lavfi=[${filters.join(',')}]';
}

/// Reaches every live player, including the hidden crossfade one.
void applyEqualizer(bool enabled, double preamp, List<double> bands) =>
    MediaKitPlayer.setEqualizer(eqFilter(enabled, preamp, bands));
