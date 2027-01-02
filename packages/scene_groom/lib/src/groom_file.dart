import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'guides.dart';
import 'strands.dart';

/// The mesh part a coat belongs to, by the name of its node and its place in
/// the mesh of that node.
typedef GroomPart = (String node, int part);

/// The part that stands for a tile.
const GroomPart tilePart = ('', 0);

/// Changes whenever files from an older version can't be read any more.
const _version = 1;

/// A file with hair that was grown during the build. It starts with a JSON
/// header, followed by the numbers of each coat in the precision they need.
Uint8List writeGroom({
  required String stamp,
  required Map<String, Object?> settings,
  required Map<GroomPart, Strands> coats,
}) {
  final body = _Writer();
  final parts = [
    for (final MapEntry(key: (node, part), value: coat) in coats.entries)
      {
        'node': node,
        'part': part,
        'count': coat.count,
        'segments': coat.segments,
        'length': coat.length,
        'width': coat.width,
        'center': [...coat.center.storage],
        'size': coat.size,
        'guides': coat.guides.count,
        'points': coat.guides.points,
        'skinned': coat.guides.skinned,
        'drape': coat.guides.drape,
        'ranges': body.coat(coat),
      },
  ];
  final header = utf8.encode(
    jsonEncode({
      'version': _version,
      'stamp': stamp,
      'settings': settings,
      'parts': parts,
    }),
  );
  final start = _even(4 + header.length);
  final numbers = body.take();
  return Uint8List(start + numbers.length)
    ..buffer.asByteData().setUint32(0, header.length, Endian.little)
    ..setAll(4, header)
    ..setAll(start, numbers);
}

/// Reads a file that [writeGroom] wrote.
final class GroomFile {
  GroomFile(Uint8List bytes) : _bytes = bytes {
    if (bytes.length < 4) throw const FormatException('Not a groom file');
    final size = ByteData.sublistView(bytes).getUint32(0, Endian.little);
    if (size > bytes.length - 4) throw const FormatException('Cut off');
    _start = _even(4 + size);
    _header =
        jsonDecode(utf8.decode(Uint8List.sublistView(bytes, 4, 4 + size)))
            as Map<String, Object?>;
    if (_header['version'] != _version) {
      throw const FormatException('Made by another version of scene_groom');
    }
  }

  final Uint8List _bytes;
  late final int _start;
  late final Map<String, Object?> _header;

  /// Names the inputs the file was made from.
  String get stamp => _header['stamp']! as String;

  Map<String, Object?> get settings =>
      _header['settings']! as Map<String, Object?>;

  Map<GroomPart, Strands> read() {
    final from = _Reader(Uint8List.sublistView(_bytes, _start));
    return {
      for (final part in _header['parts']! as List<Object?>)
        ((part! as Map)['node'] as String, (part as Map)['part'] as int):
            _readCoat(from, part),
    };
  }

  static Strands _readCoat(_Reader from, Map<Object?, Object?> part) {
    final center = (part['center']! as List).cast<num>();
    final size = (part['size']! as num).toDouble();
    final coat = Strands(
      part['count']! as int,
      part['segments']! as int,
      guides: Guides(
        part['guides']! as int,
        part['points']! as int,
        skinned: part['skinned']! as bool,
        drape: (part['drape']! as num).toDouble(),
        size: size,
      ),
      length: (part['length']! as num).toDouble(),
      width: (part['width']! as num).toDouble(),
      center: Vector3.array([for (final v in center) v.toDouble()]),
      size: size,
    );
    from
      .._range = 0
      .._ranges = [
        for (final v in part['ranges']! as List) (v as num).toDouble(),
      ];
    _strands(from, coat);
    return coat;
  }
}

int _even(int bytes) => (bytes + 3) & ~3;

/// Writes or reads all numbers of a coat, so both always agree on their order.
void _strands(_Numbers file, Strands coat) {
  final guides = coat.guides;
  file
    ..ranged(coat.positions, 3, wide: true)
    ..units(coat.normals, wide: true)
    ..ranged(coat.uvs, 2, wide: true)
    ..ranged(coat.colors, 4)
    ..ranged(coat.widths, 1)
    ..joints(coat.joints)
    ..ranged(coat.points, 3, wide: true)
    ..units(coat.directions)
    ..whole(coat.nearest)
    ..shares(coat.shares, 3)
    ..exact(guides.rest)
    ..exact(guides.joints)
    ..exact(guides.contacts)
    ..exact(guides.contactJoints);
}

/// The ways numbers are stored. Each takes the list it writes or fills.
abstract base class _Numbers {
  /// The lowest and highest value of each column that [ranged] stores.
  List<double> _ranges = [];

  /// Columns spread over their own range, in 8 bits or [wide] ones in 16. A
  /// column with a single value takes no space.
  void ranged(Float32List values, int columns, {bool wide = false});

  /// Directions, folded onto a square with 8 or 16 bits for each side.
  void units(Float32List values, {bool wide = false});

  /// Four joints and four weights.
  void joints(Float32List values);

  /// Rows of [columns] values that add up to 1, in 8 bits.
  void shares(Float32List values, int columns);

  void whole(Uint16List values);
  void exact(Float32List values);
}

final class _Writer extends _Numbers {
  final _out = BytesBuilder(copy: false);

