# Direct dependencies
Verify each on pub.dev before distributing; native media libraries have their own terms (libmpv/FFmpeg: LGPL/GPL).

- Flutter, url_launcher, youtube_explode_dart, shared_preferences: BSD-3-Clause
- flutter_riverpod, dio, just_audio_media_kit, media_kit_libs_windows_audio: MIT
- just_audio: MIT and Apache-2.0

# Bundled programs (in bin/)

## yt-dlp 2026.12.12
The source code is mainly Unlicense, with ISC and MIT parts. The packaged Windows
executable includes GPLv3+ code, so treat that distribution as GPLv3+.

- licenses/yt-dlp-LICENSE.txt
- licenses/yt-dlp-THIRD_PARTY_LICENSES.txt
- licenses/GPL-3.0.txt
- licenses/yt-dlp.tar.gz (yt-dlp source for this release)

Source and build scripts: https://github.com/yt-dlp/yt-dlp/tree/86991dfea6bcfd83eb25c29579026f60460aed13
The tarball does not contain the source of every bundled component. Whoever
redistributes this package must make sure that corresponding source is available.

## Deno 2.9.10
MIT License: licenses/deno-LICENSE.md
Source: https://github.com/denoland/deno/tree/v2.9.10
Deno embeds third-party components (including V8) with their own terms. A complete
notice list for the binary is not included here; review this before wider distribution.

YouTube videos belong to their respective owners.
