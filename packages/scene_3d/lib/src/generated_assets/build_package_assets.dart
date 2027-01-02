/// The build step other packages make their own assets with.
library;

import 'dart:async';
import 'dart:io';

import 'package:hooks/hooks.dart';
import 'package:scene_core/src/generated_assets/generated_assets.dart';

import '../importer/build_cache.dart';
import 'generated_tree.dart';
import 'package_asset_source.dart';

/// Builds [assets] of one [kind] into the app, for a package with a build step
/// of its own. The app loads each with `loadPackageAsset`.
///
/// [kind] names what they are and keeps them apart from those of other
/// packages, like `path` or `voxels`. Pass every asset of that kind. An asset
/// that is no longer in the list is removed from the app.
///
/// Only assets whose files or [PackageAssetSource.settings] changed are built,
/// all at the same time.
///
/// ```dart
/// Future<void> buildPaths(BuildInput input, BuildOutputBuilder output) =>
///     buildPackageAssets(
///       buildInput: input,
///       buildOutput: output,
///       kind: 'path',
///       assets: [
///         PackageAssetSource(
///           'assets/road.svg',
///           settings: 'v1',
///           build: () => encodePath(File('assets/road.svg')),
///         ),
///       ],
///     );
/// ```
Future<void> buildPackageAssets({
  required BuildInput buildInput,
  required BuildOutputBuilder buildOutput,
  required String kind,
  required List<PackageAssetSource> assets,
}) async {
  if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(kind)) {
    throw ArgumentError.value(
      kind,
      'kind',
      'Expected lower case letters, digits and underscores',
    );
  }
  const family = GeneratedAssetFamily.package;
  final options = HookOptions.of(buildInput);
  final root = buildInput.packageRoot;

  File fileOf(String path) {
    if (path.startsWith('../') || path.contains('/../')) {
      throw Exception('The $kind source must be inside the package: $path');
    }
    final file = File.fromUri(root.resolve(path));
    if (!file.existsSync()) throw Exception('No $kind source at $path');
    return file;
  }

  final tree = GeneratedAssetTree.open(
    root,
    buildInput.packageName,
    options: options,
  );
  final ids = <String>{};
  final work = <Future<void> Function()>[];
  for (final asset in assets) {
    final id = packageAssetId(kind, asset.source);
    if (!ids.add(id)) {
      throw ArgumentError('${asset.source} is listed twice');
    }
    final files = [
      for (final path in {asset.source, ...asset.dependencies}) fileOf(path),
    ];
    buildOutput.dependencies.addAll([for (final file in files) file.uri]);
    final stamp = [
      'package $kind ${asset.settings}',
      for (final file in files)
        sourceFingerprint(file, strict: options.strictHashing),
    ].join(' ');
    final uri = tree.fileUri(family, nameId: id, extension: '.$kind');
    final fresh = tree.isFresh(family, id, stamp, [uri]);
    work.add(() async {
      if (!fresh) writeGeneratedBytes(uri, await asset.build());
      tree.recordFile(
        family: family,
        id: id,
        uri: uri,
        stamp: stamp,
        source: asset.source,
      );
    });
  }
  if (assets.isNotEmpty) tree.requireAssetEntry();
  await Future.wait([for (final job in work) job()]);
  for (final id in tree.idsStartingWith(family, packageAssetId(kind, ''))) {
    if (!ids.contains(id)) tree.drop(family, id);
  }
  tree.save();
}
