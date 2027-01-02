import 'dart:math' as math;
import 'dart:typed_data';

import 'package:scene_groom/scene_groom.dart';
import 'package:scene_groom/src/growth.dart';
import 'package:scene_groom/src/strands.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A sphere with a texture layout and one joint for each half.
Skin sphere({bool skinned = true}) {
  const rows = 16, columns = 32;
  final stride = skinned ? skinnedFloats : plainFloats;
  final v = <double>[], ids = <int>[];
  for (var r = 0; r <= rows; r++) {
    for (var c = 0; c <= columns; c++) {
      final a = math.pi * r / rows, b = 2 * math.pi * c / columns;
      final n = [
        math.sin(a) * math.sin(b),
        math.cos(a),
        math.sin(a) * math.cos(b),
      ];
      v.addAll([...n, ...n, c / columns, r / rows, 0, 0]);
      v.addAll([1, 1, 1, 1, 1, 0, 0, 1]);
      if (skinned) v.addAll([n[1] > 0 ? 3 : 5, 0, 0, 0, 1, 0, 0, 0]);
      if (r < rows && c < columns) {
        final i = r * (columns + 1) + c, j = i + columns + 1;
        ids.addAll([i, j, i + 1, i + 1, j, j + 1]);
      }
    }
  }
  return Skin(Float32List.fromList(v), ids, stride: stride);
}

GroomMap map(int size, List<int> Function(double u, double v) color) =>
    GroomMap.fromPixels(
      Uint8List.fromList([
        for (var y = 0; y < size; y++)
          for (var x = 0; x < size; x++) ...[
            ...color((x + .5) / size, (y + .5) / size),
            255,
          ],
      ]),
      size,
      size,
    );

void main() {
  final skin = sphere();
  const n = skinnedFloats;
  Vector3 at(Hair hair, int vertex, [int offset = 0]) => Vector3(
    hair.vertices[vertex * n + offset],
    hair.vertices[vertex * n + offset + 1],
    hair.vertices[vertex * n + offset + 2],
  );

  test('hairs start on the skin and stay near it', () {
    final hair = growHair(skin, Groom(strands: 3000, length: .1));
    expect(hair.strands, 3000);
    for (var s = 0; s < hair.strands; s++) {
      final root = at(hair, s * 8), tip = at(hair, s * 8 + 7);
      expect(root.length, closeTo(1, .02));
      expect((tip - root).length, lessThan(.16));
      expect(tip.length, greaterThan(.98));
    }
  });

  test('every index stays inside its own hair', () {
    final hair = growHair(skin, Groom(strands: 500, segments: 2));
    for (final (i, index) in hair.indices.indexed) {
      expect(index ~/ 6, i ~/ hair.indicesPerStrand);
    }
  });

  test('the same settings grow the same coat', () {
    final a = growHair(skin, Groom(strands: 300));
    expect(growHair(skin, Groom(strands: 300)).vertices, a.vertices);
    expect(
      growHair(skin, Groom(strands: 300, seed: 2)).vertices,
      isNot(a.vertices),
    );
  });

  test('a part of the hairs still covers the whole skin', () {
    final hair = growHair(skin, Groom(strands: 4000));
    final counts = List<int>.filled(8, 0);
    for (var s = 0; s < 500; s++) {
      final p = at(hair, s * 8);
      counts[(p.x > 0 ? 1 : 0) + (p.y > 0 ? 2 : 0) + (p.z > 0 ? 4 : 0)]++;
    }
    for (final count in counts) {
      expect(count, closeTo(62.5, 12));
    }
  });

  test('the fur map sets length and bare skin', () {
    // The left half of the image is bare. The right half is short at the top.
    final styled = map(32, (u, v) => [v < .5 ? 64 : 255, u < .5 ? 0 : 255, 0]);
    final hair = growHair(
      skin,
      Groom(strands: 4000, length: .1, variation: 0, groomMap: styled),
    );
    expect(hair.strands, closeTo(2000, 150));
    var top = .0, bottom = .0;
    for (var s = 0; s < hair.strands; s++) {
      final root = at(hair, s * 8);
      final size = (at(hair, s * 8 + 7) - root).length;
      // The image repeats, so its left edge blends with the right one.
      final u = hair.vertices[s * 8 * n + 6];
      expect(u < .02 || u > .48, isTrue);
      if (root.y > .2) top = math.max(top, size);
      if (root.y < -.2) bottom = math.max(bottom, size);
    }
    expect(bottom / top, closeTo(4, .6));
  });

  test('a map without any hair is an error', () {
    final bare = map(4, (u, v) => [255, 0, 0]);
    expect(() => growHair(skin, Groom(groomMap: bare)), throwsArgumentError);
  });

  test('the comb map points along the image', () {
    Vector3 lean(List<int> color) {
      final hair = growHair(
        skin,
        Groom(
          strands: 2000,
          length: .05,
          variation: 0,
          clump: 0,
          combMap: map(4, (u, v) => color),
        ),
      );
      // Measured near the equator in front, where right in the image is +x.
      final sum = Vector3.zero();
      var count = 0;
      for (var s = 0; s < hair.strands; s++) {
        final root = at(hair, s * 8);
        if (root.z < .9) continue;
        sum.add((at(hair, s * 8 + 7) - root).normalized());
        count++;
      }
      return sum / count.toDouble();
    }

    expect(lean([255, 128, 0]).x, greaterThan(.5));
    expect(lean([0, 128, 0]).x, lessThan(-.5));
    expect(lean([128, 255, 0]).y, greaterThan(.5));
    expect(lean([128, 0, 0]).y, lessThan(-.5));
    final up = lean([128, 128, 0]);
    expect(up.x.abs() + up.y.abs(), lessThan(.1));
  });

  test('each hair follows the joints below its root', () {
    final hair = growHair(skin, Groom(strands: 1000));
    for (var s = 0; s < hair.strands; s++) {
      final first = s * 8 * n + plainFloats;
      final joints = hair.vertices.sublist(first, first + 8);
      expect(joints.skip(4).reduce((a, b) => a + b), closeTo(1, 1e-5));
      final y = at(hair, s * 8).y;
      if (y.abs() > .25) expect(joints[0], y > 0 ? 3 : 5);
      for (var k = 1; k < 8; k++) {
        final o = first + k * n;
        expect(hair.vertices.sublist(o, o + 8), joints);
      }
    }
  });

  test('a mesh without a skeleton gets hair too', () {
    final hair = growHair(sphere(skinned: false), Groom(strands: 100));
    expect(hair.vertices.length, 100 * 8 * plainFloats);
  });

  test('settings outside their range are refused', () {
    expect(() => Groom(loft: 1.2), throwsArgumentError);
    expect(() => Groom(length: 0), throwsArgumentError);
    expect(() => Groom(strands: 0), throwsRangeError);
    expect(() => GroomMap.decode(Uint8List(4)), throwsFormatException);
  });

  test('hairs keep an even distance', () {
    final hair = growHair(skin, Groom(strands: 2000));
    final spacing = math.sqrt(4 * math.pi / 2000);
    for (final part in [250, 2000]) {
      final wide = spacing * math.sqrt(2000 / part);
      final roots = [for (var s = 0; s < part; s++) at(hair, s * 8)];
      for (final root in roots) {
        final near = roots
            .where((other) => !identical(other, root))
            .map(root.distanceTo)
            .reduce(math.min);
        expect(near, inInclusiveRange(.45 * wide, 1.6 * wide));
      }
    }
  });
}
