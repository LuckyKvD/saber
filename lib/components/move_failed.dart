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
