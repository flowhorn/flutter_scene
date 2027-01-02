import 'dart:math' as math;

import 'package:scene_3d/gpu.dart' as gpu;
import 'package:scene_3d/scene.dart';
import 'package:vector_math/vector_math.dart';

import 'groom.dart';
import 'motion.dart';
import 'strands.dart';

final hairMaterial = FmatMaterial.define(
  const FmatSource<FmatFeature>('packages/scene_groom/assets/hair.fmat'),
);

/// The share of hairs to draw at a distance. Keep it in step with hair.fmat.
double hairShare(double distance, double full) =>
    (full / math.max(distance, 1e-4)).clamp(.125, 1).toDouble();

/// The indices to draw at a distance. Steps avoid a new range every frame.
int hairIndices(Hair hair, double distance, double full) {
  final share = (hairShare(distance, full) * 16).ceil() / 16;
  return (hair.strands * share).ceil() * hair.indicesPerStrand;
}

/// Uploads [hair] that grows on a mesh with the bounds [box].
Geometry hairGeometry(Hair hair, Aabb3? box) {
  final geometry = hair.guides.skinned
      ? SkinnedGeometry()
      : UnskinnedGeometry();
  geometry.uploadVertexData(
    hair.vertices,
    hair.vertexCount,
    hair.indices,
    indexType: gpu.IndexType.int32,
  );
  geometry
    ..setCustomAttribute('from_root', hair.fromRoot, components: 4)
    ..setCustomAttribute('follows', hair.follows, components: 4);
  if (box != null) {
    final margin = Vector3.all(1.5 * hair.length);
    final wide = Aabb3.minMax(box.min - margin, box.max + margin);
    geometry.setLocalBounds(
      wide,
      Sphere.centerRadius(wide.center, (wide.max - wide.center).length),
    );
  }
  return geometry;
}

/// Gives [material] the look of [groom] on skin with a color and a texture.
void styleHair(
  FmatMaterial material,
  Groom groom, {
  required Vector4 color,
  TextureSource? texture,
}) {
  if (texture != null) {
    material.parameters.setTextureSource('base_color_texture', texture);
  }
  material.parameters
    ..setVec4('base_color', color.clone()..multiply(groom.tint))
    ..setVec3('tip_tint', groom.tipTint)
    ..setFloat('root_shade', groom.rootShade)
    ..setFloat('roughness', groom.roughness)
    ..setFloat('variation', groom.variation)
    ..setFloat('split', groom.split.toDouble())
    ..setFloat('shine', groom.shine)
    ..setFloat('glow', groom.glow);
}

/// The number of places that can push hair aside at the same time.
const maxHairTouches = 4;

extension HairTouches on FmatMaterial {
  /// Tells the material what pushes the hair aside.
  void touch(List<HairTouch> touches) {
    final value = Vector4.zero();
    for (var i = 0; i < maxHairTouches; i++) {
      if (i < touches.length) {
        final HairTouch(:center, :radius) = touches[i];
        value.setValues(center.x, center.y, center.z, radius);
      } else {
        value.setZero();
      }
      parameters.setVec4('touch$i', value);
    }
  }
}
