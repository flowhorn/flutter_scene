import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hooks/hooks.dart';
import 'package:scene_groom/build_hooks.dart';
import 'package:scene_groom/src/groom.dart';
import 'package:scene_groom/src/groom_file.dart';
import 'package:scene_groom/src/groom_name.dart';
import 'package:scene_groom/src/growth.dart';
import 'package:scene_groom/src/strands.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'growth_test.dart' show sphere;

/// The largest difference between two lists.
double off(List<double> a, List<double> b) {
  expect(a.length, b.length);
  var most = .0;
  for (var i = 0; i < a.length; i++) {
    final d = (a[i] - b[i]).abs();
    if (d > most) most = d;
  }
  return most;
}

/// A file with one triangle called `name`.
Uint8List triangle(String name) {
  final numbers = Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 0, 1]);
  final json = utf8.encode(
    jsonEncode({
      'asset': {'version': '2.0'},
      'scenes': [
        {
          'nodes': [0],
        },
      ],
      'scene': 0,
      'nodes': [
        {'name': name, 'mesh': 0},
      ],
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': 0},
            },
          ],
        },
      ],
      'accessors': [
        {
          'bufferView': 0,
          'componentType': 5126,
          'count': 3,
          'type': 'VEC3',
          'min': [0, 0, 0],
          'max': [1, 0, 1],
        },
      ],
      'bufferViews': [
        {'buffer': 0, 'byteOffset': 0, 'byteLength': 36},
      ],
      'buffers': [
        {'byteLength': 36},
      ],
    }),
  );
  final size = (json.length + 3) & ~3;
  final text = Uint8List(size)
    ..fillRange(0, size, 32)
    ..setAll(0, json);
  Uint8List words(List<int> w) => Uint32List.fromList(w).buffer.asUint8List();
  return Uint8List.fromList([
    ...words([0x46546c67, 2, 28 + size + 36, size, 0x4e4f534a]),
    ...text,
    ...words([36, 0x004e4942]),
    ...numbers.buffer.asUint8List(),
  ]);
}

