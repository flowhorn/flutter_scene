// Where foliage grows and what each group draws. Uses stub geometry and
// materials, so it needs no GPU.
import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scene_3d/src/terrain/terrain_foliage.dart';
import 'package:scene_core/src/gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart';

class _StubGeometry extends Geometry {
  _StubGeometry() {
    setLocalBounds(
      Aabb3.minMax(Vector3(-1, 0, -1), Vector3(1, 1, 1)),
      Sphere.centerRadius(Vector3(0, .5, 0), 1.5),
    );
  }

  @override
  void bind(
    gpu.RenderPass pass,
    TransientWriter transientsBuffer,
    Matrix4 modelTransform,
    Matrix4 cameraTransform,
    Vector3 cameraPosition, {
    gpu.Shader? shaderOverride,
    double depthBias = 0.0,
  }) => throw UnsupportedError('Stub geometry is not renderable');
}

class _StubMaterial extends Material {
  @override
  void bind(
    gpu.RenderPass pass,
    TransientWriter transientsBuffer,
    Lighting lighting,
  ) => throw UnsupportedError('Stub material is not renderable');
}

/// A region of 64 by 64 that rises by [slope] along x.
TerrainData _ground({double slope = 0}) {
  final data = TerrainData(regionSize: 64, resolution: 65)
    ..addRegion(const TerrainRegionCoord(0, 0));
  for (var z = 0; z <= 64; z++) {
    for (var x = 0; x <= 64; x++) {
      data.setHeightSample(x, z, slope * x);
    }
  }
  return data;
}

TerrainFoliageRecipe _recipe({
  double density = 0.25,
  double cellSize = 8,
  bool tiled = false,
  double slopeAlignment = 0,
  MeshDrawSelection Function(MeshDrawContext, Aabb3?)? drawSelector,
}) => TerrainFoliageRecipe(
  geometry: _StubGeometry(),
  material: _StubMaterial(),
  density: density,
  minScale: 1,
  maxScale: 1,
  cullDistance: 100,
  cellSize: cellSize,
  tiled: tiled,
  slopeAlignment: slopeAlignment,
  drawSelector: drawSelector,
);

List<InstancedMesh> _grow(
  TerrainData data,
  TerrainFoliageRecipe recipe, {
  Node? parent,
}) {
  final root = parent ?? Node();
  TerrainFoliageManager(data, root, TerrainPalette())
    ..maxInstancesPerUpdate = 1 << 30
    ..update([recipe], Vector3(32, 0, 32));
  return [
    for (final cell in root.children)
      for (final part in cell.getComponents<InstancedMeshComponent>())
        part.instancedMesh,
  ];
}

List<Matrix4> _places(List<InstancedMesh> meshes) => [
  for (final mesh in meshes)
    for (var i = 0; i < mesh.instanceCount; i++) mesh.instanceTransformAt(i),
];

void main() {
  test('tiles cover the ground once, turned by quarters', () {
    final places = _places(_grow(_ground(), _recipe(tiled: true)));
    // Tiles of 2 by 2 on 64 by 64.
    expect(places, hasLength(32 * 32));
    final corners = <(int, int)>{};
    final turns = <int>{};
    for (final place in places) {
      final at = place.getTranslation();
      corners.add(((at.x - 1).round(), (at.z - 1).round()));
      expect((at.x - 1) / 2, closeTo(((at.x - 1) / 2).roundToDouble(), 1e-4));
      expect((at.z - 1) / 2, closeTo(((at.z - 1) / 2).roundToDouble(), 1e-4));
      final x = place.getColumn(0);
      final quarters = math.atan2(-x.z, x.x) / (math.pi / 2);
      expect(quarters, closeTo(quarters.roundToDouble(), 1e-4));
      turns.add(quarters.round() % 4);
    }
    expect(corners, hasLength(places.length));
    expect(turns, {0, 1, 2, 3});
  });

  test('instances lean with the ground as far as they are asked to', () {
    final data = _ground(slope: .5);
    Vector3 up(double amount) => _places(
      _grow(data, _recipe(tiled: true, slopeAlignment: amount)),
    )[40].getColumn(1).xyz;

    expect(up(0).distanceTo(Vector3(0, 1, 0)), lessThan(1e-4));
    expect(up(1).distanceTo(data.normalAt(31, 31)!), lessThan(1e-3));
    final full = math.acos(up(1).y), half = math.acos(up(.5).y);
    expect(half, closeTo(full / 2, 1e-3));
  });

  test('a group reports where it is in the world to its selector', () {
    final seen = <Aabb3>[];
    final parent = Node(localTransform: Matrix4.translationValues(100, 0, 0));
    final meshes = _grow(
      _ground(),
      _recipe(
        tiled: true,
        drawSelector: (context, bounds) {
          seen.add(bounds!);
          return const MeshDrawSelection(indexCount: 6);
        },
      ),
      parent: parent,
    );
    expect(meshes, hasLength(8 * 8));
    final context = MeshDrawContext(
      pass: MeshDrawPass.color,
      cameraPosition: Vector3.zero(),
      primaryView: true,
    );
    for (final mesh in meshes) {
      expect(mesh.drawSelector!(context).indexCount, 6);
    }
    for (final box in seen) {
      expect(box.max.x - box.min.x, closeTo(8, 1e-3));
      expect(box.min.x, greaterThanOrEqualTo(100 - 1e-3));
    }
  });

  test('small groups build together, large ones over several updates', () {
    int groups(double cellSize, double density) {
      final root = Node();
      TerrainFoliageManager(_ground(), root, TerrainPalette()).update([
        _recipe(cellSize: cellSize, density: density),
      ], Vector3(32, 0, 32));
      return root.children.length;
    }

    expect(groups(32, 1), 2);
    expect(groups(8, .25), greaterThan(100));
  });

  test('plants of a removed recipe go away', () {
    final first = _recipe(tiled: true), second = _recipe(tiled: true);
    final root = Node();
    final manager = TerrainFoliageManager(_ground(), root, TerrainPalette())
      ..maxInstancesPerUpdate = 1 << 30;
    Set<Geometry> drawn() => {
      for (final cell in root.children)
        for (final part in cell.getComponents<InstancedMeshComponent>())
          part.instancedMesh.geometry,
    };
    manager.update([first, second], Vector3(32, 0, 32));
    expect(drawn(), {first.geometry, second.geometry});
    manager.update([second], Vector3(32, 0, 32));
    expect(drawn(), {second.geometry});
    manager.update([], Vector3(32, 0, 32));
    expect(root.children, isEmpty);
  });

  test('a new cell size regrows everything once', () {
    final recipe = _recipe(tiled: true);
    final root = Node();
    final manager = TerrainFoliageManager(_ground(), root, TerrainPalette())
      ..maxInstancesPerUpdate = 1 << 30
      ..update([recipe], Vector3(32, 0, 32));
    recipe.cellSize = 16;
    manager.update([recipe], Vector3(32, 0, 32));
    final count = [
      for (final cell in root.children)
        for (final part in cell.getComponents<InstancedMeshComponent>())
          part.instancedMesh.instanceCount,
    ].fold(0, (a, b) => a + b);
    expect(count, 32 * 32);
  });
}
