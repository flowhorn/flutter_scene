import 'dart:math' as math;

import 'package:scene_3d/scene.dart' hide Skin;
import 'package:vector_math/vector_math.dart';

import 'beside.dart' if (dart.library.js_interop) 'beside_web.dart';
import 'groom.dart';
import 'groom_file.dart';
import 'growth.dart';
import 'hair_mesh.dart';
import 'motion.dart';
import 'strands.dart';
import 'swing_sheet.dart';
import 'wind_field.dart';

/// A square of hair to repeat over the ground, such as grass.
///
/// Every copy shares one mesh, one material and the wind, so a large field
/// costs little memory. Draw [geometry] with [material] wherever it should
/// grow, without scaling it. The grass of the example does that on a
/// terrain.
final class HairPatch {
  HairPatch._(this._groom, this._hair, this.side)
    : geometry = hairGeometry(
        _hair,
        Aabb3.minMax(
          Vector3(-side / 2, 0, -side / 2),
          Vector3(side / 2, 0, side / 2),
        ),
      ) {
    material.parameters
      ..setVec2('guides', Vector2.all(WindField.side.toDouble()))
      ..setFloat('field', _field.spacing)
      ..setFloat('width', _hair.width)
      ..setFloat('size', 1);
    color();
  }

  /// Prepares [groom], from a `.groom` file with a `tile`. Other ones grow on
  /// a square with this [side] first.
  static Future<HairPatch> load(Groom groom, {double side = 2}) async {
    final grown = groom.grown;
    final strands = grown == null ? null : grown[tilePart];
    if (grown != null && strands == null) {
      throw ArgumentError('The groom was made for a model and not for a tile');
    }
    final hair = await (strands == null
        ? beside(() => growHair(Skin.tile(side), groom))
        : beside(() => Hair(strands)));
    final patch = HairPatch._(groom, hair, hair.size / math.sqrt2);
    await patch.material.whenLoaded;
    return patch;
  }

  final Groom _groom;
  final Hair _hair;

  /// The side of the square.
  final double side;
  final Geometry geometry;
  final FmatMaterial material = FmatMaterial(hairMaterial);

  /// How far away the hair starts to thin out. Fewer and wider ones take over.
  double detail = 4;

  /// Where the last hairs disappear.
  double distance = 40;

  /// How far away hair still casts shadows.
  double shadowDistance = 6;

  static const _frames = 4, _places = WindField.side * WindField.side;
  final _field = WindField();
  final _sheet = SwingSheet.shared;
  int _start = -1, _frame = 0;
  double _time = 0;
  Texture2D? _bound;
  final _camera = Vector3.zero();

  /// Colors the hair like ground with this [color] and [texture], which
  /// repeats [tiling] times per unit.
  void color({Vector4? color, TextureSource? texture, double tiling = 0}) {
    styleHair(
      material,
      _groom,
      color: color ?? Vector4.all(1),
      texture: texture,
    );
    material.parameters.setFloat('ground', texture == null ? 0 : tiling);
  }

  /// Moves the hair. Call it once a frame.
  void step(
    double seconds, {
    HairMotion? motion,
    HairWind? wind,
    List<HairTouch> touches = const [],
  }) {
    _time += seconds;
    material
      ..touch(touches)
      ..parameters.setFloat('full_distance', detail)
      ..parameters.setFloat('fade', distance)
      ..parameters.setFloat('flutter', motion?.flutter ?? 0)
      ..parameters.setFloat('time', _time % 600)
      ..parameters.setFloat('sway', motion == null ? 0 : 1);
    if (motion == null) return;
    _field.step(seconds, motion, wind, _time, x: _camera.x, z: _camera.z);
    if (_start < 0) _start = _sheet.take(_frames * _places);
    _frame = (_frame + 1) % _frames;
    _sheet.values.setAll(4 * (_start + _frame * _places), _field.offsets);
    _sheet.markChanged();
    material.parameters
      ..setFloat('start', _start.toDouble())
      ..setFloat('frame', _frame.toDouble());
  }

  /// Picks how many hairs copies within [bounds] draw.
  MeshDrawSelection select(MeshDrawContext context, Aabb3? bounds) {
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
    final camera = context.cameraPosition;
    if (context.primaryView || context.pass == MeshDrawPass.color) {
      _camera.setFrom(camera);
    }
    if (bounds == null) return MeshDrawSelection.all;
    final nearest = Vector3(
      camera.x.clamp(bounds.min.x, bounds.max.x),
      camera.y.clamp(bounds.min.y, bounds.max.y),
      camera.z.clamp(bounds.min.z, bounds.max.z),
    ).distanceTo(camera);
    final shadow = context.pass == MeshDrawPass.shadow;
    if (nearest > (shadow ? shadowDistance : distance)) {
      return const MeshDrawSelection(instanceCount: 0);
    }
    return MeshDrawSelection(indexCount: hairIndices(_hair, nearest, detail));
  }

  /// Gives up the place the wind takes on the GPU.
  void release() {
    if (_start < 0) return;
    _sheet.give(_start, _frames * _places);
    _start = -1;
    material.parameters.setFloat('sway', 0);
  }
}
