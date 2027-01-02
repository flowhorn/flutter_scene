import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'motion.dart';

/// The bend of hair on a grid over the ground, for everything that grows on it.
///
/// The grid repeats endlessly. Each of its points stands for the place nearest
/// to the center that it falls on, so it follows a camera without moving.
final class WindField {
  WindField({this.spacing = .75}) : assert(spacing > 0);

  /// Points on each side.
  static const side = 32;

  /// Distance between two points in world units.
  final double spacing;

  /// For each point how far the tips are blown in world units, with 1 as the
  /// fourth value.
  final Float32List offsets = Float32List(4 * side * side);

  final _speed = Float64List(2 * side * side);

  /// The place each point stood for last. Only the first one can stand for the
  /// middle of the world, so zeros mean nothing for the others.
  final _cells = Int32List(2 * side * side)..fillRange(0, 2, -0x80000000);
  final _air = Vector3.zero();

  /// The place a point stands for, in steps from the middle of the world.
  static int _nearest(int point, int first) => first + (point - first) % side;

  /// Advances by [seconds] with the field around ([x], [z]).
  void step(
    double seconds,
    HairMotion motion,
    HairWind? wind,
    double time, {
    required double x,
    required double z,
  }) {
    final firstX = (x / spacing).floor() - side ~/ 2;
    final firstZ = (z / spacing).floor() - side ~/ 2;
    final w = 2 * math.pi * motion.stiffness, pull = w * w;
    final hold = 2 * motion.damping * w + motion.drag;
    final steps = (seconds * 60).ceil().clamp(1, 6), h = seconds / steps;
    final divide = 1 / (1 + h * hold + h * h * pull);
    for (var j = 0, i = 0; j < side; j++) {
      final cellZ = _nearest(j, firstZ);
      for (var k = 0; k < side; k++, i++) {
        final cellX = _nearest(k, firstX);
        if (wind == null) {
          _air.setZero();
        } else {
          final px = (cellX + .5) * spacing, pz = (cellZ + .5) * spacing;
          wind.at(px, 0, pz, time, _air);
        }
        final goX = motion.drag * _air.x, goZ = motion.drag * _air.z;
        if (_cells[2 * i] != cellX || _cells[2 * i + 1] != cellZ) {
          // It stands for a new place, where the wind has blown all along.
          _cells[2 * i] = cellX;
          _cells[2 * i + 1] = cellZ;
          _speed[2 * i] = _speed[2 * i + 1] = 0;
          offsets
            ..[4 * i] = goX / pull
            ..[4 * i + 2] = goZ / pull
            ..[4 * i + 3] = 1;
          continue;
        }
        if (!(seconds > 0)) continue;
        for (var s = 0; s < steps; s++) {
          final atX = offsets[4 * i], atZ = offsets[4 * i + 2];
          final vx = (_speed[2 * i] + h * (goX - pull * atX)) * divide;
          final vz = (_speed[2 * i + 1] + h * (goZ - pull * atZ)) * divide;
          _speed[2 * i] = vx;
          _speed[2 * i + 1] = vz;
          offsets
            ..[4 * i] = atX + h * vx
            ..[4 * i + 2] = atZ + h * vz;
        }
      }
    }
  }
}
