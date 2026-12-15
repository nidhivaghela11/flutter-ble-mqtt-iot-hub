// Draws the app icon source images into assets/icon/.
//
// Run:   flutter test tool/generate_app_icon_test.dart
// Then:  dart run flutter_launcher_icons
//
// Lives in tool/ (not test/) so the normal `flutter test` run skips it.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const double _size = 1024;
const Color _bgTop = Color(0xFF5C6BC0); // indigo 400
const Color _bgBottom = Color(0xFF1A237E); // indigo 900
const Color _mercury = Color(0xFFFFB300); // amber 600

void main() {
  testWidgets('generate app icon images', (tester) async {
    await tester.runAsync(() async {
      Directory('assets/icon').createSync(recursive: true);

      // Full icon (iOS, web, desktop, legacy Android): background + artwork.
      await _save('assets/icon/app_icon.png', (canvas) {
        _paintBackground(canvas);
        _paintArtwork(canvas, boxSize: _size * 0.74);
      });

      // Android adaptive icon layers. The launcher crops the outer third,
      // so the artwork stays inside the central safe zone.
      await _save('assets/icon/app_icon_background.png', _paintBackground);
      await _save('assets/icon/app_icon_foreground.png', (canvas) {
        _paintArtwork(canvas, boxSize: _size * 0.62);
      });
    });
  });
}

Future<void> _save(String path, void Function(Canvas canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final image =
      await recorder.endRecording().toImage(_size.toInt(), _size.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

void _paintBackground(Canvas canvas) {
  const rect = Rect.fromLTWH(0, 0, _size, _size);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_bgTop, _bgBottom],
      ).createShader(rect),
  );
}

/// Thermometer with wireless signal arcs on both sides, drawn in a square
/// box of [boxSize] centred on the canvas. Coordinates are in 0..1 of the box.
void _paintArtwork(Canvas canvas, {required double boxSize}) {
  final origin = (_size - boxSize) / 2;
  Offset p(double x, double y) =>
      Offset(origin + x * boxSize, origin + y * boxSize);
  double s(double v) => v * boxSize;

  final white = Paint()..color = Colors.white;
  final mercury = Paint()..color = _mercury;

  // Signal arcs: inner ones brighter, outer ones fainter.
  final arcCenter = p(0.5, 0.40);
  for (final (radius, alpha) in [(0.27, 0.95), (0.38, 0.55)]) {
    final arcPaint = Paint()
      ..color = Colors.white.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s(0.05)
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(center: arcCenter, radius: s(radius));
    const sweep = math.pi * 0.42;
    canvas.drawArc(rect, -sweep / 2, sweep, false, arcPaint); // right
    canvas.drawArc(rect, math.pi - sweep / 2, sweep, false, arcPaint); // left
  }

  // Thermometer body: stem + bulb.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromPoints(p(0.42, 0.10), p(0.58, 0.68)),
      Radius.circular(s(0.08)),
    ),
    white,
  );
  canvas.drawCircle(p(0.5, 0.75), s(0.15), white);

  // Mercury.
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromPoints(p(0.465, 0.30), p(0.535, 0.74)),
      Radius.circular(s(0.035)),
    ),
    mercury,
  );
  canvas.drawCircle(p(0.5, 0.75), s(0.095), mercury);

  // Scale ticks on the stem.
  final tick = Paint()
    ..color = _bgBottom.withValues(alpha: 0.35)
    ..strokeWidth = s(0.014)
    ..strokeCap = StrokeCap.round;
  for (final y in [0.18, 0.26]) {
    canvas.drawLine(p(0.455, y), p(0.545, y), tick);
  }
}
