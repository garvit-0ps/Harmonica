import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import 'music_filter.dart';
import 'youtube_service.dart';

/// Reads one JSON object per line, as printed by `--flat-playlist --dump-json`.
List<Track> parseMix(String output) {
  final tracks = <Track>[];
  for (final line in const LineSplitter().convert(output)) {
    try {
      final item = jsonDecode(line);
      if (item is! Map) continue;
      final id = item['id'], title = item['title'], seconds = item['duration'];
      if (id is! String || title is! String || seconds is! num) continue;
      tracks.add(Track(id, title, '${item['channel'] ?? item['uploader'] ?? 'Unknown'}',
          Duration(seconds: seconds.round()), 'https://i.ytimg.com/vi/$id/mqdefault.jpg'));
    } on FormatException {
      continue;
    }
  }
  return tracks;
}

/// YouTube's Mix (radio) for a video, through the bundled yt-dlp.
Future<List<Track>> youtubeMix(String videoId) async {
  if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) return [];
  final sep = Platform.pathSeparator;
  final bin = '${File(Platform.resolvedExecutable).parent.path}${sep}bin';
  final process = await Process.start('$bin${sep}yt-dlp.exe', [
    '--ignore-config', '--flat-playlist', '--dump-json', '--no-warnings',
    '--encoding', 'utf-8', '--socket-timeout', '15', '--playlist-end', '40',
    '--no-js-runtimes', '--js-runtimes', 'deno:$bin${sep}deno.exe',
    '--', 'https://www.youtube.com/watch?v=$videoId&list=RD$videoId',
  ]);
  final out = process.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
  process.stderr.drain<void>().ignore();
  final timeout = Future<int>.delayed(const Duration(seconds: 45), () {
    process.kill();
    return -1;
  });
  await Future.any([process.exitCode, timeout]);
  return parseMix(await out.timeout(const Duration(seconds: 5)));
}

/// The Mix first; a filtered search if it gives nothing usable.
Future<List<Track>> autoplaySongs(Track current, List<Track> avoid,
    Future<List<Track>> Function() fallback) async {
  try {
    final picks = pickSongs(await youtubeMix(current.videoId), [current, ...avoid]);
    if (picks.isNotEmpty) return picks;
  } catch (e) {
    debugPrint('No mix: ${e.runtimeType}');
  }
  return pickSongs(await fallback(), [current, ...avoid]);
}
