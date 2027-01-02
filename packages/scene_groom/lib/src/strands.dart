import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'guides.dart';

/// Floats before the joints in Scene's vertex layout: position, normal, two
/// texture coordinates, color and tangent. Skinned vertices add four joint
/// indices and four weights.
const plainFloats = 18, skinnedFloats = 26;

/// Everything that took time to work out about a coat, a few numbers for each
/// strand. [Hair] turns it into a mesh.
final class Strands {
  Strands(
    this.count,
    this.segments, {
    required this.guides,
    required this.length,
    required this.width,
    required this.center,
    required this.size,
  }) : positions = Float32List(count * 3),
       normals = Float32List(count * 3),
       uvs = Float32List(count * 2),
       colors = Float32List(count * 4),
       widths = Float32List(count),
       joints = Float32List(guides.skinned ? count * 8 : 0),
       points = Float32List(count * segments * 3),
       directions = Float32List(count * (segments + 1) * 3),
       nearest = Uint16List(count * 3),
       shares = Float32List(count * 3);

  final int count, segments;
  final Guides guides;

  /// The length and root width in use, in the units of the mesh.
  final double length, width;

  /// The middle and the diagonal of the skin.
  final Vector3 center;
  final double size;

  /// The root on the skin, with its normal, texture coordinates and color.
  final Float32List positions, normals, uvs, colors;

  /// The width of each strand relative to [width].
  final Float32List widths;

  /// Four joints and four weights for each strand on a skinned mesh.
  final Float32List joints;

  /// The way from the root to the end of each segment.
  final Float32List points;

  /// The direction of the hair at the root and at the end of each segment.
  final Float32List directions;

  /// Three guides for each strand, and how much it follows each of them.
  final Uint16List nearest;
  final Float32List shares;
}

/// The mesh of a coat in Scene's vertex layout. Any leading run of strands is
/// an even sample of the coat, so drawing fewer of them thins it out.
///
/// Every vertex carries the normal of the skin, the direction of the hair as
/// its tangent with the side and the relative width of the ribbon as the fourth
/// value, the color coordinates of its root, and its position along the hair
/// and rank as the second ones.
final class Hair {
  factory Hair(Strands from) {
    final guides = from.guides, rings = from.segments;
    final lengths = Float64List(guides.count);
    for (var g = 0; g < guides.count; g++) {
      for (var k = 0; k < guides.points; k++) {
        final i = (g * (guides.points + 1) + k) * 3;
        final x = guides.rest[i + 3] - guides.rest[i];
        final y = guides.rest[i + 4] - guides.rest[i + 1];
        final z = guides.rest[i + 5] - guides.rest[i + 2];
        lengths[g] += math.sqrt(x * x + y * y + z * z);
      }
    }
    final n = guides.skinned ? skinnedFloats : plainFloats;
    final perStrand = 2 * rings + 2, perIndex = 6 * rings;
    final out = Float32List(from.count * perStrand * n);
    final indices = Uint32List(from.count * perIndex);
    final fromRoot = Float32List(from.count * perStrand * 4);
    final follows = Float32List(from.count * perStrand * 4);
    final normal = Vector3.zero(), direction = Vector3.zero();
    final way = Vector3.zero(), last = Vector3.zero();
    var o = 0, f = 0, k = 0;
    for (var s = 0; s < from.count; s++) {
      normal.setValues(
        from.normals[3 * s],
        from.normals[3 * s + 1],
        from.normals[3 * s + 2],
      );
      var length = .0, run = .0;
      for (var i = 3 * s; i < 3 * s + 3; i++) {
        length += from.shares[i] * lengths[from.nearest[i]];
      }
      length = math.max(length, 1e-12);
      last.setZero();
      for (var ring = 0; ring <= rings; ring++) {
        final d = 3 * (s * (rings + 1) + ring);
        direction.setValues(
          from.directions[d],
          from.directions[d + 1],
          from.directions[d + 2],
        );
        if (ring == 0) {
          way.setZero();
        } else {
          final p = 3 * (s * rings + ring - 1);
          way.setValues(from.points[p], from.points[p + 1], from.points[p + 2]);
        }
        run += way.distanceTo(last);
        last.setFrom(way);
        final away = _inFrame(way, normal, direction);
        for (var sign = -1; sign <= 1; sign += 2) {
          out
            ..[o] = from.positions[3 * s] + way.x
            ..[o + 1] = from.positions[3 * s + 1] + way.y
            ..[o + 2] = from.positions[3 * s + 2] + way.z
            ..[o + 3] = normal.x
            ..[o + 4] = normal.y
            ..[o + 5] = normal.z
            ..[o + 6] = from.uvs[2 * s]
            ..[o + 7] = from.uvs[2 * s + 1]
            ..[o + 8] = ring / rings
            ..[o + 9] = s / from.count
            ..[o + 14] = direction.x
            ..[o + 15] = direction.y
            ..[o + 16] = direction.z
            ..[o + 17] = sign * from.widths[s];
          for (var i = 0; i < 4; i++) {
            out[o + 10 + i] = from.colors[4 * s + i];
          }
          for (var i = plainFloats; i < n; i++) {
            out[o + i] = from.joints[8 * s + i - plainFloats];
          }
          fromRoot
            ..[f] = away.x
            ..[f + 1] = away.y
            ..[f + 2] = away.z
            ..[f + 3] = run / length;
          for (var i = 0; i < 3; i++) {
            follows[f + i] =
                from.nearest[3 * s + i] + .999 * from.shares[3 * s + i];
          }
          follows[f + 3] = length;
          o += n;
          f += 4;
        }
        if (ring == rings) break;
        final a = s * perStrand + 2 * ring;
        indices
          ..[k++] = a
          ..[k++] = a + 1
          ..[k++] = a + 2
          ..[k++] = a + 2
          ..[k++] = a + 1
          ..[k++] = a + 3;
      }
    }
    return Hair._(
      out,
      indices,
      fromRoot,
      follows,
      guides,
      from.count,
      perIndex,
      from.length,
      from.width,
      from.center,
      from.size,
    );
  }

  Hair._(
    this.vertices,
    this.indices,
    this.fromRoot,
    this.follows,
    this.guides,
    this.strands,
    this.indicesPerStrand,
    this.length,
    this.width,
    this.center,
    this.size,
  );

  final Float32List vertices;
  final Uint32List indices;

  /// Four values for each vertex. The way from its root, along the normal, the
  /// hair and across both, and the place on its guides, 1 at their tips.
  final Float32List fromRoot;

  /// Four values for each vertex. Three guides with their share as the
  /// fraction, and their length.
  final Float32List follows;
  final Guides guides;
  final int strands, indicesPerStrand;

  int get vertexCount => strands * (indicesPerStrand ~/ 3 + 2);

  /// The length and root width in use, in the units of the mesh.
  final double length, width;

  /// The middle and the diagonal of the skin.
  final Vector3 center;
  final double size;
}

/// A direction along the normal, along the hair and across both. The material
/// builds the same frame from the skinned vertex.
Vector3 _inFrame(Vector3 way, Vector3 normal, Vector3 hair) {
  final lean = hair - normal * hair.dot(normal);
  final up = way.dot(normal);
  if (lean.length < .002) return Vector3(up, 0, 0);
  lean.normalize();
  return Vector3(up, way.dot(lean), way.dot(normal.cross(lean)));
}
