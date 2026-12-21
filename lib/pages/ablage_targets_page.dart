import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_target.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/prefs.dart';

/// Lokale Sicherungsziele der Ablage (SD-Karte, USB-Stick, Ordner im Gerät).
class AblageTargetsPage extends StatefulWidget {
  const AblageTargetsPage({super.key});

  @override
  State<AblageTargetsPage> createState() => _AblageTargetsPageState();
}

class _AblageTargetsPageState extends State<AblageTargetsPage> {
  final _text = ValueNotifier<String>('');
  final _progress = ValueNotifier<(int, int)?>(null);
  bool _busy = false;
  bool _cancel = false;

  static String _when(int ms) {
    if (ms <= 0) return 'noch nie';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _add() async {
    final r = await PdfLabNative.pickTree();
    if (r == null || !mounted) return;
    if (r.uri == stows.ablageTree.value) {
      await _info('Nicht möglich', 'Das Ziel darf nicht der Ablage-Ordner selbst sein.');
      return;
    }
    if (AblageService.targets().any((t) => t.tree == r.uri)) {
      await _info('Schon vorhanden', 'Dieser Ordner ist schon ein Sicherungsziel. Wähle einen anderen oder entferne das alte Ziel.');
      return;
    }
    final enc = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (c) => AlertDialog(
        key: const Key('target-mode'),
        title: Text('Wie soll „${r.name}“ gesichert werden?'),
        content: const Text(
          'Verschlüsselt: Die schon verschlüsselten Dateien werden 1:1 kopiert. Auf dem Stick sieht man weder Namen noch Inhalte. '
          'Zurückholen geht nur mit deinem Feder-Schlüssel.\n\n'
          'Unverschlüsselt: Jede Datei liegt mit echtem Namen im echten Ordner. Jeder, der den Stick hat, kann alles lesen. '
          'Dafür brauchst du Feder nicht, um an deine Dateien zu kommen.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          OutlinedButton(key: const Key('target-plain'), onPressed: () => Navigator.pop(c, false), child: const Text('Unverschlüsselt')),
          FilledButton(key: const Key('target-enc'), onPressed: () => Navigator.pop(c, true), child: const Text('Verschlüsselt')),
        ],
      ),
    );
    if (enc == null || !mounted) return;
    if (!enc) {
      final ok = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (c) => AlertDialog(
          key: const Key('target-plain-warn'),
          icon: const Icon(Icons.warning_amber_rounded),
          title: const Text('Achtung: Klartext'),
          content: Text('Auf „${r.name}“ liegen deine Dokumente ohne jeden Schutz. Bei Verlust oder Diebstahl des Sticks sind sie offen. Nur wählen, wenn du das bewusst willst.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Zurück')),
            FilledButton(key: const Key('target-plain-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Ja, unverschlüsselt')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    AblageService.saveTargets([...AblageService.targets(), AblageTarget(id: id, tree: r.uri, name: r.name, encrypted: enc)]);
    setState(() {});
  }

  Future<void> _info(String title, String text) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (c) => AlertDialog(title: Text(title), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))]),
  );

  Future<void> _run(AblageTarget t, {required bool restore}) async {
    if (restore) {
      final go = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (c) => AlertDialog(
          title: const Text('Zurückholen'),
          content: const Text(
            'Feder holt alle Dateien vom Ziel, die hier fehlen. Jede Datei wird vollständig geprüft. '
            'Es wird nichts gelöscht und nichts überschrieben. Auf einem neuen Gerät brauchst du denselben Feder-Schlüssel.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('target-restore-go'), onPressed: () => Navigator.pop(c, true), child: const Text('Zurückholen')),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _cancel = false;
      _text.value = 'Starte …';
      _progress.value = null;
    });
    String? fail;
    TargetReport? rep;
    try {
      rep = await AblageService.runTarget(
        t,
        restore: restore,
        onStatus: (s) => _text.value = s,
        onProgress: (d, total) => _progress.value = (d, total),
        cancelled: () => _cancel,
      );
    } on Object catch (e) {
      fail = '$e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final lines = <String>[
      if (fail != null) fail else rep!.summary(restore ? 'zurückgeholt' : 'gesichert'),
      if (rep != null && rep.errors.isNotEmpty) ...rep.errors.take(8),
      if (rep != null && rep.errors.length > 8) '… und ${rep.errors.length - 8} weitere',
      if (rep != null && rep.trashed > 0)
        restore
            ? '${rep.trashed} Dokumente liegen noch im Ablage-Papierkorb und fehlen deshalb nicht. Zurück in die Liste: Ablage → Papierkorb → „Wiederherstellen“. Was dort endgültig gelöscht wurde, holt „Zurückholen“ vom Ziel.'
            : '${rep.trashed} Dokumente im Papierkorb sind bei der Klartext-Sicherung nicht dabei (verschlüsselt schon).',
      if (rep != null && rep.cloudOnly > 0) 'Tipp: Stelle „Alles lokal vorhalten“ ein und gleiche ab, dann sind auch diese Dateien dabei.',
    ];
    await _info(fail == null && rep!.ok ? 'Fertig' : 'Bitte prüfen', lines.join('\n'));
    setState(() {});
  }

  Future<void> _remove(AblageTarget t) async {
    final go = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (c) => AlertDialog(
        title: const Text('Ziel entfernen?'),
        content: Text('„${t.name}“ wird nur aus dieser Liste gestrichen. Die Dateien auf dem Stick bleiben unberührt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Entfernen')),
        ],
      ),
    );
    if (go != true) return;
    AblageService.saveTargets([for (final o in AblageService.targets()) if (o.id != t.id) o]);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ts = AblageService.targets();
    return Scaffold(
      appBar: AppBar(title: const Text('Sicherung auf SD / USB')),
      floatingActionButton: FloatingActionButton.extended(key: const Key('target-add'), onPressed: _busy ? null : _add, icon: const Icon(Icons.add), label: const Text('Ziel hinzufügen')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Löscht nie etwas'),
            subtitle: Text('Eine Sicherung kopiert nur hinzu. Was du in Feder löschst, bleibt auf dem Ziel liegen, bis du es dort selbst entfernst.'),
          ),
          if (_busy)
            ValueListenableBuilder<String>(
              valueListenable: _text,
              builder: (context, v, w) => ListTile(
                leading: const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                title: Text(v),
                subtitle: ValueListenableBuilder<(int, int)?>(
                  valueListenable: _progress,
                  builder: (context, p, w) => p == null || p.$2 <= 0 ? const SizedBox.shrink() : LinearProgressIndicator(value: (p.$1 / p.$2).clamp(0, 1).toDouble()),
                ),
                trailing: TextButton(onPressed: () => _cancel = true, child: const Text('Abbrechen')),
              ),
            ),
          if (ts.isEmpty)
            const ListTile(key: Key('target-empty'), title: Text('Noch kein Ziel'), subtitle: Text('Mit „Ziel hinzufügen“ wählst du eine SD-Karte, einen USB-Stick oder einen Ordner.')),
          for (final t in ts)
            Card(
              key: Key('target-${t.id}'),
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(t.encrypted ? Icons.lock_outline : Icons.lock_open, color: t.encrypted ? null : Theme.of(context).colorScheme.error),
                        const SizedBox(width: 8),
                        Expanded(child: Text(t.name, style: Theme.of(context).textTheme.titleMedium)),
                        IconButton(tooltip: 'Ziel entfernen', icon: const Icon(Icons.delete_outline), onPressed: _busy ? null : () => _remove(t)),
                      ],
                    ),
                    Text(t.encrypted ? 'Verschlüsselt (1:1 kopiert)' : 'UNVERSCHLÜSSELT (echte Namen und Ordner)'),
                    Text('Zuletzt: ${_when(t.lastRun)}${t.lastText.isEmpty ? '' : ' · ${t.lastText}'}', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(key: Key('target-run-${t.id}'), onPressed: _busy ? null : () => _run(t, restore: false), icon: const Icon(Icons.save_alt), label: const Text('Jetzt sichern')),
                        if (t.encrypted) OutlinedButton.icon(key: Key('target-restore-${t.id}'), onPressed: _busy ? null : () => _run(t, restore: true), icon: const Icon(Icons.restore), label: const Text('Zurückholen')),
                      ],
                    ),
                    if (!t.encrypted)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('Zurückholen: auf der Ablage-Seite „Ordner importieren“ und den Ordner „Feder-Ablage-Klartext“ auf dem Stick wählen.', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
