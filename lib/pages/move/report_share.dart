import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';

/// Gibt einen Gesundheitsbericht weiter: verschlüsselt in die Ablage oder unverschlüsselt nach außen.
/// Liefert den Hinweis für die Anzeige oder `null`.
Future<String?> shareHealthPdf(BuildContext context, String name, Future<Uint8List> Function() build) async {
  final way = await showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (d) => AlertDialog(
      title: const Text('Bericht weitergeben?'),
      content: const Text('Der Bericht enthält Gesundheitsdaten.\n\nIn der Ablage liegt er verschlüsselt. Beim Teilen nach außen ist er unverschlüsselt.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Abbrechen')),
        TextButton(key: const Key('report-share'), onPressed: () => Navigator.pop(d, 'share'), child: const Text('Extern teilen')),
        FilledButton(key: const Key('report-ablage'), onPressed: () => Navigator.pop(d, 'ablage'), child: const Text('Verschlüsselt ablegen')),
      ],
    ),
  );
  if (way == null || !context.mounted) return null;
  if (way == 'ablage' && (!AblageService.unlocked || !AblageService.hasLocation)) {
    return 'Die Ablage ist noch nicht eingerichtet oder gesperrt (Einstellungen → Ablage).';
  }
  // Schrägstriche und Punkte aus Datumsangaben taugen nicht als Dateiname.
  final file = '${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')}.pdf';
  try {
    final bytes = await build();
    if (way == 'share') {
      if (context.mounted) await FileManager.exportFile(file, bytes, context: context);
      return null;
    }
    final store = await AblageService.open();
    final docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
    await AblageFeder.put(store, name: file, bytes: bytes, folder: 'Gesundheit', existing: docs);
    return 'Verschlüsselt in der Ablage, Ordner „Gesundheit“.';
  } on Object {
    return 'Der Bericht konnte nicht erstellt oder abgelegt werden.';
  }
}

/// Knopf „Als PDF“ für Dialoge; das Ergebnis erscheint als kurzer Hinweis.
Widget reportPdfButton(BuildContext context, String name, Future<Uint8List> Function() build) => TextButton.icon(
  key: const Key('report-pdf'),
  icon: const Icon(Icons.picture_as_pdf_outlined),
  label: const Text('Als PDF'),
  onPressed: () async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final note = await shareHealthPdf(context, name, build);
    if (note != null) messenger?.showSnackBar(SnackBar(content: Text(note)));
  },
);
