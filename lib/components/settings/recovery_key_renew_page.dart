import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/crypto/recovery_renewal.dart';
import 'package:saber/data/crypto/vault_store.dart';
import 'package:saber/data/prefs.dart';

/// Einstellungen → „Neuen Wiederherstellungsschlüssel erzeugen“.
Future<void> showRecoveryRenewPage(BuildContext context, {RecoveryRenewal? renewal}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => RecoveryRenewPage(renewal: renewal)));

enum _Step { intro, show, confirm, done }

class RecoveryRenewPage extends StatefulWidget {
  const RecoveryRenewPage({super.key, this.renewal});

  /// Für Tests austauschbar; sonst Tresor in der Nextcloud und Hauptschlüssel dieser Sitzung.
  final RecoveryRenewal? renewal;

  @override
  State<RecoveryRenewPage> createState() => _RecoveryRenewPageState();
}

Timer? _clipTimer;

class _RecoveryRenewPageState extends State<RecoveryRenewPage> {
  final _pw = TextEditingController();
  final _a = TextEditingController();
  final _b = TextEditingController();
  var _step = _Step.intro;
  var _busy = false;
  var _hide = true;
  String? _error;
  PendingRenewal? _pending;
  List<int> _blocks = const [];

  late final RecoveryRenewal _renewal = widget.renewal ?? RecoveryRenewal(NextcloudVaultStore(), FederSession.masterKey);

