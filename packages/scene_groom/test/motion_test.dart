import 'dart:math' as math;
import 'dart:typed_data';

import 'package:scene_groom/scene_groom.dart';
import 'package:scene_groom/src/growth.dart';
import 'package:scene_groom/src/strands.dart';
import 'package:scene_groom/src/guides.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'growth_test.dart' show sphere;

void main() {
  const frame = 1 / 60, motion = HairMotion();
  final short = growHair(sphere(), Groom(strands: 2000, length: .1)).guides;
  final long = growHair(
    sphere(),
    Groom(strands: 2000, length: 1, drape: .8, joints: 4, segments: 8),
  ).guides;

  /// The same transform for all joints of the sphere.
  List<Matrix4> at(Matrix4 place) => List.filled(6, place);

  /// The world place of a point of a guide.
  Vector3 point(GuideMotion hair, Matrix4 place, int guide, int k) {
    final g = hair.guides, i = (guide * (g.points + 1) + k) * 3;
    final rest = place.transformed3(
      Vector3(g.rest[i], g.rest[i + 1], g.rest[i + 2]),
    );
    if (k == 0) return rest;
    final o = (guide * g.points + k - 1) * 4;
    return rest +
        Vector3(hair.offsets[o], hair.offsets[o + 1], hair.offsets[o + 2]);
  }

  double largest(GuideMotion hair) {
    var most = .0;
    for (var i = 0; i < hair.offsets.length; i += 4) {
      most = math.max(
        most,
        Vector3(
          hair.offsets[i],
          hair.offsets[i + 1],
          hair.offsets[i + 2],
        ).length,
      );
    }
    return most;
  }

  test('hair at rest does not move', () {
    for (final guides in [short, long]) {
      final hair = GuideMotion(guides)
        ..step(at(Matrix4.identity()), frame, motion);
      for (var i = 0; i < 60; i++) {
        hair.step(at(Matrix4.identity()), frame, motion);
      }
      expect(largest(hair), lessThan(1e-5));
      expect(hair.step(at(Matrix4.identity()), frame, motion), isFalse);
    }
  });

  test('hair swings behind a moving body and settles after it stops', () {
    for (final guides in [short, long]) {
      final hair = GuideMotion(guides)
        ..step(at(Matrix4.identity()), frame, motion);
      final place = Matrix4.identity();
      for (var i = 1; i <= 30; i++) {
        place.setTranslationRaw(.03 * i, 0, 0);
        hair.step(at(place), frame, motion);
      }
      expect(largest(hair), greaterThan(.004));
      // The hair stays behind, so it points against the way of the body.
      var side = .0;
      for (var i = 0; i < hair.offsets.length; i += 4) {
        side += hair.offsets[i];
      }
      expect(side, lessThan(0));
      for (var i = 0; i < 180; i++) {
        hair.step(at(place), frame, motion);
      }
      expect(largest(hair), lessThan(1e-3));
    }
  });

  test('hair keeps its length and stays above the skin', () {
    for (final guides in [short, long]) {
      final hair = GuideMotion(guides);
      final wind = HairWind(Vector3(6, 0, 2));
      for (var i = 0; i < 240; i++) {
        final t = i * frame;
        final place = Matrix4.rotationY(2 * math.sin(9 * t))
          ..setTranslationRaw(.5 * math.sin(11 * t), .3 * math.cos(7 * t), 0);
        hair.step(at(place), frame, motion, wind: wind, time: t);
        if (i % 20 != 0) continue;
        for (var g = 0; g < guides.count; g++) {
          for (var k = 1; k <= guides.points; k++) {
            final piece = point(
              hair,
              place,
              g,
              k,
            ).distanceTo(point(hair, place, g, k - 1));
            final j = (g * (guides.points + 1) + k) * 3;
            final rest = Vector3(
              guides.rest[j] - guides.rest[j - 3],
              guides.rest[j + 1] - guides.rest[j - 2],
              guides.rest[j + 2] - guides.rest[j - 1],
            ).length;
            expect(piece, closeTo(rest, 1e-3 * rest + 1e-5));
            final away = point(hair, place, g, k) - place.getTranslation();
            // Long hair near the poles may cut the ball a little.
            expect(away.length, greaterThan(guides.points == 1 ? .985 : .9));
          }
        }
      }
    }
  });

  test('the frame rate hardly changes how the hair moves', () {
    double at60(int rate) {
      final hair = GuideMotion(short)
        ..step(at(Matrix4.identity()), 1 / rate, motion);
      var sum = .0;
      for (var i = 1; i <= rate; i++) {
        final t = i / rate;
        final place = Matrix4.translationValues(.3 * math.sin(6 * t), 0, 0);
        hair.step(at(place), 1 / rate, motion);
        sum += largest(hair) / rate;
      }
      return sum;
    }

    expect(at60(30), closeTo(at60(120), .2 * at60(120)));
  });

  test('a model that jumps somewhere else does not drag its hair along', () {
    final hair = GuideMotion(short)
      ..step(at(Matrix4.identity()), frame, motion)
      ..step(at(Matrix4.translationValues(50, 0, 0)), frame, motion);
    expect(largest(hair), lessThan(1e-4));
  });

  test('wind bends hair its way and gusts change it', () {
    final wind = HairWind(Vector3(3, 0, 0));
    final hair = GuideMotion(short);
    final sums = <double>[];
    for (var i = 0; i < 240; i++) {
      hair.step(
        at(Matrix4.identity()),
        frame,
        motion,
        wind: wind,
        time: i * frame,
      );
      var sum = .0;
      for (var o = 0; o < hair.offsets.length; o += 4) {
        sum += hair.offsets[o];
      }
      if (i > 60) sums.add(sum);
    }
    expect(sums.reduce(math.min), greaterThan(0));
    expect(
      sums.reduce(math.max) - sums.reduce(math.min),
      greaterThan(.05 * sums.reduce(math.max)),
    );
  });

  test('long hair hangs down when its head tilts', () {
    final place = Matrix4.rotationZ(math.pi / 2);
    final hair = GuideMotion(long);
    for (var i = 0; i < 300; i++) {
      hair.step(at(place), frame, motion);
    }
    var drop = .0;
    for (var g = 0; g < long.count; g++) {
      final k = long.points;
      final o = (g * k + k - 1) * 4;
      drop += hair.offsets[o + 1] / long.count;
    }
    expect(drop, lessThan(-.05));
  });

  test('every hair follows guides whose shares add up to one', () {
    final hair = growHair(sphere(), Groom(strands: 3000, length: .1));
    expect(hair.guides.count, 300);
    expect(hair.fromRoot.length, 4 * hair.vertexCount);
    for (var v = 0; v < hair.vertexCount; v++) {
      var sum = .0;
      for (var i = 0; i < 3; i++) {
        final packed = hair.follows[4 * v + i];
        expect(packed.floor(), inInclusiveRange(0, 299));
        sum += (packed - packed.floor()) / .999;
      }
      expect(sum, closeTo(1, 1e-3));
      expect(hair.fromRoot[4 * v + 3], inInclusiveRange(0, 4));
    }
  });

  test('the way from the root can be rebuilt from normal and tangent', () {
    for (final groom in [
      Groom(strands: 500, length: .1),
      Groom(strands: 500, length: .1, loft: 1, clump: 0, comb: Vector3.zero()),
      Groom(strands: 500, length: .8, drape: .8, segments: 8),
    ]) {
      final hair = growHair(sphere(), groom);
      final v = hair.vertices, ring = 2 * groom.segments + 2;
      Vector3 read(Float32List from, int i) =>
          Vector3(from[i], from[i + 1], from[i + 2]);
      for (var i = 0; i < hair.vertexCount; i++) {
        final n = read(v, i * skinnedFloats + 3)..normalize();
        final t = read(v, i * skinnedFloats + 14)..normalize();
        var lean = t - n * t.dot(n);
        lean = lean.length > .0005 ? lean.normalized() : Vector3.zero();
        final c = read(hair.fromRoot, 4 * i);
        final way = n * c.x + lean * c.y + n.cross(lean) * c.z;
        final root = read(v, (i ~/ ring) * ring * skinnedFloats);
        expect(
          (read(v, i * skinnedFloats) - root - way).length,
          lessThan(.004),
        );
      }
    }
  });
}
