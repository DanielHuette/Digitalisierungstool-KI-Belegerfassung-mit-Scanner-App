import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class Raster {
  Raster(this.width, this.height, this.rgb)
      : assert(rgb.length == width * height * 3);

  factory Raster.blank(int width, int height) =>
      Raster(width, height, Uint8List(width * height * 3));

  factory Raster.fromImage(img.Image image) {
    final rgb = image.convert(numChannels: 3, format: img.Format.uint8);
    return Raster(rgb.width, rgb.height, Uint8List.fromList(rgb.toUint8List()));
  }

  final int width;
  final int height;
  final Uint8List rgb;

  img.Image toImage() => img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgb.buffer,
        numChannels: 3,
      );

  Raster scaledToFit(int longSide) {
    final longest = math.max(width, height);
    if (longest <= longSide) return this;
    final factor = longSide / longest;
    return Raster.fromImage(img.copyResize(
      toImage(),
      width: math.max(1, (width * factor).round()),
      height: math.max(1, (height * factor).round()),
      interpolation: img.Interpolation.average,
    ));
  }

  Raster rotatedClockwise() {
    final out = Raster.blank(height, width);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final from = (y * width + x) * 3;
        final to = (x * height + (height - 1 - y)) * 3;
        out.rgb[to] = rgb[from];
        out.rgb[to + 1] = rgb[from + 1];
        out.rgb[to + 2] = rgb[from + 2];
      }
    }
    return out;
  }

  Uint8List toJpeg(int quality) => img.encodeJpg(toImage(), quality: quality);
}

Raster decodePhoto(Uint8List bytes, {int maxLongSide = 3000}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Photo could not be decoded: expected a JPEG, PNG or WebP image');
  }
  return Raster.fromImage(img.bakeOrientation(decoded)).scaledToFit(maxLongSide);
}
