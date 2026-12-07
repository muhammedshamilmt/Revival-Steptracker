import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../theme/app_colors.dart';

/// Holds both raw premultiplied RGBA bytes and encoded PNG bytes for high-DPI
/// navigation map sprites, plus lazy conversion to Google Maps [BitmapDescriptor].
class RenderedMapSprite {
  final int width;
  final int height;
  final Uint8List rgbaBytes;
  final Uint8List pngBytes;
  final double pixelRatio;

  const RenderedMapSprite({
    required this.width,
    required this.height,
    required this.rgbaBytes,
    required this.pngBytes,
    this.pixelRatio = 3.0,
  });

  BitmapDescriptor toBitmapDescriptor() {
    return BitmapDescriptor.bytes(pngBytes, imagePixelRatio: pixelRatio);
  }
}

/// Generates crisp, clean Google Maps-style navigation icons using the app's
/// primary theme red (`AppColors.primary` / `#FF0050`) with no heavy blur or spread:
/// - Clean white circular navigation puck with a flat theme-red directional arrow
/// - Clean theme-red teardrop destination pin with crisp white border & flag icon
/// - Clean theme-red route anchor dot with crisp white border ring
class NavMapIcons {
  static RenderedMapSprite? _cachedArrow;
  static RenderedMapSprite? _cachedDestPin;
  static RenderedMapSprite? _cachedDestDot;
  static RenderedMapSprite? _cachedNotePin;

  static BitmapDescriptor? _cachedArrowDescriptor;
  static BitmapDescriptor? _cachedDestPinDescriptor;
  static BitmapDescriptor? _cachedDestDotDescriptor;
  static BitmapDescriptor? _cachedNotePinDescriptor;

  /// Returns a cached Google Maps [BitmapDescriptor] for the navigation arrow.
  static Future<BitmapDescriptor> getNavigationArrowDescriptor() async {
    if (_cachedArrowDescriptor != null) return _cachedArrowDescriptor!;
    final sprite = await getNavigationArrow();
    _cachedArrowDescriptor = sprite.toBitmapDescriptor();
    return _cachedArrowDescriptor!;
  }

  /// Returns a cached Google Maps [BitmapDescriptor] for the teardrop destination pin.
  static Future<BitmapDescriptor> getDestinationPinDescriptor() async {
    if (_cachedDestPinDescriptor != null) return _cachedDestPinDescriptor!;
    final sprite = await getDestinationPin();
    _cachedDestPinDescriptor = sprite.toBitmapDescriptor();
    return _cachedDestPinDescriptor!;
  }

  /// Returns a cached Google Maps [BitmapDescriptor] for the route endpoint dot.
  static Future<BitmapDescriptor> getDestinationDotDescriptor() async {
    if (_cachedDestDotDescriptor != null) return _cachedDestDotDescriptor!;
    final sprite = await getDestinationDot();
    _cachedDestDotDescriptor = sprite.toBitmapDescriptor();
    return _cachedDestDotDescriptor!;
  }

  /// Returns a cached Google Maps [BitmapDescriptor] for pinned walk note markers.
  static Future<BitmapDescriptor> getNotePinDescriptor() async {
    if (_cachedNotePinDescriptor != null) return _cachedNotePinDescriptor!;
    final sprite = await getNotePin();
    _cachedNotePinDescriptor = sprite.toBitmapDescriptor();
    return _cachedNotePinDescriptor!;
  }

  /// Renders a clean Google Maps-style circular navigation puck (120x120 @ 3x = 40pt)
  /// with a flat theme-red directional arrow pointing UP (0° North).
  static Future<RenderedMapSprite> getNavigationArrow() async {
    if (_cachedArrow != null) return _cachedArrow!;

    const int size = 120; // 40pt @ 3x
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    );

    const cx = size / 2.0;
    const cy = size / 2.0;
    const puckRadius = 40.0;

