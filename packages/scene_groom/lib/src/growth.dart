import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'groom.dart';
import 'guides.dart';
import 'strands.dart';

/// A skin to grow hair on, in Scene's interleaved vertex layout.
final class Skin {
  Skin(this.vertices, this.indices, {required this.stride, this.colorUv});

  /// Interleaves the attributes of a mesh.
  factory Skin.fromStreams({
    required int count,
    required Float32List positions,
    Float32List? normals,
    Float32List? texCoords,
    Float32List? texCoords1,
    Float32List? colors,
    Float32List? joints,
    Float32List? weights,
    List<int>? indices,
    ColorUv? colorUv,
  }) {
    final skinned = joints != null && weights != null;
    final stride = skinned ? skinnedFloats : plainFloats;
    final vertices = Float32List(count * stride);
    void copy(Float32List? from, int size, int offset, [double missing = 0]) {
      for (var i = 0; i < count; i++) {
        for (var j = 0; j < size; j++) {
          vertices[i * stride + offset + j] = from?[i * size + j] ?? missing;
        }
      }
    }

    copy(positions, 3, 0);
    copy(normals, 3, 3);
    copy(texCoords, 2, 6);
    copy(texCoords1, 2, 8);
    copy(colors, 4, 10, 1);
    if (skinned) {
      copy(joints, 4, 18);
      copy(weights, 4, 22);
    }
    return Skin(
      vertices,
      indices ?? [for (var i = 0; i < count; i++) i],
      stride: stride,
      colorUv: colorUv,
    );
  }

  /// A flat square in the middle of the ground, for hair that repeats.
  factory Skin.tile(double side) {
    final h = side / 2;
    return Skin.fromStreams(
      count: 4,
      positions: Float32List.fromList([-h, 0, -h, h, 0, -h, h, 0, h, -h, 0, h]),
      normals: Float32List.fromList([0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0]),
      indices: const [0, 2, 1, 0, 3, 2],
    );
  }

  final Float32List vertices;
  final List<int> indices;
  final int stride;

  /// Places the color texture if it does not use the first coordinates as is.
  final ColorUv? colorUv;
}

/// Turns both texture coordinates of a vertex into those of the color texture.
final class ColorUv {
  ColorUv(this.second, this.offset, this.scale, this.rotation);

  final bool second;
  final Vector2 offset, scale;
  final double rotation;

  Vector2 call(Vector2 uv0, Vector2 uv1) {
    final uv = second ? uv1 : uv0;
    final x = uv.x * scale.x, y = uv.y * scale.y;
    final c = math.cos(rotation), s = math.sin(rotation);
    return Vector2(offset.x + c * x + s * y, offset.y - s * x + c * y);
  }
}

/// Grows the coat and makes its mesh.
Hair growHair(Skin skin, Groom groom) => Hair(growStrands(skin, groom));

