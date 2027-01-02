/// The folder Scene's build steps write to, which apps list in their assets.
const generatedFolder = 'flutter_scene_generated';

/// Where the hair of a `.groom` file is stored. Scene's manifest only knows
/// its own kinds of assets, so the name has to say it all.
String grownAsset(String path) =>
    '$generatedFolder/groom.${path.replaceAll('/', '__')}.bin';
