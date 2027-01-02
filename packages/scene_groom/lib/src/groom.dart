import 'package:meta/meta.dart';
import 'package:vector_math/vector_math.dart';

import 'groom_map.dart';
import 'groom_file.dart' show GroomPart;
import 'strands.dart';

/// How hair grows and looks. The defaults suit a short, soft coat of fur, and
/// the lengths adapt to the size of the model.
final class Groom {
  Groom({
    this.length,
    this.width,
    this.strands = 60000,
    this.segments = 3,
    this.split = 4,
    this.loft = .45,
    this.drape = 0,
    this.clump = .35,
    this.variation = .35,
    this.rootShade = .35,
    this.roughness = .45,
    this.shine = .5,
    this.glow = .5,
    Vector3? comb,
    Vector4? tint,
    Vector3? tipTint,
    this.groomMap,
    this.combMap,
    this.seed = 1,
    this.castsShadow,
    this.guides = 300,
    this.joints = 1,
  }) : comb = comb ?? Vector3(0, -.6, -1),
       tint = tint ?? Vector4(1, 1, 1, 1),
       tipTint = tipTint ?? Vector3(1, 1, 1) {
    RangeError.checkValueInInterval(strands, 1, 1 << 20, 'strands');
    RangeError.checkValueInInterval(segments, 1, 24, 'segments');
    RangeError.checkValueInInterval(split, 1, 16, 'split');
    RangeError.checkValueInInterval(guides, 1, 2048, 'guides');
    RangeError.checkValueInInterval(joints, 1, 8, 'joints');
    for (final (name, value) in [
      ('loft', loft),
      ('drape', drape),
      ('clump', clump),
      ('variation', variation),
      ('rootShade', rootShade),
      ('roughness', roughness),
      ('shine', shine),
      ('glow', glow),
    ]) {
      if (!(value >= 0 && value <= 1)) {
        throw ArgumentError.value(value, name, 'Expected 0 to 1');
      }
    }
    for (final (name, value) in [('length', length), ('width', width)]) {
      if (value != null && !(value > 0 && value.isFinite)) {
        throw ArgumentError.value(value, name, 'Expected a positive number');
      }
    }
  }

  /// Reads the settings of a `.groom` file. Names that are not there keep
  /// their defaults.
  factory Groom.fromJson(
    Map<String, Object?> json, {
    GroomMap? groomMap,
    GroomMap? combMap,
  }) {
    final left = {
      ..._defaults,
      for (final MapEntry(:key, :value) in json.entries) key: ?value,
    };
    T? take<T>(String name) => switch (left.remove(name)) {
      null => null,
      final T value => value,
      final num value when T == double => value.toDouble() as T,
      final value => throw FormatException('"$name" can not be $value'),
    };
    List<double>? row(String name, int size) {
      final values = take<List<Object?>>(name);
      if (values == null) return null;
      if (values.length != size || values.any((v) => v is! num)) {
        throw FormatException('"$name" needs $size numbers');
      }
      return [for (final v in values) (v as num).toDouble()];
    }

    final comb = row('comb', 3), tipTint = row('tipTint', 3);
    final tint = row('tint', 4);
    final groom = Groom(
      length: take('length'),
      width: take('width'),
      strands: take('strands')!,
      segments: take('segments')!,
      split: take('split')!,
      loft: take('loft')!,
      drape: take('drape')!,
      clump: take('clump')!,
      variation: take('variation')!,
      rootShade: take('rootShade')!,
      roughness: take('roughness')!,
      shine: take('shine')!,
      glow: take('glow')!,
      comb: comb == null ? null : Vector3.array(comb),
      tint: tint == null ? null : Vector4.array(tint),
      tipTint: tipTint == null ? null : Vector3.array(tipTint),
      groomMap: groomMap,
      combMap: combMap,
      seed: take('seed')!,
      castsShadow: take('castsShadow'),
      guides: take('guides')!,
      joints: take('joints')!,
    );
    if (left.isNotEmpty) {
      throw FormatException('Unknown groom setting "${left.keys.first}"');
    }
    return groom;
  }

  static final _defaults = Groom().toJson();

  /// The settings as [Groom.fromJson] reads them, without the maps.
  Map<String, Object?> toJson() => {
    'length': ?length,
    'width': ?width,
    'strands': strands,
    'segments': segments,
    'split': split,
    'loft': loft,
    'drape': drape,
    'clump': clump,
    'variation': variation,
    'rootShade': rootShade,
    'roughness': roughness,
    'shine': shine,
    'glow': glow,
    'comb': [...comb.storage],
    'tint': [...tint.storage],
    'tipTint': [...tipTint.storage],
    'seed': seed,
    'castsShadow': ?castsShadow,
    'guides': guides,
    'joints': joints,
  };

  /// Hair that was grown during the build, for the parts that have any.
  @internal
  Map<GroomPart, Strands>? grown;

  /// Length of the longest hair in the units of the mesh. By default 3% of
  /// the diagonal of the model.
  final double? length;

  /// Width of a hair at its root in the units of the mesh. By default wide
  /// enough for the hairs to cover the skin.
  final double? width;

  /// Number of strands on each mesh part, before the map removes any.
  final int strands;

  /// Straight pieces in each strand. Long hair needs more.
  final int segments;

  /// Each strand is a ribbon cut into this many hairs. Use 1 for grass.
  final int split;

  /// 0 lays the hair flat on the skin, 1 lets it stand up.
  final double loft;

  /// How far the hair hangs down and lies on the skin below it. Short fur
  /// needs none, long hair looks right from about .5.
  final double drape;

  /// How far the tips of neighboring hairs are drawn together.
  final double clump;

  /// Random differences in length, direction and brightness.
  final double variation;

  /// How much darker the hair is at the root.
  final double rootShade;

  /// Width of the highlights that run across the hair.
  final double roughness;

  /// Strength of the highlights.
  final double shine;

  /// How much light from behind shines through the hair.
  final double glow;

  /// The direction the hair is combed where there is no [combMap], in the
  /// space of the mesh. By default towards the back and down.
  final Vector3 comb;

  /// Multiplies the color, which comes from the skin below each hair.
  final Vector4 tint;

  /// Multiplies the color at the tips, for some hairs more than for others.
  final Vector3 tipTint;

  /// Red scales the length, green the density and blue the clumping. Skin with
  /// no length or density stays bare. It uses the first texture coordinates.
  final GroomMap? groomMap;

  /// The direction the hair is combed in the image, with red to the right and
  /// green up. Middle grey makes it stand up straight.
  final GroomMap? combMap;

  /// Selects a different arrangement of the same coat.
  final int seed;

  /// Whether the hair casts shadows. By default only hair longer than 6% of
  /// the model does. The body below short fur already casts the same shadow,
  /// and the gaps between its hairs would look black.
  final bool? castsShadow;

  /// Number of hairs that move with springs. The others follow the nearest.
  final int guides;

  /// Moving points on each guide. One is enough for short fur, long hair needs
  /// about four.
  final int joints;
}
