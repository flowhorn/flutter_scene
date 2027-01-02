part of 'puppy.dart';

typedef _Point = (Vector3 position, Vector3 color);

/// An eyeball in a socket, with lids that close around it.
final class _Eye {
  _Eye(this.side) {
    // The mesh of the lids takes the shape they have when it is made.
    look(0, 0, open: 1);
    socket.addAll([_eyeball, _lids]);
  }

  static const _radius = .031;
  static const _outwards = .38;

  /// -1 for the left and 1 for the right one.
  final double side;

  late final Node socket = Node();

  /// The wet surface mirrors the sun and the sky of the scene.
  late final Node _eyeball = _part(
    _disc(1.75, _iris),
    roughness: .5,
    specular: 0,
    wet: .6,
    wetRoughness: .24,
  );

  static const _rows = 18, _columns = 96;
  static const _count = (_rows + 1) * (_columns + 1);
  final _positions = Float32List(3 * _count),
      _normals = Float32List(3 * _count);
  double _open = double.nan;
  late final MeshGeometry _lidShape = MeshGeometry.fromArrays(
    positions: _positions,
    normals: _normals,
    colors: _lidColors(),
    indices: _grid(_rows, _columns, flip: false),
    storage: GeometryStorage.updatable,
    bounds: Aabb3.minMax(Vector3.all(-.1), Vector3.all(.1)),
  );
  late final Node _lids = Node(
    mesh: Mesh(
      _lidShape,
      PhysicallyBasedMaterial()
        ..metallicFactor = 0
        ..roughnessFactor = .75,
    ),
  );

  /// Turns the eye, with angles seen from the head. [open] is 1 for a relaxed
  /// eye and 0 for a closed one.
  void look(double aside, double above, {required double open}) {
    // The outer corner sits a little lower, which looks gentle. Closed eyes
    // lie flatter in the face.
    final flat = .86 - .12 * (1 - open.clamp(0, 1));
    socket.localTransform = Matrix4.translationValues(side * .0512, .0125, .1)
      ..rotateY(side * _outwards)
      ..rotateZ(-side * .16)
      ..scaleByDouble(1, 1, flat, 1);
    // The eyes sit at the sides of the head, so they meet halfway.
    _eyeball.localTransform = Matrix4.rotationY(aside - .42 * side * _outwards)
      ..rotateX(-above);
    _close(open, above);
  }

  /// How far out a row of the lids is, from their edge to below the fur.
  static double _out(int row) =>
      row < 2 ? 0 : math.pow((row - 1) / (_rows - 1), 1.6).toDouble();

  /// Shapes the lids as a ring around the opening.
  void _close(double open, double above) {
    if ((open - _open).abs() < 1e-3) return;
    final first = _open.isNaN;
    _open = open;
    for (var j = 0; j <= _columns; j++) {
      final around = 2 * math.pi * j / _columns;
      final c = math.cos(around), sn = math.sin(around);
      // The corners are a little pointed, and the upper lid is higher on the
      // side of the nose.
      final arch = math.pow(sn.abs(), 1.25).toDouble();
      final low = -.68 * arch, high = .78 * arch * (1 - .1 * side * c);
      final shut = -.42 * arch;
      final edge = sn > 0
          ? shut + (high - shut) * open
          : shut + (low - shut) * math.min(open * 1.15, 1);
      for (var i = 0; i <= _rows; i++) {
        final q = _out(i);
        final x = .84 * c + (1.72 * c - .84 * c) * q;
        final y = edge + (1.6 * sn - edge) * q;
        // The first row is the inner side, so the edge looks thick.
        final far =
            _radius *
            (i == 0
                ? .99
                : 1.062 +
                      .035 * _rise(q, 0, .1) -
                      // Below the fur around the eye.
                      .14 * _rise(math.sqrt(x * x + y * y), .95, 1.4));
        final k = 3 * (i * (_columns + 1) + j);
        _positions
          ..[k] = far * math.sin(x) * math.cos(y)
          ..[k + 1] = far * math.sin(y)
          ..[k + 2] = far * math.cos(x) * math.cos(y);
      }
    }
    _smoothNormals(_positions, _normals, _rows, _columns);
    if (first) return;
    _lidShape
      ..updatePositions(_positions)
      ..updateNormals(_normals);
  }

