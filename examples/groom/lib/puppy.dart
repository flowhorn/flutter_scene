import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart';

import 'two_bone.dart';

part 'puppy_face.dart';

/// A puppy that canters in a circle, stops, looks up, shakes itself and asks
/// to play. Each paw stays where it lands until it is lifted again.
final class Puppy {
  /// Without a [face] it is only the moving skeleton.
  Puppy(Node model, {bool face = true}) {
    final body = model.getChildByName('Puppy')!;
    final skin = body.skin!;
    for (final (i, joint) in skin.joints.indexed) {
      final bind = Matrix4.inverted(skin.inverseBindMatrices[i]);
      _joints[joint!.name] = (joint, bind.getTranslation());
    }
    if (face) _addFace();
    root.add(model);
  }

  static const length = 12.0, shakes = 7.3;

  /// Place of the puppy on its round, in its own units.
  final Node root = Node(name: 'puppy');

  /// Where the puppy looks while it rests, in its own units.
  final Vector3 watched = Vector3(.9, .55, 1.7);

  // Each joint with its bind position. Bind rotations are all identity.
  final _joints = <String, (Node, Vector3)>{};
  List<_Eye> _eyes = const [];
  _Tongue? _tongue;

  late final List<Node> paws = [
    for (final name in ['Front.L', 'Front.R', 'Hind.L', 'Hind.R'])
      _joints['Paw$name']!.$1,
  ];

  Vector3 _bind(String name) => _joints[name]!.$2;

  // Five strides make one round.
  static const _stride = .78, _round = 5 * _stride;
  static const _radius = _round / (2 * math.pi);
  static const _start = .5, _stop = 5.5, _ease = .9;
  static const _speed = _round / (_stop - _start - _ease);

  // The left and right legs land one after the other. Front and hind landings
  // bracket the gathered and the stretched part of a stride.
  static const _landings = [-.056, .056, .405, .535];

  /// How fast the puppy runs, from 0 to 1.
  static double _pace(double t) =>
      _rise(t, _start, _start + _ease) * (1 - _rise(t, _stop - _ease, _stop));

  /// The way it has run. This is the integral of [_pace].
  static double _way(double t) {
    double ramp(double from) {
      final u = ((t - from) / _ease).clamp(0.0, 1.0);
      return _ease * (u * u * u - u * u * u * u / 2) +
          math.max(0, t - from - _ease);
    }

    return _speed * (ramp(_start) - ramp(_stop - _ease));
  }

  static ({double x, double z, double turned}) _place(double way) {
    final turned = way / _radius;
    return (
      x: -_radius * math.cos(turned),
      z: _radius * math.sin(turned),
      turned: turned,
    );
  }