  @override
  void dispose() {
    _pw.dispose();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  String _message(Object e) => e is FederCryptoException ? e.message : (e is VaultConflictException ? e.toString() : 'Fehler: $e');

  Future<void> _prepare() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await _renewal.prepare(_pw.text);
      if (!mounted) return;
      setState(() {
        _pending = p;
        _blocks = RecoveryRenewal.pickBlocks(p.recoveryKey);
        _step = _Step.show;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commit() async {
    final p = _pending!;
    final parts = FederCrypto.recoveryKeyBlocks(p.recoveryKey);
    bool ok(TextEditingController c, int i) => c.text.trim().toUpperCase() == parts[i];
    if (!ok(_a, _blocks[0]) || !ok(_b, _blocks[1])) {
      setState(() => _error = 'Die Gruppen stimmen nicht. Bitte prüfe sie am aufgeschriebenen Schlüssel.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _renewal.commit(p, password: _pw.text);
      try {
        stows.recKeyDate.value = DateTime.now().toUtc().toIso8601String();
      } on Object {
        // Nur die Anzeige des Datums; der Tresor ist bereits gespeichert und geprüft.
      }
      if (!mounted) return;
      setState(() {
        _pending = null; // Schlüssel aus dem Speicher der Seite entfernen
        _step = _Step.done;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = '${_message(e)} Der bisherige Schlüssel gilt unverändert weiter.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Zwischenablage nur 60 Sekunden behalten (und nur löschen, wenn noch der Schlüssel darin steht).
  Future<void> _copy(String key) async {
    await Clipboard.setData(ClipboardData(text: key));
    _clipTimer?.cancel();
    _clipTimer = Timer(const Duration(seconds: 60), () async {
      final now = await Clipboard.getData(Clipboard.kTextPlain);
      if (now?.text == key) await Clipboard.setData(const ClipboardData(text: ''));
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kopiert. Die Zwischenablage wird in 60 Sekunden geleert.')));
    }
  }

  Future<void> _print(String key) async {
    final doc = pw.Document();
    final now = DateTime.now();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Feder - Wiederherstellungsschluessel', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.Text('Erzeugt am ${now.day}.${now.month}.${now.year}'),
            pw.SizedBox(height: 20),
            pw.Text(key, style: pw.TextStyle(font: pw.Font.courier(), fontSize: 18)),
            pw.SizedBox(height: 20),
            pw.Text('Getrennt vom Geraet aufbewahren, zum Beispiel im Safe. Wer diesen Schluessel und eine Kopie des Tresors hat, kommt an alle Daten. Frueher gedruckte Schluessel sind fuer den aktuellen Tresor ungueltig.'),
          ],
        ),
      ),
    );
    await Printing.layoutPdf(name: 'Feder-Wiederherstellungsschluessel', onLayout: (_) async => doc.save());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final key = _pending?.recoveryKey;
    final children = <Widget>[];
    switch (_step) {
      case _Step.intro:
        children
          ..add(const Text(
            'Der neue Schlüssel ersetzt den bisherigen für den aktuellen Tresor. Deine Dateien werden dafür nicht neu verschlüsselt, '
            'das Passwort bleibt gleich.',
          ))
          ..add(const SizedBox(height: 12))
          ..add(Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(8)),
            child: Text(
              'Wichtig: Brauchst du einen neuen Schlüssel, weil der alte in falsche Hände geraten sein könnte, reicht das allein nicht. '
              'Ältere Kopien des Tresors (Nextcloud-Dateiversionen, Papierkorb, alte Sicherungen) lassen sich weiter mit dem alten Schlüssel öffnen. '
              'Dann ist ein kompletter Schlüsselwechsel mit Neuverschlüsselung nötig.',
              style: TextStyle(color: cs.onErrorContainer),
            ),
          ))
          ..add(const SizedBox(height: 16))
          ..add(TextField(contextMenuBuilder: federContextMenu, 
            key: const Key('renew-password'),
            controller: _pw,
            obscureText: _hide,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Aktuelles Passwort',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
            ),
            onChanged: (_) => setState(() {}),
          ))
          ..add(const SizedBox(height: 12))
          ..add(FilledButton(key: const Key('renew-prepare'), onPressed: _busy || _pw.text.isEmpty ? null : _prepare, child: _busy ? const _Spin() : const Text('Neuen Schlüssel erzeugen')));
      case _Step.show:
        children
          ..add(const Text('Schreibe den Schlüssel auf oder drucke ihn aus und bewahre ihn getrennt vom Gerät auf. Er wird nur jetzt angezeigt.'))
          ..add(const SizedBox(height: 16))
          ..add(Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: cs.outline), borderRadius: BorderRadius.circular(8)),
            child: SelectableText(contextMenuBuilder: federContextMenu, key!, key: const Key('renew-key'), style: const TextStyle(fontFamily: 'monospace', fontSize: 18, height: 1.5)),
          ))
          ..add(Wrap(
            spacing: 8,
            children: [
              TextButton.icon(icon: const Icon(Icons.print), label: const Text('Drucken / als PDF'), onPressed: () => _print(key)),
              TextButton.icon(icon: const Icon(Icons.copy), label: const Text('Kopieren (60 s)'), onPressed: () => _copy(key)),
            ],
          ))
          ..add(const SizedBox(height: 12))
          ..add(FilledButton(key: const Key('renew-next'), onPressed: () => setState(() => _step = _Step.confirm), child: const Text('Aufgeschrieben, weiter')));
      case _Step.confirm:
        children
          ..add(Text('Zur Kontrolle: Tippe die Gruppen ${_blocks[0] + 1} und ${_blocks[1] + 1} (von links gezählt, je fünf Zeichen) von deinem Zettel ab.'))
          ..add(const SizedBox(height: 12))
          ..add(TextField(contextMenuBuilder: federContextMenu, key: const Key('renew-a'), controller: _a, autocorrect: false, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: 'Gruppe ${_blocks[0] + 1}', border: const OutlineInputBorder())))
          ..add(const SizedBox(height: 12))
          ..add(TextField(contextMenuBuilder: federContextMenu, key: const Key('renew-b'), controller: _b, autocorrect: false, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: 'Gruppe ${_blocks[1] + 1}', border: const OutlineInputBorder())))
          ..add(const SizedBox(height: 12))
          ..add(FilledButton(key: const Key('renew-commit'), onPressed: _busy ? null : _commit, child: _busy ? const _Spin() : const Text('Speichern')))
          ..add(TextButton(onPressed: _busy ? null : () => setState(() => _step = _Step.show), child: const Text('Zurück zum Schlüssel')));
      case _Step.done:
        children
          ..add(const Icon(Icons.check_circle, size: 48))
          ..add(const SizedBox(height: 12))
          ..add(const Text('Der neue Wiederherstellungsschlüssel ist gespeichert und geprüft. Der bisherige Schlüssel öffnet den aktuellen Tresor nicht mehr.', key: Key('renew-done')))
          ..add(const SizedBox(height: 16))
          ..add(FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fertig')));
    }
    if (_error != null) {
      children
        ..add(const SizedBox(height: 12))
        ..add(Text(_error!, key: const Key('renew-error'), style: TextStyle(color: cs.error)));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Neuer Wiederherstellungsschlüssel')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: children)),
    );
  }
}

class _Spin extends StatelessWidget {
  const _Spin();
  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}
