import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/dominant_color.dart';

/// The artwork is decoded very small, which is plenty for one colour.
final artColorProvider = FutureProvider.autoDispose.family<Color?, String>((ref, url) async {
  final done = Completer<Color?>();
  final stream = ResizeImage(NetworkImage(url), width: 40).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener((info, _) async {
    try {
      final bytes = await info.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final value = bytes == null ? null : dominantColor(bytes.buffer.asUint8List());
      if (!done.isCompleted) done.complete(value == null ? null : Color(value));
    } catch (_) {
      if (!done.isCompleted) done.complete(null);
    } finally {
      info.dispose();
    }
  }, onError: (_, __) {
    if (!done.isCompleted) done.complete(null);
  });
  stream.addListener(listener);
  ref.onDispose(() => stream.removeListener(listener));
  return done.future;
});

/// A soft wash of the artwork's colour, fading downwards behind [child].
class Ambient extends ConsumerStatefulWidget {
  const Ambient({super.key, required this.url, required this.child, this.height});
  final String? url;
  final Widget child;

  /// How far the wash reaches. Null fills the whole space.
  final double? height;

  @override
  ConsumerState<Ambient> createState() => _AmbientState();
}

class _AmbientState extends ConsumerState<Ambient> {
  /// Kept while the next artwork loads, so one colour blends into the next.
  Color? last;

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null) {
      last = null;
    } else {
      last = ref.watch(artColorProvider(url)).valueOrNull ?? last;
    }
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    var target = theme.colorScheme.surface.withValues(alpha: 0);
    final colour = last;
    if (colour != null) {
      // Pale on light themes and deep on dark ones, so text stays readable.
      final hsl = HSLColor.fromColor(colour);
      target = hsl
          .withSaturation(min(hsl.saturation, 0.7))
          .withLightness(light ? 0.6 : 0.35)
          .toColor()
          .withValues(alpha: light ? 0.22 : 0.38);
    }
    return Stack(children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: widget.height,
        bottom: widget.height == null ? 0 : null,
        child: IgnorePointer(
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: target),
            duration: const Duration(milliseconds: 900),
            builder: (_, value, __) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [value ?? target, (value ?? target).withValues(alpha: 0)]),
              ),
            ),
          ),
        ),
      ),
      Positioned.fill(child: widget.child),
    ]);
  }
}