/// Grows the coat. The result depends only on the arguments.
Strands growStrands(Skin skin, Groom groom) {
  final v = skin.vertices, ids = skin.indices, n = skin.stride;
  Vector3 at(int vertex, int offset) => Vector3(
    v[vertex * n + offset],
    v[vertex * n + offset + 1],
    v[vertex * n + offset + 2],
  );

  final triangles = ids.length ~/ 3;
  final areas = Float64List(triangles);
  final low = Vector3.all(double.infinity), high = -low;
  var area = .0;
  for (var t = 0; t < triangles; t++) {
    final a = at(ids[3 * t], 0);
    final b = at(ids[3 * t + 1], 0), c = at(ids[3 * t + 2], 0);
    for (final p in [a, b, c]) {
      Vector3.min(low, p, low);
      Vector3.max(high, p, high);
    }
    final size = (b - a).cross(c - a).length / 2;
    areas[t] = area += size.isFinite ? size : 0;
  }
  if (area <= 0) throw ArgumentError('The mesh has no surface to grow hair on');
  final length = groom.length ?? .03 * (high - low).length;

  final random = math.Random(groom.seed);
  final map = groom.groomMap, comb = groom.combMap;
  // More places than needed, so that the evenly spaced ones can be picked.
  final count = 4 * groom.strands;
  final places = Float32List(6 * count), density = Float32List(count);
  final faces = Int32List(count), inside = Float32List(3 * count);
  var found = 0, wanted = .0;
  for (var i = 0; i < count; i++) {
    final t = _find(areas, random.nextDouble() * area);
    var s = random.nextDouble(), w = random.nextDouble();
    if (s + w > 1) (s, w) = (1 - s, 1 - w);
    final a = ids[3 * t] * n, b = ids[3 * t + 1] * n, c = ids[3 * t + 2] * n;
    double mix(int k) => (1 - s - w) * v[a + k] + s * v[b + k] + w * v[c + k];
    if (map != null) {
      final (long, dense, _) = map.sample(mix(6), mix(7));
      if (long < .02 || dense < .02) continue;
      density[found] = dense;
      wanted += dense / 4;
    } else {
      density[found] = 1;
      wanted += 1 / 4;
    }
    for (var k = 0; k < 6; k++) {
      places[6 * found + k] = mix(k);
    }
    faces[found] = t;
    inside
      ..[3 * found] = 1 - s - w
      ..[3 * found + 1] = s
      ..[3 * found + 2] = w;
    found++;
  }
  if (found == 0) throw ArgumentError('The groom map leaves all skin bare');
  final chosen = _spread(
    places,
    density,
    found,
    math.max(1, wanted.round()),
    math.sqrt(area / groom.strands),
  );

  final roots = <_Root>[];
  for (final place in chosen) {
    final t = faces[place];
    final weights = [for (var k = 0; k < 3; k++) inside[3 * place + k]];
    final corner = [ids[3 * t], ids[3 * t + 1], ids[3 * t + 2]];
    double mix(int offset) =>
        weights[0] * v[corner[0] * n + offset] +
        weights[1] * v[corner[1] * n + offset] +
        weights[2] * v[corner[2] * n + offset];
    Vector3 mix3(int offset) =>
        Vector3(mix(offset), mix(offset + 1), mix(offset + 2));

    final uv = Vector2(mix(6), mix(7));
    final (long, _, clump) = map?.sample(uv.x, uv.y) ?? (1.0, 1.0, 1.0);

    final edge1 = at(corner[1], 0) - at(corner[0], 0);
    final edge2 = at(corner[2], 0) - at(corner[0], 0);
    var normal = mix3(3);
    if (normal.length2 < 1e-12) normal = edge1.cross(edge2);
    if (normal.length2 < 1e-24) continue;
    normal.normalize();

    var flow = groom.comb.clone();
    if (comb != null) {
      final (r, g, _) = comb.sample(uv.x, uv.y);
      flow = _inImage(
        edge1,
        edge2,
        v[corner[1] * n + 6] - v[corner[0] * n + 6],
        v[corner[1] * n + 7] - v[corner[0] * n + 7],
        v[corner[2] * n + 6] - v[corner[0] * n + 6],
        v[corner[2] * n + 7] - v[corner[0] * n + 7],
        2 * r - 1,
        2 * g - 1,
      );
    }
    // Lay the direction onto the skin, but keep it short where it points into
    // or out of the surface. The hair stands up there instead of swirling.
    final strength = math.min(1.0, flow.length);
    if (flow.length2 > 1e-12) flow.normalize();
    flow = (flow - normal * flow.dot(normal)) * strength;
    final side = normal.cross(flow);
    if (side.length2 > 1e-12) side.normalize();
    final spread = groom.variation * (random.nextDouble() - .5);
    flow += side * (spread * 1.1);

    // No two hairs bend quite the same way.
    final own = length * long;
    final stray =
        Vector3(
          random.nextDouble() - .5,
          random.nextDouble() - .5,
          random.nextDouble() - .5,
        ) *
        (own * .5 * groom.variation);

    roots.add(
      _Root(
        mix3(0),
        normal,
        flow,
        skin.colorUv?.call(uv, Vector2(mix(8), mix(9))) ?? uv,
        [for (var i = 10; i < 14; i++) mix(i)],
        n == skinnedFloats ? _joints(v, n, corner, weights) : const [],
        own * (1 - groom.variation * random.nextDouble() * .7),
        clump * groom.clump,
        // Short hair is finer, so it does not turn into wide stubs.
        (2.5 * long).clamp(.35, 1).toDouble(),
      )..pull = stray,
    );
  }
  if (roots.isEmpty) throw ArgumentError('The mesh has no usable normals');

  // Hairs lie at an angle and overlap, so this covers the skin.
  final spacing = math.sqrt(area / groom.strands);
  final width = groom.width ?? math.min(1.9 * spacing, .4 * length);
  final surface = _Surface(skin, areas, area, random);
  if (groom.drape > 0) {
    for (final root in roots) {
      root.hang(groom, surface, .5 * spacing);
    }
  }
  final guides = _guide(roots, groom, surface, (high - low).length);
  // Tufts are about a third as wide as the hair is long.
  final tuft = (.33 * length).clamp(2.5 * spacing, 9 * spacing).toDouble();
  _gather(
    roots,
    1.5 * tuft,
    (area / (tuft * tuft) * roots.length / groom.strands).round(),
    groom.loft,
  );
  final nearGuides = _NearGuides(guides, area);
  final rings = groom.segments;
  final grown = Strands(
    roots.length,
    rings,
    guides: guides,
    length: length,
    width: width,
    center: (low + high) * .5,
    size: (high - low).length,
  );
  for (final (i, root) in roots.indexed) {
    grown
      ..positions.setAll(3 * i, root.position.storage)
      ..normals.setAll(3 * i, root.normal.storage)
      ..uvs.setAll(2 * i, root.uv.storage)
      ..colors.setAll(4 * i, root.color)
      ..widths[i] = root.width;
    if (guides.skinned) grown.joints.setAll(8 * i, root.joints);
    nearGuides.follow(root, grown, i);
    for (var ring = 0; ring <= rings; ring++) {
      final t = ring / rings;
      final d =
          root.point(t + .01, groom.loft) - root.point(t - .01, groom.loft)
            ..normalize();
      grown.directions.setAll(3 * (i * (rings + 1) + ring), d.storage);
      if (ring == 0) continue;
      final way = root.point(t, groom.loft) - root.position;
      grown.points.setAll(3 * (i * rings + ring - 1), way.storage);
    }
  }
  return grown;
}

