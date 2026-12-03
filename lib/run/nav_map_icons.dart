import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Holds both raw premultiplied RGBA bytes (for Mapbox `MbxImage` / `addStyleImage`)
/// and encoded PNG bytes (for Mapbox `LocationPuck2D`).
class RenderedMapSprite {
  final int width;
  final int height;
  final Uint8List rgbaBytes;
  final Uint8List pngBytes;

  const RenderedMapSprite({
    required this.width,
    required this.height,
    required this.rgbaBytes,
    required this.pngBytes,
  });
}

/// Generates crisp high-DPI navigation map icons matching the forward-navigation style:
/// - 3D faceted orange-red directional arrow with bright white rim & drop shadow
/// - Glowing orange-red teardrop destination pin with white outline & flag icon
class NavMapIcons {
  static RenderedMapSprite? _cachedArrow;
  static RenderedMapSprite? _cachedDestPin;

  /// Renders the orange-red directional navigation arrow pointing UP (0° North).
  static Future<RenderedMapSprite> getNavigationArrow() async {
    if (_cachedArrow != null) return _cachedArrow!;

    const int size = 144; // 48pt @ 3x
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    );

    const cx = size / 2.0;
    const tipY = 20.0;
    const wingY = 114.0;
    const notchY = 92.0;
    const wingSpread = 42.0;

    // 1. Soft warm outer glow beneath arrow
    final glowPaint = Paint()
      ..color = const Color(0x55FF5500)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14.0);
    canvas.drawCircle(const Offset(cx, 74.0), 34.0, glowPaint);

    // 2. Full arrow silhouette path
    final arrowPath = Path()
      ..moveTo(cx, tipY)
      ..lineTo(cx + wingSpread, wingY)
      ..quadraticBezierTo(cx + wingSpread * 0.45, notchY + 6, cx, notchY)
      ..quadraticBezierTo(cx - wingSpread * 0.45, notchY + 6, cx - wingSpread, wingY)
      ..close();

    // 3. Soft dark drop shadow for 3D lift over roads
    final shadowPaint = Paint()
      ..color = const Color(0xAA000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6.0);
    canvas.save();
    canvas.translate(0, 5);
    canvas.drawPath(arrowPath, shadowPaint);
    canvas.restore();

    // 4. Left bright facet (orange highlight)
    final leftFacet = Path()
      ..moveTo(cx, tipY)
      ..lineTo(cx, notchY)
      ..quadraticBezierTo(cx - wingSpread * 0.45, notchY + 6, cx - wingSpread, wingY)
      ..close();

    final leftPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(cx, tipY),
        const Offset(cx - wingSpread, wingY),
        const [Color(0xFFFF7D29), Color(0xFFFF5514)],
      )
      ..style = PaintingStyle.fill;
    canvas.drawPath(leftFacet, leftPaint);

    // 5. Right deeper facet (burnt orange-red for 3D crease depth)
    final rightFacet = Path()
      ..moveTo(cx, tipY)
      ..lineTo(cx + wingSpread, wingY)
      ..quadraticBezierTo(cx + wingSpread * 0.45, notchY + 6, cx, notchY)
      ..close();

    final rightPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(cx, tipY),
        const Offset(cx + wingSpread, wingY),
        const [Color(0xFFF04810), Color(0xFFD62D0C)],
      )
      ..style = PaintingStyle.fill;
    canvas.drawPath(rightFacet, rightPaint);

    // 6. Subtle center spine highlight
    final spinePaint = Paint()
      ..color = const Color(0x55FFFFFF)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(cx, tipY + 4), const Offset(cx, notchY - 2), spinePaint);

    // 7. Crisp bright white rim border (matching reference arrow outline)
    final borderPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4.2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(arrowPath, borderPaint);

    final sprite = await _finishSprite(recorder, size, size);
    _cachedArrow = sprite;
    return sprite;
  }

  /// Renders the glowing orange-red teardrop destination pin (anchor = BOTTOM).
  static Future<RenderedMapSprite> getDestinationPin() async {
    if (_cachedDestPin != null) return _cachedDestPin!;

    const int width = 120; // 40pt @ 3x
    const int height = 144; // 48pt @ 3x
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );

    const cx = width / 2.0;
    const headCy = 52.0;
    const radius = 34.0;
    const tipY = 126.0;

    // 1. Warm radial glow behind pin
    final glowPaint = Paint()
      ..color = const Color(0x66FF5500)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14.0);
    canvas.drawCircle(const Offset(cx, headCy + 8), 36.0, glowPaint);

    // 2. Teardrop silhouette path
    final pinPath = Path();
    pinPath.addArc(
      Rect.fromCircle(center: const Offset(cx, headCy), radius: radius),
      math.pi * 0.80,
      math.pi * 1.40,
    );
    pinPath.quadraticBezierTo(cx + radius * 0.65, headCy + radius * 1.15, cx, tipY);
    pinPath.quadraticBezierTo(cx - radius * 0.65, headCy + radius * 1.15,
        cx + radius * math.cos(math.pi * 0.80), headCy + radius * math.sin(math.pi * 0.80));
    pinPath.close();

    // 3. Drop shadow
    final shadowPaint = Paint()
      ..color = const Color(0x99000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0);
    canvas.save();
    canvas.translate(0, 4);
    canvas.drawPath(pinPath, shadowPaint);
    canvas.restore();

    // 4. Vivid orange-to-red gradient fill
    final fillPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(cx, headCy - radius),
        const Offset(cx, tipY),
        const [Color(0xFFFF7A1A), Color(0xFFFF4518), Color(0xFFE62020)],
        const [0.0, 0.55, 1.0],
      )
      ..style = PaintingStyle.fill;
    canvas.drawPath(pinPath, fillPaint);

    // 5. Crisp white outline
    final strokePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.6
      ..style = PaintingStyle.stroke;
    canvas.drawPath(pinPath, strokePaint);

    // 6. Clean white flag icon inside teardrop head
    final flagPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final polePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Flag pole
    canvas.drawLine(
      const Offset(cx - 10, headCy - 13),
      const Offset(cx - 10, headCy + 15),
      polePaint,
    );
    // Waving flag banner
    final flagPath = Path()
      ..moveTo(cx - 10, headCy - 13)
      ..lineTo(cx + 14, headCy - 8)
      ..lineTo(cx + 9, headCy - 1)
      ..lineTo(cx + 14, headCy + 5)
      ..lineTo(cx - 10, headCy + 3)
      ..close();
    canvas.drawPath(flagPath, flagPaint);

    final sprite = await _finishSprite(recorder, width, height);
    _cachedDestPin = sprite;
    return sprite;
  }

  static Future<RenderedMapSprite> _finishSprite(
    ui.PictureRecorder recorder,
    int width,
    int height,
  ) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final rawByteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final pngByteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    return RenderedMapSprite(
      width: width,
      height: height,
      rgbaBytes: rawByteData!.buffer.asUint8List(),
      pngBytes: pngByteData!.buffer.asUint8List(),
    );
  }
}