void main() {
  for (final skinned in [true, false]) {
    test('a file keeps the coat (skinned: $skinned)', () {
      final groom = Groom(strands: 2000, length: .2, joints: 3, drape: .4);
      final coat = growStrands(sphere(skinned: skinned), groom);
      final bytes = writeGroom(
        stamp: 'x',
        settings: groom.toJson(),
        coats: {('Ball', 0): coat},
      );
      // Start at an odd place, like a part of a larger buffer.
      final shifted = Uint8List(bytes.length + 1)..setAll(1, bytes);
      final file = GroomFile(Uint8List.sublistView(shifted, 1));
      expect(file.stamp, 'x');
      final MapEntry(:key, value: back) = file.read().entries.single;
      expect(key, ('Ball', 0));
      expect(off(back.positions, coat.positions), lessThan(1e-4));
      expect(off(back.points, coat.points), lessThan(1e-4));
      expect(off(back.normals, coat.normals), lessThan(1e-3));
      expect(off(back.directions, coat.directions), lessThan(.02));
      expect(off(back.uvs, coat.uvs), lessThan(1e-4));
      expect(back.colors, coat.colors);
      expect(off(back.widths, coat.widths), lessThan(.005));
      expect(off(back.joints, coat.joints), lessThan(.01));
      expect(back.nearest, coat.nearest);
      expect(off(back.shares, coat.shares), lessThan(.01));
      expect(back.guides.rest, coat.guides.rest);
      expect(back.guides.contactJoints, coat.guides.contactJoints);

      final a = Hair(coat), b = Hair(back);
      expect(b.indices, a.indices);
      expect(off(b.fromRoot, a.fromRoot), lessThan(.02));
      expect(bytes.length, lessThan(a.vertices.lengthInBytes / 5));
    });
  }

  test('settings survive JSON and mistakes are named', () {
    final groom = Groom(length: .3, split: 2, comb: Vector3(1, 0, 0));
    final json = jsonDecode(jsonEncode(groom.toJson())) as Map<String, Object?>;
    expect(Groom.fromJson(json).toJson(), groom.toJson());
    expect(Groom.fromJson({}).toJson(), Groom().toJson());
    for (final (wrong, name) in [
      ({'lenght': 1}, 'lenght'),
      ({'strands': 1.5}, 'strands'),
      ({'comb': 2}, 'comb'),
      (
        {
          'tint': [1, 1],
        },
        'tint',
      ),
    ]) {
      expect(
        () => Groom.fromJson(wrong),
        throwsA(
          isA<FormatException>().having((e) => e.message, '', contains(name)),
        ),
      );
    }
  });

  group('buildGrooms', () {
    late Directory app;
    File file(String name) => File('${app.path}/$name');
    final name = grownAsset('assets/a/fur.groom');
    void settings(Map<String, Object?> json) =>
        file('assets/a/fur.groom').writeAsStringSync(jsonEncode(json));

    setUp(() {
      app = Directory.systemTemp.createTempSync('groom');
      Directory('${app.path}/assets/a').createSync(recursive: true);
      file('pubspec.yaml').writeAsStringSync(
        'name: app\nflutter:\n  assets:\n    - $generatedFolder/\n',
      );
      file('assets/a/skin.glb').writeAsBytesSync(triangle('Skin'));
      settings({'model': 'skin.glb', 'strands': 50});
    });
    tearDown(() => app.deleteSync(recursive: true));

    Future<Set<String>> run() async {
      final input = BuildInputBuilder()
        ..setupShared(
          packageRoot: app.uri,
          packageName: 'app',
          outputFile: app.uri.resolve('out.json'),
          outputDirectoryShared: app.uri.resolve('shared/'),
        )
        ..config.setupBuild(linkingEnabled: false);
      final output = BuildOutputBuilder();
      await buildGrooms(buildInput: input.build(), buildOutput: output);
      return {
        for (final uri in BuildOutput(output.json).dependencies)
          uri.path.substring(app.uri.path.length),
      };
    }

    test('grows once, and again after a change', () async {
      expect(
        await run(),
        containsAll(['assets/a/', 'assets/a/fur.groom', 'assets/a/skin.glb']),
      );
      final old = GroomFile(file(name).readAsBytesSync());
      expect(old.read()[('Skin', 0)]!.count, 50);
      final made = DateTime(2020);
      file(name).setLastModifiedSync(made);
      await run();
      expect(file(name).lastModifiedSync(), made);

      settings({'model': 'skin.glb', 'strands': 60});
      await run();
      final now = GroomFile(file(name).readAsBytesSync());
      expect(now.read()[('Skin', 0)]!.count, 60);
      expect(now.stamp, isNot(old.stamp));
    });

    test('a tile covers its square', () async {
      settings({'tile': 2, 'strands': 400, 'length': .1});
      await run();
      final grown = GroomFile(file(name).readAsBytesSync()).read()[tilePart]!;
      expect(grown.count, closeTo(400, 20));
      final quarters = <(bool, bool), int>{};
      for (var i = 0; i < grown.count; i++) {
        final x = grown.positions[3 * i], z = grown.positions[3 * i + 2];
        expect(x.abs(), lessThanOrEqualTo(1));
        expect(z.abs(), lessThanOrEqualTo(1));
        expect(grown.normals[3 * i + 1], 1);
        quarters.update((x > 0, z > 0), (n) => n + 1, ifAbsent: () => 1);
      }
      expect(quarters.values, everyElement(greaterThan(70)));
    });

    test('removes hair whose settings are gone, and nothing else', () async {
      await run();
      final other = file('$generatedFolder/texture.bin')..createSync();
      file('assets/a/fur.groom').deleteSync();
      await run();
      expect(file(name).existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    });

    test('says what is wrong', () async {
      Future<void> fails(Map<String, Object?> json, String why) {
        settings(json);
        return expectLater(
          run(),
          throwsA(predicate((e) => '$e'.contains(why), why)),
        );
      }

      await fails({}, 'either a "model"');
      await fails({'model': 'skin.glb', 'tile': 2}, 'either a "model"');
      await fails({'tile': -2}, 'positive number');
      await fails({'model': 'cat.glb'}, 'there is no "cat.glb"');
      await fails({
        'model': 'skin.glb',
        'parts': ['Tail'],
      }, 'no mesh named "Tail"');
      await fails({'model': 'skin.glb', 'fluff': 1}, 'fluff');
      file('pubspec.yaml').writeAsStringSync('name: app\n');
      await fails({'model': 'skin.glb'}, 'pubspec.yaml');
    });
  });
}
