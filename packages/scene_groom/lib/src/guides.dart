import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'motion.dart';

/// A few of the hairs, which the others follow. All positions are in the space
/// of the mesh.
final class Guides {
  Guides(
    this.count,
    this.points, {
    required this.skinned,
    required this.drape,
    required this.size,
  }) : rest = Float32List(count * (points + 1) * 3),
       joints = Float32List(skinned ? count * 8 : 0),
       contacts = Float32List(count * points * 6),
       contactJoints = Float32List(skinned ? count * points * 8 : 0);

  /// The number of guides, and of moving points on each.
  final int count, points;
  final bool skinned;

  /// How much the guides hang down.
  final double drape;

  /// The diagonal of the mesh.
  final double size;

  /// The root and the points of each guide.
  final Float32List rest;

  /// Four joints and four weights for each guide.
  final Float32List joints;

  /// A point on the skin near each moving point, and its normal. The joints
  /// belong to that part of the skin.
  final Float32List contacts, contactJoints;
}

/// Moves [guides] with damped springs. Roots follow the skin, the points swing
/// behind, keep the length of the hair and stay above the skin.
final class GuideMotion {
  GuideMotion(this.guides)
    : offsets = Float32List(guides.count * guides.points * 4),
      _at = Float64List(guides.count * guides.points * 3),
      _speed = Float64List(guides.count * guides.points * 3),
      _goal = Float64List(guides.count * guides.points * 3),
      _rest = Float64List(guides.rest.length),
      _before = Float64List(guides.rest.length),
      _contact = Float64List(guides.contacts.length),
      _height = Float64List(guides.count * guides.points),
      _droop = Float64List(guides.count * 3) {
    reset();
  }

  final Guides guides;

  /// For each point how far it moved in the world, and how much closer to the
  /// root it is than at rest.
  final Float32List offsets;

  final Float64List _at, _speed, _goal, _rest, _before, _contact, _height;
  final Float64List _droop;
  final _m = Float64List(12), _wind = Vector3.zero();
  bool _fresh = true;

  /// Puts the hair back to rest at the next step.
  void reset() {
    _fresh = true;
    offsets.fillRange(0, offsets.length, 0);
    for (var i = 3; i < offsets.length; i += 4) {
      offsets[i] = 1;
    }
  }

  /// Advances by [seconds] to the pose in [palette], the world transform of
  /// each joint or of the mesh. Returns false if nothing visible changed.
  bool step(
    List<Matrix4> palette,
    double seconds,
    HairMotion motion, {
    HairWind? wind,
    double time = 0,
  }) {
    final points = guides.points, count = guides.count;
    _before.setAll(0, _rest);
    final scale = _pose(palette);
    if (!_fresh) {
      final far = .5 * guides.size * scale, stride = (points + 1) * 3;
      for (var r = 0; r < _rest.length && !_fresh; r += stride) {
        final x = _rest[r] - _before[r];
        final y = _rest[r + 1] - _before[r + 1];
        final z = _rest[r + 2] - _before[r + 2];
        // The model was moved to another place.
        if (x * x + y * y + z * z > far * far) reset();
      }
    }
    if (_fresh) {
      _fresh = false;
      for (var g = 0; g < count; g++) {
        for (var i = 0; i < points * 3; i++) {
          final p = g * points * 3 + i;
          _at[p] = _goal[p] = _rest[g * (points + 1) * 3 + 3 + i];
        }
      }
      _speed.fillRange(0, _speed.length, 0);
      return true;
    }
    if (!(seconds > 0)) return false;
    final steps = (seconds * 120).ceil().clamp(1, 12), h = seconds / steps;
    final w = 2 * math.pi * motion.stiffness, drag = motion.drag;
    final pull = w * w, hold = 2 * motion.damping * w;
    final divide = 1 / (1 + h * (hold + drag) + h * h * pull);
    for (var g = 0; g < count; g++) {
      final r = g * (points + 1) * 3, o = g * points * 3;
      var wx = .0, wy = .0, wz = .0;
      if (wind != null) {
        wind.at(_rest[r], _rest[r + 1], _rest[r + 2], time, _wind);
        wx = _wind.x * drag;
        wy = _wind.y * drag;
        wz = _wind.z * drag;
      }
      for (var s = 1; s <= steps; s++) {
        final f = s / steps, e = 1 - f;
        // The point before and its place at rest.
        var px = e * _before[r] + f * _rest[r];
        var py = e * _before[r + 1] + f * _rest[r + 1];
        var pz = e * _before[r + 2] + f * _rest[r + 2];
        var qx = px, qy = py, qz = pz;
        for (var k = 0; k < points; k++) {
          final i = o + 3 * k, j = r + 3 * k + 3;
          final tx = e * _before[j] + f * _rest[j];
          final ty = e * _before[j + 1] + f * _rest[j + 1];
          final tz = e * _before[j + 2] + f * _rest[j + 2];
          final sx = tx - qx, sy = ty - qy, sz = tz - qz;
          final length = math.sqrt(sx * sx + sy * sy + sz * sz);
          qx = tx;
          qy = ty;
          qz = tz;
          // Each piece wants its direction at rest, seen from the one before.
          final gx = px + sx + length * _droop[3 * g];
          final gy = py + sy + length * _droop[3 * g + 1];
          final gz = pz + sz + length * _droop[3 * g + 2];
          final ox = _at[i], oy = _at[i + 1], oz = _at[i + 2];
          final vx =
              (_speed[i] +
                  h * (pull * (gx - ox) + wx) +
                  hold * (gx - _goal[i])) *
              divide;
          final vy =
              (_speed[i + 1] +
                  h * (pull * (gy - oy) + wy) +
                  hold * (gy - _goal[i + 1])) *
              divide;
          final vz =
              (_speed[i + 2] +
                  h * (pull * (gz - oz) + wz) +
                  hold * (gz - _goal[i + 2])) *
              divide;
          _goal[i] = gx;
          _goal[i + 1] = gy;
          _goal[i + 2] = gz;
          var x = ox + h * vx, y = oy + h * vy, z = oz + h * vz;
          for (var pass = 0; pass < 2; pass++) {
            final dx = x - px, dy = y - py, dz = z - pz;
            final d = math.sqrt(dx * dx + dy * dy + dz * dz);
            if (d > 1e-12) {
              final fit = length / d;
              x = px + dx * fit;
              y = py + dy * fit;
              z = pz + dz * fit;
            }
            if (pass == 1) break;
            final c = (o + 3 * k) * 2;
            final nx = _contact[c + 3], ny = _contact[c + 4];
            final nz = _contact[c + 5];
            final low =
                _height[g * points + k] -
                ((x - _contact[c]) * nx +
                    (y - _contact[c + 1]) * ny +
                    (z - _contact[c + 2]) * nz);
            if (low <= 0) break;
            x += low * nx;
            y += low * ny;
            z += low * nz;
          }
          _speed[i] = (x - ox) / h;
          _speed[i + 1] = (y - oy) / h;
          _speed[i + 2] = (z - oz) / h;
          _at[i] = px = x;
          _at[i + 1] = py = y;
          _at[i + 2] = pz = z;
        }
      }
    }
    return _write();
  }

