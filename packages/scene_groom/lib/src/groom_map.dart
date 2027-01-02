import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// An image that styles a coat, read while the hair is grown.
final class GroomMap {
  /// Uses tightly packed 8-bit RGBA pixels, top row first.
  GroomMap.fromPixels(this.pixels, this.width, this.height) {
    if (width < 1 || height < 1 || pixels.length != width * height * 4) {
      throw ArgumentError('Expected $width x $height RGBA pixels');
    }
  }

  /// Decodes a PNG, JPEG or WebP file.
  factory GroomMap.decode(Uint8List bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) throw const FormatException('Unknown image format');
    final rgba = image.convert(format: img.Format.uint8, numChannels: 4);
    return GroomMap.fromPixels(
      rgba.getBytes(order: img.ChannelOrder.rgba),
      rgba.width,
      rgba.height,
    );
  }

  final Uint8List pixels;
  final int width, height;

  /// The filtered color at a texture coordinate, each channel from 0 to 1.
  /// Coordinates outside the image repeat it.
  (double r, double g, double b) sample(double u, double v) {
    final x = (u - u.floorToDouble()) * width - .5;
    final y = (v - v.floorToDouble()) * height - .5;
    final x0 = x.floor(), y0 = y.floor();
    final fx = x - x0, fy = y - y0;
    var r = .0, g = .0, b = .0;
    for (var j = 0; j < 2; j++) {
      for (var i = 0; i < 2; i++) {
        final w = (i == 0 ? 1 - fx : fx) * (j == 0 ? 1 - fy : fy) / 255;
        final k = 4 * (((y0 + j) % height) * width + (x0 + i) % width);
        r += w * pixels[k];
        g += w * pixels[k + 1];
        b += w * pixels[k + 2];
      }
    }
    return (r, g, b);
  }
}
