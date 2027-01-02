import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Color;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart';

import 'grass.dart';
import 'meadow.dart';

const backdrop = Color(0xffb9c4cc);
const backdropRgba = Rgba(0xb9 / 255, 0xc4 / 255, 0xcc / 255, 1);

/// The sun, the sky and the two kinds of ground.
final class Studio {
  Studio._(this.meadowGround);

  static Future<Studio> load(Scene scene) async {
    final sky = await rootBundle.load('assets/sky.hdr');
    final studio = Studio._(await loadMeadow());
    scene
      ..environment = await EnvironmentMap.fromEquirectImageBytes(
        bytes: Uint8List.sublistView(sky),
      )
      ..environmentIntensity = .75
      ..skybox = Skybox(EnvironmentSkySource())
      ..directionalLight = DirectionalLight(
        direction: -Vector3(.79, .92, .35),
        color: Vector3(1, .93, .8),
        intensity: 3.2,
        castsShadow: true,
        shadowMaxDistance: 9,
        shadowMapResolution: 2048,
      )
      ..add(studio.meadowGround)
      ..add(studio.floor);
    return studio;
  }

  final Node meadowGround;

  bool get grassy => _grassy;
  bool _grassy = true;
  set grassy(bool value) {
    _grassy = value;
    _grass.enabled = value;
  }

  Grass get _grass => meadowGround.getComponents<Grass>().first;

  /// Completes when the grass has grown.
  Future<void> get grown async {
    while (!_grass.isLoaded) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  final Node floor = Node(
    mesh: Mesh(
      PlaneGeometry(width: 30, depth: 30),
      PhysicallyBasedMaterial()
        ..baseColorFactor = Vector4(.42, .45, .42, 1)
        ..metallicFactor = 0
        ..roughnessFactor = 1,
    ),
  );

  void show({required bool grass}) {
    for (final paw in paws) {
      paw.radius = 0;
    }
    meadowGround.visible = grass;
    floor.visible = !grass;
  }
}
