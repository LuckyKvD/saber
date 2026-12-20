import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_share.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/ablage_page.dart';

/// „Teilen mit Feder“: Dateien aus anderen Apps landen im festen Ablage-Ordner „Eingang“
/// (verschlüsselt, zurückgelesen und geprüft) und lassen sich dort später in die richtigen Ordner verschieben.
Future<void> receiveSharedFiles(BuildContext context, List<String> paths, {required VoidCallback show}) async {
  if (paths.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!AblageService.unlocked || !AblageService.hasLocation) {
    final setup = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Ablage nicht eingerichtet'),
        content: Text(
          !AblageService.unlocked
              ? 'Die Ablage braucht die aktive Feder-Verschlüsselung. Die Dateien wurden nicht abgelegt.'
              : 'Es ist noch kein Speicherort für die Ablage gewählt. Die Dateien wurden nicht abgelegt.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Schließen')),
          if (AblageService.unlocked) FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Ablage einrichten')),
        ],
      ),
    );
    if (setup == true && context.mounted) {
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const AblagePage()));
    }
    return;
  }
  var cancel = false;
  final msg = ValueNotifier<String>('Lege ${paths.length == 1 ? 'die Datei' : '${paths.length} Dateien'} im Eingang ab …');
  unawaited(
    showDialog<void>(
      useRootNavigator: false,
      barrierDismissible: false,
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Teilen mit Feder'),
        content: ValueListenableBuilder<String>(valueListenable: msg, builder: (_, v, _) => Text(v)),
        actions: [TextButton(onPressed: () => cancel = true, child: const Text('Abbrechen'))],
      ),
    ),
  );
  ImportReport? report;
  String? fail;
  try {
    final store = await AblageService.open();
    final scan = await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value);
    final tmp = (await getTemporaryDirectory()).path;
    report = await AblageShare.addFiles(
      store,
      paths,
      folder: AblageBrowse.inbox,
      existing: scan.docs,
      deleteTemp: (p) => p.startsWith(tmp),
      cancelled: () => cancel,
      onProgress: (i, n, path, done, size) => msg.value = 'Datei ${i + 1} von $n\n${path.split('/').last}',
    );
  } on Object catch (e) {
    fail = '$e';
  } finally {
    if (context.mounted) Navigator.of(context).pop();
    msg.dispose();
  }
  AblageAuto.requestSoon();
  if (fail != null) {
    messenger?.showSnackBar(SnackBar(content: Text('Ablegen nicht möglich: $fail')));
    return;
  }
  final ok = report?.entries.where((e) => e.status == ImportStatus.ok).length ?? 0;
  final bad = report?.entries.where((e) => e.status == ImportStatus.failed).toList() ?? const [];
  messenger?.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(
        bad.isEmpty
            ? (ok == 1 ? 'Im Eingang abgelegt und geprüft.' : '$ok Dateien im Eingang abgelegt und geprüft.')
            : '$ok abgelegt, ${bad.length} fehlgeschlagen: ${bad.first.error}',
      ),
      action: SnackBarAction(label: 'Zeigen', onPressed: show),
    ),
  );
}