  bool _write() {
    final points = guides.points;
    var moved = false;
    for (var g = 0; g < guides.count; g++) {
      final r = g * (points + 1) * 3;
      for (var k = 0; k < points; k++) {
        final i = (g * points + k) * 3, j = r + 3 * k + 3;
        final out = (g * points + k) * 4;
        final ax = _at[i] - _rest[r], bx = _rest[j] - _rest[r];
        final ay = _at[i + 1] - _rest[r + 1], by = _rest[j + 1] - _rest[r + 1];
        final az = _at[i + 2] - _rest[r + 2], bz = _rest[j + 2] - _rest[r + 2];
        final now = ax * ax + ay * ay + az * az;
        final then = bx * bx + by * by + bz * bz;
        final x = ax - bx, y = ay - by, z = az - bz;
        final ex = x - offsets[out], ey = y - offsets[out + 1];
        final ez = z - offsets[out + 2];
        if (ex * ex + ey * ey + ez * ez > 1e-7 * then) moved = true;
        _next[out] = x;
        _next[out + 1] = y;
        _next[out + 2] = z;
        _next[out + 3] = then > 0 ? math.sqrt(now / then) : 1;
      }
    }
    if (moved) offsets.setAll(0, _next);
    return moved;
  }

  late final _next = Float32List(offsets.length);

  /// Places the guides and the skin below them, and returns the world scale.
  double _pose(List<Matrix4> palette) {
    final points = guides.points, rest = guides.rest;
    final contacts = guides.contacts;
    var scale = .0;
    if (!guides.skinned) scale = _blend(palette, null, 0);
    for (var g = 0; g < guides.count; g++) {
      if (guides.skinned) scale = _blend(palette, guides.joints, 8 * g);
      for (var k = 0; k <= points; k++) {
        _place(rest, _rest, (g * (points + 1) + k) * 3, 1, 1);
      }
      final droop = guides.drape / scale;
      _droop[3 * g] = droop * _m[1];
      _droop[3 * g + 1] = guides.drape * -1 + droop * _m[5];
      _droop[3 * g + 2] = droop * _m[9];
      for (var k = 0; k < points; k++) {
        final c = (g * points + k) * 6;
        final own = guides.skinned
            ? _blend(palette, guides.contactJoints, 8 * (g * points + k))
            : scale;
        _place(contacts, _contact, c, 1, 1);
        _place(contacts, _contact, c + 3, 0, 1 / own);
        final j = (g * (points + 1) + k + 1) * 3;
        var height = .0;
        for (var a = 0; a < 3; a++) {
          height += (_rest[j + a] - _contact[c + a]) * _contact[c + 3 + a];
        }
        _height[g * points + k] = math.min(height, .3 * height);
      }
    }
    return scale;
  }

  void _place(
    Float32List from,
    Float64List to,
    int i,
    double move,
    double size,
  ) {
    final x = from[i] * size, y = from[i + 1] * size, z = from[i + 2] * size;
    to[i] = _m[0] * x + _m[1] * y + _m[2] * z + _m[3] * move;
    to[i + 1] = _m[4] * x + _m[5] * y + _m[6] * z + _m[7] * move;
    to[i + 2] = _m[8] * x + _m[9] * y + _m[10] * z + _m[11] * move;
  }

  /// Blends up to four transforms into rows, and returns their scale.
  double _blend(List<Matrix4> palette, Float32List? joints, int at) {
    _m.fillRange(0, 12, 0);
    for (var j = 0; j < (joints == null ? 1 : 4); j++) {
      final weight = joints == null ? 1.0 : joints[at + 4 + j];
      if (weight == 0) continue;
      final s = palette[joints == null ? 0 : joints[at + j].toInt()].storage;
      for (var row = 0; row < 3; row++) {
        for (var column = 0; column < 4; column++) {
          _m[4 * row + column] += weight * s[4 * column + row];
        }
      }
    }
    final x = math.sqrt(_m[0] * _m[0] + _m[4] * _m[4] + _m[8] * _m[8]);
    final y = math.sqrt(_m[1] * _m[1] + _m[5] * _m[5] + _m[9] * _m[9]);
    final z = math.sqrt(_m[2] * _m[2] + _m[6] * _m[6] + _m[10] * _m[10]);
    return math.max((x + y + z) / 3, 1e-12);
  }
}