  /// A dark edge that turns into the color of the fur.
  static Float32List _lidColors() {
    final colors = <double>[];
    for (var i = 0; i <= _rows; i++) {
      final color = Vector3.zero();
      Vector3.mix(
        Vector3(.014, .008, .006),
        Vector3(.62, .32, .125),
        _rise(_out(i), .04, .13),
        color,
      );
      for (var j = 0; j <= _columns; j++) {
        colors.addAll([...color.storage, 1]);
      }
    }
    return Float32List.fromList(colors);
  }

  /// The color at an angle from the middle of the eye. Puppies have big
  /// pupils, and hardly any white shows.
  static _Point _iris(double angle, double around) {
    const pupil = .52, edge = 1.12;
    final cornea = 1 + .05 * math.exp(-math.pow(angle / .6, 4));
    final inside = ((angle - pupil) / (edge - pupil)).clamp(.0, 1.0);
    final streaks =
        .5 +
        .25 * math.sin(41 * around + 2 * math.sin(7 * around)) +
        .25 * math.sin(67 * around + 3 * inside);
    // Light that falls in from above makes the lower half glow.
    final below = _rise(-math.sin(around), -.5, 1);
    final color = Vector3.zero();
    Vector3.mix(
      Vector3(.045, .016, .007),
      Vector3(.42, .165, .045),
      below * (.75 + .25 * streaks) * (1 - .45 * inside),
      color,
    );
    Vector3.mix(
      Vector3(.003, .002, .002),
      color,
      _rise(angle, .44, .62),
      color,
    );
    // A dark ring around the iris, then the white of the eye.
    Vector3.mix(
      color,
      Vector3(.012, .006, .004),
      _rise(angle, .88, 1.1),
      color,
    );
    Vector3.mix(color, Vector3(.2, .14, .11), _rise(angle, 1.14, 1.28), color);
    return (_direction(angle, around) * (_radius * cornea), color);
  }
}

/// A soft tongue that lies in the lower jaw and bends over the lip.
final class _Tongue {
  _Tongue() {
    bend(hang: .03, droop: 1.45, side: 0);
  }

  static const _rows = 44, _columns = 40;
  static const _count = (_rows + 1) * (_columns + 1);

  /// Lengths of the part inside the mouth and of the bend over the lip, and
  /// half the width.
  static const _inside = .068, _lip = .046, _width = .021;

  final _positions = Float32List(3 * _count),
      _normals = Float32List(3 * _count);
  late final MeshGeometry _shape = MeshGeometry.fromArrays(
    positions: _positions,
    normals: _normals,
    texCoords: _coordinates(),
    colors: _colors(),
    indices: _grid(_rows, _columns, flip: true),
    storage: GeometryStorage.updatable,
    bounds: Aabb3.minMax(Vector3.all(-.3), Vector3.all(.3)),
  );
  bool _shown = false;

  late final Node node = Node(
    mesh: Mesh(
      _shape,
      PhysicallyBasedMaterial(
          baseColorTexture: _skin.color,
          normalTexture: _skin.bumps,
        )
        ..metallicFactor = 0
        ..roughnessFactor = .36
        ..normalScale = .55,
    ),
  );

  /// How far along a row is. Rows get closer together towards the round tip.
  static double _along(int row) => 1.0 - math.pow(1 - row / _rows, 1.7);

  /// The same across the upper and the lower side.
  static Float32List _coordinates() => Float32List.fromList([
    for (var i = 0; i <= _rows; i++)
      for (var j = 0; j <= _columns; j++) ...[
        .5 + .5 * math.cos(2 * math.pi * j / _columns),
        _along(i),
      ],
  ]);

