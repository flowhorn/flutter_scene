import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// How hair follows the surface it grows on.
final class HairMotion {
  const HairMotion({
    this.stiffness = 3.5,
    this.damping = .35,
    this.drag = 1.5,
    this.flutter = 0,
  }) : assert(stiffness > 0 && damping >= 0 && drag >= 0 && flutter >= 0);

  /// How many times a second a hair swings back and forth. Stiff hair follows
  /// the body closely.
  final double stiffness;

  /// 0 keeps swinging, 1 comes to rest without swinging past.
  final double damping;

  /// How strongly the air holds the hair back, and how well it catches wind.
  final double drag;

  /// How much each hair moves on its own while it is bent, from 0 to about 1.
  /// Grass and leaves tremble, fur does not.
  final double flutter;
}

/// Something that pushes hair aside, for example a foot in the grass.
final class HairTouch {
  HairTouch(this.center, this.radius) : assert(radius >= 0);

  /// Its middle in world units. Move it to move the hair.
  final Vector3 center;

  /// How far it reaches in world units.
  double radius;
}

/// Wind with gusts that travel over the surface. Several coats can share one.
final class HairWind {
  HairWind(this.velocity, {this.gusts = .6, this.size = 1})
    : assert(gusts >= 0 && size > 0);

  /// Direction and speed in world units per second.
  Vector3 velocity;

  /// How much the speed changes between gusts, relative to the speed.
  double gusts;

  /// Distance between gusts in world units.
  double size;

  /// Writes the wind at a place and a time in seconds to [out].
  ///
  /// Gusts are patches of faster air that drift along with the wind. They are
  /// wider than they are deep, and the wind turns a little inside of them.
  void at(double x, double y, double z, double time, Vector3 out) {
    final speed = velocity.length;
    if (speed == 0) return out.setZero();
    final level = math.sqrt(velocity.x * velocity.x + velocity.z * velocity.z);
    // Across the wind and level with the ground.
    final ax = level > 0 ? velocity.z / level : 1.0;
    final az = level > 0 ? -velocity.x / level : 0.0;
    final along =
        ((x * velocity.x + y * velocity.y + z * velocity.z) / speed -
            speed * time) /
        size;
    final across = (x * ax + z * az) / size;
    final front = _noise(along + .35 * _noise(.6 * across, 7.3), .45 * across);
    final patch = _noise(2.3 * along + 11.7, 1.3 * across - .13 * time);
    final fine = _noise(5.1 * along - 3.1, 3.7 * across + .4 * time);
    // Most of the time the air is calm, and then a gust comes through.
    final gust = front * front * 1.9 + .45 * patch + .25 * fine - .82;
    final strength = math.max(.05, 1 + gusts * 1.5 * gust);
    final turn =
        speed * gusts * (1.1 * (patch - .5) + .5 * (fine - .5)) * strength;
    out.setValues(
      velocity.x * strength + ax * turn,
      velocity.y * strength,
      velocity.z * strength + az * turn,
    );
  }

  /// Smooth random values from 0 to 1, one unit apart.
  static double _noise(double x, double y) {
    final i = x.floor(), j = y.floor();
    final fx = x - i, fy = y - j;
    final u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy);
    final a = _hash(i, j), b = _hash(i + 1, j);
    final c = _hash(i, j + 1), d = _hash(i + 1, j + 1);
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
  }

  static double _hash(int i, int j) {
    var h = (i * 374761393 + j * 668265263) & 0xffffffff;
    h = ((h ^ (h >> 13)) * 1274126177) & 0xffffffff;
    return ((h ^ (h >> 16)) & 0xffff) / 0xffff;
  }
}
