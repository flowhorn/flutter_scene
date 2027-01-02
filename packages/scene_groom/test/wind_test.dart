import 'dart:math' as math;

import 'package:scene_groom/src/motion.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  final wind = HairWind(Vector3(2, 0, 1), size: 2);
  Vector3 at(double x, double z, double time) {
    final out = Vector3.zero();
    wind.at(x, 0, z, time, out);
    return out;
  }

  test('gusts come and go without jumps', () {
    final speeds = <double>[];
    var last = at(1, 2, 0);
    for (var i = 1; i < 3600; i++) {
      final now = at(1, 2, i / 60);
      expect(now.distanceTo(last), lessThan(.5));
      speeds.add(now.length);
      last = now;
    }
    expect(speeds.reduce(math.min), lessThan(.6 * wind.velocity.length));
    expect(speeds.reduce(math.max), greaterThan(1.3 * wind.velocity.length));
  });

  test('a gust moves along with the wind', () {
    // The same gust arrives a second later, one second of wind further on.
    var moved = .0, stayed = .0;
    for (var i = 0; i < 400; i++) {
      final x = .37 * i, z = .61 * (i % 17);
      final before = at(x, z, 3);
      moved += before.distanceTo(at(x + 2, z + 1, 4));
      stayed += before.distanceTo(at(x, z, 4));
    }
    expect(moved, lessThan(.5 * stayed));
  });

  test('without wind the air is still', () {
    final out = Vector3.all(1);
    HairWind(Vector3.zero()).at(1, 2, 3, 4, out);
    expect(out.length, 0);
  });
}