  static Float32List _colors() {
    final colors = <double>[];
    for (var i = 0; i <= _rows; i++) {
      for (var j = 0; j <= _columns; j++) {
        final b = 2 * math.pi * j / _columns;
        final cb = math.cos(b), top = math.sin(b) > 0;
        final color = Vector3.zero();
        // Dark in the throat, and a little paler and pinker at the rim.
        Vector3.mix(
          Vector3(.24, .035, .04),
          Vector3(.66, .17, .19),
          _rise(_along(i), .25, .8),
          color,
        );
        Vector3.mix(
          color,
          Vector3(.76, .27, .28),
          .6 * _rise(cb.abs(), .6, 1) * _rise(_along(i), .4, .8),
          color,
        );
        final groove = top ? math.exp(-60 * cb * cb) : .0;
        final soft = top ? math.exp(-9 * cb * cb) : .5;
        color.scale((1 - .22 * groove) * (1 - .14 * soft));
        colors.addAll([...color.storage, 1]);
      }
    }
    return Float32List.fromList(colors);
  }

  static final ({Texture2D color, Texture2D bumps}) _skin = _makeSkin();

  /// Many small round bumps, and blotches in a slightly different color.
  static ({Texture2D color, Texture2D bumps}) _makeSkin() {
    const width = 384, height = 1152, cell = 7;
    const across = width ~/ cell + 2, down = height ~/ cell + 2;
    final random = math.Random(4);
    final at = Float32List(3 * across * down);
    for (var i = 0; i < at.length; i++) {
      at[i] = random.nextDouble();
    }
    final high = Float32List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final cx = x ~/ cell, cy = y ~/ cell;
        var best = .0;
        for (var i = math.max(0, cx - 1); i <= cx + 1; i++) {
          for (var j = math.max(0, cy - 1); j <= cy + 1; j++) {
            final k = 3 * (j * across + i);
            final dx = x / cell - i - .15 - .7 * at[k];
            final dy = y / cell - j - .15 - .7 * at[k + 1];
            final size = .42 + .25 * at[k + 2];
            final far = (dx * dx + dy * dy) / (size * size);
            if (far < 1) {
              best = math.max(best, (1 - far) * (.55 + .45 * at[k + 2]));
            }
          }
        }
        high[y * width + x] = best;
      }
    }
    double smooth(double x, double y) =>
        math.sin(x + 1.7 * math.sin(.8 * y)) * math.sin(y + 1.3 * math.sin(x));
    final color = Uint8List(4 * width * height);
    final bumps = Uint8List(4 * width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        final left = high[y * width + math.max(x - 1, 0)];
        final right = high[y * width + math.min(x + 1, width - 1)];
        final above = high[math.max(y - 1, 0) * width + x];
        final below = high[math.min(y + 1, height - 1) * width + x];
        final n = Vector3((left - right) * 1.3, (above - below) * 1.3, 1)
          ..normalize();
        final blotch = smooth(x / 41, y / 47) + .5 * smooth(x / 17, y / 19);
        final light = .89 + .07 * high[i] + .03 * blotch;
        color
          ..[4 * i] = (255 * (light + .02)).clamp(0, 255).round()
          ..[4 * i + 1] = (255 * (light - .01 + .02 * blotch))
              .clamp(0, 255)
              .round()
          ..[4 * i + 2] = (255 * light).clamp(0, 255).round()
          ..[4 * i + 3] = 255;
        bumps
          ..[4 * i] = (127.5 + 127.5 * n.x).round()
          ..[4 * i + 1] = (127.5 + 127.5 * n.y).round()
          ..[4 * i + 2] = (127.5 + 127.5 * n.z).round()
          ..[4 * i + 3] = 255;
      }
    }
    return (
      color: Texture2D.fromPixels(color, width, height),
      bumps: Texture2D.fromPixels(
        bumps,
        width,
        height,
        content: TextureContent.normal,
      ),
    );
  }

  /// Lets a part of the length [hang] down behind the lip. [droop] is the angle
  /// it falls at, [tip] what its end bends on top of that, and [side] the angle
  /// it swings out to.
  void bend({
    required double hang,
    required double droop,
    required double side,
    double tip = 0,
  }) {
    final length = _inside + _lip + hang;
    final down = Vector3.zero(), up = Vector3.zero();
    final along = Vector3.zero(), across = Vector3.zero();
    final middle = Vector3(0, -.0195, .03), p = Vector3.zero();
    var last = .0;
    for (var i = 0; i <= _rows; i++) {
      final s = length * _along(i);
      final over = _rise(s, _inside, _inside + _lip);
      final end = _rise(s, length - .018, length);
      final late = _rise(s, _inside + .5 * _lip, length);
      final turn =
          -.01 * (1 - over) + droop * over + tip * late - .3 * end * over;
      // It swings more and more towards the tip and keeps its width.
      final swing = side * _rise(s, _inside + .4 * _lip, length + .01) * 1.3;
      down.setValues(0, -math.sin(turn), math.cos(turn));
      up.setValues(0, math.cos(turn), math.sin(turn));
      along
        ..setFrom(down)
        ..scale(math.cos(swing))
        ..x = math.sin(swing);
      across
        ..setFrom(down)
        ..scale(-math.sin(swing))
        ..x = math.cos(swing);
      middle.addScaled(along, s - last);
      last = s;
      final close = ((s - length + .021) / .021).clamp(.0, 1.0);
      final round = math.sqrt(math.max(.0, 1 - close * close));
      // A little narrower where the lips hold it.
      final wide =
          _width * (.9 - .06 * over * (1 - over) * 4 + .1 * over) * round;
      final thick = (.0078 - .0038 * over) * math.pow(round, .6);
      for (var j = 0; j <= _columns; j++) {
        final b = 2 * math.pi * j / _columns;
        final cb = math.cos(b), sb = math.sin(b);
        // The sides curl up, and a groove runs down the middle.
        final lift =
            thick * sb +
            .004 * cb * cb * round * (1 - .5 * over) -
            (sb > 0 ? .0016 * math.exp(-30 * cb * cb) * round : 0);
        p
          ..setFrom(middle)
          ..addScaled(across, wide * cb)
          ..addScaled(up, lift);
        _positions.setAll(3 * (i * (_columns + 1) + j), p.storage);
      }
    }
    _smoothNormals(_positions, _normals, _rows, _columns, flip: true);
    if (!_shown) {
      _shown = true;
      return;
    }
    _shape
      ..updatePositions(_positions)
      ..updateNormals(_normals);
  }
}