final class _Root {
  _Root(
    this.position,
    this.normal,
    this.flow,
    this.uv,
    this.color,
    this.joints,
    this.length,
    this.clump,
    this.width,
  );

  final Vector3 position, normal, flow;
  final Vector2 uv;
  final List<double> color, joints;
  final double length, clump, width;

  /// How far the clump moves the tip.
  Vector3 pull = Vector3.zero();

  List<Vector3>? _path;

  /// The hair leaves the skin steeply and then bends over in its direction.
  Vector3 point(double t, double loft) {
    if (_path case final path?) {
      final x = t * (path.length - 1);
      final i = x.floor().clamp(0, path.length - 2);
      return path[i] + (path[i + 1] - path[i]) * (x - i) + pull * (t * t);
    }
    final up = length * (loft * t * (1.25 - .25 * t) + .12 * t * (1 - t));
    final along = length * (1 - .55 * loft) * t * (.45 + .55 * t);
    return position + normal * up + flow * along + pull * (t * t);
  }

  /// Lets the hair fall, and lays it on the skin it meets.
  void hang(Groom groom, _Surface surface, double clearance) {
    const steps = 12;
    final path = [position];
    final size = length / steps;
    for (var i = 1; i <= steps; i++) {
      final t = (i - .5) / steps;
      final way = point(t + .01, groom.loft) - point(t - .01, groom.loft)
        ..normalize();
      final fall = groom.drape * (1 - (1 - t) * (1 - t));
      way
        ..scale(1 - fall)
        ..y -= fall;
      if (way.length2 < 1e-12) way.setFrom(normal);
      way.normalize();
      var next = path.last + way * size;
      for (var pass = 0; pass < 2; pass++) {
        final near = surface.nearest(next, surface.reach);
        if (near < 0) break;
        final up = surface.normalAt(near);
        final gap = (next - surface.pointAt(near)).dot(up);
        if (gap >= clearance * math.min(1, 4 * t)) break;
        next += up * (clearance * math.min(1, 4 * t) - gap);
        next = path.last + (next - path.last).normalized() * size;
      }
      path.add(next);
    }
    _path = path;
  }
}

