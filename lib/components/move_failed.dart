import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/net_status.dart';

/// Meldung, die man nicht übersehen kann: gespeichert, aber nicht verschoben.
Future<void> showMoveFailed(BuildContext context, String reason) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    key: const Key('move-failed'),
    title: const Text('Nicht verschoben'),
    content: Text('Deine Änderungen sind gespeichert. $reason'),
    actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
  ),
);

const moveOffline = 'Verschieben geht nur mit Verbindung. Bitte versuche es noch einmal, wenn du wieder online bist.';

/// Fragt das System frisch, ob eine Verbindung besteht (Flugmodus).
Future<bool> isOfflineNow() async {
  try {
    await NetStatus.check().timeout(const Duration(seconds: 2));
  } on Object {
    // Dann gilt, was zuletzt bekannt war.
  }
  return NetStatus.offline.value || NetErrors.recentlyOffline;
}

/// Prüft mit sichtbarer Anzeige, ob verschoben werden kann. Wenn nicht, sagt
/// ein Fenster Bescheid, und es wird nichts geändert.
Future<bool> checkMovePossible(BuildContext context, Future<bool> Function() reachable) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Prüfe Verbindung …'))]),
        ),
      ),
    ),
  );
  final ok = !await isOfflineNow() && await reachable();
  navigator.pop();
  if (ok || !context.mounted) return ok;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('move-impossible'),
      title: const Text('Verschieben geht gerade nicht'),
      content: const Text('Keine Verbindung zu Nextcloud. Es wurde nichts geändert.'),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );
  return false;
}
