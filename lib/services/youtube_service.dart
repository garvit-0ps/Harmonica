import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'platform_support.dart';

/// A queue entry. It holds the video ID, never a stream URL.
class Track {
  const Track(this.videoId, this.title, this.channel, this.duration, this.thumbnail);
  final String videoId, title, channel, thumbnail;
  final Duration? duration;
  String get page => 'https://www.youtube.com/watch?v=$videoId';
}

/// A short-lived stream URL and the headers needed to open it.
class AudioStream {
  const AudioStream(this.url, this.headers, {this.direct = false});
  final Uri url;
  final Map<String, String> headers;

  /// Found by the quick in-app lookup, not by yt-dlp.
  final bool direct;
}

class ExtractionException implements Exception {
  ExtractionException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Removes URLs and secrets, and shortens the text.
String _clean(String text) {
  var out = text
      .replaceAll(RegExp(r'https?://[^\s,)\]]+'), '<url>')
      .replaceAllMapped(
          RegExp(r'\b(key|sig|lsig|signature|token|pot|cookie|authorization)\s*[=:]\s*[^\s&,;]+',
              caseSensitive: false),
          (m) => '${m[1]}=<hidden>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (out.length > 300) out = '${out.substring(0, 300)}...';
  return out;
}

/// Highest bitrate among MP4 and WebM streams.
T? pickBest<T>(Iterable<T> streams, String Function(T) container, int Function(T) bitrate) {
  T? best;
  for (final s in streams) {
    if (!const ['mp4', 'webm'].contains(container(s))) continue;
    if (best == null || bitrate(s) > bitrate(best)) best = s;
  }
  return best;
}

String formatTime(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return d.inHours > 0
      ? '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}'
      : '${d.inMinutes}:${two(d.inSeconds % 60)}';
}

String describeError(Object e) {
  if (e is ExtractionException) return 'Stream extraction failed.\n${e.message}';
  final String stage;
  if (e is RequestLimitExceededException) {
    stage = 'YouTube is limiting requests. Wait, then retry.';
  } else if (e is TimeoutException) {
    stage = 'The request timed out.';
  } else if (e is SocketException || '$e'.contains('ClientException')) {
    stage = 'Network problem.';
  } else if (e is YoutubeExplodeException) {
    stage = 'YouTube search failed.';
  } else if ('${e.runtimeType}'.startsWith('Player')) {
    stage = 'The player could not open the stream.';
  } else {
    stage = 'Playback failed.';
  }
  return '$stage\n${e.runtimeType}: ${_clean('$e')}';
}

class YoutubeService {
  final YoutubeExplode _yt = YoutubeExplode();
  Process? _running;
  int _request = 0;
  static final _open = <YoutubeService>{};
  static bool _exiting = false;

  YoutubeService() {
    _open.add(this);
  }

  /// For app exit: ends every yt-dlp this app started for playback.
  static Future<void> stopAll() async {
    _exiting = true;
    await Future.wait([
      for (final service in _open.toList()) service._cancel(),
    ]);
  }

  Future<void> _cancel() {
    _request++;
    return _stop();
  }

  Future<List<Track>> search(String words) async {
    if (words.trim().isEmpty) return [];
    final found = await _yt.search.search(words.trim()).timeout(const Duration(seconds: 20));
    return [
      for (final v in found)
        if (!v.isLive)
          Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)
    ];
  }

  /// The playable stream, found by yt-dlp.
  Future<AudioStream> audioUrl(String videoId) async => _parse(await _dump(videoId));

  /// Everything yt-dlp knows about a video, including chapters and heatmap.
  Future<Map<dynamic, dynamic>> info(String videoId) async => _decode(await _dump(videoId));

  /// Runs the bundled yt-dlp. A newer request stops the older one.
  Future<String> _dump(String videoId) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
      throw ExtractionException('Invalid video ID.');
    }
    if (_exiting) throw ExtractionException('The app is closing.');
    if (isAndroid) throw ExtractionException('This song cannot be played on Android yet.');
    final mine = ++_request;
    await _stop();

