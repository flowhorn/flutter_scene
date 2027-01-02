# scene_groom

Hair, fur and grass for any mesh in Scene. It uses Scene's own materials and components, so it works in an ordinary Flutter app and adds nothing to the renderer.

The hair grows while the app is built, and the app only loads it.

## Start

Describe the coat in a `.groom` file next to the model. Paths are relative to the file.

```json
{
  "model": "dog.glb",
  "parts": ["Body"],
  "groomMap": "dog_fur.png",
  "length": 0.05
}
```

`parts` names the nodes that get hair, by default every one with a mesh. The other names are the settings of `Groom`.

Add the step to `hook/build.dart`, and list `flutter_scene_generated/` under `flutter: assets:`.

```dart
import 'package:hooks/hooks.dart';
import 'package:scene_groom/build_hooks.dart';

void main(List<String> args) => build(
  args,
  (input, output) => buildGrooms(buildInput: input, buildOutput: output),
);
```

Load it in the app:

```dart
final dog = await Node.fromGlbAsset('assets/dog.glb');
dog.addComponent(GroomComponent(await loadGroom('assets/dog.groom')));
scene.add(dog);
```

The hair takes its color from the model, follows its skeleton and swings with springs. It grows again only when the settings, the model, a map or the growth code changed. A strand adds 40 to 70 bytes to the app.

## Grow it in the app

Editors and meshes made in code can grow hair without a file:

```dart
dog.addComponent(GroomComponent(Groom()));
```

It appears once it has grown in the background, which takes about a second for a coat and longer for dense ones. Its length adapts to the size of the model.

## Style it

The names are the same in a `.groom` file, where the maps are paths to images.

```dart
Groom(
  length: .05,   // in the units of the mesh
  loft: .6,      // 0 lies flat, 1 stands up
  clump: .5,     // tufts
  groomMap: GroomMap.decode(groomPng),
  combMap: GroomMap.decode(combPng),
)
```

Both maps are ordinary images painted on the texture layout of the model (`TEXCOORD_0`).

| Map | Red | Green | Blue |
| --- | --- | --- | --- |
| `groomMap` | Length, from bare to `length` | Density | Clumping, multiplied with `clump` |
| `combMap` | Left to right in the image | Down to up in the image | Not used |

Middle grey in the comb map makes the hair stand up. Without one, `comb` sets a single direction for the whole model.

Paint the density black where there is no hair, such as eyes, a nose or paws. Hair can also be limited to some mesh parts with `where` on the component.

Long hair needs more pieces and some weight, and grass is a ribbon that is not cut into hairs:

```dart
Groom(length: .5, segments: 10, joints: 5, drape: .75)
Groom(length: .1, width: .01, split: 1, loft: .9)
```

## Move it

```dart
final wind = HairWind(Vector3(2, 0, 0));
dog.addComponent(
  GroomComponent(Groom(), motion: const HairMotion(stiffness: 3), wind: wind),
);
```

`motion` and `wind` can change at any time. Several models can share one `HairWind`, and its gusts travel from one to the next. Long hair looks best with a stiffness near 2. Set `motion` to null for stiff hair. Set `enabled` to false to hide the hair at once and keep it for later.

`touches` takes up to four `HairTouch` places that push the hair aside.

## Repeat it

Hair on the ground, such as grass, does not need a mesh of its own. Give the `.groom` file a `tile` instead of a `model`, the side of a square:

```json
{ "tile": 2, "strands": 8000, "length": 0.2, "width": 0.0125, "split": 1, "segments": 3 }
```

`HairPatch.load` prepares it to be drawn many times. All copies share one mesh, one material and one grid of winds around the camera, so a field of any size takes the memory of one square. The [Grass](../../examples/groom/lib/grass.dart) component of the example places the copies on a terrain.

## How it works

`Groom.strands` ribbons grow on each mesh part, 60,000 by default. The material cuts each into four fine hairs. Far away, fewer and wider ribbons are drawn. The ribbons are stored so that any leading part of them covers the skin evenly.

The first 300 are guides. Each frame the CPU moves them with damped springs. Their roots follow the skeleton, their tips swing behind, and they keep their length and stay above the skin. A small texture carries the result to the material, where every other hair follows the three guides around it. Hair that is out of sight or far away does not move.

The material shades hair as thin, see-through fibres through Scene's `Light()` hook, with a highlight across the strands, a colored one below it and light shining through from behind.

Models that share their meshes and a `Groom` object, such as copies made with `Node.clone`, share the hair but move on their own. 60,000 strands take about 70 MB on the GPU and the same again in memory.

Limits:

- It needs motion vectors for skinned meshes with a `Vertex()` hook, and the joints in `extractMeshData`. Both are separate commits on this branch.
- Hair stays above the skin it lies on. It does not collide with other parts of the body, other hair or other objects.
- Temporal anti-aliasing cuts off soft edges, because Scene keeps or drops whole pixels there. Multisampling, Scene's default where it is available, draws them.
- Only tested on macOS. On Vulkan a material can read last frame's texture in its vertex stage ([flutter#193371](https://github.com/flutter/flutter/issues/193371)), so hair may trail a frame behind.
- Files with hair curves (Alembic, USD or a Blender hair system) can't be imported.
- Morph targets move the skin but not the hair.

The [example](../../examples/groom) shows fur, long hair and grass with live controls.