/// Points spread over the skin, to find the part of it that is near.
final class _Surface {
  _Surface(this.skin, Float64List areas, double area, math.Random random)
    : _cell = 3 * math.sqrt(area / _count) {
    final v = skin.vertices, ids = skin.indices, n = skin.stride;
    for (var i = 0; i < _count; i++) {
      final t = _find(areas, random.nextDouble() * area);
      var s = random.nextDouble(), w = random.nextDouble();
      if (s + w > 1) (s, w) = (1 - s, 1 - w);
      _faces[i] = t;
      _inside
        ..[3 * i] = 1 - s - w
        ..[3 * i + 1] = s
        ..[3 * i + 2] = w;
      for (var k = 0; k < 6; k++) {
        for (var c = 0; c < 3; c++) {
          _places[6 * i + k] += _inside[3 * i + c] * v[ids[3 * t + c] * n + k];
        }
      }
      final slot = _slot(
        (_places[6 * i] / _cell).floor(),
        (_places[6 * i + 1] / _cell).floor(),
        (_places[6 * i + 2] / _cell).floor(),
      );
      _next[i] = _heads[slot];
      _heads[slot] = i;
    }
  }

  static const _count = 8000;
  final Skin skin;
  final double _cell;
  final _places = Float32List(6 * _count), _inside = Float32List(3 * _count);
  final _faces = Int32List(_count);
  final _heads = Int32List(1 << 14)..fillRange(0, 1 << 14, -1);
  final _next = Int32List(_count);

  static int _slot(int x, int y, int z) =>
      ((x * 73856093) ^ (y * 19349663) ^ (z * 83492791)) & ((1 << 14) - 1);

  /// How far hair that touches the skin looks for it.
  double get reach => 2 * _cell;

  Vector3 pointAt(int i) =>
      Vector3(_places[6 * i], _places[6 * i + 1], _places[6 * i + 2]);
  Vector3 normalAt(int i) =>
      Vector3(_places[6 * i + 3], _places[6 * i + 4], _places[6 * i + 5])
        ..normalize();

  List<double> jointsAt(int i) {
    final t = 3 * _faces[i];
    return _joints(
      skin.vertices,
      skin.stride,
      [for (var c = 0; c < 3; c++) skin.indices[t + c]],
      [for (var c = 0; c < 3; c++) _inside[3 * i + c]],
    );
  }

  /// The nearest point within [far], or -1.
  int nearest(Vector3 p, double far) {
    final px = p.x, py = p.y, pz = p.z;
    final x = (px / _cell).floor();
    final y = (py / _cell).floor();
    final z = (pz / _cell).floor();
    var best = far * far, found = -1;
    for (var ring = 0; ring <= 8 && (ring - 1) * _cell < far; ring++) {
      for (var i = -ring; i <= ring; i++) {
        for (var j = -ring; j <= ring; j++) {
          final inside = i.abs() < ring && j.abs() < ring;
          for (var k = -ring; k <= ring; k += inside ? 2 * ring : 1) {
            var q = _heads[_slot(x + i, y + j, z + k)];
            for (; q >= 0; q = _next[q]) {
              final dx = _places[6 * q] - px;
              final dy = _places[6 * q + 1] - py;
              final dz = _places[6 * q + 2] - pz;
              final d = dx * dx + dy * dy + dz * dz;
              if (d < best) {
                best = d;
                found = q;
              }
            }
          }
        }
      }
      if (found >= 0 && best <= ring * _cell * ring * _cell) break;
    }
    return found;
  }
}

