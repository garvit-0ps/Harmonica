import 'package:flutter/material.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import 'music_filter.dart';
import 'youtube_service.dart';

class Genre {
  const Genre(this.id, this.name, this.color, this.query);
  final String id, name, query;
  final Color color;
}

const forYou = [
  Genre('workout', 'Workout', Colors.deepOrange, 'workout music'),
  Genre('rock', 'Rock', Colors.redAccent, 'rock songs'),
  Genre('sleep', 'Sleep', Colors.indigo, 'sleep music'),
  Genre('hiphop', 'Desi hip-hop', Colors.orange, 'desi hip hop songs'),
  Genre('family', 'Family', Colors.cyan, 'family friendly songs'),
  Genre('jazz', 'Jazz', Colors.blue, 'jazz music'),
];
const moods = [
  Genre('chill', 'Chill', Colors.lightBlue, 'chill music'),
  Genre('feelgood', 'Feel good', Colors.green, 'feel good songs'),
  Genre('party', 'Party', Colors.purple, 'party songs'),
  Genre('sleepmood', 'Sleep', Colors.indigoAccent, 'sleep music playlist'),
  Genre('commute', 'Commute', Colors.amber, 'commute music'),
  Genre('focus', 'Focus', Colors.blueGrey, 'focus music instrumental'),
  Genre('romance', 'Romance', Colors.pink, 'romantic songs'),
  Genre('workoutmood', 'Workout', Colors.deepOrangeAccent, 'gym workout music'),
  Genre('energize', 'Energize', Colors.yellow, 'upbeat energetic songs'),
  Genre('gaming', 'Gaming', Colors.grey, 'gaming music'),
  Genre('sad', 'Sad', Colors.blueGrey, 'sad songs'),
];
const genres = [
  Genre('african', 'African', Colors.green, 'african music'),
  Genre('bhojpuri', 'Bhojpuri', Colors.pinkAccent, 'bhojpuri songs'),
  Genre('country', 'Country & Americana', Colors.blue, 'country songs'),
  Genre('desi', 'Desi hip-hop', Colors.grey, 'desi hip hop'),
  Genre('folk', 'Folk & acoustic', Colors.green, 'folk acoustic songs'),
  Genre('haryanvi', 'Haryanvi', Colors.cyan, 'haryanvi songs'),
  Genre('hiphopgenre', 'Hip-hop', Colors.deepOrange, 'hip hop songs'),
  Genre('arabic', 'Arabic', Colors.amber, 'arabic music'),
  Genre('carnatic', 'Carnatic classical', Colors.orange, 'carnatic classical music'),
  Genre('dance', 'Dance & electronic', Colors.blue, 'dance electronic music'),
  Genre('devotional', 'Devotional', Colors.deepPurple, 'devotional songs'),
  Genre('ghazal', 'Ghazal/sufi', Colors.cyan, 'ghazal sufi songs'),
  Genre('hindi', 'Hindi', Colors.yellow, 'hindi songs'),
  Genre('indie', 'Indian indie', Colors.indigo, 'indian indie music'),
  Genre('pop', 'Indian pop', Colors.lightBlue, 'indian pop songs'),
];
const allGenres = [...forYou, ...moods, ...genres];

Genre? genreById(String id) => allGenres.cast<Genre?>().firstWhere((g) => g!.id == id,
    orElse: () => null);

Future<List<Track>> genreSongs(YoutubeExplode client, Genre genre) async {
  final found = await client.search.search(genre.query).timeout(const Duration(seconds: 20));
  return pickSongs(
      [for (final v in found) if (!v.isLive) Track(v.id.value, v.title, v.author, v.duration, v.thumbnails.mediumResUrl)],
      const []);
}
