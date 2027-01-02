import 'package:hooks/hooks.dart';
import 'package:scene_3d/build_hooks.dart';

void main(List<String> args) => build(
  args,
  (input, output) => buildMaterials(
    buildInput: input,
    buildOutput: output,
    bundleName: 'groom',
  ),
);
