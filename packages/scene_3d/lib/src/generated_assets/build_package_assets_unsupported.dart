import 'package_asset_source.dart';

/// Build steps run on the native VM only.
Future<void> buildPackageAssets({
  required Object buildInput,
  required Object buildOutput,
  required String kind,
  required List<PackageAssetSource> assets,
}) => throw UnsupportedError('buildPackageAssets runs in a build hook only.');
