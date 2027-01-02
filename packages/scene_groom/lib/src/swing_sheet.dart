import 'dart:typed_data';

import 'package:scene_3d/scene.dart';

/// One texture with the guide offsets of every coat. Each upload makes the GPU
/// wait for the frame before, so all coats share a single one per frame.
final class SwingSheet {
  SwingSheet._();

  static final shared = SwingSheet._();

  static const width = 1024;
  int _height = 4, _used = 0;
  final _free = <int, List<int>>{};
  Texture2D? _texture;
  bool _changed = false;

  Float32List _values = Float32List(4 * width * 4);

  /// Four values for each offset. It is replaced when the sheet grows.
  Float32List get values => _values;
  int get height => _height;

  Texture2D get texture => _texture ??= Texture2D.fromData(
    _values,
    width,
    _height,
    format: DataTextureFormat.rgba32Float,
  );

  /// Reserves [count] offsets in a row, all at rest, and returns the first.
  int take(int count) {
    final free = _free[count];
    final int start;
    if (free != null && free.isNotEmpty) {
      start = free.removeLast();
    } else {
      start = _used;
      _used += count;
      if (_used > width * _height) {
        while (_used > width * _height) {
          _height *= 2;
        }
        _values = Float32List(4 * width * _height)..setAll(0, _values);
        _texture = null;
      }
    }
    for (var i = start; i < start + count; i++) {
      _values
        ..fillRange(4 * i, 4 * i + 3, 0)
        ..[4 * i + 3] = 1;
    }
    _changed = true;
    return start;
  }

  /// Returns what [take] reserved.
  void give(int start, int count) => (_free[count] ??= []).add(start);

  void markChanged() => _changed = true;

  /// Brings the texture up to date before the first coat is drawn.
  void upload() {
    if (!_changed) return;
    _changed = false;
    texture.sampledTexture!.overwrite(ByteData.sublistView(_values));
  }
}
