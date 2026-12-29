import 'package:flutter/foundation.dart' show debugPrint;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'music_filter.dart';
import 'youtube_service.dart';

class Artist {
  const Artist(this.channelId, this.name, this.subscribers, this.avatar);
  final String channelId, name, avatar;
  final int subscribers;
  String get subtitle =>
      subscribers <= 0 ? '' : '${_short(subscribers)} subscribers';
}

String _short(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(n % 1000000 < 100000 ? 0 : 2)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(0)}K';
  return '$n';
}

/// Channels found across a few music searches, de-duplicated and ranked by
/// subscriber count. This reflects search relevance, not a real global chart.
Future<List<Artist>> topArtists(YoutubeExplode client) async {
  final seen = <String, SearchChannel>{};
  for (final query in const ['popular music artist', 'hit songs 2026', 'top hindi singer']) {
    try {
      final found = await client.search
          .searchContent(query, filter: TypeFilters.channel)
          .timeout(const Duration(seconds: 15));
      for (final item in found) {
        if (item is! SearchChannel) continue;
        seen.putIfAbsent(item.id.value, () => item);
      }
    } catch (e) {
      debugPrint('Artist search failed: ${e.runtimeType}');
    }
  }
  // Search results carry no subscriber count, so each channel is looked up.
  final list = await Future.wait(seen.values.take(18).map((found) async {
    var avatar = found.thumbnails.isEmpty ? '' : found.thumbnails.last.url.toString();
    var subscribers = 0;
    try {
      final channel = await client.channels.get(found.id).timeout(const Duration(seconds: 15));
      subscribers = channel.subscribersCount ?? 0;
      if (channel.logoUrl.isNotEmpty) avatar = channel.logoUrl;
    } catch (e) {
      debugPrint('Artist details failed: ${e.runtimeType}');
    }
    return Artist(found.id.value, found.name, subscribers, avatar);
  }));
  list.sort((a, b) => b.subscribers.compareTo(a.subscribers));
  return list.take(9).toList();
}

class ArtistProfile {
  const ArtistProfile(this.artist, this.banner, this.totalViews, this.songs);
  final Artist artist;
  final String? banner;
  final int? totalViews;
  final List<Track> songs;
}

/// Channel details and popular uploads. The exact Channel/ChannelClient API
/// shape is the least certain part of this file; if it fails to compile,
/// send the error and it can be corrected against the installed version.
Future<ArtistProfile> loadArtist(YoutubeExplode client, Artist artist) async {
  Channel? channel;
  try {
    channel = await client.channels.get(ChannelId(artist.channelId));
  } catch (e) {
    debugPrint('Channel lookup failed: ${e.runtimeType}');
  }
  final uploads = <Track>[];
  try {
    final videos =
        client.channels.getUploads(ChannelId(artist.channelId)).timeout(const Duration(seconds: 20));
    await for (final v in videos) {
      if (uploads.length == 20) break;
      final length = v.duration;
      if (length != null && isSong(v.title, length)) {
        uploads.add(Track(v.id.value, v.title, artist.name, length, v.thumbnails.mediumResUrl));
      }
    }
  } catch (e) {
    debugPrint('Channel uploads failed: ${e.runtimeType}');
  }
  final banner = channel?.bannerUrl;
  return ArtistProfile(
      channel == null
          ? artist
          : Artist(artist.channelId, channel.title,
              channel.subscribersCount ?? artist.subscribers,
              channel.logoUrl),
      banner == null || banner.isEmpty ? null : banner,
      null,
      uploads);
}

/// Unpacks the compact id used for navigation to an artist page.
Artist artistFromId(String id) {
  final parts = id.split('|');
  return Artist(parts[0], parts.length > 1 ? parts[1] : '',
      parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0, parts.length > 3 ? parts[3] : '');
}
