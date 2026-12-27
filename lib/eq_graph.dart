import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'services/equalizer.dart';

const _labels = ['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];
const _names = [
  '31 Hz', '62 Hz', '125 Hz', '250 Hz', '500 Hz', //
  '1 kHz', '2 kHz', '4 kHz', '8 kHz', '16 kHz'
];

String eqDb(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} dB';

/// One coordinate system for both painting and hit-testing.
class _Plot {
  const _Plot(this.size);
  final Size size;
  static const left = 42.0, right = 10.0, top = 10.0, bottom = 22.0;

  double get step => (size.width - left - right) / (eqFrequencies.length - 1);
  double get height => size.height - top - bottom;
  double x(int band) => left + step * band;
  double y(double gain) => top + height * (eqMaxGain - gain) / (2 * eqMaxGain);
  Offset node(int band, double gain) => Offset(x(band), y(gain));

  /// Snaps to half a decibel.
  double gain(double dy) {
    final raw = eqMaxGain - (dy - top) / height * 2 * eqMaxGain;
    return eqClamp((raw * 2).round() / 2);
  }

  int? hit(Offset p, List<double> gains) {
    final band = ((p.dx - left) / step).round().clamp(0, eqFrequencies.length - 1);
    if ((p.dx - x(band)).abs() > step / 2 + 4) return null;
    return (p.dy - y(gains[band])).abs() > 24 ? null : band;
  }
}

class EqGraph extends StatefulWidget {
  const EqGraph(
      {super.key, required this.gains, required this.onChanged, required this.onDone});
  final List<double> gains;
  final void Function(int band, double gain) onChanged;
  final VoidCallback onDone;

  @override
  State<EqGraph> createState() => _EqGraphState();
}

class _EqGraphState extends State<EqGraph> {
  int? active, pointer;

  /// Keeps the node from jumping to the cursor when it is picked up.
  double grab = 0;

  void release(int id) {
    if (id != pointer) return;
    setState(() => pointer = null);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final band = active;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          band == null
              ? 'Drag a point to adjust a band'
              : '${_names[band]}: ${eqDb(widget.gains[band])}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall),
      const SizedBox(height: 4),
      SizedBox(
        height: 220,
        child: LayoutBuilder(builder: (_, box) {
          final plot = _Plot(box.biggest);
          return MouseRegion(
            cursor: pointer != null
                ? SystemMouseCursors.grabbing
                : active != null
                    ? SystemMouseCursors.grab
                    : MouseCursor.defer,
            onHover: (e) {
              final next = plot.hit(e.localPosition, widget.gains);
              if (pointer == null && next != active) setState(() => active = next);
            },
            onExit: (_) {
              if (pointer == null) setState(() => active = null);
            },
            child: Listener(
              onPointerDown: (e) {
                if (pointer != null || e.buttons != kPrimaryButton) return;
                final hit = plot.hit(e.localPosition, widget.gains);
                if (hit == null) return;
                grab = plot.y(widget.gains[hit]) - e.localPosition.dy;
                setState(() {
                  active = hit;
                  pointer = e.pointer;
                });
              },
              onPointerMove: (e) {
                final held = active;
                if (e.pointer != pointer || held == null) return;
                final gain = plot.gain(e.localPosition.dy + grab);
                if (gain != widget.gains[held]) widget.onChanged(held, gain);
              },
              onPointerUp: (e) => release(e.pointer),
              onPointerCancel: (e) => release(e.pointer),
              // Claims drags, so the Settings page does not scroll under a node.
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                          EagerGestureRecognizer.new, (_) {}),
                },
                child: CustomPaint(
                    size: box.biggest,
                    painter: _EqPainter(List.of(widget.gains), active, theme.colorScheme)),
              ),
            ),
          );
        }),
      ),
    ]);
  }
}

class _EqPainter extends CustomPainter {
  _EqPainter(this.gains, this.active, this.scheme);
  final List<double> gains;
  final int? active;
  final ColorScheme scheme;

  void label(Canvas canvas, String text, Offset at, {bool right = false}) {
    final painter = TextPainter(
        text: TextSpan(
            text: text, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
        textDirection: TextDirection.ltr)
      ..layout();
    painter.paint(
        canvas, at - Offset(right ? painter.width : painter.width / 2, painter.height / 2));
    painter.dispose();
  }

  /// A monotone cubic: smooth, through every node, with no overshoot.
  Path curve(_Plot plot) {
    final points = [for (var i = 0; i < gains.length; i++) plot.node(i, gains[i])];
    double slope(int i) {
      if (i == 0) return points[1].dy - points[0].dy;
      if (i == points.length - 1) return points[i].dy - points[i - 1].dy;
      final a = points[i].dy - points[i - 1].dy, b = points[i + 1].dy - points[i].dy;
      return a * b > 0 ? 2 * a * b / (a + b) : 0;
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    final third = plot.step / 3;
    for (var i = 0; i < points.length - 1; i++) {
      path.cubicTo(points[i].dx + third, points[i].dy + slope(i) / 3,
          points[i + 1].dx - third, points[i + 1].dy - slope(i + 1) / 3,
          points[i + 1].dx, points[i + 1].dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = _Plot(size);
    final grid = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1;
    for (var db = -12; db <= 12; db += 6) {
      final y = plot.y(db.toDouble());
      canvas.drawLine(
          Offset(_Plot.left, y),
          Offset(size.width - _Plot.right, y),
          db == 0
              ? (Paint()
                ..color = scheme.onSurfaceVariant
                ..strokeWidth = 1.5)
              : grid);
      label(canvas, '${db > 0 ? '+' : ''}$db dB', Offset(_Plot.left - 8, y), right: true);
    }
    for (var i = 0; i < gains.length; i++) {
      final x = plot.x(i);
      canvas.drawLine(Offset(x, _Plot.top), Offset(x, _Plot.top + plot.height), grid);
      label(canvas, _labels[i], Offset(x, size.height - 8));
    }

    final line = curve(plot);
    final floor = _Plot.top + plot.height;
    final area = Path.from(line)
      ..lineTo(plot.x(gains.length - 1), floor)
      ..lineTo(plot.x(0), floor)
      ..close();
    canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.primary.withValues(alpha: 0.35),
                scheme.primary.withValues(alpha: 0),
              ]).createShader(Offset.zero & size));
    canvas.drawPath(
        line,
        Paint()
          ..color = scheme.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);

    for (var i = 0; i < gains.length; i++) {
      final at = plot.node(i, gains[i]);
      if (i == active) {
        canvas.drawCircle(at, 12, Paint()..color = scheme.primary.withValues(alpha: 0.25));
      }
      canvas.drawCircle(at, 5.5, Paint()..color = i == active ? scheme.primary : scheme.surface);
      canvas.drawCircle(
          at,
          5.5,
          Paint()
            ..color = scheme.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_EqPainter old) =>
      old.active != active || old.scheme != scheme || !listEquals(old.gains, gains);
}
