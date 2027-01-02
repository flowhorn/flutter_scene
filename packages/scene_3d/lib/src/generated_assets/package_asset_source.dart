import 'dart:async';

/// One asset for `buildPackageAssets` to build.
final class PackageAssetSource {
  /// Describes what [build] makes from [source].
  const PackageAssetSource(
    this.source, {
    this.dependencies = const [],
    this.settings = '',
    required this.build,
  });

  /// The file it is made from, relative to the package. The app loads the asset
  /// by this path.
  final String source;

  /// Other files it is made from, relative to the package.
  final List<String> dependencies;

  /// Everything else the result depends on, such as the version of the code
  /// that makes it. The asset is built again when this or a file changes.
  final String settings;

  /// Makes the bytes the app loads. Runs only when something changed.
  final FutureOr<List<int>> Function() build;
}
