import 'dart:math' as math;

import 'package:scene_3d/scene.dart' hide Skin;
import 'package:vector_math/vector_math.dart';

import 'groom.dart';
import 'beside.dart' if (dart.library.js_interop) 'beside_web.dart';
import 'growth.dart';
import 'guides.dart';
import 'hair_mesh.dart';
import 'motion.dart';
import 'strands.dart';
import 'swing_sheet.dart';

/// Puts hair on the meshes below its node, for example a model loaded with
/// `Node.fromGlbAsset`. Hair from `loadGroom` shows at once, and any other
/// [groom] grows in the background first. The hair takes its color from the skin, follows the
/// skeleton of the model and swings with [motion] and [wind].
///
/// Models that share their meshes and a [Groom], like the ones `Node.clone`
/// makes, also share the grown hair. Each still moves on its own.
///
/// Changing the meshes or the materials afterwards does not change the coat.
/// Remove this component and add a new one for that.
final class GroomComponent extends Component {
  GroomComponent(
    this.groom, {
    this.motion = const HairMotion(),
    this.wind,
    this.touches = const [],
    this.where,
  });

  /// The number of [touches] that count.
  static const maxTouches = maxHairTouches;

  final Groom groom;

  /// How the hair swings. Without it the hair is stiff.
  HairMotion? motion;

  /// The wind the hair moves in, if there is any.
  HairWind? wind;

  /// Things that push the hair aside. Only the first [maxTouches] do.
  List<HairTouch> touches;

  /// Picks the mesh parts that get a coat. By default all of them do.
  final bool Function(Node node, MeshPrimitive part)? where;

  final List<_Coat> _coats = [];
  double _time = 0;

  /// The number of hairs on all meshes.
  int get strands => _coats.fold(0, (sum, coat) => sum + coat.hair.strands);

  @override
  Future<void> onLoad() async {
    final parts = <(Node, MeshPrimitive, Strands?)>[];
    final grown = groom.grown;
    void visit(Node node) {
      final own = node.mesh?.primitives ?? const <MeshPrimitive>[];
      for (final (i, part) in own.indexed) {
        final strands = grown?[(node.name, i)];
        if (grown != null ? strands == null : !part.geometry.isReadable) {
          continue;
        }
        if (where?.call(node, part) ?? true) parts.add((node, part, strands));
      }
      node.children.forEach(visit);
    }

    visit(node);
    if (parts.isEmpty) {
      throw StateError(
        grown == null
            ? '"${node.name}" has no readable mesh to grow hair on'
            : '"${node.name}" has none of the parts this groom was made for: '
                  '${[for (final (name, _) in grown.keys) name].join(', ')}',
      );
    }
    for (final (node, part, strands) in parts) {
      final hair = await _growOn(part, groom, strands);
      final coat = _Coat(node, part.material, groom, hair);
      await coat.material.whenLoaded;
      _coats.add(coat);
      if (isAttached && enabled) node.addComponent(coat.mesh);
    }
  }

  @override
  Component cloneFor(Node cloneOwner) => GroomComponent(
    groom,
    motion: motion,
    wind: wind,
    touches: touches,
    where: where,
  );

  /// Whether the hair shows. Switching it keeps the grown hair, so this is
  /// immediate.
  @override
  set enabled(bool value) {
    if (value == enabled) return;
    super.enabled = value;
    if (!isAttached) return;
    value ? _show() : _hide();
  }

  void _show() {
    for (final coat in _coats) {
      if (!coat.mesh.isAttached) coat.node.addComponent(coat.mesh);
    }
  }

  void _hide() {
    for (final coat in _coats) {
      if (coat.mesh.isAttached) coat.node.removeComponent(coat.mesh);
      coat.release();
    }
  }

  @override
  void onAttach() {
    if (enabled) _show();
  }

  @override
  void update(double deltaSeconds) {
    _time += deltaSeconds;
    for (final coat in _coats) {
      coat
        ..fitToWorld()
        ..swing(deltaSeconds, motion, wind, _time)
        ..material.touch(touches);
    }
  }

