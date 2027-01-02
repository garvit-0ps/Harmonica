import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import 'music_filter.dart';
import 'youtube_service.dart';
import 'platform_support.dart';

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
  if (isAndroid) return []; // Needs yt-dlp, which is Windows only.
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

/// How many songs Endless Radio adds at a time.
const radioBatch = 15;

/// The Mix first, topped up by a filtered search when it gives too few.
Future<List<Track>> autoplaySongs(Track current, List<Track> avoid,
    Future<List<Track>> Function() fallback) async {
  var picks = <Track>[];
  try {
    picks = pickSongs(await youtubeMix(current.videoId), [current, ...avoid],
        limit: radioBatch);
  } catch (e) {
    debugPrint('No mix: ${e.runtimeType}');
  }
  if (picks.length >= 10) return picks;
  try {
    return [
      ...picks,
      ...pickSongs(await fallback(), [current, ...avoid, ...picks],
          limit: radioBatch - picks.length)
    ];
  } catch (e) {
    if (picks.isEmpty) rethrow;
    return picks;
  }
}
