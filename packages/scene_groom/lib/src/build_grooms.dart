import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';
import 'package:scene/scene.dart';
import 'package:scene_3d/export.dart' show importGlbToSceneDocument;
// The reader for the meshes of a document is not public yet.
// ignore: implementation_imports
import 'package:scene_3d/src/exporter/document_geometry.dart';
import 'package:vector_math/vector_math.dart';

import 'groom.dart';
import 'groom_file.dart';
import 'groom_map.dart';
import 'groom_name.dart';
import 'growth.dart';

/// Grows the hair for every `.groom` file below [folder] while the app is
/// built, so that `loadGroom` only has to read it.
///
/// A `.groom` file is JSON with the settings of a `Groom`, and
///
/// - `model`, a `.glb` file, or `tile`, the side of a flat square for hair
///   that repeats, such as grass,
/// - `parts`, the names of the nodes that get hair, by default all with a mesh,
/// - `groomMap` and `combMap`, images.
///
/// Paths are relative to the `.groom` file. Files whose inputs did not change
/// are not grown again.
///
/// ```dart
/// void main(List<String> args) => build(
///   args,
///   (input, output) => buildGrooms(buildInput: input, buildOutput: output),
/// );
/// ```
Future<void> buildGrooms({
  required BuildInput buildInput,
  required BuildOutputBuilder buildOutput,
  String folder = 'assets/',
}) async {
  final root = buildInput.packageRoot;
  final pubspec = File.fromUri(root.resolve('pubspec.yaml'));
  if (!pubspec.readAsStringSync().contains('- $generatedFolder/')) {
    throw Exception(
      'scene_groom: list $generatedFolder/ under flutter: assets: in '
      '${pubspec.path}, or the hair never reaches the app.',
    );
  }
  final sources = <String>[];
  final start = Directory.fromUri(root.resolve(folder));
  if (start.existsSync()) {
    buildOutput.dependencies.add(start.uri);
    for (final entry in start.listSync(recursive: true, followLinks: false)) {
      if (entry is Directory) buildOutput.dependencies.add(entry.uri);
      if (entry is! File || !entry.path.endsWith('.groom')) continue;
      sources.add(entry.uri.path.substring(root.path.length));
    }
  }
  sources.sort();

  final code = _code();
  final keep = <String>{};
  await Future.wait([
    for (final source in sources)
      () async {
        final out = root.resolve(grownAsset(source));
        keep.add(out.pathSegments.last);
        final uri = root.resolve(source);
        final inputs = await Isolate.run(() => _growFile(uri, out, code));
        buildOutput.dependencies.addAll(inputs);
      }(),
  ]);

  // Hair whose settings are gone would still ship.
  final generated = Directory.fromUri(root.resolve('$generatedFolder/'));
  if (!generated.existsSync()) return;
  for (final file in generated.listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    final ours = name.startsWith('groom.') && name.endsWith('.groom.bin');
    if (ours && !keep.contains(name)) file.deleteSync();
  }
}

