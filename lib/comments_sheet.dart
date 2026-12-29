import 'package:flutter/material.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'services/youtube_service.dart';

/// Comments for [track], fetched directly from YouTube (no sign-in needed).
/// The exact CommentsClient call is the least certain part of this file.
Future<CommentsList?> _comments(String videoId) async {
  final yt = YoutubeExplode();
  try {
    final video = await yt.videos.get(videoId);
    return await yt.videos.comments.getComments(video);
  } finally {
    yt.close();
  }
}

void showComments(BuildContext context, Track track) {
  // Fetched once, not again each time the sheet is dragged.
  final request = _comments(track.videoId);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (context, scroll) => FutureBuilder<CommentsList?>(
        future: request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final comments = snapshot.data;
          if (snapshot.hasError || comments == null || comments.isEmpty) {
            return const Center(child: Text('No comments could be loaded.'));
          }
          return ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            itemCount: comments.length,
            itemBuilder: (_, i) {
              final c = comments[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(child: Text(c.author.isEmpty ? '?' : c.author.characters.first)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.author, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(c.text),
                  ])),
                ]),
              );
            },
          );
        },
      ),
    ),
  );
}
