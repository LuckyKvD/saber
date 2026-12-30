import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai_busy.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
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
    (FindingKind.arzt, Icons.medical_information_outlined, 'Als Arzt-, Klinik- oder sonstigen Bericht ablegen'),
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

/// Fenster mit der fertigen Bewertung und dem Ort, an dem sie liegt.
Future<void> _result(BuildContext context, Finding f) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (d) => AlertDialog(
    key: const Key('finding-ready'),
    icon: const Icon(Icons.task_alt, size: 32),
    title: const Text('Bewertung fertig', textAlign: TextAlign.center),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Text('${f.title}\nDu findest sie unter Gesundheit → Berichte und unter Befunde → ${f.kind.heading}.\n\n${f.text}\n\n${HealthFindings.note}'),
      ),
    ),
    actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
  ),
);

/// Meldet die fertige Bewertung auch dann, wenn die Seite von vorhin schon zu ist.
Future<void> _announce(BuildContext context, Finding f) async {
  if (WidgetsBinding.instance.lifecycleState != null && WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
    try {
      // Ohne Werte und ohne Titel des Befunds.
      await Notices.instance.platform.show(const NoticeRequest(id: 72010, title: 'Befund bewertet', body: 'Die Bewertung liegt unter Gesundheit → Berichte.', channel: NoticeChannel.week, payload: {'k': 'p'}));
    } on Object {
      // Das Fenster unten bleibt.
    }
  }
  final target = context.mounted ? context : kinoNavigatorKey.currentState?.overlay?.context;
  if (target == null || !target.mounted) return;
  await _result(target, f);
}

Future<void> _failed(BuildContext context, Finding f, Object error) async {
  final target = context.mounted ? context : kinoNavigatorKey.currentState?.overlay?.context;
  if (target == null || !target.mounted) return;
  await showDialog<void>(
    context: target,
    useRootNavigator: false,
    builder: (d) => AlertDialog(
      key: const Key('finding-failed'),
      title: const Text('Noch nicht beurteilt'),
      content: Text('${f.title} ist gespeichert, die KI hat aber nicht geantwortet: $error\n\nUnter Gesundheit → Berichte antippen und „Von der KI beurteilen“ wählen.'),
      actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
    ),
  );
}

/// Legt die PDF als Befund ab und fragt, ob die KI sie gleich beurteilen soll.
Future<void> fileAsFinding(BuildContext context, FindingKind kind, List<int> pdf) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text)));
  Finding? added, existing;
  String message;
  try {
    final problem = HealthFindings.check(pdf);
    if (problem != null) {
      message = problem;
    } else {
      final result = await HealthFindings.addShared(kind, DateTime.now(), pdf);
      added = result.added;
      existing = result.existing;
      message = added == null
          ? 'Diese PDF liegt schon als ${result.existing!.title} bei den Befunden.'
          : 'Als „${kind.label}“ abgelegt. Du findest sie unter Gesundheit → Berichte.';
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
        if (added == null && existing != null && existing.text.isNotEmpty)
          TextButton(key: const Key('finding-filed-show'), onPressed: () => unawaited(_result(d, existing!)), child: const Text('Bewertung ansehen')),
        TextButton(onPressed: () => Navigator.pop(d), child: Text(ask ? 'Später' : 'OK')),
        if (ask) FilledButton(key: const Key('finding-filed-assess'), onPressed: () => Navigator.pop(d, true), child: const Text('Jetzt beurteilen')),
      ],
    ),
  );
  if (assess != true) return;
  if (!context.mounted) return;
  unawaited(
    withAiBusy(context, 'Die KI beurteilt den Befund', HealthFindings.assess(added!)).then(
      (f) async {
        HealthFolders.changed.value++;
        say('${f.title} ist beurteilt (Gesundheit → Berichte).');
        await _announce(context, f);
      },
      // Als Fenster: eine kurze Einblendung geht leicht unter, wenn die Seite schon gewechselt ist.
      onError: (Object e) => _failed(context, added!, e),
    ),
  );
}
