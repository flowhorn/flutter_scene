// Assets another package builds into an app, from the hook to the loader.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_scene/build_hooks.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks/hooks.dart';
import 'package:scene_3d/src/generated_assets/generated_tree.dart';

/// Reads assets from the folder of an app, the way a bundle would.
final class _FolderAssets extends AssetSource {
  _FolderAssets(this.root);

  final Uri root;

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File.fromUri(root.resolve(key)).readAsBytesSync());

  @override
  Future<List<String>> listKeys() async => [
    for (final file in Directory.fromUri(
      root.resolve('flutter_scene_generated/'),
    ).listSync().whereType<File>())
      'flutter_scene_generated/${file.uri.pathSegments.last}',
  ];
}

void main() {
  late Directory app;
  var builds = 0;

  setUp(() {
    builds = 0;
    app = Directory.systemTemp.createTempSync('package_assets');
    File.fromUri(app.uri.resolve('pubspec.yaml')).writeAsStringSync(
      'name: app\nflutter:\n  assets:\n    - flutter_scene_generated/\n',
    );
    for (final name in ['a.txt', 'b.txt', 'shared.txt']) {
      File.fromUri(app.uri.resolve(name)).writeAsStringSync(name);
    }
  });
  tearDown(() => app.deleteSync(recursive: true));

  PackageAssetSource shout(String source, {String settings = ''}) =>
      PackageAssetSource(
        source,
        dependencies: const ['shared.txt'],
        settings: settings,
        build: () async {
          builds++;
          final text = File.fromUri(app.uri.resolve(source)).readAsStringSync();
          return utf8.encode(text.toUpperCase());
        },
      );

  Future<BuildOutputBuilder> run(
    List<PackageAssetSource> assets, {
    String kind = 'shout',
  }) async {
    final builder = BuildInputBuilder()
      ..setupShared(
        packageRoot: app.uri,
        packageName: 'app',
        outputFile: app.uri.resolve('output.json'),
        outputDirectoryShared: app.uri.resolve('shared/'),
      )
      ..config.setupBuild(linkingEnabled: false);
    final output = BuildOutputBuilder();
    await buildPackageAssets(
      buildInput: builder.build(),
      buildOutput: output,
      kind: kind,
      assets: assets,
    );
    return output;
  }

  Future<String> load(String source, {String kind = 'shout'}) async {
    final data = await loadPackageAsset(
      kind,
      source,
      bundle: _FolderAssets(app.uri),
    );
    return utf8.decode(Uint8List.sublistView(data));
  }

  test('an app loads what the hook built, by source', () async {
    final output = await run([shout('a.txt'), shout('b.txt')]);
    expect(await load('a.txt'), 'A.TXT');
    expect(await load('b.txt'), 'B.TXT');
    expect(
      output.build().dependencies.map((uri) => uri.pathSegments.last),
      containsAll(['a.txt', 'b.txt', 'shared.txt']),
    );
  });

  test('only what changed is built again', () async {
    final assets = [shout('a.txt'), shout('b.txt')];
    await run(assets);
    await run(assets);
    expect(builds, 2);

    File.fromUri(app.uri.resolve('a.txt')).writeAsStringSync('changed');
    await run(assets);
    expect(builds, 3);
    expect(await load('a.txt'), 'CHANGED');

    File.fromUri(app.uri.resolve('shared.txt')).writeAsStringSync('changed');
    await run(assets);
    expect(builds, 5);

    await run([shout('a.txt', settings: 'v2'), shout('b.txt')]);
    expect(builds, 6);
  });

  test('assets that are no longer listed leave the app', () async {
    await run([shout('a.txt'), shout('b.txt')]);
    await run([shout('a.txt')], kind: 'whisper');
    await run([shout('a.txt')]);
    await expectLater(load('b.txt'), throwsStateError);
    expect(await load('a.txt'), 'A.TXT');
    // Those of another kind are not this step's to remove.
    expect(await load('a.txt', kind: 'whisper'), 'A.TXT');
  });

  test('says what is wrong', () async {
    await expectLater(run([shout('a.txt')], kind: 'A b'), throwsArgumentError);
    await expectLater(
      run([shout('a.txt'), shout('a.txt')]),
      throwsArgumentError,
    );
    await expectLater(run([shout('c.txt')]), throwsException);
    await expectLater(run([shout('../a.txt')]), throwsException);
    File.fromUri(
      app.uri.resolve('pubspec.yaml'),
    ).writeAsStringSync('name: app\n');
    await expectLater(
      run([shout('a.txt')]),
      throwsA(isA<MissingGeneratedAssetEntryException>()),
    );
  });
}
