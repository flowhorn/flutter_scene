/// Automatic terrain foliage, the ship-the-function tier.
///
/// Carpet vegetation is a pure function of the terrain data, never stored.
/// Each recipe declares what grows where (a palette layer, density, slope
/// limits); scatter cells around the camera generate instances
/// deterministically from a per-cell hash and materialize as instanced
/// draws, with a guard band so boundary cells never thrash as the camera
/// oscillates, and a per-frame build cap so cell churn cannot hitch a frame.
/// Edits regrow the cells they touch, and nothing about any of it is
/// serialized.
library;

import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

import 'package:scene_3d/src/components/instanced_mesh_component.dart';
import 'package:scene_3d/src/geometry/geometry.dart';
import 'package:scene_3d/src/instanced_mesh.dart';
import 'package:scene_3d/src/material/material.dart';
import 'package:scene_3d/src/mesh_draw.dart';
import 'package:scene_3d/src/node.dart';
import 'package:scene_3d/src/terrain/terrain_control.dart';
import 'package:scene_3d/src/terrain/terrain_data.dart';
import 'package:scene_3d/src/terrain/terrain_palette.dart';

/// What one foliage species grows on and how densely.
/// {@category Terrain}
class TerrainFoliageRecipe {
  /// Creates a recipe instancing [geometry] shaded by [material].
  TerrainFoliageRecipe({
    required this.geometry,
    required this.material,
    this.layer = 0,
    this.density = 0.3,
    this.maxSlopeDegrees = 35.0,
    this.minScale = 0.8,
    this.maxScale = 1.2,
    this.cullDistance = 64.0,
    this.cellSize = 32.0,
    this.tiled = false,
    this.slopeAlignment = 0.0,
    this.drawSelector,
    this.seed = 0,
  }) : assert(cellSize > 0),
       assert(slopeAlignment >= 0 && slopeAlignment <= 1);

  /// The geometry drawn once per instance.
  final Geometry geometry;

  /// The material the instances draw with.
  final Material material;

  /// The palette layer this species grows on; its painted weight scales
  /// the local density, so painting the ground re-grows it.
  int layer;

  /// Instances per square world unit at full layer weight.
  double density;

  /// Ground steeper than this grows nothing.
  double maxSlopeDegrees;

  /// The smallest random uniform scale.
  double minScale;

  /// The largest random uniform scale.
  double maxScale;

  /// How far from the camera cells materialize.
  double cullDistance;

  /// World size of the square groups the instances are drawn and culled in.
  /// Smaller ones follow the view and [drawSelector] more closely, for more
  /// draws. A group holds at most 1024 instances.
  double cellSize;

  /// Whether instances sit on a grid, each turned by a random number of
  /// quarters, instead of at random places. Square geometry with an area of
  /// `1 / density` then covers the ground without gaps, for a lawn of repeated
  /// tiles. [cellSize] should be a multiple of the side of a tile.
  bool tiled;

  /// How far instances lean with the ground, from 0 for upright trees to 1 for
  /// patches that lie flat on a slope.
  double slopeAlignment;

  /// Picks the part of the geometry each group draws, for level of detail. It
  /// gets the bounds of the group in world space, or null while they are
  /// unknown. See [MeshDrawSelector].
  MeshDrawSelection Function(MeshDrawContext context, Aabb3? bounds)?
  drawSelector;

  /// Varies placement between recipes sharing a layer.
  int seed;
}

class _CellKey {
  const _CellKey(this.recipe, this.x, this.z);
  final int recipe;
  final int x;
  final int z;

  @override
  bool operator ==(Object other) =>
      other is _CellKey &&
      other.recipe == recipe &&
      other.x == x &&
      other.z == z;

  @override
  int get hashCode => Object.hash(recipe, x, z);
}

class _FoliageCell {
  _FoliageCell(this.node, this.recipe) : size = recipe.cellSize;
  final Node node;

  /// What it grew from. The recipe at its place in the list can change.
  final TerrainFoliageRecipe recipe;
  final double size;

  /// Whether the ground changed since this grew. It stays up until its
  /// replacement is built, so a stroke does not blink the plants under it.
  bool stale = false;
}

/// A tiny 32-bit-safe deterministic generator, so a cell scatters the same
/// way on every platform (dart2js has no int64).
class _CellRandom {
  _CellRandom(int seed) : _state = (seed ^ 0x9e3779b9) & 0xffffffff {
    if (_state == 0) _state = 1;
    next();
    next();
  }

  int _state;

