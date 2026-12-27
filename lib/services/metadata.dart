/// Removes video labels such as "(Official Video)" from a YouTube title.
String cleanTitle(String title) {
  const words = r'(official|video|audio|lyrics?|visuali[sz]er|hd|4k|remaster(ed)?|mv)';
  final out = title
      .replaceAll(RegExp('[\\(\\[][^\\)\\]]*\\b$words\\b[^\\)\\]]*[\\)\\]]', caseSensitive: false), '')
      .replaceAll(RegExp('\\s*\\|.*\\b$words\\b.*\$', caseSensitive: false), '')
      .replaceAll(
          RegExp(r'\s+(official (music )?video|official audio|lyric video)\s*$',
              caseSensitive: false),
          '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out.isEmpty ? title.trim() : out;
}

String cleanArtist(String channel) => channel
    .replaceAll(RegExp(r'(\s*-\s*topic|vevo|\s+official)\s*$', caseSensitive: false), '')
    .trim();

/// Splits "Artist - Song" only when the left side matches the channel.
(String, String) artistAndSong(String title, String channel) {
  String key(String s) => s.toLowerCase().replaceAll(RegExp(r'\s'), '');
  final artist = cleanArtist(channel);
  final clean = cleanTitle(title);
  final dash = clean.indexOf(' - ');
  if (dash > 0) {
    final left = clean.substring(0, dash);
    if (key(artist).contains(key(left)) || key(left).contains(key(artist))) {
      return (left, clean.substring(dash + 3).trim());
    }
  }
  return (artist, clean);
}
