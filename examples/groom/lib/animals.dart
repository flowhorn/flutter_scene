import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_scene/scene.dart';
import 'package:scene_groom/scene_groom.dart';
import 'package:vector_math/vector_math.dart';

import 'meadow.dart';
import 'puppy.dart';

/// A model standing on the floor, and the settings of its coat.
final class Animal {
  Animal(
    this.name,
    this.model,
    this.groom, {
    this.maps = const (null, null),
    this.move = _still,
    this.motion = const HairMotion(),
    this.look = _ignore,
    this.onGrass = false,
    Node? bind,
    double height = 1,
  }) : stand = _stand(model, _box(bind ?? model), height),
       loft = groom.loft,
       clump = groom.clump {
    stand.addComponent(_clock);
  }

  late final _clock = _Clock(move);

  /// The coat to begin with. Other settings grow a new one.
  final Groom groom;

  /// The images with the lengths and directions of the hair, for new coats.
  final (String? groom, String? comb) maps;
  final HairMotion motion;

  final String name;
  final Node model;
  final Node stand;

  /// Tells the model where the camera is.
  final void Function(Vector3 eye) look;

  /// Whether it stands on the meadow.
  final bool onGrass;

  /// Poses the model at a time in seconds.
  final void Function(double time) move;

  bool get furry => _furry;
  bool _furry = true;
  set furry(bool value) {
    _furry = value;
    _coat?.enabled = value;
  }

  bool mapped = true, moving = true;

  /// The length of the hair relative to [groom].
  double length = 1;
  double loft, clump;
  GroomComponent? _coat;

  Future<void>? _growing;
  bool _again = false;

  /// Replaces the coat with one for the current settings. The old one stays
  /// until the new one has grown.
  void grow() {
    if (_growing != null) {
      _again = true;
      return;
    }
    _growing = _regrow().whenComplete(() {
      _growing = null;
      if (!_again) return;
      _again = false;
      grow();
    });
  }

  Future<void> _regrow() async {
    final old = _coat,
        next = _coat = await _newCoat()
          ..enabled = furry;
    model.addComponent(next);
    while (!next.isLoaded) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (old != null) model.removeComponent(old);
  }

  Future<GroomComponent> _newCoat() async {
    final same =
        mapped && length == 1 && loft == groom.loft && clump == groom.clump;
    final (groomMap, combMap) = same || !mapped ? (null, null) : maps;
    return GroomComponent(
      same
          ? groom
          : Groom.fromJson(
              {
                ...groom.toJson(),
                'length': length * groom.length!,
                'loft': loft,
                'clump': clump,
              },
              groomMap: groomMap == null ? null : await _map(groomMap),
              combMap: combMap == null ? null : await _map(combMap),
            ),
      motion: moving ? motion : null,
      wind: breeze,
      // The eyes and the nose have no skeleton and stay bare.
      where: (node, _) =>
          node.skin != null || below(model).every((n) => n.skin == null),
    );
  }

  /// Starts the animation again at a time in seconds.
  void restart(double time) => _clock.time = time;

  /// A copy of this model that shares its hair and copies its pose.
  Node follower(Vector3 at) {
    final copy = stand.clone();
    final nodes = [stand, ...below(stand)], copies = [copy, ...below(copy)];
    void pose(double _) {
      for (final (i, node) in nodes.indexed.skip(1)) {
        copies[i].localTransform = node.localTransform.clone();
      }
    }

    copy
      ..localTransform = (stand.localTransform.clone()
        ..setTranslation(stand.localTransform.getTranslation() + at))
      ..addComponent(_Clock(pose));
    return copy;
  }

  /// Completes when all hair has grown. Starts that if nothing has yet.
  Future<void> get grown async {
    if (_coat == null) grow();
    while (_growing != null) {
      await _growing;
    }
  }

  /// Whether all hair of a model or a copy has grown.
  static bool ready(Node stand) => below(stand).every(
    (node) => node.getComponents<GroomComponent>().every(
      (hair) => hair.isLoaded && hair.strands > 0,
    ),
  );

