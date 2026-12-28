class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration time;
  final String text;
}

/// Reads LRC text such as "[01:02.50] words". A line may have several times.
List<LyricLine> parseLrc(String lrc) {
  final stamp = RegExp(r'^\s*\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  final shift = RegExp(r'\[offset:\s*([+-]?\d+)\s*\]').firstMatch(lrc);
  // A positive offset shows the words earlier.
  final offset = Duration(milliseconds: int.tryParse(shift?[1] ?? '') ?? 0);
  final lines = <LyricLine>[];
  for (var rest in lrc.split('\n')) {
    final times = <Duration>[];
    for (var m = stamp.firstMatch(rest); m != null; m = stamp.firstMatch(rest)) {
      times.add(Duration(
          minutes: int.parse(m[1]!),
          seconds: int.parse(m[2]!),
          milliseconds: int.parse((m[3] ?? '0').padRight(3, '0'))));
      rest = rest.substring(m.end);
    }
    for (final time in times) {
      final shifted = time - offset;
      lines.add(LyricLine(shifted.isNegative ? Duration.zero : shifted, rest.trim()));
    }
  }
  return lines..sort((a, b) => a.time.compareTo(b.time));
}

/// The line being sung at [position], or -1 before the first one.
int activeLine(List<LyricLine> lines, Duration position) {
  var low = 0, high = lines.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    if (lines[middle].time <= position) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low - 1;
}