/// A nose with two nostrils that curl outwards. Its back lies in the muzzle
/// and its top runs on into the bridge.
Node _nose() => _part(
  _ball((d) {
    final low = math.max(0.0, -d.y), front = _rise(d.z, 0, .5);
    final x = d.x.abs();
    double spot(double u, double v, double size) =>
        math.exp(-((x - u) * (x - u) + (d.y - v) * (d.y - v)) / (size * size));
    final hole =
        front *
        (spot(.4, -.2, .16) + spot(.54, -.12, .12) + .7 * spot(.68, .02, .09))
            .clamp(.0, 1.0);
    final cleft = math.exp(-160 * d.x * d.x) * front * _rise(-d.y, -.15, .5);
    // Flatter in front than a ball, and long towards the back.
    final deep = d.z > 0
        ? .0135 * math.pow(d.z, .7)
        : .03 * d.z * (1 - .25 * d.y);
    return (
      Vector3(
        .033 * d.x * (1 + .22 * d.y) * (1 + .18 * math.min(d.z, 0)),
        -.0315 +
            (d.y > 0 ? .0185 : .022) * d.y +
            .003 * d.y * d.y * low -
            // The front leans back a little towards the mouth.
            .002 * front,
        .172 + deep + .0035 * d.y * front - .0075 * hole - .0022 * cleft,
      ),
      Vector3(.03, .021, .018) * ((1 - .93 * hole) * (1 - .5 * cleft)),
    );
  }),
  roughness: .5,
  wet: .55,
  wetRoughness: .3,
  bumps: (_Tongue._skin.bumps, 2.2, .5),
);

Vector3 _direction(double angle, double around) => Vector3(
  math.sin(angle) * math.cos(around),
  math.sin(angle) * math.sin(around),
  math.cos(angle),
);

/// A shape for each direction from the middle of a ball.
_Point Function(double, double) _ball(_Point Function(Vector3 d) shape) =>
    (u, v) {
      final a = math.pi * (v - .5), b = 2 * math.pi * u;
      return shape(
        Vector3(
          math.cos(a) * math.cos(b),
          math.sin(a),
          math.cos(a) * math.sin(b),
        ),
      );
    };

