import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart';

import 'animals.dart';
import 'camera.dart';
import 'meadow.dart';
import 'studio.dart';

typedef _Clip = ({
  String file,
  String animal,
  double start,
  double seconds,
  double turn,
  double pan,
  double distance,
  double height,
  double wind,
});

const _clips = <_Clip>[
  (
    file: 'run',
    animal: 'Puppy',
    start: 0,
    seconds: 7.2,
    turn: .9,
    pan: 2 * math.pi - .4,
    distance: 2.1,
    height: .7,
    wind: 1,
  ),
  (
    file: 'play',
    animal: 'Puppy',
    start: 7.2,
    seconds: 4.8,
    turn: .5,
    pan: .3,
    distance: 1.7,
    height: .75,
    wind: 1,
  ),
  (
    file: 'wind',
    animal: 'Puppy',
    start: 8.8,
    seconds: 5,
    turn: -.5,
    pan: .25,
    distance: 4.2,
    height: 1.2,
    wind: 1.6,
  ),
  (
    file: 'face',
    animal: 'Puppy',
    start: 5.6,
    seconds: 4,
    turn: .25,
    pan: .5,
    distance: 1.25,
    height: .85,
    wind: 1,
  ),
  (
    file: 'hair',
    animal: 'Long hair',
    start: 0,
    seconds: 3.5,
    turn: .3,
    pan: 0,
    distance: 2.5,
    height: .75,
    wind: 0,
  ),
  (
    file: 'dash',
    animal: 'Dash',
    start: 0,
    seconds: 3.5,
    turn: .3,
    pan: .5,
    distance: 2.1,
    height: .7,
    wind: .8,
  ),
];

