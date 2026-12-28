import 'dart:async';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show RequestLimitExceededException;

import 'youtube_service.dart';

/// True for problems that retrying or reconnecting can fix.
bool isConnectionError(Object e) =>
    e is SocketException ||
    e is TimeoutException ||
    e is RequestLimitExceededException ||
    '$e'.contains('ClientException') ||
    '$e'.contains('SocketException');

/// Searches, and if nothing comes back, tries YouTube's suggested spellings.
/// The second value is the corrected query, when one was used.
Future<(List<Track>, String?)> smartSearch(
    String words,
    Future<List<Track>> Function(String) search,
    Future<List<String>> Function(String) suggest) async {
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
  for (final idea in ideas.where((s) => s.trim().toLowerCase() != wanted).take(2)) {
    final found = await attempt(idea);
    if (found.isNotEmpty) return (found, idea);
  }
  return (<Track>[], null);
}
