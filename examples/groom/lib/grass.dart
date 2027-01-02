import 'package:flutter_scene/scene.dart';
import 'package:scene_groom/scene_groom.dart';

/// Covers a layer of the terrain on the same node with grass.
///
/// A small square of blades repeats over the ground. It takes its color from
/// the layer, bends in the [wind] and gets sparser with distance. Painting the
/// terrain makes it grow or disappear.
final class Grass extends Component {
  /// [groom] comes from a `.groom` file with a `tile`.
  Grass(
    this.groom, {
    this.layer = 0,
    this.detail = 4,
    this.distance = 40,
    this.shadowDistance = 6,
    this.motion = const HairMotion(
      stiffness: 2.2,
      damping: .3,
      drag: 2.2,
      flutter: .5,
    ),
    this.wind,
    this.touches = const [],
  });

  final Groom groom;

  /// The place of the terrain layer it grows on in the palette.
  final int layer;

  /// How far away it starts to thin out, where the last blades disappear, and
  /// how far away blades still cast shadows.
  double detail, distance, shadowDistance;

  /// How the blades swing. Without it they are stiff.
  HairMotion? motion;
  HairWind? wind;

  /// Things that push the blades aside, such as feet.
  List<HairTouch> touches;

  HairPatch? _patch;
  TerrainFoliageRecipe? _recipe;

  @override
  Future<void> onLoad() async {
    final patch = await HairPatch.load(groom);
    _patch = patch;
    _recipe = TerrainFoliageRecipe(
      geometry: patch.geometry,
      material: patch.material,
      layer: layer,
      density: 1 / (patch.side * patch.side),
      cellSize: 3 * patch.side,
      minScale: 1,
      maxScale: 1,
      maxSlopeDegrees: 60,
      cullDistance: distance,
      tiled: true,
      slopeAlignment: 1,
      drawSelector: patch.select,
    );
    if (isAttached && enabled) _plant();
  }

  TerrainComponent get _terrain {
    final terrains = node.getComponents<TerrainComponent>();
    if (terrains.isEmpty) {
      throw StateError('Grass needs a TerrainComponent on the same node');
    }
    return terrains.first;
  }

  void _plant() {
    final recipe = _recipe;
    if (recipe == null) return;
    final terrain = _terrain;
    if (terrain.foliage.contains(recipe)) return;
    final ground = terrain.palette.layers[layer];
    _patch!.color(
      color: ground.color,
      texture: ground.albedoTexture,
      tiling: ground.tiling,
    );
    terrain.foliage.add(recipe);
  }

  void _clear() {
    for (final terrain in node.getComponents<TerrainComponent>()) {
      terrain.foliage.remove(_recipe);
    }
    _patch?.release();
  }

  /// Whether the grass shows. Switching it keeps what was loaded.
  @override
  set enabled(bool value) {
    if (value == enabled) return;
    super.enabled = value;
    if (!isAttached) return;
    value ? _plant() : _clear();
  }

  @override
  void onAttach() {
    if (enabled) _plant();
  }

  @override
  void onDetach() => _clear();

  @override
  void update(double deltaSeconds) {
    _recipe?.cullDistance = distance;
    _patch
      ?..detail = detail
      ..distance = distance
      ..shadowDistance = shadowDistance
      ..step(deltaSeconds, motion: motion, wind: wind, touches: touches);
  }

  @override
  Component cloneFor(Node cloneOwner) => Grass(
    groom,
    layer: layer,
    detail: detail,
    distance: distance,
    shadowDistance: shadowDistance,
    motion: motion,
    wind: wind,
    touches: touches,
  );
}
