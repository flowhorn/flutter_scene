// Reading a skinned mesh back with its joints.
//
//   flutter test --enable-impeller --enable-flutter-gpu test/skinned_mesh_data_test.dart
import 'dart:typed_data';

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/gpu_available.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final gpuReady = gpuAvailable();

  test('extractMeshData reads the joints of a skinned mesh', () {
    const stride = 26;
    final vertices = Float32List(3 * stride);
    for (var v = 0; v < 3; v++) {
      vertices
        ..[v * stride] = v.toDouble()
        ..setRange(v * stride + 18, v * stride + 22, [v + 1, 7, 0, 0])
        ..setRange(v * stride + 22, v * stride + 26, [.75, .25, 0, 0]);
    }
    final geometry = SkinnedGeometry()..uploadVertexData(vertices, 3, null);
    final data = geometry.extractMeshData();
    expect(data.joints, [1, 7, 0, 0, 2, 7, 0, 0, 3, 7, 0, 0]);
    expect(data.weights, [
      for (var v = 0; v < 3; v++) ...[.75, .25, 0, 0],
    ]);
    // They follow the vertices, whatever space those are in.
    final moved = data.transformed(Matrix4.translationValues(5, 0, 0));
    expect(moved.joints, data.joints);
    expect(moved.weights, data.weights);
    // A soup has other vertices, and drops them.
    expect(data.unweld().joints, isNull);
  }, skip: gpuReady ? false : 'needs --enable-impeller --enable-flutter-gpu');
}
