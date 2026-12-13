import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'corners.dart';
import 'raster.dart';

enum PageFilter { document, color, gray, blackWhite }

const _maxUpscale = 2.5;
const _minEdge = 8;
const _backgroundSide = 96;
const _minBackground = 40.0;
const _documentContrast = 1.35;
const _grayContrast = 1.2;
const _grayTarget = 245.0;
const _blackWhiteCut = 200.0;

List<double> homography(List<Corner> from, List<Corner> to) {
  final a = List.generate(8, (_) => List<double>.filled(8, 0));
  final b = List<double>.filled(8, 0);
  for (var i = 0; i < 4; i++) {
    final x = from[i].x, y = from[i].y, u = to[i].x, v = to[i].y;
    a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y];
    b[2 * i] = u;
    a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y];
    b[2 * i + 1] = v;
  }
  for (var col = 0; col < 8; col++) {
    var pivot = col;
    for (var row = col + 1; row < 8; row++) {
      if (a[row][col].abs() > a[pivot][col].abs()) pivot = row;
    }
    if (a[pivot][col].abs() < 1e-12) {
      throw ArgumentError('Corners must form a quadrilateral, not a line or a point');
    }
    final rowSwap = a[col];
    a[col] = a[pivot];
    a[pivot] = rowSwap;
    final valueSwap = b[col];
    b[col] = b[pivot];
    b[pivot] = valueSwap;
    for (var row = 0; row < 8; row++) {
      if (row == col) continue;
      final factor = a[row][col] / a[col][col];
      for (var k = col; k < 8; k++) {
        a[row][k] -= factor * a[col][k];
      }
      b[row] -= factor * b[col];
    }
  }
  return [for (var i = 0; i < 8; i++) b[i] / a[i][i], 1];
}

({int width, int height}) flattenedSize(List<Corner> corners, int longSide) {
  double distance(Corner p, Corner q) => math.sqrt(math.pow(p.x - q.x, 2) + math.pow(p.y - q.y, 2));
  final w = math.max(distance(corners[0], corners[1]), distance(corners[3], corners[2]));
  final h = math.max(distance(corners[0], corners[3]), distance(corners[1], corners[2]));
  final factor = math.min(longSide / math.max(w, h), _maxUpscale);
  return (width: math.max(_minEdge, (w * factor).round()), height: math.max(_minEdge, (h * factor).round()));
}

Raster flatten(Raster source, List<Corner> corners, int longSide) {
  final size = flattenedSize(corners, longSide);
  final w = size.width, h = size.height;
  final m = homography([
    (x: 0, y: 0),
    (x: w.toDouble(), y: 0),
    (x: w.toDouble(), y: h.toDouble()),
    (x: 0, y: h.toDouble()),
  ], corners);
  final out = Raster.blank(w, h);
  final sw = source.width, sh = source.height, src = source.rgb, dst = out.rgb;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final z = m[6] * x + m[7] * y + 1;
      final sx = ((m[0] * x + m[1] * y + m[2]) / z).clamp(0.0, sw - 1.001);
      final sy = ((m[3] * x + m[4] * y + m[5]) / z).clamp(0.0, sh - 1.001);
      final x0 = sx.floor(), y0 = sy.floor();
      final fx = sx - x0, fy = sy - y0;
      final x1 = math.min(x0 + 1, sw - 1), y1 = math.min(y0 + 1, sh - 1);
      final i00 = (y0 * sw + x0) * 3, i10 = (y0 * sw + x1) * 3;
      final i01 = (y1 * sw + x0) * 3, i11 = (y1 * sw + x1) * 3;
      final o = (y * w + x) * 3;
      for (var c = 0; c < 3; c++) {
        final top = src[i00 + c] * (1 - fx) + src[i10 + c] * fx;
        final bottom = src[i01 + c] * (1 - fx) + src[i11 + c] * fx;
        dst[o + c] = (top * (1 - fy) + bottom * fy).round();
      }
    }
  }
  return out;
}

Raster applyFilter(Raster page, PageFilter filter) {
  if (filter == PageFilter.color) return page;
  final background = _background(page);
  final out = Raster.blank(page.width, page.height);
  final src = page.rgb, bg = background.rgb, dst = out.rgb;
  for (var i = 0; i < src.length; i += 3) {
    if (filter == PageFilter.document) {
      for (var c = 0; c < 3; c++) {
        final lifted = src[i + c] / math.max(_minBackground, bg[i + c].toDouble()) * 255;
        dst[i + c] = (255 - (255 - lifted) * _documentContrast).clamp(0, 255).round();
      }
      continue;
    }
    final light = math.max(_minBackground, (bg[i] + bg[i + 1] + bg[i + 2]) / 3);
    final luma = 0.299 * src[i] + 0.587 * src[i + 1] + 0.114 * src[i + 2];
    final relative = luma / light * _grayTarget;
    final value = filter == PageFilter.blackWhite
        ? (relative < _blackWhiteCut ? 0 : 255)
        : (255 - (255 - math.min(255.0, relative)) * _grayContrast).clamp(0, 255).round();
    dst[i] = dst[i + 1] = dst[i + 2] = value;
  }
  return out;
}

Raster _background(Raster page) {
  final factor = _backgroundSide / math.max(page.width, page.height);
  final small = img.copyResize(
    page.toImage(),
    width: math.max(2, (page.width * factor).round()),
    height: math.max(2, (page.height * factor).round()),
    interpolation: img.Interpolation.average,
  );
  final blurred = img.gaussianBlur(small, radius: 3);
  return Raster.fromImage(img.copyResize(
    blurred,
    width: page.width,
    height: page.height,
    interpolation: img.Interpolation.linear,
  ));
}

Uint8List renderPageJpeg(Raster source, List<Corner> corners, PageFilter filter, int longSide, int quality) =>
    applyFilter(flatten(source, corners, longSide), filter).toJpeg(quality);
