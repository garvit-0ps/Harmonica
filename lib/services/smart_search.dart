import 'dart:async';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show RequestLimitExceededException;

import 'fuzzy.dart';
import 'youtube_service.dart';

/// True for problems that retrying or reconnecting can fix.
bool isConnectionError(Object e) =>
    e is SocketException ||
    e is TimeoutException ||
    e is RequestLimitExceededException ||
    '$e'.contains('ClientException') ||
    '$e'.contains('SocketException');

/// Searches, and if nothing comes back, tries a similar recent search, then
/// YouTube's suggested spellings, then simpler queries. The second value is the
/// query that was used instead, if any.
Future<(List<Track>, String?)> smartSearch(
    String words,
    Future<List<Track>> Function(String) search,
    Future<List<String>> Function(String) suggest,
    {List<String> recent = const []}) async {
  Future<List<Track>> attempt(String query) async {
    try {
      return await search(query);
    } catch (e) {
      // The search library can throw when a query simply matches nothing.
      if (isConnectionError(e)) rethrow;
      return [];
    }
  }

  final first = await attempt(words);
  if (first.isNotEmpty) return (first, null);
  List<String> ideas;
  try {
    ideas = await suggest(words).timeout(const Duration(seconds: 5));
  } catch (e) {
    if (isConnectionError(e)) rethrow;
    ideas = [];
  }
  final wanted = words.trim().toLowerCase();
  bool other(String s) => s.trim().toLowerCase() != wanted;
  final similar = recent.where((s) => other(s) && similarity(normalize(s), normalize(words)) >= 0.75);
  final candidates = <String>{
    ...similar.take(1),
    ...ideas.where(other).take(2),
    ...simplerQueries(words),
  };
  // A few tries only, so a hopeless query does not keep the spinner going.
  for (final idea in candidates.take(4)) {
    final found = await attempt(idea);
    if (found.isNotEmpty) return (found, idea);
  }
  return (<Track>[], null);
}
