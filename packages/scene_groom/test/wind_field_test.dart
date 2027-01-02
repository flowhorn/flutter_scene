import 'package:scene_groom/src/motion.dart';
import 'package:scene_groom/src/wind_field.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  const motion = HairMotion(stiffness: 2.2, damping: .3, drag: 2.2);
  final wind = HairWind(Vector3(2, 0, 1), size: 2);

  /// The bend at the grid point nearest to a place.
  (double, double) at(WindField field, double x, double z) {
    final i = (x / field.spacing).floor() % WindField.side;
    final j = (z / field.spacing).floor() % WindField.side;
    final p = 4 * (j * WindField.side + i);
    return (field.offsets[p], field.offsets[p + 2]);
  }

  WindField blown(double x, {double toX = 0}) {
    final field = WindField();
    for (var i = 0; i < 120; i++) {
      field.step(1 / 60, motion, wind, i / 60, x: x + toX * i / 119, z: 0);
    }
    return field;
  }

  test('a place bends the same wherever the camera is', () {
    final here = blown(0), moving = blown(0, toX: 6);
    for (final (x, z) in [(1.0, 2.0), (-3.0, 4.0), (5.0, -6.0)]) {
      expect(at(moving, x, z), at(here, x, z));
    }
  });

  test('grass leans with the wind and comes back without it', () {
    final field = blown(0);
    final (x, z) = at(field, 1, 1);
    expect(x, greaterThan(.001));
    expect(z, greaterThan(.0005));
    for (var i = 0; i < 600; i++) {
      field.step(1 / 60, motion, null, 0, x: 0, z: 0);
    }
    for (final value in field.offsets.indexed) {
      if (value.$1 % 4 == 3) continue;
      expect(value.$2, closeTo(0, 1e-6));
    }
  });

  test('long frames and jumps of the camera stay calm', () {
    final field = blown(0)
      ..step(5, motion, wind, 7, x: -900, z: 400)
      ..step(0, motion, wind, 7, x: 900, z: -400)
      ..step(2, motion, wind, 9, x: 900, z: -400);
    for (final (i, value) in field.offsets.indexed) {
      if (i % 4 != 3) expect(value.abs(), lessThan(.2));
    }
  });
}
