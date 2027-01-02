import 'package:flutter/widgets.dart';

import 'animals.dart';
import 'meadow.dart';
import 'studio.dart';

const _ink = Color(0xff22282d), _paper = Color(0xfff3f5f6);

/// Picks the animal and styles its coat.
class Controls extends StatelessWidget {
  const Controls({
    required this.animals,
    required this.shown,
    required this.onShow,
    required this.onChanged,
    required this.studio,
    required this.onSwitch,
    super.key,
  });

  final List<Animal> animals;
  final Animal shown;
  final ValueChanged<Animal> onShow;

  /// Called after a setting of [shown] changed.
  final VoidCallback onChanged;

  final Studio studio;

  /// Called after a change that needs no new hair.
  final VoidCallback onSwitch;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: _paper,
    child: Container(
      width: double.infinity,
      padding: const .all(12),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: .center,
        children: [
          for (final animal in animals)
            _Choice(
              animal.name,
              selected: identical(animal, shown),
              onTap: () => onShow(animal),
            ),
          const SizedBox(width: 12),
          _Choice(
            'Fur',
            selected: shown.furry,
            onTap: () {
              shown.furry = !shown.furry;
              onSwitch();
            },
          ),
          _Choice(
            'Grass',
            selected: studio.grassy,
            onTap: () {
              studio.grassy = !studio.grassy;
              onSwitch();
            },
          ),
          _Choice(
            'Maps',
            selected: shown.mapped,
            onTap: () {
              shown.mapped = !shown.mapped;
              onChanged();
            },
          ),
          _Choice(
            'Motion',
            selected: shown.moving,
            onTap: () {
              shown.moving = !shown.moving;
              onChanged();
            },
          ),
          const SizedBox(width: 12),
          _Dial(
            'Wind',
            value: breeze.velocity.x / 4,
            onEnd: (value) {
              breeze.velocity.setValues(4 * value, 0, 1.5 * value);
              onSwitch();
            },
          ),
          _Dial(
            'Length',
            value: shown.length / 3,
            onEnd: (value) {
              shown.length = 3 * value.clamp(.03, 1);
              onChanged();
            },
          ),
          _Dial(
            'Loft',
            value: shown.loft,
            onEnd: (value) {
              shown.loft = value;
              onChanged();
            },
          ),
          _Dial(
            'Clump',
            value: shown.clump,
            onEnd: (value) {
              shown.clump = value;
              onChanged();
            },
          ),
        ],
      ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice(this.label, {required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? _ink : const Color(0x1422282d),
          borderRadius: .circular(8),
        ),
        child: Padding(
          padding: const .symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(fontSize: 14, color: selected ? _paper : _ink),
          ),
        ),
      ),
    ),
  );
}

/// A slider from 0 to 1 that reports its value when it is let go.
class _Dial extends StatefulWidget {
  const _Dial(this.label, {required this.value, required this.onEnd});

  final String label;
  final double value;
  final ValueChanged<double> onEnd;

  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> {
  static const _width = 120.0;
  double? _dragged;

  void _drag(Offset at) =>
      setState(() => _dragged = (at.dx / _width).clamp(0, 1).toDouble());

  void _end() {
    final value = _dragged;
    setState(() => _dragged = null);
    if (value != null) widget.onEnd(value);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: .min,
    spacing: 8,
    children: [
      Text(widget.label, style: const TextStyle(fontSize: 14, color: _ink)),
      GestureDetector(
        behavior: .opaque,
        onHorizontalDragDown: (details) => _drag(details.localPosition),
        onHorizontalDragUpdate: (details) => _drag(details.localPosition),
        onHorizontalDragEnd: (_) => _end(),
        onHorizontalDragCancel: _end,
        child: SizedBox(
          width: _width,
          height: 32,
          child: CustomPaint(painter: _DialPainter(_dragged ?? widget.value)),
        ),
      ),
    ],
  );
}

class _DialPainter extends CustomPainter {
  const _DialPainter(this.value);

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, x = value.clamp(0, 1) * size.width;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = .round;
    canvas
      ..drawLine(
        Offset(0, y),
        Offset(size.width, y),
        line..color = const Color(0x3322282d),
      )
      ..drawLine(Offset(0, y), Offset(x, y), line..color = _ink)
      ..drawCircle(Offset(x, y), 8, Paint()..color = _ink);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.value != value;
}