/// Takes the first hairs as guides. They are spread evenly over the skin.
Guides _guide(List<_Root> roots, Groom groom, _Surface surface, double size) {
  final skinned = surface.skin.stride == skinnedFloats;
  final guides = Guides(
    math.min(groom.guides, roots.length),
    groom.joints,
    skinned: skinned,
    drape: groom.drape,
    size: size,
  );
  for (var g = 0; g < guides.count; g++) {
    final root = roots[g];
    if (skinned) guides.joints.setAll(8 * g, root.joints);
    for (var k = 0; k <= guides.points; k++) {
      final p = root.point(k / guides.points, groom.loft);
      guides.rest.setAll((g * (guides.points + 1) + k) * 3, p.storage);
      if (k == 0) continue;
      final c = g * guides.points + k - 1;
      final near = surface.nearest(p, 2 * root.length);
      guides.contacts
        ..setAll(
          6 * c,
          (near < 0 ? root.position : surface.pointAt(near)).storage,
        )
        ..setAll(
          6 * c + 3,
          (near < 0 ? root.normal : surface.normalAt(near)).storage,
        );
      if (!skinned) continue;
      guides.contactJoints.setAll(
        8 * c,
        near < 0 ? root.joints : surface.jointsAt(near),
      );
    }
  }
  return guides;
}

double _distance2(Float32List a, int i, Float32List b, int j) {
  final x = a[i] - b[j], y = a[i + 1] - b[j + 1], z = a[i + 2] - b[j + 2];
  return x * x + y * y + z * z;
}

/// Finds the guides around a hair.
final class _NearGuides {
  _NearGuides(this.guides, double area)
    : _cell = 1.5 * math.sqrt(area / guides.count) {
    for (var g = 0; g < guides.count; g++) {
      final i = g * _stride;
      final slot = _slot(
        (guides.rest[i] / _cell).floor(),
        (guides.rest[i + 1] / _cell).floor(),
        (guides.rest[i + 2] / _cell).floor(),
      );
      _next[g] = _heads[slot];
      _heads[slot] = g;
    }
  }

  final Guides guides;
  final double _cell;
  late final int _stride = 3 * (guides.points + 1);
  final _heads = Int32List(1 << 13)..fillRange(0, 1 << 13, -1);
  late final _next = Int32List(guides.count);

  /// The hair that last looked at each guide, because cells can share a slot.
  late final _seen = Int32List(guides.count);
  int _hair = 0;
  final _near = Int32List(4), _far = Float64List(4);

  static int _slot(int x, int y, int z) =>
      ((x * 73856093) ^ (y * 19349663) ^ (z * 83492791)) & ((1 << 13) - 1);

  void _look(int g, _Root root, Float32List at) {
    if (_seen[g] == _hair) return;
    _seen[g] = _hair;
    var d = _distance2(guides.rest, g * _stride, at, 0);
    if (d > _far[3]) return;
    // Hair on the other side of an ear moves on its own.
    final facing = guides.contacts;
    final c = 6 * g * guides.points + 3;
    final dot =
        facing[c] * root.normal.x +
        facing[c + 1] * root.normal.y +
        facing[c + 2] * root.normal.z;
    if (dot < .2) d *= 16;
    // Of two that are equally far the first one counts.
    bool before(int i) => _far[i] < d || _far[i] == d && _near[i] < g;
    if (before(3)) return;
    var i = 3;
    for (; i > 0 && !before(i - 1); i--) {
      _far[i] = _far[i - 1];
      _near[i] = _near[i - 1];
    }
    _far[i] = d;
    _near[i] = g;
  }