  void pose(double time) {
    const sin = math.sin, cos = math.cos;
    Matrix4 turnX(double a) => Matrix4.rotationX(a);
    Matrix4 turnY(double a) => Matrix4.rotationY(a);
    Matrix4 turnZ(double a) => Matrix4.rotationZ(a);

    final t = time % length;
    final way = _way(t), run = _pace(t);
    final (:x, :z, turned: heading) = _place(way);
    final step = 2 * math.pi * way / _stride;
    final turn = .25 * run;
    final calm =
        1 - _rise(t, _start - .3, _start + .4) * (1 - _rise(t, 5.1, 5.9));
    final listen = _rise(t, 6.0, 6.35) * (1 - _rise(t, 6.95, 7.3));
    final bow = _rise(t, 9.5, 10) * (1 - _rise(t, 10.9, 11.4));
    final shake = _rise(t, shakes, shakes + .35) * (1 - _rise(t, 8.2, 9));
    // The shake starts at the head and runs down the body.
    double twist(double lag) => shake * sin(34 * (t - shakes) - lag);

    root.localTransform = Matrix4.translationValues(x, 0, z)..rotateY(heading);
    final placed = <String, Matrix4>{};
    // Sets a joint from its position and rotation in the puppy's own space.
    void place(String name, Vector3 at, Matrix4 rotation) {
      final node = _joints[name]!.$1;
      final global = placed[name] = rotation.clone()..setTranslation(at);
      final parent = placed[node.parent?.name];
      node.localTransform = parent == null
          ? global
          : Matrix4.inverted(parent) * global as Matrix4;
    }

    final pant = .5 + .5 * sin(11.2 * time + .9 * sin(2.7 * time));
    // It pants after the run and for the play bow. In between the tongue is in
    // and the mouth closed.
    final out = 1 - _rise(t, 5.7, 6.15) * (1 - _rise(t, 9.3, 9.75));
    final open = _rise(out, 0, .8);

    // Trunk. Hips and shoulders rock and roll against each other.
    final breath = .005 * sin(3.3 * time) + .003 * pant;
    final bounce = run * (.031 - .017 * cos(step * 2 - .54)) + breath;
    final rock = .031 * run * cos(step - .23);
    final chest = Vector3(
      .053 * turn + .012 * twist(.9),
      .296 + bounce - rock - .125 * bow,
      .145 + .04 * bow,
    );
    final rump = Vector3(
      -.022 * turn + .012 * twist(2),
      .288 + bounce + rock + .022 * bow,
      -.155 + .025 * run * cos(step),
    );
    final along = chest - rump;
    final rest = _bind('Chest') - _bind('Pelvis');
    final back = turnY(math.atan2(along.x, along.z))
      ..multiply(
        turnX(math.atan2(rest.y, rest.z) - math.atan2(along.y, along.z)),
      );
    final roll = .115 * run * sin(step - .28), bend = .22 * turn;
    place(
      'Pelvis',
      rump,
      back * turnY(-bend) * turnZ(.24 * twist(2) - roll) as Matrix4,
    );
    place(
      'Spine',
      (rump + chest) * .5,
      back * turnZ(.3 * twist(1.5)) as Matrix4,
    );
    place(
      'Chest',
      chest,
      back * turnY(bend) * turnZ(.28 * twist(.9) + roll) as Matrix4,
    );

    // Looks at the camera while it rests, otherwise along its way.
    final toEye = math.atan2(watched.x - x, watched.z - z) - heading;
    final look = math.atan2(sin(toEye), cos(toEye)).clamp(-1.2, 1.2);
    final glance = .41 * turn;
    final yaw = glance + (look - glance) * calm * .92 + .06 * sin(2.7 * time);
    final tilt =
        .3 * listen +
        calm * (1 - shake) * .09 * sin(2.1 * time) +
        .042 * sin(step - .38) * run -
        .24 * turn +
        .5 * twist(0);
    final pitch =
        .02 +
        .03 * sin(3.1 * time) -
        .071 * run * cos(step - .75) -
        .12 * bow +
        .12 * shake;
    final facing = turnY(yaw);
    final head = facing * turnZ(tilt) * turnX(pitch) as Matrix4;
    final neck = chest + Vector3(0, .089 - .029 * bow, .045 + .038 * bow);
    final skull =
        neck +
        facing.transform3(
          Vector3(0, .083 + .019 * run * cos(step - .53), .069 + .033 * run),
        );
    const nape = (.028, .027), sternum = .026;
    final top = skull - head.transform3(Vector3(0, nape.$1, nape.$2));
    final bottom = chest - Vector3(0, sternum, 0);
    final bindAxis =
        _bind('Head') -
        Vector3(0, nape.$1, nape.$2) -
        (_bind('Chest') - Vector3(0, sternum, 0));
    place(
      'Neck',
      (top + bottom) * .5,
      swing(bindAxis.normalized(), (top - bottom).normalized()) *
              turnY(yaw * .5) *
              turnZ(.3 * twist(.5))
          as Matrix4,
    );
    place(
      'Collar',
      neck + facing.transform3(Vector3(0, -.004, .003)),
      turnY(yaw * .72) * turnX(.49) * turnZ(.3 * twist(.5)) as Matrix4,
    );
    // Puppies have big heads.
    final big = Matrix4.diagonal3Values(1.09, 1.09, 1.09);
    place('Head', skull, head * big as Matrix4);

    // A child's position that only follows its parent.
    Vector3 carried(String parent, String child) =>
        placed[parent]!.transform3(_bind(child) - _bind(parent));

    // The bind pose has an open mouth, so closing it turns the jaw up.
    final shut = 1 - open * (1.02 + .22 * pant * out);
    place(
      'Jaw',
      carried('Head', 'Jaw') + head.transform3(Vector3(0, .009 * shut, 0)),
      head * turnX(-.17 * shut) * big as Matrix4,
    );
    // The tongue hangs over the lip. Every stride throws it up, the tip comes
    // after the rest, and it flops to one side while the puppy runs.
    final loose = run * out, bounceAt = step * 2 - 2.1;
    _tongue?.bend(
      hang: out * (.054 + .012 * pant) - .034 + loose * .007 * cos(bounceAt),
      droop:
          1.37 * _rise(out, 0, .6) +
          .05 * pant * out +
          loose * (-.3 + .4 * cos(bounceAt)) -
          .2 * out * shake * (.5 + .5 * sin(34 * (t - shakes) - 2)),
      tip: loose * (-.3 + .6 * cos(bounceAt - 1.3)),
      side:
          .04 * sin(2.1 * time) +
          loose * (.34 + .24 * sin(step - .9)) -
          .32 * out * twist(1.2),
    );

    // It blinks now and then, squints while it shakes and looks with its eyes
    // before the head has turned.
    final blink = math.max(shake, _rise(cos(2.1 * time + .6), .975, .997));
    final seen = Matrix4.inverted(
      root.localTransform * placed['Head']! as Matrix4,
    ).transformed3(watched);
    final aside = math.atan2(seen.x, seen.z).clamp(-.38, .38) * calm;
    final above = math.atan2(seen.y, seen.z.abs()).clamp(-.2, .25) * calm;
    // Small quick movements between two looks.
    final beat = (time * .8).floor(), part = time * .8 - beat;
    double dart(int i) => .05 * sin(12.9 * i) * sin(4.1 * i);
    final jump =
        dart(beat - 1) + (dart(beat) - dart(beat - 1)) * _rise(part, 0, .07);
    for (final eye in _eyes) {
      eye.look(aside + jump, above, open: (1 - blink) * (1 + .1 * listen));
    }

    for (final (name, side) in const [('L', -1.0), ('R', 1.0)]) {
      // Ears lag behind the head and fly out when it shakes.
      final flap =
          .088 * listen * (1 + .38 * side) +
          run * (.16 + .21 * cos(step * 2 - 1.7 + side * .4)) +
          .03 * sin(3.9 * time + side) +
          shake * (.55 + .5 * side * sin(34 * (t - shakes) - 1.4));
      final ear =
          head *
                  turnZ(side * (.15 + flap + .09 * bow)) *
                  turnX(.11 + .27 * run + .1 * run * sin(step))
              as Matrix4;
      final curl =
          turnX(.19 * run * cos(2 * step - 2.35 + side * .4)) *
                  turnZ(.5 * twist(2.4))
              as Matrix4;
      // The ears stick out sideways in the bind pose.
      final hinge = _bind('Ear.$name'), tip = _bind('EarTip.$name');
      final hang = swing((tip - hinge).normalized(), Vector3(0, -1, 0));
      place(
        'Ear.$name',
        carried('Head', 'Ear.$name'),
        ear * hang * big as Matrix4,
      );
      place(
        'EarTip.$name',
        carried('Ear.$name', 'EarTip.$name'),
        ear * curl * hang * big as Matrix4,
      );
    }

    final wag = (.26 + .34 * calm) * (1 - shake);
    final tail =
        turnY(wag * sin(11.5 * time) - .33 * turn) *
                turnX(-.09 + .2 * calm + .06 * sin(5.9 * time) + .15 * bow) *
                turnZ(.4 * twist(2.6))
            as Matrix4;
    for (var i = 0; i < 4; i++) {
      final s = i / 4;
      final sway = .42 * s * sin(11.5 * time - 2.4 * s) + .2 * s * twist(3 + s);
      place(
        'Tail.$i',
        i == 0
            ? rump + Vector3(0, .047, -.075)
            : carried('Tail.${i - 1}', 'Tail.$i'),
        tail * turnY(-math.atan(sway)) as Matrix4,
      );
    }

    final c = cos(heading), s = sin(heading);
    for (var leg = 0; leg < 4; leg++) {
      final front = leg < 2, side = leg.isOdd ? 1.0 : -1.0;
      final name = '${front ? 'Front' : 'Hind'}.${leg.isOdd ? 'R' : 'L'}';
      // The paw rests on its last footprint, then swings to the next one.
      final phase = way / _stride - _landings[leg];
      final i = phase.floor();
      final u = ((phase - i - .17) / .66).clamp(0.0, 1.0);
      Vector3 footprint(int i) {
        final at = _place((i + _landings[leg]) * _stride);
        final c = cos(at.turned), s = sin(at.turned);
        final x = .079 * side, z = front ? .16 : -.137;
        return Vector3(at.x + x * c + z * s, 0, at.z + z * c - x * s);
      }

      final a = footprint(i), b = footprint(i + 1);
      final swung = a + (b - a) * _rise(u, 0, 1);
      final dx = swung.x - x, dz = swung.z - z;
      final standX = side * (.08 + .029 * bow);
      final standZ = front ? .17 + .148 * bow : -.142;
      final lift = math.pow(sin(math.pi * u), 1.6) * run;
      final paw = Vector3(
        standX + (dx * c - dz * s - standX) * run,
        .041 + lift * (front ? .135 : .114),
        standZ + (dx * s + dz * c - standZ) * run,
      );
      final hip =
          (front ? chest : rump) +
          Vector3(.056 * side, .018 * turn * side, front ? .006 : -.004);
      final bind = _bind('Upper$name');
      final upper = _bind('Lower$name') - bind;
      final whole = _bind('Paw$name') - bind;
      // A little stretch keeps the paw in place at the longest reach.
      final reach = upper.length + (whole - upper).length;
      final stretch = math.max(1.0, (paw - hip).length / (.998 * reach));
      final knee = solveTwoBone(
        root: hip,
        middle: hip + upper * stretch,
        end: hip + whole * stretch,
        target: paw,
      ).middle;
      place(
        'Upper$name',
        hip,
        swing(upper.normalized(), (knee - hip).normalized()),
      );
      place(
        'Lower$name',
        knee,
        swing((whole - upper).normalized(), (paw - knee).normalized()),
      );
      place('Paw$name', paw, turnX(lift * (.69 - u) * 1.75));
    }
  }

  /// Eyes with lids, a nose, a tongue and a collar with a tag.
  void _addFace() {
    final collar = _joints['Collar']!.$1;
    final tongue = _tongue = _Tongue();
    _joints['Jaw']!.$1.add(tongue.node);
    _eyes = [_Eye(-1), _Eye(1)];
    _joints['Head']!.$1
      ..addAll([for (final eye in _eyes) eye.socket])
      ..add(_nose());
    collar
      ..add(
        _part(
          _ball(
            (d) => (
              Vector3(
                .128 * d.x * (1 + .49 * d.y * d.y),
                .019 * d.y,
                .135 * d.z * (1 + .49 * d.y * d.y),
              ),
              Vector3(.004, .2, .22),
            ),
          ),
          roughness: .5,
        ),
      )
      ..add(
        _part(
          _ball(
            (d) => (
              Vector3(.016 * d.x, .017 * d.y - .022, .005 * d.z + .139),
              Vector3(.9, .42, .03),
            ),
          ),
          roughness: .25,
          metal: .8,
        ),
      );
  }
}

/// Rises smoothly from 0 to 1.
double _rise(double x, double from, double to) {
  final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