  int next() {
    var x = _state;
    x = (x ^ (x << 13)) & 0xffffffff;
    x = (x ^ (x >> 17)) & 0xffffffff;
    x = (x ^ (x << 5)) & 0xffffffff;
    return _state = x;
  }

  double nextDouble() => next() / 0xffffffff;
}

int _hashCell(int x, int z, int seed) {
  var h = seed & 0xffffffff;
  h = (h ^ (x * 0x27d4eb2d)) & 0xffffffff;
  h = (h ^ (z * 0x165667b1)) & 0xffffffff;
  h = (h ^ (h >> 15)) & 0xffffffff;
  return h;
}

/// Manages the scatter cells for one terrain's recipes.
///
/// Owned by the terrain component; not public API.
class TerrainFoliageManager {
  /// Creates a manager scattering over [data] under [parent].
  TerrainFoliageManager(this.data, this.parent, this.palette);

  /// The terrain samples foliage grows from.
  final TerrainData data;

  /// The node foliage cell nodes hang under.
  final Node parent;

  /// The palette, for the autoshader rule painted ground defers to.
  final TerrainPalette palette;

  /// Instances placed per update before the rest waits for the next one, so a
  /// fast camera cannot hitch a frame. Groups of few instances build together.
  int maxInstancesPerUpdate = 2048;

  /// The hard per-cell instance cap, a safety valve against extreme
  /// densities.
  int maxInstancesPerCell = 1024;

  final Map<_CellKey, _FoliageCell> _cells = {};

  /// Rebuilds residency around terrain-local [camera] for [recipes].
  void update(List<TerrainFoliageRecipe> recipes, Vector3 camera) {
    // Discard cells for removed recipes or beyond the discard band.
    final discard = <_CellKey>[];
    for (final entry in _cells.entries) {
      final key = entry.key;
      if (key.recipe >= recipes.length) {
        discard.add(key);
        continue;
      }
      final recipe = recipes[key.recipe];
      final cellSize = recipe.cellSize;
      final centerX = (key.x + 0.5) * cellSize;
      final centerZ = (key.z + 0.5) * cellSize;
      final dx = centerX - camera.x;
      final dz = centerZ - camera.z;
      // Build out to 1.3x the cull distance, discard beyond 1.4x, so a cell
      // on the boundary never thrashes between the two as the camera sways.
      final discardRadius = recipe.cullDistance * 1.4 + cellSize * 0.7071;
      if (!identical(entry.value.recipe, recipe) ||
          entry.value.size != cellSize ||
          dx * dx + dz * dz > discardRadius * discardRadius) {
        discard.add(key);
      }
    }
    for (final key in discard) {
      _dropCell(key);
    }

    // Grow missing and stale cells inside the guard band.
    var placed = 0;
    for (var index = 0; index < recipes.length; index++) {
      final recipe = recipes[index];
      final cellSize = recipe.cellSize;
      final buildRadius = recipe.cullDistance * 1.3;
      final minX = ((camera.x - buildRadius) / cellSize).floor();
      final maxX = ((camera.x + buildRadius) / cellSize).floor();
      final minZ = ((camera.z - buildRadius) / cellSize).floor();
      final maxZ = ((camera.z + buildRadius) / cellSize).floor();
      for (var cz = minZ; cz <= maxZ && placed < maxInstancesPerUpdate; cz++) {
        for (
          var cx = minX;
          cx <= maxX && placed < maxInstancesPerUpdate;
          cx++
        ) {
          final key = _CellKey(index, cx, cz);
          final cell = _cells[key];
          if (cell != null && !cell.stale) continue;
          final centerX = (cx + 0.5) * cellSize;
          final centerZ = (cz + 0.5) * cellSize;
          final dx = centerX - camera.x;
          final dz = centerZ - camera.z;
          if (dx * dx + dz * dz > buildRadius * buildRadius) continue;
          // An empty group costs a little too.
          placed += math.max(_buildCell(key, recipe), 16);
        }
      }
    }
  }

  /// Regrows the cells over [rect], in samples, of the region at [coord].
  void invalidate(TerrainRegionCoord coord, TerrainRect rect) {
    // Slopes read one sample past the edit.
    final spacing = data.sampleSpacing;
    final originX = coord.x * data.regionSize;
    final originZ = coord.z * data.regionSize;
    final minX = originX + (rect.minX - 1) * spacing;
    final maxX = originX + (rect.maxX + 1) * spacing;
    final minZ = originZ + (rect.minZ - 1) * spacing;
    final maxZ = originZ + (rect.maxZ + 1) * spacing;
    _cells.forEach((key, cell) {
      final cellSize = cell.size;
      if (key.x * cellSize < maxX &&
          (key.x + 1) * cellSize > minX &&
          key.z * cellSize < maxZ &&
          (key.z + 1) * cellSize > minZ) {
        cell.stale = true;
      }
    });
  }

