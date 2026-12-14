import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Lässt einen Würfel richtig würfeln: er springt, kippt um zwei Achsen und dreht sich,
/// solange [rolling] gilt; danach liegt er ruhig. Die Augenzahl wechselt das Spiel selbst.
class TumblingDie extends StatefulWidget {
  const TumblingDie({super.key, required this.rolling, required this.size, required this.child});

  final bool rolling;
  final double size;
  final Widget child;

  @override
  State<TumblingDie> createState() => _TumblingDieState();
}

class _TumblingDieState extends State<TumblingDie> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void initState() {
    super.initState();
    if (widget.rolling) _c.repeat();
  }

  @override
  void didUpdateWidget(TumblingDie old) {
    super.didUpdateWidget(old);
    if (widget.rolling && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.rolling && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        if (!widget.rolling) return child!;
        final t = _c.value;
        final bounce = sin(t * pi).abs(); // Sprung: oben in der Mitte jeder Runde
        final m = Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateX(t * 2 * pi)
          ..rotateY(t * 2 * pi * 0.75 + 0.6)
          ..rotateZ(sin(t * 2 * pi) * 0.5);
        return Transform.translate(
          offset: Offset(sin(t * 2 * pi) * widget.size * 0.12, -bounce * widget.size * 0.3),
          child: Transform.scale(scale: 1 + bounce * 0.12, child: Transform(alignment: Alignment.center, transform: m, child: child)),
        );
      },
    );
  }
}