/// A round shape from its middle up to an [angle].
_Point Function(double, double) _disc(
  double angle,
  _Point Function(double angle, double around) shape,
) =>
    (u, v) => shape(angle * v, 2 * math.pi * u);

List<int> _grid(int rows, int columns, {required bool flip}) => [
  for (var i = 0; i < rows; i++)
    for (var j = 0; j < columns; j++)
      for (final (down, right)
          in flip
              ? const [(0, 0), (0, 1), (1, 0), (0, 1), (1, 1), (1, 0)]
              : const [(0, 0), (1, 0), (0, 1), (0, 1), (1, 0), (1, 1)])
        (i + down) * (columns + 1) + j + right,
];

/// Normals across a grid whose first and last column meet.
void _smoothNormals(
  Float32List positions,
  Float32List normals,
  int rows,
  int columns, {
  bool flip = false,
}) {
  Vector3 at(int i, int j) {
    final k = 3 * (i * (columns + 1) + j);
    return Vector3(positions[k], positions[k + 1], positions[k + 2]);
  }

  for (var i = 0; i <= rows; i++) {
    for (var j = 0; j <= columns; j++) {
      // All points of a closed end are the same, so look one row further in.
      var row = i;
      Vector3 along() =>
          at(math.min(row + 1, rows), j) - at(math.max(row - 1, 0), j);
      Vector3 across() =>
          at(row, (j + 1) % columns) - at(row, (j + columns - 1) % columns);
      if (across().length2 < 1e-14) row = i == 0 ? 1 : (i == rows ? i - 1 : i);
      final normal = along().cross(across())..normalize();
      if (flip) normal.negate();
      normals.setAll(3 * (i * (columns + 1) + j), normal.storage);
    }
  }
}

/// Scene only compiles a clear layer into materials that ask for it.
final _wet = FmatMaterial.define(
  PhysicallyBasedMaterial.source,
  features: const {
    PhysicallyBasedFeature.clearcoat,
    PhysicallyBasedFeature.normalMap,
  },
);

/// A smooth part of the face from a function of two numbers from 0 to 1. The
/// first one goes all the way round. The second one has to lead to the left of
/// it, seen from outside. [wet] adds a clear layer that mirrors the scene, and
/// [bumps] is a normal map with how often it repeats and how strong it is.
Node _part(
  _Point Function(double u, double v) shape, {
  double roughness = 1,
  double metal = 0,
  double specular = 1,
  double wet = 0,
  double wetRoughness = 0,
  (Texture2D, double repeat, double scale)? bumps,
}) {
  const rows = 72, columns = 96, count = (rows + 1) * (columns + 1);
  final positions = Float32List(3 * count), normals = Float32List(3 * count);
  final colors = Float32List(4 * count)..fillRange(0, 4 * count, 1);
  final coordinates = Float32List(2 * count);
  for (var i = 0, k = 0; i <= rows; i++) {
    for (var j = 0; j <= columns; j++, k++) {
      final (at, color) = shape(j / columns, i / rows);
      positions.setAll(3 * k, at.storage);
      colors.setAll(4 * k, color.storage);
      coordinates
        ..[2 * k] = j / columns * (bumps?.$2 ?? 1)
        ..[2 * k + 1] = i / rows * (bumps?.$2 ?? 1) / 3;
    }
  }
  _smoothNormals(positions, normals, rows, columns);
  return Node(
    mesh: Mesh(
      MeshGeometry.fromArrays(
        positions: positions,
        normals: normals,
        texCoords: coordinates,
        colors: colors,
        indices: _grid(rows, columns, flip: false),
      ),
      PhysicallyBasedMaterial(definition: _wet, normalTexture: bumps?.$1)
        ..metallicFactor = metal
        ..roughnessFactor = roughness
        ..normalScale = bumps?.$3 ?? 1
        ..specular = specular
        ..clearcoat = wet
        ..clearcoatRoughness = wetRoughness,
    ),
  );
}