/// Grows the hair of one file and returns everything it was made from.
List<Uri> _growFile(Uri source, Uri out, String code) {
  Never wrong(String message) =>
      throw Exception('scene_groom: ${source.toFilePath()}: $message');

  final Map<String, Object?> json;
  try {
    json =
        jsonDecode(File.fromUri(source).readAsStringSync())
            as Map<String, Object?>;
  } on Object catch (error) {
    wrong('$error');
  }
  final inputs = [source];
  Uint8List? read(String name) {
    final path = json.remove(name);
    if (path == null) return null;
    if (path is! String) wrong('"$name" must be a path');
    final file = File.fromUri(source.resolve(path));
    if (!file.existsSync()) wrong('there is no "$path"');
    inputs.add(file.uri);
    return file.readAsBytesSync();
  }

  final text = jsonEncode(json);
  final model = read('model');
  final tile = json.remove('tile');
  if ((model == null) == (tile == null)) {
    wrong('name either a "model" or the size of a "tile"');
  }
  if (tile != null && !(tile is num && tile > 0 && tile.isFinite)) {
    wrong('"tile" must be a positive number');
  }
  final groomMap = read('groomMap'), combMap = read('combMap');
  final stamp = sha256.convert([
    ...utf8.encode('$code $text'),
    for (final file in [model, groomMap, combMap]) ...[
      0,
      if (file != null) ...sha256.convert(file).bytes,
    ],
  ]).toString();
  final target = File.fromUri(out);
  if (target.existsSync()) {
    try {
      if (GroomFile(target.readAsBytesSync()).stamp == stamp) return inputs;
    } on Object {
      // It is made again below.
    }
  }

  try {
    final parts = json.remove('parts');
    if (parts is! List<Object?>?) wrong('"parts" must be a list of names');
    final groom = Groom.fromJson(
      json,
      groomMap: groomMap == null ? null : GroomMap.decode(groomMap),
      combMap: combMap == null ? null : GroomMap.decode(combMap),
    );
    final skins = model == null
        ? {tilePart: Skin.tile((tile! as num).toDouble())}
        : _skins(importGlbToSceneDocument(model), parts?.toSet());
    final missing = parts?.toSet()
      ?..removeAll([for (final (node, _) in skins.keys) node]);
    if (missing != null && missing.isNotEmpty) {
      wrong('the model has no mesh named "${missing.first}"');
    }
    if (skins.isEmpty) wrong('the model has no mesh to grow hair on');
    final clock = Stopwatch()..start();
    final coats = {
      for (final MapEntry(key: part, value: skin) in skins.entries)
        part: growStrands(skin, groom),
    };
    final bytes = writeGroom(
      stamp: stamp,
      settings: groom.toJson(),
      coats: coats,
    );
    target.parent.createSync(recursive: true);
    // Another build may read the folder at the same time.
    File('${target.path}.$pid.tmp')
      ..writeAsBytesSync(bytes)
      ..renameSync(target.path);
    final count = coats.values.fold(0, (sum, coat) => sum + coat.count);
    stdout.writeln(
      'scene_groom: grew $count strands for ${source.pathSegments.last} in '
      '${clock.elapsedMilliseconds} ms, '
      '${(bytes.length / 1e6).toStringAsFixed(1)} MB',
    );
  } on FormatException catch (error) {
    wrong(error.message);
  } on ArgumentError catch (error) {
    wrong('$error');
  }
  return inputs;
}

/// The meshes of a model as the app will see them.
Map<GroomPart, Skin> _skins(SceneDocument model, Set<Object?>? wanted) {
  final skins = <GroomPart, Skin>{};
  for (final node in model.nodes.values) {
    if (wanted != null && !wanted.contains(node.name)) continue;
    for (final component in node.components) {
      if (component.type != 'mesh') continue;
      final list = component.properties['primitives'];
      final parts = list is ListValue
          ? [for (final part in list.values) (part as MapValue).values]
          : [component.properties];
      for (final (i, part) in parts.indexed) {
        final resource =
            model.resources[(part['geometry']! as ResourceRefValue).id];
        final material =
            model.resources[(part['material'] as ResourceRefValue?)?.id];
        skins[(node.name, i)] = _skin(
          readDocumentGeometry(model, resource! as GeometryResource),
          material is MaterialResource ? material : null,
        );
      }
    }
  }
  return skins;
}

Skin _skin(DocumentGeometry from, MaterialResource? material) {
  final joints = from.joints, weights = from.weights;
  ColorUv? colorUv;
  if (material?.properties['baseColorTextureTransform'] case MapValue(
    :final values,
  )) {
    Vector2 pair(String name) => (values[name]! as Vec2Value).value;
    colorUv = ColorUv(
      (values['texCoord']! as IntValue).value == 1,
      pair('offset'),
      pair('scale'),
      (values['rotation']! as DoubleValue).value,
    );
  }
  return Skin.fromStreams(
    count: from.vertexCount,
    positions: from.positions,
    normals: from.normals,
    texCoords: from.texCoords,
    texCoords1: from.texCoords1,
    colors: from.colors,
    joints: joints,
    weights: weights,
    indices: from.indices,
    colorUv: colorUv,
  );
}

/// Names the code that decides how hair looks, so a change to it grows
/// everything again.
String _code() {
  final sums = [
    for (final name in const [
      'build_grooms',
      'groom',
      'groom_file',
      'groom_map',
      'growth',
      'guides',
      'strands',
    ])
      if (Isolate.resolvePackageUriSync(
            Uri.parse('package:scene_groom/src/$name.dart'),
          )
          case final uri?)
        sha256.convert(File.fromUri(uri).readAsBytesSync()).toString(),
  ];
  return sums.join(' ');
}
