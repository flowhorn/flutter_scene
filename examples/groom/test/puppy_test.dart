import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groom/puppy.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  const paws = ['PawFront.L', 'PawFront.R', 'PawHind.L', 'PawHind.R'];

  (Puppy, Node) puppy() {
    final model = _skeleton();
    return (Puppy(model, face: false), model);
  }

  test('a paw on the ground does not slide while the puppy runs', () {
    final (dog, model) = puppy();
    var held = 0;
    for (final name in paws) {
      final paw = model.getChildByName(name)!;
      Vector3? last;
      // The run is at full speed here.
      for (var t = 1.5; t < 4.5; t += 1 / 60) {
        dog.pose(t);
        final at = paw.globalTransform.getTranslation();
        if (last != null && at.y < .0411 && last.y < .0411) {
          expect(at.distanceTo(last), lessThan(1e-3), reason: '$name at $t');
          held++;
        }
        last = at;
      }
    }
    expect(held, greaterThan(150));
  });

  test('every joint moves smoothly through the whole loop', () {
    final (dog, model) = puppy();
    final joints = ['Head', 'Chest', 'Pelvis', 'Tail.3', ...paws];
    for (final name in joints) {
      final joint = model.getChildByName(name)!;
      final way = <Vector3>[];
      for (var i = 0; i < Puppy.length * 60 + 10; i++) {
        dog.pose(i / 60);
        way.add(joint.globalTransform.getTranslation());
      }
      for (var i = 2; i < way.length; i++) {
        // A sudden start, stop or bounce shows up as a large change of speed.
        final change = (way[i] - way[i - 1] * 2.0 + way[i - 2]).length;
        expect(change, lessThan(.02), reason: '$name at ${i / 60}');
      }
    }
  });
}

/// The joints of the puppy without its mesh.
Node _skeleton() {
  const joints = {
    'Pelvis': (null, .0, .288, -.155),
    'Spine': ('Pelvis', .0, .292, -.005),
    'Chest': ('Spine', .0, .296, .145),
    'Neck': ('Chest', .0, .355, .189),
    'Collar': ('Neck', .0, .381, .193),
    'Head': ('Neck', .0, .468, .259),
    'Jaw': ('Head', .0, .398, .304),
    'Ear.L': ('Head', -.106, .529, .247),
    'EarTip.L': ('Ear.L', -.216, .48, .247),
    'Ear.R': ('Head', .106, .529, .247),
    'EarTip.R': ('Ear.R', .216, .48, .247),
    'Tail.0': ('Pelvis', .0, .335, -.23),
    'Tail.1': ('Tail.0', .0, .371, -.302),
    'Tail.2': ('Tail.1', .0, .415, -.37),
    'Tail.3': ('Tail.2', .0, .468, -.434),
    'UpperFront.L': ('Chest', -.056, .296, .151),
    'LowerFront.L': ('UpperFront.L', -.078, .164, .107),
    'PawFront.L': ('LowerFront.L', -.08, .041, .17),
    'UpperFront.R': ('Chest', .056, .296, .151),
    'LowerFront.R': ('UpperFront.R', .078, .164, .107),
    'PawFront.R': ('LowerFront.R', .08, .041, .17),
    'UpperHind.L': ('Pelvis', -.056, .288, -.159),
    'LowerHind.L': ('UpperHind.L', -.078, .169, -.079),
    'PawHind.L': ('LowerHind.L', -.08, .041, -.142),
    'UpperHind.R': ('Pelvis', .056, .288, -.159),
    'LowerHind.R': ('UpperHind.R', .078, .169, -.079),
    'PawHind.R': ('LowerHind.R', .08, .041, -.142),
  };
  final model = Node(name: 'model'), nodes = <String, Node>{};
  final skin = Skin();
  for (final MapEntry(key: name, value: (parent, x, y, z)) in joints.entries) {
    final node = nodes[name] = Node(name: name);
    (nodes[parent] ?? model).add(node);
    skin.joints.add(node);
    skin.inverseBindMatrices.add(Matrix4.translationValues(-x, -y, -z));
  }
  return model..add(Node(name: 'Puppy')..skin = skin);
}
