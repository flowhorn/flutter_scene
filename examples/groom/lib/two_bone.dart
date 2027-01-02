import 'dart:math' as math;

import 'package:vector_math/vector_math.dart';

/// Where the middle and end of a two-bone chain go to reach [target].
///
/// Keeps both bone lengths and the side the chain currently bends to. A
/// target out of reach gives the closest pose in its direction.
({Vector3 middle, Vector3 end}) solveTwoBone({
  required Vector3 root,
  required Vector3 middle,
  required Vector3 end,
  required Vector3 target,
}) {
  final upper = middle.distanceTo(root), lower = end.distanceTo(middle);
  final chain = (end - root)..normalize();
  final aim = target - root;
  final distance = aim.length;
  if (distance < 1e-9) return (middle: middle.clone(), end: end.clone());
  aim.scale(1 / distance);
  final reach = distance.clamp((upper - lower).abs(), upper + lower);

  // Carry the current bend direction along as the chain swings to the target.
  final bend = swing(chain, aim).transform3(middle - root);
  bend.sub(aim * bend.dot(aim));
  if (bend.length2 < 1e-12) {
    // A straight chain has no bend of its own, so pick any fixed side.
    bend.setFrom(
      aim.cross(aim.x.abs() < .9 ? Vector3(1, 0, 0) : Vector3(0, 1, 0)),
    );
  }
  bend.normalize();
  final along = (upper * upper + reach * reach - lower * lower) / (2 * reach);
  final across = math.sqrt(math.max(0, upper * upper - along * along));
  return (middle: root + aim * along + bend * across, end: root + aim * reach);
}

/// The shortest rotation that turns direction [from] into [to].
Matrix4 swing(Vector3 from, Vector3 to) {
  final axis = from.cross(to);
  final sine = axis.length;
  final rotation = Matrix4.identity();
  if (sine < 1e-9) return rotation;
  return rotation..rotate(axis / sine, math.atan2(sine, from.dot(to)));
}
