import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:scene_groom/scene_groom.dart';
import 'package:vector_math/vector_math.dart';

import 'grass.dart';
import 'ground.dart';

/// The wind all animals share. Its speed is set by the controls.
final breeze = HairWind(Vector3(1.3, 0, .5), gusts: .9, size: 2.6);

/// The paws in the grass.
final paws = [for (var i = 0; i < 4; i++) HairTouch(Vector3.zero(), 0)];

/// Hills with grass and flowers, and a flat place in the middle.
Future<Node> loadMeadow() async {
  final grass = await loadGroom('assets/grass.groom');
  final palette = TerrainPalette(
    layers: [
      TerrainLayer(
        name: 'Meadow',
        albedoTexture: _ground(),
        tiling: 1 / _extent,
      ),
    ],
    autoshader: TerrainAutoshader(steepLayer: 0),
  );
  final data = TerrainData(regionSize: _extent / 2, resolution: 129);
  for (final x in [-1, 0]) {
    for (final z in [-1, 0]) {
      data.addRegion(TerrainRegionCoord(x, z));
    }
  }
  for (var j = -128; j <= 128; j++) {
    for (var i = -128; i <= 128; i++) {
      final x = i * data.sampleSpacing, z = j * data.sampleSpacing;
      data.setHeightSample(i, j, groundHeight(x, z));
    }
  }
  // Nobody sees the ground behind the hills.
  for (final (hole, radius) in [(true, 2 * _extent), (false, 19.0)]) {
    paintTerrainHole(
      data,
      brush: TerrainBrush(radius: radius, falloff: 1),
      hole: hole,
      x: 0,
      z: 0,
    );
  }
  return Node(name: 'meadow')
    ..addComponent(TerrainComponent(data: data, palette: palette))
    ..addComponent(Grass(grass, wind: breeze, touches: paws))
    ..add(_flowers());
}

/// The sides of the terrain in meters.
const _extent = 64.0;

/// Lush and dry patches. The blades take their color from it too.
Texture2D _ground() {
  const size = 512;
  final pixels = Uint8List(4 * size * size);
  int encode(double linear) =>
      (255 * math.pow(linear, 1 / 2.2)).round().clamp(0, 255);
  for (var j = 0; j < size; j++) {
    for (var i = 0; i < size; i++) {
      // The image repeats, so its corner is the middle of the meadow.
      final x = ((i + .5) / size + .5) % 1 * _extent - _extent / 2;
      final z = ((j + .5) / size + .5) % 1 * _extent - _extent / 2;
      final broad = groundPatches(.5 * x, .5 * z);
      final tuft = groundPatches(2.1 * x, 2.1 * z);
      final dry = (.65 * broad + .35 * tuft).clamp(0.0, 1.0);
      final k = 4 * (j * size + i);
      pixels
        ..[k] = encode(.04 + .15 * dry)
        ..[k + 1] = encode(.115 + .105 * dry)
        ..[k + 2] = encode(.014 + .016 * dry)
        ..[k + 3] = 255;
    }
  }
  return Texture2D.fromPixels(pixels, size, size);
}

/// Daisies between the blades. They bend in the same wind.
Node _flowers() {
  final random = math.Random(5);
  final petals = _bloom(petals: true), heart = _bloom(petals: false);
  final stem = Mesh(
    CylinderGeometry(topRadius: .0022, bottomRadius: .003, height: 1),
    PhysicallyBasedMaterial()
      ..baseColorFactor = Vector4(.08, .17, .03, 1)
      ..metallicFactor = 0
      ..roughnessFactor = .8,
  );
  final flowers = <_Flower>[];
  for (var i = 0; i < 130; i++) {
    final a = 2 * math.pi * random.nextDouble();
    final r = 1.5 + 7 * random.nextDouble() * random.nextDouble();
    final x = r * math.sin(a), z = r * math.cos(a);
    final size = .027 + .016 * random.nextDouble();
    final high = .15 + .07 * random.nextDouble();
    final plant = Node()
      ..addAll([
        Node(
          mesh: stem,
          localTransform: Matrix4.translationValues(0, high / 2, 0)
            ..scaleByDouble(1, high, 1, 1),
        ),
        Node(
          localTransform: Matrix4.translationValues(0, high, 0)
            ..rotateY(6 * random.nextDouble())
            ..rotateX(.15 + .45 * random.nextDouble())
            ..scaleByDouble(size, size, size, 1),
        )..addAll([Node(mesh: petals), Node(mesh: heart)]),
      ]);
    flowers.add(
      _Flower(
        plant,
        Vector3(x, groundHeight(x, z), z),
        1.1 + random.nextDouble(),
      ),
    );
  }
  return Node(name: 'flowers')
    ..addAll([for (final flower in flowers) flower.node])
    ..addComponent(_FlowerWind(flowers));
}

/// A plant that swings around its root.
final class _Flower {
  _Flower(this.node, this.root, this.pace);

  final Node node;
  final Vector3 root;

  /// How many times a second it swings.
  final double pace;
  double x = 0, z = 0, speedX = 0, speedZ = 0;
}

final class _FlowerWind extends Component {
  _FlowerWind(this.flowers);

  final List<_Flower> flowers;
  final _air = Vector3.zero();
  double _time = 0;

  @override
  void update(double deltaSeconds) {
    _time += deltaSeconds;
    final h = math.min(deltaSeconds, 1 / 30);
    for (final f in flowers) {
      breeze.at(f.root.x, f.root.y, f.root.z, _time, _air);
      final w = 2 * math.pi * f.pace, hold = .5 * w;
      f.speedX += h * (w * w * (.11 * _air.x - f.x) - hold * f.speedX);
      f.speedZ += h * (w * w * (.11 * _air.z - f.z) - hold * f.speedZ);
      f.x += h * f.speedX;
      f.z += h * f.speedZ;
      f.node.localTransform = Matrix4.translation(f.root)
        ..rotateZ(-f.x.clamp(-.9, .9))
        ..rotateX(f.z.clamp(-.9, .9));
    }
  }
}

/// The white petals or the yellow middle of a daisy, one unit wide.
Mesh _bloom({required bool petals}) {
  final positions = <double>[], indices = <int>[];
  void fan(Vector3 middle, int count, Vector3 Function(double angle) edge) {
    final first = positions.length ~/ 3;
    positions.addAll(middle.storage);
    for (var i = 0; i <= count; i++) {
      positions.addAll(edge(2 * math.pi * i / count).storage);
      if (i < count) indices.addAll([first, first + i + 1, first + i + 2]);
    }
  }

  if (petals) {
    for (var i = 0; i < 13; i++) {
      final turn = Matrix4.rotationY(2 * math.pi * i / 13);
      fan(
        turn.transformed3(Vector3(0, .1, .62)),
        10,
        (a) => turn.transformed3(
          Vector3(
            .17 * math.sin(a),
            .12 * (.6 + .4 * math.cos(a)),
            .6 + .4 * math.cos(a),
          ),
        ),
      );
    }
  } else {
    fan(
      Vector3(0, .24, 0),
      16,
      (a) => Vector3(.26 * math.sin(a), .1, .26 * math.cos(a)),
    );
  }
  return Mesh(
    MeshGeometry.fromArrays(
      positions: Float32List.fromList(positions),
      indices: indices,
    ),
    PhysicallyBasedMaterial()
      ..baseColorFactor = petals
          ? Vector4(.85, .85, .82, 1)
          : Vector4(.85, .42, .02, 1)
      ..metallicFactor = 0
      ..roughnessFactor = .8
      ..doubleSided = true,
  );
}
