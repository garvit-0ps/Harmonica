import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library_store.dart';
import 'sync_plan.dart';
import 'youtube_account.dart';
import 'youtube_service.dart';

/// Imported likes. A copy from YouTube that is never uploaded.
const likedId = 'yt_liked';

class SyncStatus {
  const SyncStatus(
      {this.signedIn = false,
      this.hasBuiltIn = false,
      this.hasCustom = false,
      this.busy = false,
      this.who = '',
      this.message = ''});
  final bool signedIn, hasBuiltIn, hasCustom, busy;
  final String who, message;
}

/// The quota day changes at midnight Pacific time (an hour late in summer).
String _quotaDay() =>
    DateTime.now().toUtc().subtract(const Duration(hours: 8)).toIso8601String().substring(0, 10);

class YoutubeSync extends StateNotifier<SyncStatus> {
  YoutubeSync(this._ref) : super(const SyncStatus()) {
    _start();
    _timer = Timer.periodic(const Duration(hours: 1), (_) => _resume());
  }
  final Ref _ref;
  final account = YoutubeAccount();
  late final Timer _timer;
  Map<String, dynamic> _saved = {};
  int _done = 0, _total = 0;

  void _show(String message, {bool busy = false}) {
    if (!mounted) return;
    final d = account.data;
    state = SyncStatus(
        signedIn: account.signedIn,
        hasBuiltIn: account.hasBuiltIn,
        hasCustom: account.hasCustom,
        busy: busy,
        who: [d['name'], d['email']].where((s) => s != null && s.isNotEmpty).join(' • '),
        message: message);
  }

  Future<void> _start() async {
    try {
      await account.load();
      await _loadProgress();
      _show('${_saved['message'] ?? ''}');
      await _resume();
    } catch (e) {
      debugPrint('Account: $e');
      _show('The saved sign-in could not be read. Sign in again.');
    }
  }

  Future<void> _resume() async {
    final paused = _saved['paused'];
    if (paused is String && paused != _quotaDay() && account.signedIn) {
      // Resume the same kind of run: an import never turns into an upload.
      await sync(upload: _saved['pausedUpload'] != false);
    }
  }

  String get _progressKey => 'yt_sync_${account.data['sub']}';

  Future<void> _loadProgress() async {
    final text = (await SharedPreferences.getInstance()).getString(_progressKey);
    _saved = text == null ? {} : jsonDecode(text) as Map<String, dynamic>;
    _saved.putIfAbsent('links', () => <String, dynamic>{});
  }

  Future<void> _persist() async {
    if (_saved['day'] != _quotaDay()) {
      _saved['day'] = _quotaDay();
      _saved['units'] = 0;
    }
    _saved['units'] = (_saved['units'] as int? ?? 0) + account.spent;
    account.spent = 0;
    await (await SharedPreferences.getInstance()).setString(_progressKey, jsonEncode(_saved));
  }

  Future<void> signIn({String? customId, String? customSecret}) async {
    if (state.busy) return;
    _show('Finish signing in using your browser…', busy: true);
    try {
      await account.signIn(customId: customId, customSecret: customSecret);
      await _loadProgress();
      _show('Signed in. You can import now.');
    } on TimeoutException {
      _show('Sign-in timed out. Try again.');
    } on SignInNeeded {
      _show('Google rejected the sign-in code. Try again.');
    } catch (e) {
      _show('Sign-in failed. ${e is DioException ? 'Check your connection.' : e}');
    }
  }

  Future<void> forgetCustom() async {
    if (state.busy) return;
    await account.forgetCustom();
    _show('Custom credentials removed.');
  }

  Future<void> signOut() async {
    if (state.busy) return;
    await account.signOut();
    _show('Signed out. Your playlists and sync progress are kept.');
  }

  /// With [upload] false, only copies from YouTube and removes nothing.
  Future<void> sync({bool upload = true}) async {
    if (state.busy || !account.signedIn) return;
    _done = 0;
    _total = 0;
    _show(upload ? 'Syncing…' : 'Importing…', busy: true);
    String message;
    try {
      await _run(upload);
      _saved.remove('paused');
      message = upload ? 'Synced. $_done changes uploaded.' : 'Imported from YouTube.';
    } on QuotaReached {
      _saved['paused'] = _quotaDay();
      _saved['pausedUpload'] = upload;
      message = 'Paused for quota: $_done of at least $_total uploads done. '
          'It resumes after midnight Pacific time while Harmonica is open, '
          'or the next time you open it.';
    } on SignInNeeded {
      message = 'Your Google sign-in expired. Sign in again; nothing was lost.';
    } catch (e) {
      message = 'Sync stopped. ${e is DioException ? 'Check your connection.' : e}';
    }
    await _persist();
    message = '$message About ${_saved['units']} quota units used by this copy today.';
    _saved['message'] = message;
    await _persist();
    _show(message);
  }

  LibraryController get _library => _ref.read(libraryProvider.notifier);
  Map<String, dynamic> get _links => _saved['links'] as Map<String, dynamic>;

