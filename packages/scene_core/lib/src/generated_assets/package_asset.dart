import 'dart:typed_data';

import 'package:scene_core/src/base/assets.dart';

import 'generated_asset_fetch.dart';
import 'generated_asset_lookup.dart';
import 'generated_assets.dart';

/// Loads what the build step of a package made with `buildPackageAssets`, by
/// the [kind] of that package and the [source] path it was made from.
///
/// Packages wrap this in a loader of their own. Pass [package] to disambiguate
/// when more than one package has an asset for the same source.
///
/// ```dart
/// Future<Path> loadPath(String source) async =>
///     Path.decode(await loadPackageAsset('path', source));
/// ```
/// {@category Assets and loading}
Future<ByteData> loadPackageAsset(
  String kind,
  String source, {
  String? package,
  AssetSource? bundle,
}) async {
  final index = await loadGeneratedAssetIndex(bundle);
  final key = index.resolveKey(
    GeneratedAssetFamily.package,
    packageAssetId(kind, source),
    package: package,
  );
  if (key == null) {
    throw StateError(
      'No $kind for source "$source" was found. '
      '${generatedAssetFixHint('it')}',
    );
  }
  return loadGeneratedAsset(key, bundle: bundle);
}
