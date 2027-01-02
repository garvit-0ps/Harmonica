import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/download_manager.dart';
import 'services/download_providers.dart';
import 'services/youtube_service.dart';
import 'services/platform_support.dart';

/// Download, cancel with progress, or remove, for one song.
class DownloadButton extends ConsumerStatefulWidget {
  const DownloadButton(this.track, {super.key});
  final Track track;
  @override
  ConsumerState<DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends ConsumerState<DownloadButton> {
  late final DownloadManager manager = ref.read(downloadManagerProvider);
  late final StreamSubscription<DownloadState> changes;

  @override
  void initState() {
    super.initState();
    changes = manager.changes.listen((state) {
      if (state.videoId == widget.track.videoId) setState(() {});
    });
  }

  @override
  void dispose() {
    changes.cancel();
    super.dispose();
  }

  Future<void> download() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final state = await manager.start(widget.track);
    if (state.status == DownloadStatus.failed) {
      messenger?.showSnackBar(SnackBar(content: Text(state.error ?? 'Download failed.')));
    }
  }

  Future<void> remove() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await manager.remove(widget.track.videoId);
    } catch (e) {
      debugPrint('Could not remove a download: $e');
      messenger?.showSnackBar(const SnackBar(content: Text('Could not remove the download.')));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (isAndroid) return const SizedBox.shrink();
    final id = widget.track.videoId;
    final saved = ref.watch(downloadStoreProvider.select((s) => s.record(id) != null));
    final state = manager.status(id);

    if (state?.status == DownloadStatus.downloading) {
      final progress = state?.progress;
      return IconButton(
          tooltip: progress == null
              ? 'Cancel download'
              : 'Cancel download (${(progress * 100).floor()}%)',
          onPressed: () => manager.cancel(id),
          icon: SizedBox.square(
              dimension: 24,
              child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(value: progress, strokeWidth: 2),
                const Icon(Icons.close, size: 14),
              ])));
    }
    if (saved) {
      return PopupMenuButton<VoidCallback>(
          tooltip: 'Downloaded',
          icon: Icon(Icons.download_done, color: Theme.of(context).colorScheme.primary),
          onSelected: (action) => action(),
          itemBuilder: (_) =>
              [PopupMenuItem(value: remove, child: const Text('Remove download'))]);
    }
    return IconButton(
        tooltip: 'Download',
        icon: const Icon(Icons.download_outlined),
        onPressed: download);
  }
}

/// A small mark beside songs that play offline. Takes no space otherwise.
class DownloadedBadge extends ConsumerWidget {
  const DownloadedBadge(this.videoId, {super.key});
  final String videoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(downloadStoreProvider.select((s) => s.record(videoId) != null));
    if (!saved) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Tooltip(
            message: 'Downloaded',
            child: Icon(Icons.download_done,
                size: 18, color: Theme.of(context).colorScheme.primary)));
  }
}
