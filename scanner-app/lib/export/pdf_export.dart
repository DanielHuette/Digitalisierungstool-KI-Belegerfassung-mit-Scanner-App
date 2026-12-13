import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../scan/corners.dart';
import '../scan/flatten.dart';
import '../scan/raster.dart';

enum QualityLevel {
  small('Klein', 'Schnell per WhatsApp, für Belege', 1240, 60, null),
  email('E-Mail (GMX & Co.)', 'Standard: gut lesbar, höchstens 10 MB gesamt', 1754, 72, 10),
  high('Hoch', 'Für Ablage und Druck (300 dpi)', 3508, 86, null),
  original('Original', 'Volle Auflösung der Kamera', 6000, 93, null);

  const QualityLevel(this.label, this.description, this.longSide, this.jpegQuality, this.limitMegabytes);

  final String label;
  final String description;
  final int longSide;
  final int jpegQuality;
  final int? limitMegabytes;
}

class ScannedPage {
  ScannedPage({required this.source, required this.corners, this.filter = PageFilter.document});

  Raster source;
  List<Corner> corners;
  PageFilter filter;
}

const bytesPerMegabyte = 1024 * 1024;
const _base64Growth = 1.37;
const _maxShrinkRounds = 6;
const _minJpegQuality = 45;
const _qualityStep = 8;
const _sideShrink = 0.85;

const mailProviders = [
  (name: 'GMX', limitMegabytes: 20),
  (name: 'WEB.DE', limitMegabytes: 20),
  (name: 'Gmail', limitMegabytes: 25),
  (name: 'Outlook', limitMegabytes: 20),
  (name: 'T-Online', limitMegabytes: 32),
  (name: 'Yahoo', limitMegabytes: 25),
];

bool fitsMailLimit(int pdfBytes, int limitMegabytes) => pdfBytes * _base64Growth <= limitMegabytes * bytesPerMegabyte;

Future<Uint8List> buildPdf(List<ScannedPage> pages, QualityLevel level) async {
  if (pages.isEmpty) throw ArgumentError('A PDF needs at least one page');
  var longSide = level.longSide, quality = level.jpegQuality;
  late Uint8List bytes;
  for (var round = 0; round < _maxShrinkRounds; round++) {
    bytes = await _render(pages, longSide, quality);
    final limit = level.limitMegabytes;
    if (limit == null || bytes.length <= limit * bytesPerMegabyte) break;
    quality = math.max(_minJpegQuality, quality - _qualityStep);
    longSide = (longSide * _sideShrink).round();
  }
  return bytes;
}

Future<Uint8List> _render(List<ScannedPage> pages, int longSide, int quality) {
  final doc = pw.Document(compress: true);
  for (final page in pages) {
    final flat = applyFilter(flatten(page.source, page.corners, longSide), page.filter);
    final format = flat.width > flat.height ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
    doc.addPage(pw.Page(
      pageFormat: format,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Center(
        child: pw.Image(pw.MemoryImage(flat.toJpeg(quality)), fit: pw.BoxFit.contain),
      ),
    ));
  }
  return doc.save();
}