    final sep = Platform.pathSeparator;
    final bin = '${File(Platform.resolvedExecutable).parent.path}${sep}bin';
    final ytDlp = '$bin${sep}yt-dlp.exe';
    final deno = '$bin${sep}deno.exe';
    for (final path in [ytDlp, deno]) {
      if (!await File(path).exists()) {
        throw ExtractionException('Missing bin$sep${path.split(sep).last}. Extract the whole ZIP.');
      }
    }

    final Process process;
    try {
      process = await Process.start(
          ytDlp,
          [
            '--ignore-config',
            '--no-playlist',
            '--no-progress',
            '--encoding', 'utf-8',
            '--socket-timeout', '15',
            '--no-js-runtimes',
            '--js-runtimes', 'deno:$deno',
            '--format', 'bestaudio',
            '--dump-single-json',
            '--',
            'https://www.youtube.com/watch?v=$videoId',
          ],
          runInShell: false);
    } on ProcessException catch (e) {
      throw ExtractionException('Could not start yt-dlp: ${_clean(e.message)}');
    }
    const decoder = Utf8Decoder(allowMalformed: true);
    final out = process.stdout.transform(decoder).join();
    final err = process.stderr.transform(decoder).join();
    if (mine != _request) {
      out.ignore();
      err.ignore();
      await _kill(process);
      throw ExtractionException('Replaced by a newer request.');
    }
    _running = process;

    try {
      final code = await process.exitCode.timeout(const Duration(seconds: 60));
      final output = await out.timeout(const Duration(seconds: 5));
      final errors = await err.timeout(const Duration(seconds: 5));
      if (mine != _request) throw ExtractionException('Replaced by a newer request.');
      if (code != 0) {
        final lines = errors.split('\n').where((l) => l.startsWith('ERROR:')).join(' ');
        throw ExtractionException(
            'yt-dlp exit code $code. ${_clean(lines.isEmpty ? errors : lines)}');
      }
      return output;
    } on TimeoutException {
      out.ignore();
      err.ignore();
      await _kill(process);
      throw ExtractionException('yt-dlp did not finish within 30 seconds.');
    } finally {
      if (identical(_running, process)) _running = null;
    }
  }

  Map<dynamic, dynamic> _decode(String output) {
    Object? data;
    try {
      data = jsonDecode(output);
    } on FormatException {
      throw ExtractionException('yt-dlp returned invalid JSON.');
    }
    if (data is! Map) throw ExtractionException('yt-dlp returned unexpected data.');
    return data;
  }

  AudioStream _parse(String output) {
    final data = _decode(output);
    var format = data;
    final downloads = data['requested_downloads'];
    if (format['url'] is! String && downloads is List && downloads.isNotEmpty) {
      if (downloads.first is Map) format = downloads.first as Map;
    }
    final raw = format['url'];
    final url = raw is String ? Uri.tryParse(raw) : null;
    if (url == null || !(url.isScheme('https') || url.isScheme('http'))) {
      throw ExtractionException('yt-dlp returned no playable audio URL.');
    }
    final headers = format['http_headers'] ?? data['http_headers'];
    return AudioStream(url, {
      if (headers is Map)
        for (final h in headers.entries) '${h.key}': '${h.value}',
    });
  }

  Future<void> _stop() async {
    final process = _running;
    _running = null;
    if (process != null) await _kill(process);
  }

  /// Ends yt-dlp together with any Deno child process.
  Future<void> _kill(Process process) async {
    try {
      final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      await Process.run('$root\\System32\\taskkill.exe', ['/PID', '${process.pid}', '/T', '/F']);
    } on ProcessException {
      // Fall through to the direct kill below.
    }
    process.kill();
  }

  void close() {
    _open.remove(this);
    _request++;
    _stop();
    _yt.close();
  }
}