/// Writes pictures, a video and timings to [folder] with a fixed time step.
/// Only the wind differs between runs. The video needs ffmpeg.
Future<void> capture(
  Scene scene,
  List<Animal> animals,
  Studio studio,
  String folder, {
  required Set<String> parts,
  Set<String>? clips,
  required void Function(double turn, double distance, double height) look,
}) async {
  void show(Animal? animal) {
    for (final other in animals) {
      other.stand.visible = identical(other, animal);
    }
    studio.show(grass: animal?.onGrass ?? true);
  }

  // Draws at twice the size, so single hairs stay smooth.
  const width = 1920, height = 1200;
  SceneCapture film(Camera camera) => SceneCapture(
    scene,
    view: RenderView(camera: camera, renderScale: 2),
    width: width,
    height: height,
    backgroundColor: backdropRgba,
  );
  void follow(
    Animal animal,
    PerspectiveCamera camera,
    double turn,
    double far,
    double high,
  ) {
    final next = orbit(turn, far, high, animal.center);
    camera
      ..position = next.position
      ..target = next.target;
    focus(scene, camera);
    animal.look(camera.position);
  }

  final log = File('$folder/times.txt').openWrite();
  if (parts.contains('pictures')) {
    for (final (name, label, time, turn, distance, high) in const [
      ('Puppy', 'rest', 6.0, .5, 1.9, .75),
      ('Puppy', 'face', 9.3, .45, 1.15, .8),
      ('Puppy', 'profile', 10.6, 1.5, 1.2, .8),
      ('Puppy', 'run', 2.6, 1.9, 2.0, .6),
      ('Puppy', 'side', 9.2, 1.6, 1.7, .6),
      ('Dash', 'front', .3, .4, 2.0, .7),
      ('Long hair', 'front', .3, .4, 2.5, .7),
    ]) {
      final animal = animals.firstWhere((animal) => animal.name == name)
        ..restart(time);
      show(animal);
      final camera = orbit(turn, distance, high);
      final shot = film(camera);
      await shot.prepare();
      for (var i = 0; i < 12; i++) {
        follow(animal, camera, turn, distance, high);
        await shot.next();
      }
      follow(animal, camera, turn, distance, high);
      await _write(await shot.next(), '$folder/$name-$label.png');
      shot.dispose();
    }
  }
  if (parts.contains('video')) {
    for (final clip in _clips) {
      if (clips != null && !clips.contains(clip.file)) continue;
      final animal = animals.firstWhere((animal) => animal.name == clip.animal)
        ..restart(clip.start);
      show(animal);
      breeze.velocity.setValues(2.2 * clip.wind, 0, .8 * clip.wind);
      final ffmpeg = await Process.start('ffmpeg', [
        ...'-y -loglevel error -f rawvideo -pix_fmt rgba'.split(' '),
        ...'-s ${width}x$height -r 60 -i - -c:v libx264 -preset fast'.split(
          ' ',
        ),
        ...'-crf 12 -pix_fmt yuv420p $folder/${clip.file}.mp4'.split(' '),
      ]);
      unawaited(ffmpeg.stderr.forEach(stderr.add));
      final camera = orbit(clip.turn, clip.distance, clip.height);
      final shot = film(camera);
      await shot.prepare();
      for (var i = 0; i < clip.seconds * 60; i++) {
        final turn = clip.turn + clip.pan * i / (clip.seconds * 60);
        follow(animal, camera, turn, clip.distance, clip.height);
        ffmpeg.stdin.add((await shot.next()).rgba);
        if (i % 4 == 0) await ffmpeg.stdin.flush();
      }
      shot.dispose();
      await ffmpeg.stdin.close();
      if (await ffmpeg.exitCode != 0) {
        log.writeln('ffmpeg failed for ${clip.file}');
      }
    }
    breeze.velocity.setValues(1.3, 0, .5);
  }
  if (parts.contains('times')) {
    final puppy = animals.firstWhere((animal) => animal.name == 'Puppy');
    show(puppy);
    final crowd = <Node>[];
    for (final count in [1, 10]) {
      while (crowd.length < count - 1) {
        final i = crowd.length + 1;
        final other = puppy.follower(
          Vector3(1.4 * (i % 5) - 2.8, 0, -1.5 * (i ~/ 5)),
        );
        crowd.add(other);
        scene.add(other);
      }
      look(0, count == 1 ? 2.1 : 5.5, 1.3);
      for (final moving in [true, false]) {
        puppy.moving = moving;
        for (final node in [puppy.stand, ...crowd]) {
          puppy.setMotion(node);
        }
        while (![puppy.stand, ...crowd].every(Animal.ready)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        puppy.restart(6);
        final shot = SceneCapture(
          scene,
          view: RenderView(camera: orbit(0, count == 1 ? 2.1 : 5.5, 1.3)),
          width: 1920,
          height: 1080,
          backgroundColor: backdropRgba,
        );
        await shot.prepare();
        final update = <double>[], draw = <double>[];
        for (var i = 0; i < 240; i++) {
          final watch = Stopwatch()..start();
          shot.skip(1);
          update.add(watch.elapsedMicroseconds / 1000);
          watch.reset();
          final frame = await shot.next();
          draw.add(watch.elapsedMicroseconds / 1000);
          if (i == 239) {
            await _write(frame, '$folder/crowd-$count-$moving.png');
          }
        }
        shot.dispose();
        log.writeln(
          '$count puppies, motion $moving: '
          'update ${_median(update)} ms, frame with readback '
          '${_median(draw)} ms, live ${await _liveRate()} fps',
        );
      }
    }
  }
  await log.close();
}

/// Frames the app shows in a second, measured over four.
Future<String> _liveRate() async {
  final shown = <int>[];
  void record(List<ui.FrameTiming> frames) => shown.addAll([
    for (final frame in frames) frame.timestampInMicroseconds(.rasterFinish),
  ]);
  await Future<void>.delayed(const Duration(seconds: 1));
  SchedulerBinding.instance.addTimingsCallback(record);
  await Future<void>.delayed(const Duration(seconds: 4));
  SchedulerBinding.instance.removeTimingsCallback(record);
  if (shown.length < 2) return 'no';
  final seconds = (shown.last - shown.first) / 1e6;
  return ((shown.length - 1) / seconds).toStringAsFixed(0);
}

String _median(List<double> times) =>
    ((times.skip(40).toList()..sort())[100]).toStringAsFixed(2);

Future<void> _write(CapturedFrame frame, String path) async {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    frame.rgba,
    frame.width,
    frame.height,
    .rgba8888,
    done.complete,
  );
  final data = await (await done.future).toByteData(format: .png);
  await File(path).writeAsBytes(data!.buffer.asUint8List());
}
