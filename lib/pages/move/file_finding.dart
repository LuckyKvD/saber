import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_folders.dart';

/// Auswahlzeilen für die drei Befundarten; der Rückgabewert ist `finding-<art>`.
List<Widget> findingTiles(BuildContext dialog, String keyPrefix) => [
  const Padding(
    padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Text('In die Gesundheit', style: TextStyle(fontWeight: FontWeight.w700)),
  ),
  for (final (kind, icon, title) in const [
    (FindingKind.labor, Icons.bloodtype_outlined, 'Als Blutwerte ablegen'),
    (FindingKind.ekg, Icons.monitor_heart_outlined, 'Als EKG ablegen'),
    (FindingKind.arzt, Icons.medical_information_outlined, 'Als Arzt- oder Klinikbericht ablegen'),
  ])
    ListTile(key: Key('$keyPrefix-finding-${kind.name}'), leading: Icon(icon), title: Text(title), onTap: () => Navigator.pop(dialog, 'finding-${kind.name}')),
];

/// Vierter Weg: die PDF an einen selbst gewählten Ort kopieren. Rückgabewert `save`.
Widget saveToTile(BuildContext dialog, String keyPrefix) => ListTile(
  key: Key('$keyPrefix-save'),
  leading: const Icon(Icons.save_alt),
  title: const Text('Ziel auswählen …'),
  subtitle: const Text('Ordner im Hauptspeicher oder auf der SD-Karte'),
  onTap: () => Navigator.pop(dialog, 'save'),
);

/// Öffnet die Ordnerauswahl von Android und speichert dort eine Kopie.
Future<void> saveToChosen(BuildContext context, String name, Uint8List pdf) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  String? message;
  try {
    final path = await FilePicker.saveFile(fileName: name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf', bytes: pdf);
    if (path != null) message = 'Gespeichert.';
  } on Object {
    message = 'Die PDF konnte dort nicht gespeichert werden.';
  }
  if (message != null) messenger?.showSnackBar(SnackBar(content: Text(message)));
}

/// Die gewählte Befundart oder `null`, wenn etwas anderes gewählt wurde.
FindingKind? findingChoice(String choice) => FindingKind.values.where((k) => choice == 'finding-${k.name}').firstOrNull;

/// Legt die PDF als Befund ab und fragt, ob die KI sie gleich beurteilen soll.
Future<void> fileAsFinding(BuildContext context, FindingKind kind, List<int> pdf) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text)));
  Finding? added;
  String message;
  try {
    final problem = HealthFindings.check(pdf);
    if (problem != null) {
      message = problem;
    } else {
      final result = await HealthFindings.addShared(kind, DateTime.now(), pdf);
      added = result.added;
      message = added == null
          ? 'Diese PDF liegt schon als ${result.existing!.title} bei den Befunden.'
          : 'Als „${kind.label}“ abgelegt. Du findest sie unter Gesundheit → Befunde.';
      if (added != null) HealthFolders.changed.value++;
    }
  } on Object {
    message = 'Die PDF konnte nicht abgelegt werden.';
  }
  if (!context.mounted) return;
  final ask = added != null && AiClient.configured;
  final assess = await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (d) => AlertDialog(
      key: const Key('finding-filed'),
      title: Text(added == null ? 'Nicht abgelegt' : 'Abgelegt'),
      content: Text(ask ? '$message\n\nJetzt von der KI beurteilen lassen? Dabei geht die ganze PDF an ${AiClient.provider.label}, auch Name und Geburtsdatum darin.' : message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(ask ? 'Später' : 'OK')),
        if (ask) FilledButton(key: const Key('finding-filed-assess'), onPressed: () => Navigator.pop(d, true), child: const Text('Jetzt beurteilen')),
      ],
    ),
  );
  if (assess != true) return;
  say('Die KI beurteilt den Befund. Das kann ein paar Minuten dauern.');
  unawaited(
    HealthFindings.assess(added!).then(
      (f) {
        HealthFolders.changed.value++;
        say('${f.title} ist beurteilt (Gesundheit → Befunde).');
      },
      onError: (Object e) => say('Noch nicht beurteilt: $e'),
    ),
  );
}