  /// Notes the three guides around a hair with their shares.
  void follow(_Root root, Strands grown, int strand) {
    final at = root.position.storage;
    final near = _near..fillRange(0, 4, 0);
    final far = _far..fillRange(0, 4, double.infinity);
    _hair++;
    final x = (at[0] / _cell).floor();
    final y = (at[1] / _cell).floor();
    final z = (at[2] / _cell).floor();
    // Everything within ring cells has been seen once a ring is done.
    var ring = 0;
    for (; ring <= 4; ring++) {
      for (var i = -ring; i <= ring; i++) {
        for (var j = -ring; j <= ring; j++) {
          final inside = i.abs() < ring && j.abs() < ring;
          for (var k = -ring; k <= ring; k += inside ? 2 * ring : 1) {
            var g = _heads[_slot(x + i, y + j, z + k)];
            for (; g >= 0; g = _next[g]) {
              _look(g, root, at);
            }
          }
        }
      }
      if (far[3] < ring * _cell * ring * _cell) break;
    }
    if (ring > 4) {
      for (var g = 0; g < guides.count; g++) {
        _look(g, root, at);
      }
    }
    final soft = .1 * far[0] + 1e-12;
    // A guide fades out before the next nearest one replaces it.
    final least = 1 / (far[3] + soft);
    final shares = [
      for (var i = 0; i < 3; i++) math.max(1 / (far[i] + soft) - least, .0),
    ];
    var sum = shares[0] + shares[1] + shares[2];
    if (!(sum > 0)) {
      shares[0] = sum = 1;
    }
    for (var i = 0; i < 3; i++) {
      grown
        ..nearest[3 * strand + i] = near[i]
        ..shares[3 * strand + i] = shares[i] / sum;
    }
  }
}

/// Draws the tips towards the nearest of the first [count] hairs.
void _gather(List<_Root> roots, double size, int count, double loft) {
  if (roots.every((root) => root.clump == 0)) return;
  (int, int, int) cell(Vector3 p) =>
      ((p.x / size).floor(), (p.y / size).floor(), (p.z / size).floor());
  final leaders = <(int, int, int), List<_Root>>{};
  for (final root in roots.take(math.max(1, count))) {
    (leaders[cell(root.position)] ??= []).add(root);
  }
  for (final root in roots) {
    final (x, y, z) = cell(root.position);
    _Root? nearest;
    var best = size * size;
    for (var i = 0; i < 27; i++) {
      final key = (x + i % 3 - 1, y + i ~/ 3 % 3 - 1, z + i ~/ 9 - 1);
      for (final leader in leaders[key] ?? const <_Root>[]) {
        final distance = leader.position.distanceToSquared(root.position);
        // Hair on the other side of an ear or a fold does not belong here.
        if (distance < best && leader.normal.dot(root.normal) > .5) {
          best = distance;
          nearest = leader;
        }
      }
    }
    if (nearest == null || identical(nearest, root)) continue;
    final gap = nearest.point(1, loft) - root.point(1, loft);
    final reach = math.min(1.0, .7 * root.length / math.max(gap.length, 1e-9));
    root.pull += gap * (root.clump * reach);
  }
}

/// The direction on a triangle that points [right] and [up] in its texture.
Vector3 _inImage(
  Vector3 edge1,
  Vector3 edge2,
  double u1,
  double v1,
  double u2,
  double v2,
  double right,
  double up,
) {
  final det = u1 * v2 - u2 * v1;
  final size = math.min(1.0, math.sqrt(right * right + up * up));
  if (det.abs() < 1e-14 || size < .02) return Vector3.zero();
  final du = (edge1 * v2 - edge2 * v1) / det;
  final dv = (edge2 * u1 - edge1 * u2) / det;
  if (du.length2 < 1e-24 || dv.length2 < 1e-24) return Vector3.zero();
  // Texture coordinates grow downwards.
  final flow = du.normalized() * right - dv.normalized() * up;
  if (flow.length2 < 1e-12) return Vector3.zero();
  return flow.normalized() * size;
}

