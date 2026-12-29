import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Laufbalken mit mitlaufender Zeit: man sieht, dass noch gearbeitet wird.
class AiBusy extends StatefulWidget {
  const AiBusy({super.key});

  @override
  State<AiBusy> createState() => _AiBusyState();
}

class _AiBusyState extends State<AiBusy> {
  var _seconds = 0;
  late final Timer _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _seconds++));

  @override
  void initState() {
    super.initState();
    _timer.isActive; // startet die Uhr
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LinearProgressIndicator(),
      const SizedBox(height: 8),
      Text('Läuft seit ${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}', key: const Key('ai-busy-time')),
    ],
  );
}

/// Zeigt während [work] ein Fenster mit Fortschritt. Es schließt sich selbst; „Ausblenden“ lässt die Arbeit weiterlaufen.
Future<T> withAiBusy<T>(BuildContext context, String title, Future<T> work) {
  unawaited(showDialog<void>(context: context, useRootNavigator: false, barrierDismissible: false, builder: (_) => _AiBusyDialog(title: title, work: work)));
  return work;
}

class _AiBusyDialog extends StatefulWidget {
  const _AiBusyDialog({required this.title, required this.work});
  final String title;
  final Future<Object?> work;

  @override
  State<_AiBusyDialog> createState() => _AiBusyDialogState();
}

class _AiBusyDialogState extends State<_AiBusyDialog> {
  var _closed = false;

  @override
  void initState() {
    super.initState();
    // Den Fehler behandelt der Aufrufer; hier wird nur geschlossen.
    widget.work.then((_) => _close(), onError: (Object _) => _close());
  }

  void _close() {
    if (!mounted || _closed) return;
    _closed = true;
    final route = ModalRoute.of(context);
    if (route != null) Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const Key('ai-busy'),
    title: Text(widget.title),
    content: const AiBusy(),
    actions: [
      TextButton(
        key: const Key('ai-busy-hide'),
        onPressed: () {
          _closed = true;
          Navigator.pop(context);
        },
        child: const Text('Ausblenden'),
      ),
    ],
  );
}
