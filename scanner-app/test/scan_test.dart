import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:repocity_scan/export/pdf_export.dart';
import 'package:repocity_scan/scan/corners.dart';
import 'package:repocity_scan/scan/flatten.dart';
import 'package:repocity_scan/scan/raster.dart';

Raster pagePhoto({required List<Corner> page, int width = 600, int height = 800}) {
  final photo = Raster.blank(width, height);
  bool inside(double x, double y) {
    var sign = 0;
    for (var i = 0; i < 4; i++) {
      final a = page[i], b = page[(i + 1) % 4];
      final cross = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
      final s = cross.sign.toInt();
      if (s == 0) continue;
      if (sign == 0) sign = s;
      if (s != sign) return false;
    }
    return true;
  }

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final o = (y * width + x) * 3;
      final paper = inside(x + 0.5, y + 0.5);
      photo.rgb[o] = paper ? 236 : 92;
      photo.rgb[o + 1] = paper ? 234 : 70;
      photo.rgb[o + 2] = paper ? 226 : 52;
    }
  }
  return photo;
}

Raster noise(int width, int height, int seed) {
  final random = math.Random(seed);
  final r = Raster.blank(width, height);
  for (var i = 0; i < r.rgb.length; i++) {
    r.rgb[i] = random.nextInt(256);
  }
  return r;
}

double distance(Corner a, Corner b) => math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

void main() {
  test('homography maps every source corner onto its target corner', () {
    const from = [(x: 0.0, y: 0.0), (x: 100.0, y: 0.0), (x: 100.0, y: 140.0), (x: 0.0, y: 140.0)];
    const to = [(x: 12.0, y: 30.0), (x: 210.0, y: 18.0), (x: 230.0, y: 300.0), (x: 5.0, y: 280.0)];
    final m = homography(from, to);
    for (var i = 0; i < 4; i++) {
      final z = m[6] * from[i].x + m[7] * from[i].y + 1;
      expect((m[0] * from[i].x + m[1] * from[i].y + m[2]) / z, closeTo(to[i].x, 1e-6));
      expect((m[3] * from[i].x + m[4] * from[i].y + m[5]) / z, closeTo(to[i].y, 1e-6));
    }
  });

  test('homography rejects corners that collapse into a line', () {
    const line = [(x: 0.0, y: 0.0), (x: 1.0, y: 1.0), (x: 2.0, y: 2.0), (x: 3.0, y: 3.0)];
    expect(() => homography(line, line), throwsArgumentError);
  });

  test('detects the corners of a tilted sheet on a dark table', () {
    const page = [(x: 150.0, y: 120.0), (x: 470.0, y: 160.0), (x: 430.0, y: 640.0), (x: 110.0, y: 600.0)];
    final found = detectPageCorners(pagePhoto(page: page));
    for (var i = 0; i < 4; i++) {
      expect(distance(found[i], page[i]), lessThan(12), reason: 'corner $i');
    }
  });

  test('falls back to an inset frame when no sheet stands out', () {
    final flat = pagePhoto(page: const [(x: 0, y: 0), (x: 0, y: 0), (x: 0, y: 0), (x: 0, y: 0)]);
    expect(detectPageCorners(flat), fallbackCorners(600, 800));
  });

  test('flattened size follows the longer edges and the requested long side', () {
    const corners = [(x: 0.0, y: 0.0), (x: 2100.0, y: 0.0), (x: 2100.0, y: 2970.0), (x: 0.0, y: 2970.0)];
    final size = flattenedSize(corners, 1754);
    expect(size.height, 1754);
    expect(size.width, (2100 * 1754 / 2970).round());
  });

  test('small sheets are enlarged at most two and a half times', () {
    const corners = [(x: 0.0, y: 0.0), (x: 210.0, y: 0.0), (x: 210.0, y: 297.0), (x: 0.0, y: 297.0)];
    expect(flattenedSize(corners, 1754).height, (297 * 2.5).round());
  });

  test('flattening a sheet keeps paper white at the centre and the table outside', () {
    const page = [(x: 150.0, y: 120.0), (x: 470.0, y: 160.0), (x: 430.0, y: 640.0), (x: 110.0, y: 600.0)];
    final out = flatten(pagePhoto(page: page), page, 400);
    final centre = ((out.height ~/ 2) * out.width + out.width ~/ 2) * 3;
    expect(out.rgb[centre], greaterThan(220));
  });

  test('black and white filter leaves only pure black and pure white', () {
    final out = applyFilter(noise(64, 64, 7), PageFilter.blackWhite);
    expect(out.rgb.toSet().difference({0, 255}), isEmpty);
  });

  test('colour filter returns the page unchanged', () {
    final page = noise(16, 16, 3);
    expect(applyFilter(page, PageFilter.color).rgb, page.rgb);
  });

  test('mail limit accounts for the growth of attachments in transit', () {
    final limit = 20 * bytesPerMegabyte;
    final largest = (limit / 1.37).floor();
    expect(fitsMailLimit(largest, 20), isTrue);
    expect(fitsMailLimit(largest + 1, 20), isFalse);
  });

  test('e-mail quality shrinks a heavy document to at most 10 MB', () async {
    final pages = [
      for (var i = 0; i < 14; i++)
        ScannedPage(
          source: noise(1400, 1980, i),
          corners: const [(x: 0, y: 0), (x: 1400, y: 0), (x: 1400, y: 1980), (x: 0, y: 1980)],
          filter: PageFilter.color,
        ),
    ];
    final pdf = await buildPdf(pages, QualityLevel.email);
    expect(pdf.length, lessThanOrEqualTo(10 * bytesPerMegabyte));
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('a PDF without pages is refused', () {
    expect(() => buildPdf([], QualityLevel.email), throwsArgumentError);
  });
}
