import 'dart:async';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/zoom_slider.dart';

/// Statuszeile unter dem Dokument: Seite der Schreibmarke, Wörter und Zeichen.
/// Gezählt wird mit kurzer Verzögerung, damit Tippen flüssig bleibt.
class DocStatusBar extends StatefulWidget {
  const DocStatusBar({super.key, required this.controller, required this.pages, required this.words, this.state = '', this.zoom});

  /// Vergrößerung; mit ihr erscheint rechts ein Schieber.
  final ValueNotifier<double>? zoom;

  /// Speicherstand (steht rechts, weil es im Menüband keine Titelzeile gibt).
  final String state;

  final QuillController controller;

  /// Seite der Schreibmarke (ab 1) und Seitenzahl; `null`, solange noch nicht umbrochen ist.
  final (int, int)? Function() pages;
  final int Function() words;

  @override
  State<DocStatusBar> createState() => _DocStatusBarState();
}

class _DocStatusBarState extends State<DocStatusBar> {
  Timer? _timer;
  String _text = '';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_later);
    _later();
  }

  @override
  void didUpdateWidget(DocStatusBar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_later);
      widget.controller.addListener(_later);
      _later();
    }
  }

  void _later() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), _count);
  }

  void _count() {
    if (!mounted) return;
    final p = widget.pages();
    final chars = widget.controller.document.length - 1;
    setState(() => _text = [if (p != null) 'Seite ${p.$1} von ${p.$2}', '${widget.words()} Wörter', '$chars Zeichen'].join('   ·   '));
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_later);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('doc-status'),
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Container(
      height: 28,
      width: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(child: Text(_text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
          Text(widget.state, style: const TextStyle(fontSize: 12)),
          if (widget.zoom case final zoom?)
            ValueListenableBuilder<double>(
              valueListenable: zoom,
              builder: (context, v, _) => ZoomSlider(value: v, min: 0.6, max: 4, onChanged: (z) => zoom.value = z),
            ),
        ],
      ),
    ),
  );
}