  @override
  void onDetach() => _hide();
}

/// Grown hair for each skin and groom, for as long as both are in use.
final _grown = Expando<Expando<Future<_Hair>>>();

typedef _Hair = ({Hair hair, Geometry geometry});

Future<_Hair> _growOn(MeshPrimitive part, Groom groom, Strands? strands) =>
    (_grown[part.geometry] ??= Expando())[groom] ??= _growNew(
      part,
      groom,
      strands,
    );

Future<Hair> _grow(Skin skin, Groom groom) =>
    beside(() => growHair(skin, groom));
Future<Hair> _weave(Strands strands) => beside(() => Hair(strands));

Future<_Hair> _growNew(
  MeshPrimitive part,
  Groom groom,
  Strands? strands,
) async {
  final source = part.geometry;
  final hair = strands == null
      ? await _grow(_skinOf(source, part.material), groom)
      : await _weave(strands);
  if (hair.guides.skinned != source is SkinnedGeometry) {
    throw StateError('The groom was made for another model. Build it again');
  }
  return (hair: hair, geometry: hairGeometry(hair, source.localBounds));
}

/// The component that draws a coat. [GroomComponent] clones it.
final class _CoatMesh extends MeshComponent {
  _CoatMesh(super.mesh);

  @override
  Component? cloneFor(Node cloneOwner) => null;
}

final class _Coat {
  _Coat(this.node, Material skin, Groom groom, _Hair grown)
    : hair = grown.hair {
    final texture = skin is PhysicallyBasedMaterial
        ? skin.baseColorTexture
        : null;
    final color = skin is PhysicallyBasedMaterial
        ? skin.baseColorFactor
        : Vector4.all(1);
    styleHair(material, groom, color: color, texture: texture);
    material.parameters.setVec2(
      'guides',
      Vector2(hair.guides.count.toDouble(), hair.guides.points.toDouble()),
    );
    mesh = _CoatMesh(
      Mesh.primitives(
        primitives: [
          MeshPrimitive(grown.geometry, material)
            ..castsShadow = groom.castsShadow ?? hair.length > .06 * hair.size
            ..drawSelector = _select,
        ],
      ),
    );
    fitToWorld();
  }

  final Node node;
  final FmatMaterial material = FmatMaterial(hairMaterial);
  final Hair hair;
  late final MeshComponent mesh;
  double _scale = 0, _full = 1;
  Vector3 _center = Vector3.zero();

  late final _motion = GuideMotion(hair.guides);

  /// The offsets of the guides in the last few frames, one after the other.
  /// The GPU may still read the older ones, for motion vectors or because it
  /// is a frame behind.
  static const _frames = 4;
  late final _places = _frames * hair.guides.count * hair.guides.points;
  final _sheet = SwingSheet.shared;
  int _start = -1;
  Texture2D? _bound;
  int _frame = 0;
  double _nearest = double.infinity, _distance = double.infinity;
  double _unseen = 0;
  final _palette = <Matrix4>[];

