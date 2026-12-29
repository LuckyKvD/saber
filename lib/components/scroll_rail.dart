import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Immer sichtbarer Schieber zum Ziehen, für Finger und Maus.
class ScrollRail extends StatefulWidget {
  const ScrollRail({super.key, required this.controller, required this.axis});

  static const size = 16.0;

  final ScrollController controller;
  final Axis axis;

  @override
  State<ScrollRail> createState() => _ScrollRailState();
}

class _ScrollRailState extends State<ScrollRail> {
  ({double max, double view}) _seen = (max: 0, view: 0);

  ({double max, double view}) _metrics() {
    final c = widget.controller;
    if (c.positions.length != 1 || !c.position.hasContentDimensions || !c.position.hasViewportDimension) return (max: 0, view: 0);
    return (max: c.position.maxScrollExtent, view: c.position.viewportDimension);
  }

  /// Der Inhalt wird erst nach dem Aufbau vermessen: bei Abweichung noch einmal zeichnen.
  void _check() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _metrics() != _seen) setState(() {});
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final horizontal = widget.axis == Axis.horizontal;
    return SizedBox(
      width: horizontal ? null : ScrollRail.size,
      height: horizontal ? ScrollRail.size : null,
      child: LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            _seen = _metrics();
            _check();
            final length = horizontal ? box.maxWidth : box.maxHeight;
            final total = _seen.max + _seen.view;
            final thumb = total <= 0 ? length : math.min(length, math.max(40.0, length * _seen.view / total));
            final room = length - thumb;
            final at = _seen.max <= 0 ? 0.0 : (widget.controller.offset / _seen.max).clamp(0.0, 1.0) * room;
            void drag(DragUpdateDetails d) {
              if (room <= 0 || _seen.max <= 0) return;
              final delta = horizontal ? d.delta.dx : d.delta.dy;
              widget.controller.jumpTo((widget.controller.offset + delta * _seen.max / room).clamp(0.0, _seen.max));
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: horizontal ? drag : null,
              onVerticalDragUpdate: horizontal ? null : drag,
              child: ColoredBox(
                color: cs.surfaceContainerHigh,
                child: Stack(
                  children: [
                    Positioned(
                      left: horizontal ? at : 3,
                      top: horizontal ? 3 : at,
                      width: horizontal ? thumb : ScrollRail.size - 6,
                      height: horizontal ? ScrollRail.size - 6 : thumb,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: cs.outline, borderRadius: BorderRadius.circular(5)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
