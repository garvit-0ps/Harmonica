import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dpapi.dart';
import 'platform_support.dart';

const _key = 'yt_account';
const _scope = 'https://www.googleapis.com/auth/youtube';

// Filled in by --dart-define at build time. Empty in a plain local build.
// A desktop app cannot keep these secret; PKCE protects the sign-in itself.
const _builtInId = String.fromEnvironment('YOUTUBE_CLIENT_ID');
const _builtInSecret = String.fromEnvironment('YOUTUBE_CLIENT_SECRET');

/// Whether a Client ID and Secret are worth sending to Google.
bool validClient(String id, String secret) =>
    id.trim().endsWith('.apps.googleusercontent.com') && secret.trim().isNotEmpty;

class SignInNeeded implements Exception {}

class QuotaReached implements Exception {}

class ApiError implements Exception {
  ApiError(this.status, this.reason);
  final int status;
  final String reason;
  @override
  String toString() => 'Google error $status: $reason';
}

/// Google sign-in (desktop flow with PKCE) and calls to the YouTube Data API.
class YoutubeAccount {
  final Dio _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      validateStatus: (_) => true));
  Map<String, String> data = {};

  bool get hasBuiltIn => validClient(_builtInId, _builtInSecret);
  bool get hasCustom => validClient(data['id'] ?? '', data['secret'] ?? '');
  bool get _usesBuiltIn => data['builtin'] == 'yes';

  /// Quota units used since the sync last recorded them.
  int spent = 0;
  bool get signedIn => (data['refresh'] ?? '').isNotEmpty;

  Future<void> load() async {
    if (isAndroid) return; // Saved sign-ins use Windows encryption.
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved == null) return;
    final json = jsonDecode(utf8.decode(unprotect(base64Decode(saved)))) as Map;
    data = {for (final e in json.entries) '${e.key}': '${e.value}'};
  }

  Future<void> _save() async {
    final bytes = protect(utf8.encode(jsonEncode(data)));
    await (await SharedPreferences.getInstance()).setString(_key, base64Encode(bytes));
  }

  String _random() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(48, (_) => random.nextInt(256))).replaceAll('=', '');
  }

  /// With no arguments: saved custom credentials if any, otherwise the built-in ones.
  Future<void> signIn({String? customId, String? customSecret}) async {
    if (isAndroid) throw StateError('YouTube sign-in is not available on Android yet.');
    final custom = customId != null || hasCustom;
    final clientId = (customId ?? (custom ? data['id']! : _builtInId)).trim();
    final secret = (customSecret ?? (custom ? data['secret'] ?? '' : _builtInSecret)).trim();
    if (!validClient(clientId, secret)) {
      throw StateError('Enter a Client ID ending in .apps.googleusercontent.com and its Secret.');
    }
    final verifier = _random(), state = _random();
    final challenge =
        base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    final String code;
    try {
      final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': clientId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': 'openid email profile $_scope',
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': state,
        'access_type': 'offline',
        'prompt': 'consent',
      });
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError('Could not open your browser.');
      }
      // Ignore anything that does not carry our one-time state value.
      final request = await server
          .firstWhere((r) => r.uri.queryParameters['state'] == state)
          .timeout(const Duration(minutes: 3));
      final answer = request.uri.queryParameters['code'];
      request.response
        ..headers.contentType = ContentType.html
        ..write('<p>You can close this tab and return to Harmonica.</p>');
      await request.response.close();
      if (answer == null) throw StateError('Sign-in was cancelled.');
      code = answer;
    } finally {
      await server.close(force: true);
    }
    final token = await _token({
      'client_id': clientId,
      'client_secret': secret,
      'code': code,
      'code_verifier': verifier,
      'grant_type': 'authorization_code',
      'redirect_uri': redirect,
    });
    if (!'${token['scope']}'.split(' ').contains(_scope) || token['refresh_token'] == null) {
      throw StateError('YouTube access was not granted. Sign in again and allow it.');
    }
    data = {
      'refresh': '${token['refresh_token']}',
      if (custom) 'id': clientId,
      if (custom) 'secret': secret,
      if (!custom) 'builtin': 'yes',
    };
    _keep(token);
    final me = await _dio.get<dynamic>('https://openidconnect.googleapis.com/v1/userinfo',
        options: Options(headers: {'Authorization': 'Bearer ${data['access']}'}));
    final info = me.data is Map ? me.data as Map : const {};
    for (final field in ['sub', 'name', 'email']) {
      data[field] = '${info[field] ?? ''}';
    }
    if (data['sub']!.isEmpty) throw StateError('Google did not say which account this is.');
    await _save();
  }

  Future<Map> _token(Map<String, String> form) async {
    final r = await _dio.post<dynamic>('https://oauth2.googleapis.com/token',
        data: form, options: Options(contentType: Headers.formUrlEncodedContentType));
    final body = r.data is Map ? r.data as Map : const {};
    if (r.statusCode == 200) return body;
    // The refresh token was revoked or has expired.
    if (body['error'] == 'invalid_grant') throw SignInNeeded();
    throw ApiError(r.statusCode ?? 0, '${body['error_description'] ?? body['error']}');
  }

  void _keep(Map token) {
    data['access'] = '${token['access_token']}';
    final seconds = token['expires_in'] is int ? token['expires_in'] as int : 3000;
    data['expires'] =
        DateTime.now().add(Duration(seconds: seconds - 60)).toIso8601String();
  }

  Future<String> _access() async {
    if (!signedIn) throw SignInNeeded();
    final expires = DateTime.tryParse(data['expires'] ?? '');
    if (expires != null && DateTime.now().isBefore(expires)) return data['access']!;
    // Refresh with the same client that signed in.
    final clientId = _usesBuiltIn ? _builtInId : data['id'] ?? '';
    final secret = _usesBuiltIn ? _builtInSecret : data['secret'] ?? '';
    try {
      if (!validClient(clientId, secret)) throw SignInNeeded();
      _keep(await _token({
        'client_id': clientId,
        'client_secret': secret,
        'refresh_token': data['refresh']!,
        'grant_type': 'refresh_token',
      }));
    } on SignInNeeded {
      data.remove('refresh');
      await _save();
      rethrow;
    } on ApiError catch (e) {
      // 401: the client no longer exists or its secret changed.
      if (e.status != 401) rethrow;
      data.remove('refresh');
      await _save();
      throw SignInNeeded();
    }
    await _save();
    return data['access']!;
  }

  Future<Map> call(String method, String path, Map<String, String> query, [Object? body]) async {
    final token = await _access();
    // Google's published costs: 1 unit to read, 50 to change something.
    spent += method == 'GET' ? 1 : 50;
    final r = await _dio.request<dynamic>('https://www.googleapis.com/youtube/v3/$path',
        queryParameters: query,
        data: body,
        options: Options(
            method: method, headers: {'Authorization': 'Bearer $token'}));
    final status = r.statusCode ?? 0;
    final answer = r.data is Map ? r.data as Map : const {};
    if (status >= 200 && status < 300) return answer;
    var reason = 'request failed';
    final error = answer['error'];
    if (error is Map && error['errors'] is List && (error['errors'] as List).isNotEmpty) {
      reason = '${(error['errors'] as List).first['reason']}';
    }
    if (const ['quotaExceeded', 'dailyLimitExceeded', 'rateLimitExceeded'].contains(reason)) {
      throw QuotaReached();
    }
    if (status == 401) {
      data.remove('expires');
      throw ApiError(status, 'access expired, press Sync again');
    }
    throw ApiError(status, reason);
  }

  /// Every item of a paged list.
  Future<List<Map>> list(String path, Map<String, String> query, {int pages = 100}) async {
    final items = <Map>[];
    String? page;
    do {
      final body = await call('GET', path,
          {...query, 'maxResults': '50', if (page != null) 'pageToken': page});
      items.addAll((body['items'] as List? ?? []).whereType<Map>());
      page = body['nextPageToken'] as String?;
    } while (page != null && --pages > 0);
    return items;
  }

  /// Forgets saved custom credentials and any sign-in made with them.
  Future<void> forgetCustom() async {
    data = {};
    await _save();
  }

  /// Removes the tokens. Custom credentials stay for the next sign-in.
  Future<void> signOut() async {
    final token = data['refresh'];
    data = hasCustom ? {'id': data['id']!, 'secret': data['secret']!} : {};
    await _save();
    if (token == null) return;
    try {
      await _dio.post<dynamic>('https://oauth2.googleapis.com/revoke',
          data: {'token': token},
          options: Options(contentType: Headers.formUrlEncodedContentType));
    } on DioException {
      // Offline: the local copy is already gone.
    }
  }
}
