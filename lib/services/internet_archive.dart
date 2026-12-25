import 'package:dio/dio.dart';

/// Only CC0, CC BY, CC BY-SA and public domain are accepted.
bool isAllowedLicense(String? url) {
  final u = Uri.tryParse(url?.trim() ?? '');
  if (u == null || !(u.host == 'creativecommons.org' || u.host == 'www.creativecommons.org')) return false;
  return RegExp(r'^/(publicdomain/(zero|mark)/|licenses/(by|by-sa|publicdomain)(/|$))').hasMatch(u.path);
}

String _text(dynamic v, [String fallback = '']) =>
    v == null ? fallback : (v is List ? v.join(', ') : '$v');

Duration? parseLength(dynamic v) {
  if (v == null) return null;
  var seconds = 0.0;
  for (final part in '$v'.split(':')) {
    final n = double.tryParse(part);
    if (n == null) return null;
    seconds = seconds * 60 + n;
  }
  return Duration(milliseconds: (seconds * 1000).round());
}

class Item {
  Item(this.id, this.title, this.artist, this.license);
  final String id, title, artist, license;
  String get artwork => 'https://archive.org/services/img/$id';
  String get page => 'https://archive.org/details/$id';
  factory Item.fromJson(Map j) => Item(_text(j['identifier']), _text(j['title'], 'Untitled'),
      _text(j['creator'], 'Unknown artist'), _text(j['licenseurl']));
}

class Track {
  Track(this.item, this.title, this.url, this.length);
  final Item item;
  final String title;
  final Uri url;
  final Duration? length;
}

List<Track> parseTracks(String id, Map data) {
  final meta = data['metadata'];
  if (meta is! Map) return [];
  final item = Item.fromJson({...meta, 'identifier': id});
  if (!isAllowedLicense(item.license)) return [];
  final files = (data['files'] as List? ?? []).whereType<Map>().where((f) => '${f['private']}' != 'true');
  // Use one format per item so the same song is not listed twice.
  for (final ext in ['.mp3', '.ogg', '.flac', '.wav']) {
    final matches = files.where((f) => _text(f['name']).toLowerCase().endsWith(ext)).toList();
    if (matches.isEmpty) continue;
    return [
      for (final f in matches)
        Track(
            item,
            _text(f['title'], _text(f['name'])),
            Uri(scheme: 'https', host: 'archive.org', pathSegments: ['download', id, ..._text(f['name']).split('/')]),
            parseLength(f['length']))
    ];
  }
  return [];
}

class InternetArchive {
  InternetArchive([Dio? dio])
      : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 30)));
  final Dio _dio;

  Future<List<Item>> search(String words) async {
    final clean = words.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').trim().toLowerCase();
    if (clean.isEmpty) return [];
    final r = await _dio.get('https://archive.org/advancedsearch.php', queryParameters: {
      'q': '($clean) AND mediatype:audio AND licenseurl:*creativecommons*',
      'fl[]': ['identifier', 'title', 'creator', 'licenseurl'],
      'rows': 100,
      'output': 'json',
    }, options: Options(listFormat: ListFormat.multi));
    final docs = (r.data['response']['docs'] as List).cast<Map>();
    return docs.map(Item.fromJson).where((i) => isAllowedLicense(i.license)).toList();
  }

  Future<List<Track>> tracks(String id) async {
    final r = await _dio.get('https://archive.org/metadata/${Uri.encodeComponent(id)}');
    return parseTracks(id, r.data as Map);
  }
}
