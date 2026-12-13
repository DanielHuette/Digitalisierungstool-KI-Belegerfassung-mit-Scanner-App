import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../export/pdf_export.dart';
import '../scan/corners.dart';
import '../scan/flatten.dart';
import '../scan/raster.dart';
import '../ui/style.dart';

const _previewSide = 1600;
const _stageInset = 26.0;
const _grabRadius = 44.0;
const _loupeRadius = 52.0;
const _loupeZoom = 2.2;

const filterLabels = {
  PageFilter.document: 'Dokument',
  PageFilter.color: 'Farbe',
  PageFilter.gray: 'Graustufen',
  PageFilter.blackWhite: 'Schwarzweiß',
};

Raster _shrinkForPreview(Raster raster) => raster.scaledToFit(_previewSide);

Raster _rotate(Raster raster) => raster.rotatedClockwise();

Future<ui.Image> rasterToImage(Raster raster) {
  final rgba = Uint8List(raster.width * raster.height * 4);
  for (var i = 0, j = 0; i < raster.rgb.length; i += 3, j += 4) {
    rgba[j] = raster.rgb[i];
    rgba[j + 1] = raster.rgb[i + 1];
    rgba[j + 2] = raster.rgb[i + 2];
    rgba[j + 3] = 255;
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, raster.width, raster.height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

class EditScreen extends StatefulWidget {
  const EditScreen({super.key, required this.page, required this.pageNumber});

  final ScannedPage page;
  final int pageNumber;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> {
  late List<Corner> _corners = List.of(widget.page.corners);
  late PageFilter _filter = widget.page.filter;
  late Raster _source = widget.page.source;
  ui.Image? _preview;
  double _previewScale = 1;
  int? _dragging;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    final source = _source;
    final small = await compute(_shrinkForPreview, source);
    final image = await rasterToImage(small);
    if (!mounted) return;
    setState(() {
      _preview = image;
      _previewScale = small.width / source.width;
    });
  }

  Future<void> _rotatePage() async {
    setState(() => _busy = true);
    final source = _source;
    final rotated = await compute(_rotate, source);
    _corners = [for (final c in _corners) (x: source.height - c.y, y: c.x)];
    _corners = [_corners[3], _corners[0], _corners[1], _corners[2]];
    _source = rotated;
    await _loadPreview();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _autoCorners() async {
    final source = _source;
    final found = await compute(detectPageCorners, source);
    HapticFeedback.selectionClick();
    if (mounted) setState(() => _corners = found);
  }

  void _accept() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(ScannedPage(source: _source, corners: _corners, filter: _filter));
  }

  ({double scale, Offset origin}) _fit(Size stage) {
    final w = _source.width.toDouble(), h = _source.height.toDouble();
    final scale = math.min((stage.width - 2 * _stageInset) / w, (stage.height - 2 * _stageInset) / h);
    return (scale: scale, origin: Offset((stage.width - w * scale) / 2, (stage.height - h * scale) / 2));
  }

  void _start(Offset local, Size stage) {
    final fit = _fit(stage);
    var best = -1;
    var bestDistance = _grabRadius;
    for (var i = 0; i < 4; i++) {
      final p = fit.origin + Offset(_corners[i].x, _corners[i].y) * fit.scale;
      final d = (p - local).distance;
      if (d < bestDistance) {
        best = i;
        bestDistance = d;
      }
    }
    if (best < 0) return;
    HapticFeedback.selectionClick();
    setState(() => _dragging = best);
  }

  void _move(Offset local, Size stage) {
    final index = _dragging;
    if (index == null) return;
    final fit = _fit(stage);
    final p = (local - fit.origin) / fit.scale;
    setState(() => _corners[index] = (
          x: p.dx.clamp(0.0, _source.width.toDouble()),
          y: p.dy.clamp(0.0, _source.height.toDouble()),
        ));
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      backgroundColor: Palette.night,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(children: [
              PlasticButton(
                onTap: () => Navigator.of(context).pop(),
                radius: 22,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: const Text('Abbrechen', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              Expanded(child: Center(child: MetalText('SEITE ${widget.pageNumber}', style: sectionTitle()))),
              PlasticButton(
                onTap: _busy ? null : _rotatePage,
                semanticLabel: 'Drehen',
                radius: 22,
                padding: const EdgeInsets.all(11),
                child: const Icon(Icons.rotate_right, size: 20),
              ),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Glass(
                padding: EdgeInsets.zero,
                child: LayoutBuilder(builder: (context, box) {
                  final stage = box.biggest;
                  return GestureDetector(
                    onPanStart: (d) => _start(d.localPosition, stage),
                    onPanUpdate: (d) => _move(d.localPosition, stage),
                    onPanEnd: (_) => setState(() => _dragging = null),
                    child: preview == null
                        ? const Center(child: CircularProgressIndicator(color: Palette.gold))
                        : CustomPaint(
                            size: stage,
                            painter: _CropPainter(
                              image: preview,
                              previewScale: _previewScale,
                              fit: _fit(stage),
                              corners: _corners,
                              active: _dragging,
                            ),
                          ),
                  );
                }),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 8, 18, 0),
            child: Text('Ecken ziehen, bis sie auf den Ecken des Blatts liegen.',
                textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, fontSize: 13)),
          ),
          SizedBox(
            height: 70,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              children: [
                for (final entry in filterLabels.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: PlasticButton(
                      onTap: () => setState(() => _filter = entry.key),
                      selected: entry.key == _filter,
                      radius: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Row(children: [
              PlasticButton(
                onTap: _busy ? null : _autoCorners,
                radius: 28,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: const Text('Automatisch', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PlasticButton(
                  onTap: _busy ? null : _accept,
                  gold: true,
                  radius: 28,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: const Center(child: Text('Übernehmen', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter({required this.image, required this.previewScale, required this.fit, required this.corners, required this.active});

  final ui.Image image;
  final double previewScale;
  final ({double scale, Offset origin}) fit;
  final List<Corner> corners;
  final int? active;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = fit.scale / previewScale;
    final imageRect = fit.origin & Size(image.width * shown, image.height * shown);
    canvas.drawImageRect(image, Offset.zero & Size(image.width.toDouble(), image.height.toDouble()), imageRect, Paint()..filterQuality = FilterQuality.medium);
    final points = [for (final c in corners) fit.origin + Offset(c.x, c.y) * fit.scale];
    final outline = Path()..addPolygon(points, true);
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), outline),
      Paint()..color = const Color(0x8C040814),
    );
    canvas.drawPath(outline, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const Color(0x99020613));
    canvas.drawPath(outline, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Palette.goldLight);
    for (var i = 0; i < 4; i++) {
      final radius = i == active ? 17.0 : 13.0;
      canvas.drawCircle(points[i], radius + 2, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = const Color(0x99020613));
      canvas.drawCircle(points[i], radius, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..shader = metalGradient.createShader(Rect.fromCircle(center: points[i], radius: radius)));
    }
    final index = active;
    if (index != null) _paintLoupe(canvas, size, points[index], corners[index]);
  }

  void _paintLoupe(Canvas canvas, Size size, Offset at, Corner corner) {
    final centre = Offset(at.dx < size.width / 2 ? size.width - _loupeRadius - 16 : _loupeRadius + 16, _loupeRadius + 16);
    final zoom = fit.scale * _loupeZoom / previewScale;
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: centre, radius: _loupeRadius)));
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(centre.dx - corner.x * previewScale * zoom, centre.dy - corner.y * previewScale * zoom, image.width * zoom, image.height * zoom),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final cross = Paint()
      ..color = Palette.goldLight
      ..strokeWidth = 1;
    canvas.drawLine(centre - const Offset(10, 0), centre + const Offset(10, 0), cross);
    canvas.drawLine(centre - const Offset(0, 10), centre + const Offset(0, 10), cross);
    canvas.restore();
    canvas.drawCircle(centre, _loupeRadius, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Palette.gold);
  }

  @override
  bool shouldRepaint(_CropPainter old) => true;
}
