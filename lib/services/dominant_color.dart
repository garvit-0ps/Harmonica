import 'dart:math';
import 'dart:typed_data';

/// The most vivid common colour in raw RGBA pixels, as 0xAARRGGBB.
/// Falls back to the average for grey or black artwork.
int? dominantColor(Uint8List rgba) {
  if (rgba.length < 4) return null;
  // Twelve hue groups; each holds weight, red, green and blue.
  final groups = List.generate(12, (_) => [0.0, 0.0, 0.0, 0.0]);
  final all = [0.0, 0.0, 0.0, 0.0];
  void add(List<double> into, double weight, int r, int g, int b) {
    into[0] += weight;
    into[1] += r * weight;
    into[2] += g * weight;
    into[3] += b * weight;
  }

  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    add(all, 1, r, g, b);
    final high = max(r, max(g, b)), low = min(r, min(g, b));
    if (high < 40) continue;
    final saturation = (high - low) / high;
    if (saturation < 0.25) continue;
    final span = (high - low).toDouble();
    var hue = high == r
        ? (g - b) / span
        : high == g
            ? 2 + (b - r) / span
            : 4 + (r - g) / span;
    if (hue < 0) hue += 6;
    add(groups[(hue * 2).floor() % 12], saturation * high / 255, r, g, b);
  }
  var best = groups.reduce((a, b) => a[0] >= b[0] ? a : b);
  if (best[0] == 0) best = all;
  int channel(int n) => (best[n] / best[0]).round().clamp(0, 255);
  return 0xff000000 | channel(1) << 16 | channel(2) << 8 | channel(3);
}