  void _add(TypedData data) {
    _out
      ..add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))
      ..add(Uint8List(_even(_out.length) - _out.length));
  }

  Uint8List take() => _out.takeBytes();

  /// Adds a coat and returns its ranges.
  List<double> coat(Strands coat) {
    _ranges = [];
    _strands(this, coat);
    return _ranges;
  }

  @override
  void ranged(Float32List values, int columns, {bool wide = false}) {
    final most = wide ? 65535 : 255;
    for (var c = 0; c < columns; c++) {
      var low = double.infinity, high = -low;
      for (var i = c; i < values.length; i += columns) {
        low = math.min(low, values[i]);
        high = math.max(high, values[i]);
      }
      _ranges.addAll([low, high]);
      if (low == high) continue;
      final rows = values.length ~/ columns;
      final List<int> out = wide ? Uint16List(rows) : Uint8List(rows);
      for (var i = 0; i < rows; i++) {
        final value = values[i * columns + c];
        out[i] = ((value - low) / (high - low) * most).round();
      }
      _add(out as TypedData);
    }
  }

  @override
  void units(Float32List values, {bool wide = false}) {
    final most = wide ? 32767 : 127;
    final rows = values.length ~/ 3;
    final List<int> out = wide ? Int16List(2 * rows) : Int8List(2 * rows);
    for (var i = 0; i < rows; i++) {
      final x = values[3 * i], y = values[3 * i + 1], z = values[3 * i + 2];
      final sum = x.abs() + y.abs() + z.abs();
      var u = sum > 0 ? x / sum : .0, v = sum > 0 ? y / sum : .0;
      if (z < 0) {
        (u, v) = ((1 - v.abs()) * _sign(u), (1 - u.abs()) * _sign(v));
      }
      out[2 * i] = (u * most).round();
      out[2 * i + 1] = (v * most).round();
    }
    _add(out as TypedData);
  }

  @override
  void joints(Float32List values) {
    final rows = values.length ~/ 8;
    final names = Uint16List(4 * rows), weights = Float32List(4 * rows);
    for (var i = 0; i < rows; i++) {
      for (var k = 0; k < 4; k++) {
        names[4 * i + k] = values[8 * i + k].toInt();
        weights[4 * i + k] = values[8 * i + 4 + k];
      }
    }
    whole(names);
    shares(weights, 4);
  }

  @override
  void shares(Float32List values, int columns) =>
      _add(Uint8List.fromList([for (final v in values) (v * 255).round()]));

  @override
  void whole(Uint16List values) => _add(values);

  @override
  void exact(Float32List values) => _add(values);
}

final class _Reader extends _Numbers {
  _Reader(Uint8List bytes)
    // Views of 16 and 32 bits need an aligned start.
    : _bytes = bytes.offsetInBytes % 4 == 0 ? bytes : Uint8List.fromList(bytes);

  final Uint8List _bytes;
  int _at = 0, _range = 0;

  (ByteBuffer, int) _take(int bytes) {
    if (_at + bytes > _bytes.length) throw const FormatException('Cut off');
    final start = _bytes.offsetInBytes + _at;
    _at = _even(_at + bytes);
    return (_bytes.buffer, start);
  }

  List<int> _ints(int count, {required bool wide, bool signed = false}) {
    final (buffer, start) = _take(wide ? 2 * count : count);
    return switch ((wide, signed)) {
      (true, true) => buffer.asInt16List(start, count),
      (true, false) => buffer.asUint16List(start, count),
      (false, true) => buffer.asInt8List(start, count),
      (false, false) => buffer.asUint8List(start, count),
    };
  }

  @override
  void ranged(Float32List values, int columns, {bool wide = false}) {
    for (var c = 0; c < columns; c++) {
      final low = _ranges[_range++], high = _ranges[_range++];
      final rows = values.length ~/ columns;
      if (low == high) {
        for (var i = c; i < values.length; i += columns) {
          values[i] = low;
        }
        continue;
      }
      final from = _ints(rows, wide: wide);
      final step = (high - low) / (wide ? 65535 : 255);
      for (var i = 0; i < rows; i++) {
        values[i * columns + c] = low + from[i] * step;
      }
    }
  }

  @override
  void units(Float32List values, {bool wide = false}) {
    final rows = values.length ~/ 3, most = wide ? 32767 : 127;
    final from = _ints(2 * rows, wide: wide, signed: true);
    for (var i = 0; i < rows; i++) {
      var x = from[2 * i] / most, y = from[2 * i + 1] / most;
      final z = 1 - x.abs() - y.abs();
      if (z < 0) {
        (x, y) = ((1 - y.abs()) * _sign(x), (1 - x.abs()) * _sign(y));
      }
      final size = math.sqrt(x * x + y * y + z * z);
      values
        ..[3 * i] = x / size
        ..[3 * i + 1] = y / size
        ..[3 * i + 2] = z / size;
    }
  }

  @override
  void joints(Float32List values) {
    final rows = values.length ~/ 8;
    final names = Uint16List(4 * rows), weights = Float32List(4 * rows);
    whole(names);
    shares(weights, 4);
    for (var i = 0; i < rows; i++) {
      for (var k = 0; k < 4; k++) {
        values[8 * i + k] = names[4 * i + k].toDouble();
        values[8 * i + 4 + k] = weights[4 * i + k];
      }
    }
  }

  @override
  void shares(Float32List values, int columns) {
    final from = _ints(values.length, wide: false);
    for (var i = 0; i < values.length; i += columns) {
      var sum = 0;
      for (var c = 0; c < columns; c++) {
        sum += from[i + c];
      }
      for (var c = 0; c < columns; c++) {
        values[i + c] = sum > 0 ? from[i + c] / sum : 0;
      }
    }
  }

  @override
  void whole(Uint16List values) =>
      values.setAll(0, _ints(values.length, wide: true));

  @override
  void exact(Float32List values) {
    final (buffer, start) = _take(4 * values.length);
    values.setAll(0, buffer.asFloat32List(start, values.length));
  }
}

double _sign(double x) => x < 0 ? -1 : 1;