    // 1. Crisp white circular puck background
    final puckFill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(cx, cy), puckRadius, puckFill);

    // 2. Subtle thin dark outline (no blur, no shadow)
    final puckBorder = Paint()
      ..color = const Color(0x2E000000)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(const Offset(cx, cy), puckRadius, puckBorder);

    // 3. Simple flat Google-style directional arrow centered inside, pointing UP
    final arrowPath = Path()
      ..moveTo(cx, cy - 23.0) // Top tip
      ..lineTo(cx + 18.0, cy + 17.0) // Bottom right wing
      ..lineTo(cx, cy + 9.0) // Center notch
      ..lineTo(cx - 18.0, cy + 17.0) // Bottom left wing
      ..close();

    final arrowPaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.fill;
    canvas.drawPath(arrowPath, arrowPaint);

    final sprite = await _finishSprite(recorder, size, size);
    _cachedArrow = sprite;
    return sprite;
  }

  /// Renders a clean theme-red teardrop destination pin (anchor = BOTTOM).
  static Future<RenderedMapSprite> getDestinationPin() async {
    if (_cachedDestPin != null) return _cachedDestPin!;

    const int width = 108; // 36pt @ 3x
    const int height = 132; // 44pt @ 3x
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );

    const cx = width / 2.0;
    const headCy = 46.0;
    const radius = 32.0;
    const tipY = 120.0;

    final pinPath = Path();
    pinPath.addArc(
      Rect.fromCircle(center: const Offset(cx, headCy), radius: radius),
      math.pi * 0.80,
      math.pi * 1.40,
    );
    pinPath.quadraticBezierTo(
      cx + radius * 0.65,
      headCy + radius * 1.15,
      cx,
      tipY,
    );
    pinPath.quadraticBezierTo(
      cx - radius * 0.65,
      headCy + radius * 1.15,
      cx + radius * math.cos(math.pi * 0.80),
      headCy + radius * math.sin(math.pi * 0.80),
    );
    pinPath.close();

    // Solid theme-red fill (no blur/glow)
    final fillPaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.fill;
    canvas.drawPath(pinPath, fillPaint);

    // Crisp white outline
    final strokePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke;
    canvas.drawPath(pinPath, strokePaint);

    // Clean white flag icon inside teardrop head
    final flagPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final polePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      const Offset(cx - 9, headCy - 12),
      const Offset(cx - 9, headCy + 14),
      polePaint,
    );
    final flagPath = Path()
      ..moveTo(cx - 9, headCy - 12)
      ..lineTo(cx + 13, headCy - 7)
      ..lineTo(cx + 8, headCy - 1)
      ..lineTo(cx + 13, headCy + 5)
      ..lineTo(cx - 9, headCy + 3)
      ..close();
    canvas.drawPath(flagPath, flagPaint);

    final sprite = await _finishSprite(recorder, width, height);
    _cachedDestPin = sprite;
    return sprite;
  }

  /// Renders a crisp theme-red route endpoint dot with white border ring (no blur/glow).
  static Future<RenderedMapSprite> getDestinationDot() async {
    if (_cachedDestDot != null) return _cachedDestDot!;

    const int size = 60; // 20pt @ 3x
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    );

    const center = Offset(size / 2.0, size / 2.0);

    final fillPaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 15.0, fillPaint);

    final ringPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4.5
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, 15.0, ringPaint);

    final sprite = await _finishSprite(recorder, size, size);
    _cachedDestDot = sprite;
    return sprite;
  }

  /// Renders a crisp 96x96 @ 3x circular note pin (`AppColors.starGold` fill,
  /// white outer ring, dark note lines).
  static Future<RenderedMapSprite> getNotePin() async {
    if (_cachedNotePin != null) return _cachedNotePin!;

    const int size = 96; // 32pt @ 3x
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    );

    const center = Offset(size / 2.0, size / 2.0);
    const radius = 34.0;

    final fillPaint = Paint()
      ..color = AppColors.starGold
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, fillPaint);

    final ringPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 5.0
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, ringPaint);

    // Centered dark document/note lines icon
    final linePaint = Paint()
      ..color = const Color(0xFF131D2E)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      const Offset(size / 2.0 - 13, size / 2.0 - 9),
      const Offset(size / 2.0 + 13, size / 2.0 - 9),
      linePaint,
    );
    canvas.drawLine(
      const Offset(size / 2.0 - 13, size / 2.0),
      const Offset(size / 2.0 + 13, size / 2.0),
      linePaint,
    );
    canvas.drawLine(
      const Offset(size / 2.0 - 13, size / 2.0 + 9),
      const Offset(size / 2.0 + 5, size / 2.0 + 9),
      linePaint,
    );

    final sprite = await _finishSprite(recorder, size, size);
    _cachedNotePin = sprite;
    return sprite;
  }

  static Future<RenderedMapSprite> _finishSprite(
    ui.PictureRecorder recorder,
    int width,
    int height,
  ) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final rawByteData = await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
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