/// The four strongest joints of a point on a triangle.
List<double> _joints(
  Float32List v,
  int stride,
  List<int> corner,
  List<double> weights,
) {
  final sums = <double, double>{};
  for (var c = 0; c < 3; c++) {
    final base = corner[c] * stride + plainFloats;
    for (var j = 0; j < 4; j++) {
      final weight = weights[c] * v[base + 4 + j];
      if (weight > 0) {
        sums.update(v[base + j], (w) => w + weight, ifAbsent: () => weight);
      }
    }
  }
  final top = sums.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final kept = top.take(4).toList();
  final total = kept.fold(.0, (sum, entry) => sum + entry.value);
  return [
    for (var i = 0; i < 4; i++) i < kept.length ? kept[i].key : 0,
    for (var i = 0; i < 4; i++) i < kept.length ? kept[i].value / total : 0,
  ];
}

/// Picks [target] of the first [count] places in an order where every leading
/// run is spread evenly. Each pass fills the gaps the wider one before left.
List<int> _spread(
  Float32List places,
  Float32List density,
  int count,
  int target,
  double spacing,
) {
  var slots = 1 << 12;
  while (slots < 2 * target) {
    slots *= 2;
  }
  final chosen = <int>[];
  final taken = Uint8List(count), next = Int32List(count);
  final heads = Int32List(slots);
  // How near a chosen hair is, squared. It rules a place out until the gap
  // gets smaller than that, without looking around again.
  final blocked = Float64List(count)..fillRange(0, count, double.infinity);
  int slot(int x, int y, int z) =>
      ((x * 73856093) ^ (y * 19349663) ^ (z * 83492791)) & (slots - 1);
  // The widest spacing leaves about a hundred hairs.
  var gap = spacing * math.sqrt(math.max(1, target / 100));
  for (; chosen.length < target; gap *= .8) {
    final last = gap < .35 * spacing;
    heads.fillRange(0, slots, -1);
    int cell(int place, int axis) => (places[6 * place + axis] / gap).floor();
    void add(int place) {
      final s = slot(cell(place, 0), cell(place, 1), cell(place, 2));
      next[place] = heads[s];
      heads[s] = place;
    }

    bool free(int place) {
      final own = gap / math.sqrt(math.max(density[place], .1));
      if (blocked[place] < own * own) return false;
      final reach = (own / gap).ceil();
      final x = cell(place, 0), y = cell(place, 1), z = cell(place, 2);
      final p = 6 * place;
      for (var i = x - reach; i <= x + reach; i++) {
        for (var j = y - reach; j <= y + reach; j++) {
          for (var k = z - reach; k <= z + reach; k++) {
            for (var q = heads[slot(i, j, k)]; q >= 0; q = next[q]) {
              final o = 6 * q;
              final dx = places[o] - places[p];
              final dy = places[o + 1] - places[p + 1];
              final dz = places[o + 2] - places[p + 2];
              final away = dx * dx + dy * dy + dz * dz;
              if (away >= own * own) continue;
              // The other side of an ear has its own hair.
              if (places[o + 3] * places[p + 3] +
                      places[o + 4] * places[p + 4] +
                      places[o + 5] * places[p + 5] >
                  0) {
                blocked[place] = away;
                return false;
              }
            }
          }
        }
      }
      return true;
    }

    chosen.forEach(add);
    for (var i = 0; i < count && chosen.length < target; i++) {
      if (taken[i] != 0 || !(last || free(i))) continue;
      taken[i] = 1;
      chosen.add(i);
      add(i);
    }
    if (last) break;
  }
  return chosen;
}

int _find(Float64List sums, double value) {
  var low = 0, high = sums.length - 1;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (sums[middle] > value) {
      high = middle;
    } else {
      low = middle + 1;
    }
  }
  return low;
}
