import 'dart:typed_data';

import 'package:scene_3d/scene.dart' show AssetNotFoundException, AssetSource;
// The app's own assets are not public yet.
// ignore: implementation_imports
import 'package:scene_core/src/base/assets.dart' show defaultAssetSource;

import 'beside.dart' if (dart.library.js_interop) 'beside_web.dart';
import 'groom.dart';
import 'groom_file.dart';
import 'groom_name.dart';

/// Loads hair that `buildGrooms` grew while the app was built, by the path of
/// its `.groom` file. Nothing grows when the app starts.
///
/// Name the [package] if the file belongs to one.
Future<Groom> loadGroom(
  String path, {
  String? package,
  AssetSource? bundle,
}) async {
  final key = package == null
      ? grownAsset(path)
      : 'packages/$package/${grownAsset(path)}';
  final ByteData data;
  try {
    data = await (bundle ?? defaultAssetSource).load(key);
  } on Object catch (error) {
    throw AssetNotFoundException(
      key,
      'Call buildGrooms in hook/build.dart and list '
      '$generatedFolder/ in the assets ($error)',
    );
  }
  return _read(Uint8List.sublistView(data));
}

Future<Groom> _read(Uint8List bytes) => beside(() {
  final file = GroomFile(bytes);
  return Groom.fromJson(file.settings)..grown = file.read();
});