  /// Drops every cell.
  void clear() {
    for (final key in List.of(_cells.keys)) {
      _dropCell(key);
    }
  }

  void _dropCell(_CellKey key) {
    final cell = _cells.remove(key);
    if (cell != null) parent.remove(cell.node);
  }

  /// Grows one group and returns how many places it tried.
  int _buildCell(_CellKey key, TerrainFoliageRecipe recipe) {
    final random = _CellRandom(_hashCell(key.x, key.z, recipe.seed));
    final cellSize = recipe.cellSize;
    final wanted = recipe.density * cellSize * cellSize;
    final side = math.min(
      math.sqrt(wanted).round(),
      math.sqrt(maxInstancesPerCell).floor(),
    );
    final attempts = recipe.tiled
        ? side * side
        : wanted.round().clamp(0, maxInstancesPerCell);
    final mesh = InstancedMesh(
      geometry: recipe.geometry,
      material: recipe.material,
    );
    final slopeLimit = math.cos(recipe.maxSlopeDegrees * math.pi / 180.0);
    final spacing = data.sampleSpacing;
    var placed = 0;
    for (var i = 0; i < attempts; i++) {
      final u = random.nextDouble(), v = random.nextDouble();
      final keep = random.nextDouble();
      final turn = random.nextDouble();
      final double x, z, yaw;
      if (recipe.tiled) {
        x = (key.x + (i % side + 0.5) / side) * cellSize;
        z = (key.z + (i ~/ side + 0.5) / side) * cellSize;
        yaw = (turn * 4).floor() * math.pi / 2;
      } else {
        x = (key.x + u) * cellSize;
        z = (key.z + v) * cellSize;
        yaw = turn * 2 * math.pi;
      }
      final scale =
          recipe.minScale +
          random.nextDouble() * (recipe.maxScale - recipe.minScale);
      final gx = (x / spacing).round();
      final gz = (z / spacing).round();
      final control = data.controlAtSample(gx, gz);
      if (control == null || controlHole(control)) continue;
      final normal = data.normalAt(x, z);
      if (normal == null || normal.y < slopeLimit) continue;
      final weight = _effectiveLayerWeight(control, normal.y, recipe.layer);
      if (weight <= 0 || keep > weight / 255.0) continue;
      final height = data.heightAt(x, z);
      if (height == null) continue;
      mesh.addInstance(
        Matrix4.compose(
          Vector3(x, height, z),
          _lean(normal, recipe.slopeAlignment) *
              Quaternion.axisAngle(Vector3(0, 1, 0), yaw),
          Vector3.all(scale),
        ),
      );
      placed++;
    }
    final selector = recipe.drawSelector;
    if (selector != null && placed > 0) {
      mesh.drawSelector = (context) =>
          selector(context, _worldBounds(mesh, parent));
    }
    final node = Node(name: 'foliage_${key.recipe}_${key.x}_${key.z}')
      ..isGenerated = true;
    if (placed > 0) node.addComponent(InstancedMeshComponent(mesh));
    _dropCell(key);
    parent.add(node);
    _cells[key] = _FoliageCell(node, recipe);
    return attempts;
  }

  /// Turns up towards [normal], by [amount] of the way.
  static Quaternion _lean(Vector3 normal, double amount) {
    if (amount == 0) return Quaternion.identity();
    final angle = math.acos(normal.y.clamp(-1.0, 1.0));
    // Level ground has no direction to lean in.
    if (angle < 1e-4) return Quaternion.identity();
    final axis = Vector3(normal.z, 0, -normal.x)..normalize();
    return Quaternion.axisAngle(axis, angle * amount);
  }

  static Aabb3? _worldBounds(InstancedMesh mesh, Node parent) {
    final bounds = mesh.aggregateBounds;
    return bounds == null
        ? null
        : (Aabb3.copy(bounds)..transform(parent.globalTransform));
  }

  /// The weight of [layer] at a control texel, honoring the autoshader the
  /// same way the surface shader does, so grass follows what actually
  /// renders.
  int _effectiveLayerWeight(int control, double slopeCos, int layer) {
    if (!controlAutoshader(control)) {
      return controlLayerWeight(control, layer);
    }
    final rule = palette.autoshader;
    final steepWeight = (rule.steepness(slopeCos) * 255).round();
    var weight = 0;
    if (layer == rule.steepLayer) weight += steepWeight;
    if (layer == rule.flatLayer) weight += 255 - steepWeight;
    return weight;
  }
}
