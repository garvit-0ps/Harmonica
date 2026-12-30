import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'download_providers.dart';
import 'stream_resolver.dart';
import 'youtube_service.dart';

/// Asks YouTube for the audio streams only. The video ID is already known, so
/// there is no title lookup and no watch page.
Future<AudioStream> _directStream(YoutubeExplode client, String videoId) async {
  final timer = Stopwatch()..start();
  final manifest = await client.videos.streams
      .getManifest(videoId, requireWatchPage: false)
      .timeout(const Duration(seconds: 6));
  // Dubbed videos carry several languages: keep the original one.
  final audio = manifest.audioOnly
      .where((s) =>
          (s.audioTrack?.audioIsDefault ?? true) &&
          const ['mp4', 'webm'].contains(s.container.name))
      .toList()
    ..sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
  if (audio.isEmpty) throw ExtractionException('No audio-only stream.');
  // The best one up to about 160 kbps, which is the usual top quality.
  final usual = audio.where((s) => s.bitrate.bitsPerSecond <= 175000);
  final pick = usual.isEmpty ? audio.first : usual.last;
  debugPrint('Stream resolved directly in ${timer.elapsedMilliseconds} ms.');
  return AudioStream(pick.url, const {}, direct: true);
}

/// Playback's yt-dlp service is passed in. Background work gets its own, so
/// the two never cancel each other.
final streamResolverProvider =
    Provider.family<StreamResolver, YoutubeService>((ref, playback) {
  final client = YoutubeExplode();
  final background = YoutubeService();
  ref.onDispose(() {
    client.close();
    background.close();
  });
  final downloads = ref.read(downloadStoreProvider);
  return StreamResolver(
      local: downloads.localUri,
      direct: (id) => _directStream(client, id),
      fallback: (id, quiet) => (quiet ? background : playback).audioUrl(id));
});
