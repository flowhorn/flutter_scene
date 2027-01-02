import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart';

/// Keeps the animal sharp and softens the hills behind it.
void focus(Scene scene, PerspectiveCamera camera) {
  final distance = camera.position.distanceTo(camera.target);
  scene.depthOfField
    ..enabled = true
    ..focusDistance = distance
    ..focusRange = 1.1
    ..backgroundOnly = true
    ..fStop = 1.6
    ..focalLength = .05;
}

/// A camera at an angle around a point, by default the middle of an animal.
PerspectiveCamera orbit(
  double turn,
  double distance,
  double height, [
  Vector3? around,
]) {
  final target = around ?? Vector3(0, .5, 0);
  return PerspectiveCamera(
    position: Vector3(
      target.x + distance * math.sin(turn),
      height,
      target.z + distance * math.cos(turn),
    ),
    target: target,
    fovNear: .02,
  );
}