  Future<void> _run(bool upload) async {
    final remote = await account.list('playlists', {'part': 'snippet', 'mine': 'true'});
    final byId = {for (final p in remote) '${p['id']}': p['snippet'] as Map};

    // Import playlists that are not linked to a local one yet.
    for (final entry in byId.entries) {
      if (_links.values.any((l) => l['remote'] == entry.key)) continue;
      // Re-attach a playlist this app created if the app closed before saving the link.
      final tag = RegExp(r'\[harmonia:(\w+)\]').firstMatch('${entry.value['description']}')?[1];
      final library = _ref.read(libraryProvider);
      final localId =
          tag != null && library.playlist(tag) != null ? tag : 'yt${entry.key}';
      if (library.playlist(localId) == null) {
        await _library.apply((d) => d.create(localId, '${entry.value['title']}'));
      }
      _links[localId] = {'remote': entry.key, 'base': <String>[]};
      await _persist();
    }

    // Count uploads first, for the progress message.
    for (final p in _ref.read(libraryProvider).playlists) {
      if (!upload || p.id == likedId) continue;
      final base = ((_links[p.id]?['base'] ?? []) as List).toSet();
      _total += p.tracks.where((t) => !base.contains(t.videoId)).length +
          (_links[p.id] == null ? 1 : 0);
    }

    for (final p in [..._ref.read(libraryProvider).playlists]) {
      if (p.id == likedId) continue;
      if (_links[p.id] == null) {
        if (!upload) continue;
        final made = await account.call('POST', 'playlists', {
          'part': 'snippet,status'
        }, {
          'snippet': {'title': p.name, 'description': 'From Harmonia [harmonia:${p.id}]'},
          'status': {'privacyStatus': 'private'},
        });
        _links[p.id] = {'remote': '${made['id']}', 'base': <String>[]};
        byId['${made['id']}'] = {};
        _done++;
        await _persist();
      }
      // A playlist deleted on YouTube is kept here and left alone.
      if (byId.containsKey(_links[p.id]['remote'])) await _merge(p.id, upload);
    }
    await _importLikes();
  }

  Future<void> _merge(String localId, bool upload) async {
    final link = _links[localId] as Map;
    final playlist = '${link['remote']}';
    final items = await account.list(
        'playlistItems', {'part': 'snippet,status', 'playlistId': playlist});
    final remote = <String, List<String>>{};
    final info = <String, Map>{};
    final unavailable = <String>{};
    for (final item in items) {
      final snippet = item['snippet'] as Map;
      final id = '${(snippet['resourceId'] as Map)['videoId']}';
      remote.putIfAbsent(id, () => []).add('${item['id']}');
      info[id] = snippet;
      // Deleted and private videos have no owner. They still count as present.
      if (snippet['videoOwnerChannelTitle'] == null) unavailable.add(id);
    }
    final local = _ref.read(libraryProvider).playlist(localId);
    if (local == null) return;
    final skipped = ((link['skipped'] ?? []) as List).map((e) => '$e').toSet();
    final plan = SyncPlan(
        (link['base'] as List).map((e) => '$e').toSet(),
        {for (final t in local.tracks) t.videoId}.difference(skipped),
        remote.keys.toSet(),
        unavailable);

    // Local changes are free. Save them before recording them as in step.
    final fresh = await _tracks(plan.download, info);
    await _library.apply((d) {
      var next = d;
      for (final t in fresh) {
        next = next.add(localId, t);
      }
      for (final id in upload ? plan.deleteLocal : const <String>{}) {
        next = next.remove(localId, id);
      }
      return next;
    });
    // An import keeps the old record, so a later sync still sees pending removals.
    final base = <String>{
      if (!upload) ...(link['base'] as List).map((e) => '$e'),
      ...plan.inStep,
      for (final t in fresh) t.videoId
    };
    Future<void> record() async {
      link['base'] = base.toList();
      link['skipped'] = skipped.toList();
      await _persist();
    }

    await record();
    if (!upload) return;
    for (final id in plan.deleteRemote) {
      for (final item in remote[id]!) {
        await account.call('DELETE', 'playlistItems', {'id': item});
      }
      base.remove(id);
      _done++;
      await record();
    }
    for (final id in plan.upload) {
      try {
        await account.call('POST', 'playlistItems', {
          'part': 'snippet'
        }, {
          'snippet': {
            'playlistId': playlist,
            'resourceId': {'kind': 'youtube#video', 'videoId': id}
          }
        });
        base.add(id);
        _done++;
      } on ApiError catch (e) {
        // This video cannot be added at all. Do not spend quota on it again.
        if (e.status != 404 && e.status != 400) rethrow;
        skipped.add(id);
      }
      await record();
      _show('Uploading… $_done of $_total', busy: true);
    }
  }

  Future<List<Track>> _tracks(Set<String> ids, Map<String, Map> info) async {
    if (ids.isEmpty) return [];
    final all = ids.toList(), lengths = <String, Duration?>{};
    for (var i = 0; i < all.length; i += 50) {
      final videos = await account.list('videos',
          {'part': 'contentDetails', 'id': all.skip(i).take(50).join(',')});
      for (final v in videos) {
        lengths['${v['id']}'] = isoDuration('${(v['contentDetails'] as Map)['duration']}');
      }
    }
    return [
      for (final id in all)
        Track(id, '${info[id]!['title']}', '${info[id]!['videoOwnerChannelTitle']}',
            lengths[id], 'https://i.ytimg.com/vi/$id/mqdefault.jpg')
    ];
  }

  Future<void> _importLikes() async {
    final videos = await account.list(
        'videos', {'part': 'snippet,contentDetails', 'myRating': 'like'},
        pages: 20);
    if (videos.isEmpty) return;
    await _library.apply((d) {
      var next = d.playlist(likedId) == null ? d.create(likedId, 'Liked on YouTube') : d;
      for (final v in videos) {
        final id = '${v['id']}', snippet = v['snippet'] as Map;
        next = next.add(
            likedId,
            Track(
                id,
                '${snippet['title']}',
                '${snippet['channelTitle']}',
                isoDuration('${(v['contentDetails'] as Map)['duration']}'),
                'https://i.ytimg.com/vi/$id/mqdefault.jpg'));
      }
      return next;
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }
}

final youtubeSyncProvider =
    StateNotifierProvider<YoutubeSync, SyncStatus>((ref) => YoutubeSync(ref));
