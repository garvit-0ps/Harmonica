import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'youtube_service.dart';

const _key = 'library_v1';

Future<LibraryData> loadLibrary() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.get(_key);
    if (saved is! String) return const LibraryData();
    try {
      return LibraryData.decode(saved);
    } on FormatException {
      // Keep the unreadable text, so a later save does not destroy it.
      await prefs.setString('${_key}_backup', saved);
      return const LibraryData();
    }
  } catch (e) {
    debugPrint('Could not read the library: $e');
    return const LibraryData();
  }
}

Directory _coversFolder() {
  final root = Platform.environment['APPDATA'];
  if (root == null) throw const FileSystemException('APPDATA is not set.');
  final sep = Platform.pathSeparator;
  return Directory('$root${sep}Harmonia${sep}covers');
}

/// Saves a small copy of the image, so the original can be moved or deleted.
/// Throws if the file is not a readable image.
Future<String> _copyCover(Uint8List bytes, String id) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 512, allowUpscaling: false);
  final frame = await codec.getNextFrame();
  final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
  frame.image.dispose();
  codec.dispose();
  if (png == null) throw const FileSystemException('Could not convert the image.');
  final folder = await _coversFolder().create(recursive: true);
  final file = File('${folder.path}${Platform.pathSeparator}$id-'
      '${DateTime.now().microsecondsSinceEpoch}.png');
  await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
  return file.path;
}

/// Deletes our own copy only, never a file elsewhere on the PC.
Future<void> _deleteCover(String? path) async {
  if (path == null) return;
  try {
    if (!path.startsWith(_coversFolder().path)) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  } on FileSystemException catch (e) {
    debugPrint('Could not delete an old cover: ${e.message}');
  }
}

class LibraryController extends StateNotifier<LibraryData> {
  LibraryController([super.initial = const LibraryData()]);
  Future<void> _saving = Future.value();

  void _set(LibraryData next) {
    state = next;
    _saving = _saving.then((_) async {
      try {
        await (await SharedPreferences.getInstance()).setString(_key, next.encode());
      } catch (e) {
        debugPrint('Could not save the library: $e');
      }
    });
  }

  /// Applies a change and completes once it has been saved.
  Future<void> apply(LibraryData Function(LibraryData) change) {
    _set(change(state));
    return _saving;
  }

  void toggleFavorite(Track track) => _set(state.toggleFavorite(track));
  void heard(Track track) => _set(state.heard(track));
  void countPlay(Track track) => _set(state.countPlay(track));
  void rename(String id, String name) => _set(state.rename(id, name));
  void add(String id, Track track) => _set(state.add(id, track));
  void remove(String id, String videoId) => _set(state.remove(id, videoId));

  /// Returns the new playlist's ID.
  Future<String> create(String name, [Uint8List? image]) async {
    final id = 'pl${DateTime.now().microsecondsSinceEpoch}';
    final cover = image == null ? null : await _copyCover(image, id);
    _set(state.create(id, name, cover));
    return id;
  }

  /// A null [image] removes the cover.
  Future<void> setCover(String id, Uint8List? image) async {
    final old = state.playlist(id)?.cover;
    final cover = image == null ? null : await _copyCover(image, id);
    _set(state.setCover(id, cover));
    await _deleteCover(old);
  }

  Future<void> delete(String id) async {
    final old = state.playlist(id)?.cover;
    _set(state.delete(id));
    await _deleteCover(old);
  }
}

final libraryProvider =
    StateNotifierProvider<LibraryController, LibraryData>((ref) => LibraryController());