  /// Moves the guides, unless the coat is out of sight or too far away.
  void swing(double seconds, HairMotion? motion, HairWind? wind, double time) {
    // A frame can be updated without being drawn, so wait a moment.
    if (_nearest.isFinite) {
      _distance = _nearest;
      _unseen = 0;
    } else if ((_unseen += seconds) > .25) {
      _distance = double.infinity;
    }
    _nearest = double.infinity;
    final sway = motion == null
        ? 0.0
        : ((8 * _full - _distance) / (2 * _full)).clamp(0, 1).toDouble();
    material.parameters
      ..setFloat('sway', sway)
      ..setFloat('flutter', motion?.flutter ?? 0)
      ..setFloat('time', time % 600);
    if (sway == 0) {
      _motion.reset();
      return;
    }
    final skin = node.skin;
    final count = skin?.joints.length ?? 1;
    while (_palette.length < count) {
      _palette.add(Matrix4.identity());
    }
    if (skin == null) {
      _palette[0].setFrom(node.globalTransform);
    } else {
      for (final (i, joint) in skin.joints.indexed) {
        if (joint == null) continue;
        _palette[i]
          ..setFrom(joint.globalTransform)
          ..multiply(skin.inverseBindMatrices[i]);
      }
    }
    if (!_motion.step(_palette, seconds, motion!, wind: wind, time: time)) {
      return;
    }
    if (_start < 0) _start = _sheet.take(_places);
    _frame = (_frame + 1) % _frames;
    final points = hair.guides.points, guides = hair.guides.count;
    final from = _motion.offsets, to = _sheet.values;
    var o = 4 * _start + _frame * from.length;
    for (var k = 0; k < points; k++) {
      for (var g = 0; g < guides; g++) {
        final i = 4 * (g * points + k);
        to
          ..[o++] = from[i]
          ..[o++] = from[i + 1]
          ..[o++] = from[i + 2]
          ..[o++] = from[i + 3];
      }
    }
    _sheet.markChanged();
    material.parameters
      ..setFloat('start', _start.toDouble())
      ..setFloat('frame', _frame.toDouble());
  }

  /// Gives up the place of a coat that is no longer shown.
  void release() {
    if (_start < 0) return;
    _sheet.give(_start, _places);
    _start = -1;
    _motion.reset();
    material.parameters.setFloat('sway', 0);
  }

  /// The hair width follows the size of the model in the world. Scene exposes
  /// the skinned position, but not how much it was scaled.
  void fitToWorld() {
    final place = node.globalTransform.clone();
    final skin = node.skin;
    if (skin != null) {
      for (final (i, joint) in skin.joints.indexed) {
        if (joint == null) continue;
        place
          ..setFrom(joint.globalTransform)
          ..multiply(skin.inverseBindMatrices[i]);
        break;
      }
    }
    _center = place.transformed3(hair.center);
    final volume = place.determinant();
    final scale = math.pow(volume.abs(), 1 / 3).toDouble();
    if ((scale - _scale).abs() <= 1e-3 * scale) return;
    _scale = scale;
    _full = .8 * hair.size * scale;
    material.parameters
      ..setFloat('width', hair.width * scale)
      ..setFloat('size', volume < 0 ? -scale : scale)
      ..setFloat('full_distance', _full);
  }

  MeshDrawSelection _select(MeshDrawContext context) {
    // All coats have moved by now.
    _sheet.upload();
    if (!identical(_bound, _sheet.texture)) {
      _bound = _sheet.texture;
      material.parameters
        ..setTextureSource('swing', _sheet.texture)
        ..setVec2(
          'sheet',
          Vector2(SwingSheet.width.toDouble(), _sheet.height.toDouble()),
        );
    }
    // The nearest hair decides.
    final distance =
        context.cameraPosition.distanceTo(_center) - hair.size * _scale / 2;
    _nearest = math.min(_nearest, distance);
    return MeshDrawSelection(indexCount: hairIndices(hair, distance, _full));
  }
}

Skin _skinOf(Geometry geometry, Material material) {
  final data = geometry.extractMeshData();
  ColorUv? colorUv;
  if (material is PhysicallyBasedMaterial) {
    final transform = material.baseColorTextureTransform;
    final second = material.baseColorTextureTexCoord == 1;
    if (second || !transform.isIdentity) {
      colorUv = ColorUv(
        second,
        transform.offset.clone(),
        transform.scale.clone(),
        transform.rotation,
      );
    }
  }
  return Skin.fromStreams(
    count: data.vertexCount,
    positions: data.positions,
    normals: data.normals,
    texCoords: data.texCoords,
    texCoords1: data.texCoords1,
    colors: data.colors,
    joints: data.joints,
    weights: data.weights,
    indices: data.indices,
    colorUv: colorUv,
  );
}
