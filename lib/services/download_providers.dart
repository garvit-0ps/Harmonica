import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'download_manager.dart';
import 'download_store.dart';

/// Rebuilds listeners when the set of downloaded songs changes.
final downloadStoreProvider =
    ChangeNotifierProvider<DownloadStore>((ref) => DownloadStore.localData());

final downloadManagerProvider = Provider<DownloadManager>((ref) {
  // read, not watch: a change in the list must not replace running downloads.
  final manager = DownloadManager(ref.read(downloadStoreProvider));
  ref.onDispose(manager.dispose);
  return manager;
});
