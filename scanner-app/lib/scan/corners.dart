import 'dart:math' as math;
import 'dart:typed_data';

import 'raster.dart';

typedef Corner = ({double x, double y});

const _analysisSide = 220;
const _minPageShare = 0.12;
const _maxPageShare = 0.97;
const _fallbackInset = 0.06;
const _saturationPenalty = 0.5;

List<Corner> fallbackCorners(int width, int height) => [
      (x: width * _fallbackInset, y: height * _fallbackInset),
      (x: width * (1 - _fallbackInset), y: height * _fallbackInset),
      (x: width * (1 - _fallbackInset), y: height * (1 - _fallbackInset)),
      (x: width * _fallbackInset, y: height * (1 - _fallbackInset)),
    ];

List<Corner> detectPageCorners(Raster photo) {
  final small = photo.scaledToFit(_analysisSide);
  final w = small.width, h = small.height, count = w * h;
  final brightness = Float64List(count);
  final histogram = List<int>.filled(256, 0);
  for (var i = 0; i < count; i++) {
    final r = small.rgb[i * 3], g = small.rgb[i * 3 + 1], b = small.rgb[i * 3 + 2];
    final saturation = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
    final value = 0.299 * r + 0.587 * g + 0.114 * b - saturation * _saturationPenalty;
    brightness[i] = value;
    histogram[value.clamp(0, 255).toInt()]++;
  }
  final threshold = _otsuThreshold(histogram, count);
  final bright = Uint8List(count);
  for (var i = 0; i < count; i++) {
    if (brightness[i] > threshold) bright[i] = 1;
  }
  final page = _largestRegion(bright, w, h);
  if (page.size < count * _minPageShare || page.size > count * _maxPageShare) {
    return fallbackCorners(photo.width, photo.height);
  }
  final scaleX = photo.width / w, scaleY = photo.height / h;
  return _extremePoints(page.members, w)
      .map((p) => (x: (p.$1 + 0.5) * scaleX, y: (p.$2 + 0.5) * scaleY))
      .toList();
}

int _otsuThreshold(List<int> histogram, int total) {
  var sum = 0.0;
  for (var i = 0; i < 256; i++) {
    sum += i * histogram[i];
  }
  var sumBackground = 0.0, weightBackground = 0, best = 0.0, threshold = 128;
  for (var i = 0; i < 256; i++) {
    weightBackground += histogram[i];
    if (weightBackground == 0) continue;
    final weightForeground = total - weightBackground;
    if (weightForeground == 0) break;
    sumBackground += i * histogram[i];
    final meanBackground = sumBackground / weightBackground;
    final meanForeground = (sum - sumBackground) / weightForeground;
    final between = weightBackground * weightForeground * math.pow(meanBackground - meanForeground, 2);
    if (between > best) {
      best = between.toDouble();
      threshold = i;
    }
  }
  return threshold;
}

({int size, List<int> members}) _largestRegion(Uint8List mask, int w, int h) {
  final visited = Uint8List(mask.length);
  var best = <int>[];
  final stack = <int>[];
  for (var start = 0; start < mask.length; start++) {
    if (mask[start] == 0 || visited[start] == 1) continue;
    final region = <int>[];
    visited[start] = 1;
    stack.add(start);
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      region.add(p);
      final x = p % w, y = p ~/ w;
      for (final q in [
        if (x > 0) p - 1,
        if (x < w - 1) p + 1,
        if (y > 0) p - w,
        if (y < h - 1) p + w,
      ]) {
        if (mask[q] == 1 && visited[q] == 0) {
          visited[q] = 1;
          stack.add(q);
        }
      }
    }
    if (region.length > best.length) best = region;
  }
  return (size: best.length, members: best);
}

List<(int, int)> _extremePoints(List<int> members, int w) {
  var topLeft = (0, 0), topRight = (0, 0), bottomRight = (0, 0), bottomLeft = (0, 0);
  var minSum = 1 << 30, maxDiff = -(1 << 30), maxSum = -(1 << 30), minDiff = 1 << 30;
  for (final p in members) {
    final x = p % w, y = p ~/ w;
    if (x + y < minSum) {
      minSum = x + y;
      topLeft = (x, y);
    }
    if (x - y > maxDiff) {
      maxDiff = x - y;
      topRight = (x, y);
    }
    if (x + y > maxSum) {
      maxSum = x + y;
      bottomRight = (x, y);
    }
    if (x - y < minDiff) {
      minDiff = x - y;
      bottomLeft = (x, y);
    }
  }
  return [topLeft, topRight, bottomRight, bottomLeft];
}
