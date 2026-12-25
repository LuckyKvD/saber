import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lang drücken und ziehen ordnet Dinge um: auf ein anderes fallen lassen, und es rückt dorthin.
/// Wird nach dem langen Drücken nicht gezogen, gilt [onStill] (die bisherige Aktion beim Halten).
class DragReorder extends StatefulWidget {
  const DragReorder({super.key, required this.group, required this.id, required this.onMove, required this.child, this.onStill, this.feedback});

  /// Nur Dinge derselben Gruppe lassen sich aufeinander ziehen.
  final String group;
  final String id;
  final void Function(String from, String to) onMove;
  final Widget child;
  final VoidCallback? onStill;
  final Widget? feedback;

  @override
  State<DragReorder> createState() => _DragReorderState();
}

class _DragReorderState extends State<DragReorder> {
  var _way = 0.0;

  @override
  Widget build(BuildContext context) {
    return DragTarget<(String, String)>(
      onWillAcceptWithDetails: (d) => d.data.$1 == widget.group && d.data.$2 != widget.id,
      onAcceptWithDetails: (d) => widget.onMove(d.data.$2, widget.id),
      builder: (context, over, _) => LayoutBuilder(
        builder: (context, box) => LongPressDraggable<(String, String)>(
          data: (widget.group, widget.id),
          hapticFeedbackOnStart: false,
          onDragStarted: () {
            _way = 0;
            HapticFeedback.selectionClick();
          },
          onDragUpdate: (d) => _way += d.delta.distance,
          onDragEnd: (d) {
            if (!d.wasAccepted && _way < 12 && mounted) widget.onStill?.call();
          },
          feedback: Material(
            type: MaterialType.transparency,
            child: Opacity(
              opacity: 0.85,
              child: widget.feedback ?? SizedBox(width: box.hasBoundedWidth ? box.maxWidth : null, child: widget.child),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: widget.child),
          child: over.isEmpty ? widget.child : Opacity(opacity: 0.5, child: widget.child),
        ),
      ),
    );
  }
}

/// [from] rückt an die Stelle von [to].
List<String> moveId(List<String> ids, String from, String to) {
  final i = ids.indexOf(from);
  final j = ids.indexOf(to);
  if (i < 0 || j < 0 || i == j) return List.of(ids);
  return List.of(ids)
    ..removeAt(i)
    ..insert(j, from);
}

/// Wendet die gemerkte Reihenfolge auf die vorhandenen Kennungen an. Neues bleibt an seinem
/// gewohnten Platz, Verschwundenes fällt weg.
List<String> applyOrder(List<String> ids, String saved) {
  List<String> order;
  try {
    order = saved.isEmpty ? const [] : (jsonDecode(saved) as List).cast<String>();
  } on Object {
    order = const [];
  }
  final out = [for (final k in order) if (ids.contains(k)) k];
  for (var i = 0; i < ids.length; i++) {
    if (!out.contains(ids[i])) out.insert(i.clamp(0, out.length).toInt(), ids[i]);
  }
  return out;
}
