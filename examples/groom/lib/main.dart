import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';

import 'animals.dart';
import 'camera.dart';
import 'capture.dart';
import 'controls.dart';
import 'studio.dart';

void main() => runApp(const GroomApp());

/// Writes pictures, a video and timings to this folder and quits.
final _folder = Platform.environment['GROOM_CAPTURE'];

class GroomApp extends StatefulWidget {
  const GroomApp({super.key});

  @override
  State<GroomApp> createState() => _GroomAppState();
}

class _GroomAppState extends State<GroomApp> {
  final _scene = Scene();
  List<Animal> _animals = const [];
  late Animal _shown;
  late final Studio _studio;
  final _start = Stopwatch()..start();

  /// Completes when everything in view has its hair. The scene stays hidden
  /// until then, so no bare model shows up first.
  Future<void> _ready = Future<void>.value();
  bool _hidden = true;
  double _turn = .6, _distance = 2.3, _height = .6;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Scene.initializeStaticResources();
    final studio = _studio = await Studio.load(_scene);
    final animals = [await loadPuppy(), await loadDash(), longHair()];
    for (final animal in animals) {
      _scene.add(animal.stand);
    }
    setState(() {
      _animals = animals;
      _show(animals.first);
    });
    await _ready;
    debugPrint('Ready after ${_start.elapsedMilliseconds} ms');
    // Long hair is the one coat that grows in the app. By now the first animal
    // is on screen.
    for (final animal in animals.skip(1)) {
      await animal.grown;
    }
    if (_folder case final folder?) {
      final parts = Platform.environment['GROOM_PARTS'];
      await capture(
        _scene,
        animals,
        studio,
        folder,
        look: (turn, distance, height) => setState(() {
          _turn = turn;
          _distance = distance;
          _height = height;
        }),
        clips: Platform.environment['GROOM_CLIPS']?.split(',').toSet(),
        parts: parts?.split(',').toSet() ?? {'pictures', 'video', 'times'},
      );
      exit(0);
    }
  }

  void _show(Animal animal) {
    _shown = animal;
    _studio.show(grass: animal.onGrass);
    for (final other in _animals) {
      other.stand.visible = identical(other, animal);
    }
    _hidden = true;
    final ready = _ready = Future.wait([
      animal.grown,
      if (animal.onGrass) _studio.grown,
    ]);
    ready.then((_) {
      if (mounted && identical(ready, _ready)) setState(() => _hidden = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_animals.isEmpty) return const ColoredBox(color: backdrop);
    return Directionality(
      textDirection: .ltr,
      child: ColoredBox(
        color: backdrop,
        child: Column(
          children: [
            Expanded(
              child: Listener(
                behavior: .opaque,
                onPointerMove: (event) => setState(() {
                  _turn -= event.delta.dx * .008;
                  _height = (_height + event.delta.dy * .004).clamp(.05, 2);
                }),
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent) return;
                  setState(() {
                    _distance *= math.exp(event.scrollDelta.dy * .002);
                    _distance = _distance.clamp(.7, 12);
                  });
                },
                child: AnimatedOpacity(
                  opacity: _hidden ? 0 : 1,
                  duration: Duration(milliseconds: _hidden ? 0 : 400),
                  child: SceneView(
                    _scene,
                    cameraBuilder: (_) {
                      final camera = orbit(
                        _turn,
                        _distance,
                        _height,
                        _shown.center,
                      );
                      _shown.look(camera.position);
                      focus(_scene, camera);
                      return camera;
                    },
                  ),
                ),
              ),
            ),
            Controls(
              animals: _animals,
              shown: _shown,
              onShow: (animal) => setState(() => _show(animal)),
              onChanged: () => setState(_shown.grow),
              studio: _studio,
              onSwitch: () => setState(() {}),
            ),
          ],
        ),
      ),
    );
  }
}
