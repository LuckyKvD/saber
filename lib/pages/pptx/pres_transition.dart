import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Ein Übergang zwischen zwei Folien zum Zeitpunkt [t] (0 bis 1).
class PresTransition extends StatelessWidget {
  const PresTransition({super.key, required this.kind, required this.t, required this.old, required this.next});
  final String kind;
  final double t;
  final Widget old;
  final Widget next;

  static Matrix4 _turn(double angle) => Matrix4.identity()
    ..setEntry(3, 2, 0.001)
    ..rotateY(angle);

  /// Abgewandte Seiten liegen im Schatten.
  static Widget _shade(Widget child, double dark) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned.fill(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, dark))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (t >= 1) return next;
    final e = Curves.easeInOut.transform(t);
    final children = switch (kind) {
      'push' => [
        FractionalTranslation(translation: Offset(-e, 0), child: old),
        FractionalTranslation(translation: Offset(1 - e, 0), child: next),
      ],
      'wipe' => [old, ClipRect(clipper: _Wipe(e), child: next)],
      // 3D-Würfel: beide Folien sind benachbarte Seiten eines Würfels, der sich
      // dreht. Er rückt dabei nach hinten, damit die Kanten sichtbar werden.
      'cube' => [
        const ColoredBox(color: Colors.black),
        Transform.scale(
          scale: 1 - 0.3 * math.sin(math.pi * e),
          child: Stack(
            fit: StackFit.expand,
            children: [
              FractionalTranslation(
                translation: Offset(-e, 0),
                child: Transform(alignment: Alignment.centerRight, transform: _turn(e * math.pi / 2), child: _shade(old, 0.6 * e)),
              ),
              FractionalTranslation(
                translation: Offset(1 - e, 0),
                child: Transform(alignment: Alignment.centerLeft, transform: _turn(-(1 - e) * math.pi / 2), child: _shade(next, 0.6 * (1 - e))),
              ),
            ],
          ),
        ),
      ],
      // Umblättern: die alte Seite dreht sich um ihre linke Kante weg.
      'page' => [
        next,
        Transform(
          alignment: Alignment.centerLeft,
          transform: _turn(e * math.pi / 2),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              old,
              Positioned.fill(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.35 * e))),
            ],
          ),
        ),
      ],
      'fallin' => [old, FractionalTranslation(translation: Offset(0, Curves.bounceOut.transform(t) - 1), child: next)],
      'fallout' => [
        next,
        FractionalTranslation(
          translation: Offset(0, Curves.easeInCubic.transform(t) * 1.3),
          child: Transform.rotate(angle: t * t * 0.25, child: old),
        ),
      ],
      _ => [old, Opacity(opacity: e, child: next)],
    };
    return Stack(fit: StackFit.expand, children: children);
  }
}

/// Deckt die Folie von rechts nach links auf.
class _Wipe extends CustomClipper<Rect> {
  const _Wipe(this.t);
  final double t;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(size.width * (1 - t), 0, size.width, size.height);

  @override
  bool shouldReclip(_Wipe old) => old.t != t;
}
