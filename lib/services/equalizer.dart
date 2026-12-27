import 'package:just_audio_media_kit/mediakit_player.dart';

const eqFrequencies = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const eqMaxGain = 12.0;
const eqNames = {
  'off': 'Off / Flat',
  'acoustic': 'Acoustic',
  'small': 'Small Speakers',
  'bass': 'Bass Boosted',
  'custom': 'Custom',
};
const _presets = <String, List<double>>{
  'acoustic': [3, 3, 2, 1, 0, 0, 1, 2, 2, 1],
  'small': [-6, -2, 4, 4, 2, 0, 1, 2, 2, 1],
  'bass': [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
};

/// Exactly ten gains within range, whatever was stored.
List<double> eqSanitize(Iterable<double> values) {
  final list = values.toList();
  return List.generate(eqFrequencies.length, (i) {
    final v = i < list.length ? list[i] : 0.0;
    return v.isFinite ? v.clamp(-eqMaxGain, eqMaxGain) : 0.0;
  });
}

/// The bundled FFmpeg has the `equalizer` filter only, so nothing else is used.
String eqFilter(String preset, List<double> custom) {
  final gains = eqSanitize(preset == 'custom' ? custom : _presets[preset] ?? const []);
  final bands = [
    for (var i = 0; i < gains.length; i++)
      if (gains[i] != 0)
        'equalizer=f=${eqFrequencies[i]}:t=o:w=1:g=${gains[i].toStringAsFixed(1)}'
  ];
  return bands.isEmpty ? '' : 'lavfi=[${bands.join(',')}]';
}

void applyEqualizer(String preset, List<double> custom) =>
    MediaKitPlayer.setEqualizer(eqFilter(preset, custom));
