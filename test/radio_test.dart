import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:harmonia/services/dominant_color.dart';
import 'package:harmonia/services/music_filter.dart';
import 'package:harmonia/services/youtube_service.dart';

void main() {
  test('the vivid colour wins over a dark background', () {
    final pixels = Uint8List.fromList([
      for (var i = 0; i < 10; i++) ...[5, 5, 5, 255],
      for (var i = 0; i < 3; i++) ...[200, 30, 30, 255],
    ]);
    expect(dominantColor(pixels), 0xffc81e1e);
  });

  test('grey artwork gives its average, and no pixels give nothing', () {
    expect(dominantColor(Uint8List.fromList([100, 100, 100, 255])), 0xff646464);
    expect(dominantColor(Uint8List(0)), isNull);
  });

  test('a radio batch holds fifteen different songs', () {
    final found = [
      for (var i = 0; i < 30; i++)
        Track('id$i', 'Song number $i', 'Artist $i', const Duration(minutes: 3), '')
    ];
    expect(pickSongs(found, found.take(2), limit: 15).length, 15);
  });
}
