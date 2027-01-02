# Groom

A puppy and Dash with fur on a meadow, and long hair, all grown by [scene_groom](../../packages/scene_groom).

![The puppy on the meadow](groom.jpg)

```sh
flutter create . --platforms=macos
flutter run -d macos --profile --enable-flutter-gpu --enable-impeller
```

Drag to look around and scroll to get closer. Turn off **Motion** to see stiff hair, and turn off **Maps** to see what the fur looks like without any images.

The fur and the grass grow while the app is built, from the `.groom` files in `assets/`. [hook/build.dart](hook/build.dart) is all it takes. The long hair grows in the app, because its ball is made in code. So does a new coat after changing **Length**, **Loft**, **Clump** or **Maps**.

The grass is one square of two meters that [Grass](lib/grass.dart) repeats over Scene's terrain.

## Assets

- The puppy and the images in `assets/` are made by code in [zero_scene](https://github.com/flowhorn/zero_scene). Dash is the model in [assets_src](../assets_src).
- The sky is [Klöppenheim 06 (Pure Sky)](https://polyhaven.com/a/kloppenheim_06_puresky) by Greg Zaal and Jarod Guest, [CC0](https://polyhaven.com/license).

## Pictures and timings

Start the app with the path of an existing folder in `GROOM_CAPTURE` to write pictures, video clips and timings there and quit. The clips need ffmpeg.

- `GROOM_PARTS` picks some of `pictures`, `video` and `times`.
- `GROOM_CLIPS` picks some of the clips `run`, `play`, `wind`, `face`, `hair` and `dash`.
