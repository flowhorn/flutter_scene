import 'dart:math' as math;

/// Flat in the middle, rising into low hills that hide the edge.
double groundHeight(double x, double z) {
  final r = math.sqrt(x * x + z * z), out = math.max(0.0, r - 4);
  return .0085 * out * out +
      .02 * math.min(out, 3) * (math.sin(.9 * x + 1) + math.cos(.8 * z));
}

/// Smooth random patches from 0 to 1.
double groundPatches(double x, double z) {
  double at(int i, int j) {
    final h = math.sin(i * 127.1 + j * 311.7) * 43758.5453;
    return h - h.floorToDouble();
  }

  final i = x.floor(), j = z.floor();
  double ease(double u) => u * u * (3 - 2 * u);
  final u = ease(x - i), v = ease(z - j);
  return (at(i, j) * (1 - u) + at(i + 1, j) * u) * (1 - v) +
      (at(i, j + 1) * (1 - u) + at(i + 1, j + 1) * u) * v;
}
