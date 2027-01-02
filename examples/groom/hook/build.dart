import 'package:hooks/hooks.dart';
import 'package:scene_groom/build_hooks.dart';

void main(List<String> args) => build(
  args,
  (input, output) => buildGrooms(buildInput: input, buildOutput: output),
);