  /// Turns the springs of a model and its copies on or off.
  void setMotion(Node stand) {
    for (final node in below(stand)) {
      for (final hair in node.getComponents<GroomComponent>()) {
        hair.motion = moving ? motion : null;
      }
    }
  }

  /// The point the camera follows.
  Vector3 get center => model.globalTransform.getTranslation()..y = .5;
}

/// All nodes under this one.
Iterable<Node> below(Node node) sync* {
  for (final child in node.children) {
    yield child;
    yield* below(child);
  }
}

/// Poses a model before its hair moves.
final class _Clock extends Component {
  _Clock(this.move);

  final void Function(double time) move;
  double time = 0;

  @override
  void update(double deltaSeconds) => move(time += deltaSeconds);

  @override
  Component? cloneFor(Node cloneOwner) => null;
}

void _still(double time) {}
void _ignore(Vector3 eye) {}

/// A ball with long hair that hangs down and swings as it turns.
Animal longHair() {
  final model = Node(
    mesh: Mesh(
      SphereGeometry(radius: .5, segments: 48, rings: 24),
      PhysicallyBasedMaterial()
        ..baseColorFactor = Vector4(.30, .12, .045, 1)
        ..metallicFactor = 0
        ..roughnessFactor = .9,
    ),
  );
  return Animal(
    'Long hair',
    model,
    Groom(
      length: .7,
      strands: 16000,
      segments: 10,
      joints: 5,
      drape: .75,
      loft: .5,
      clump: .6,
      roughness: .35,
      shine: .9,
      comb: Vector3(.2, -1, .1),
    ),
    motion: const HairMotion(stiffness: 2, damping: .5, drag: .8),
    move: (time) =>
        model.localTransform = Matrix4.rotationY(1.6 * math.sin(1.7 * time))
          ..translateByDouble(0, .12 * math.sin(3.1 * time).abs(), 0, 1),
  );
}

Aabb3 _box(Node model) {
  final points = model.extractMeshData().positions;
  final first = Vector3(points[0], points[1], points[2]);
  final box = Aabb3.minMax(first, first);
  for (var i = 0; i < points.length; i += 3) {
    box.hullPoint(Vector3(points[i], points[i + 1], points[i + 2]));
  }
  return box;
}

/// Scales a model to a height and puts it on the floor.
Node _stand(Node model, Aabb3 box, double height) {
  final scale = height / (box.max.y - box.min.y);
  return Node(
    localTransform: Matrix4.diagonal3Values(scale, scale, scale)
      ..translateByDouble(-box.center.x, -box.min.y, -box.center.z, 1),
  )..add(model);
}

Future<GroomMap> _map(String name) async {
  final data = await rootBundle.load('assets/$name.png');
  return GroomMap.decode(Uint8List.sublistView(data));
}

Future<Animal> loadDash() async {
  final model = await Node.fromGlbAsset('assets/dash.glb');
  model.createAnimationClip(model.findAnimationByName('Walk')!)
    ..loop = true
    ..play();
  return Animal(
    'Dash',
    model,
    await loadGroom('assets/dash.groom'),
    onGrass: true,
    maps: ('dash_fur', null),
  );
}

Future<Animal> loadPuppy() async {
  final model = await Node.fromGlbAsset('assets/puppy.glb');
  final skin = model.getChildByName('Puppy')!.mesh!.primitives.single.material;
  (skin as PhysicallyBasedMaterial).baseColorFactor = Vector4(.7, .4, .18, 1);
  final puppy = Puppy(model)..pose(0);
  late final Animal animal;
  return animal = Animal(
    'Puppy',
    puppy.root,
    await loadGroom('assets/puppy.groom'),
    bind: model,
    onGrass: true,
    maps: ('puppy_fur', 'puppy_comb'),
    move: (time) {
      puppy.pose(time);
      for (final (i, paw) in puppy.paws.indexed) {
        paws[i]
          ..center.setFrom(paw.globalTransform.getTranslation())
          ..radius = .1;
      }
    },
    look: (eye) => puppy.watched.setFrom(
      Matrix4.inverted(animal.stand.globalTransform).transformed3(eye),
    ),
  );
}
