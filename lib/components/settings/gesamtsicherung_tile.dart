import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:cryptography/cryptography.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/gesamtsicherung.dart';
import 'package:saber/data/gesamtsicherung_service.dart';
import 'package:saber/data/gesamtsicherung_reminder.dart';
import 'package:saber/data/prefs.dart';

/// Einstellungen: verschlüsselte Gesamtsicherung erstellen und Zielordner wählen.
class GesamtsicherungTile extends StatefulWidget {
  const GesamtsicherungTile({super.key});

  @override
  State<GesamtsicherungTile> createState() => _GesamtsicherungTileState();
}

class _GesamtsicherungTileState extends State<GesamtsicherungTile> {
  var _busy = false;
  final _msg = ValueNotifier<String>('');
  var _progressOpen = false;

  /// Dialog, der während der Arbeit offen bleibt und den Fortschritt zeigt (nicht wegwischbar).
  void _showProgress(String title) {
    _msg.value = 'Start …';
    _progressOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(title),
            content: Row(
              children: [
                const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)),
                const SizedBox(width: 20),
                Expanded(
                  child: ValueListenableBuilder<String>(valueListenable: _msg, builder: (_, v, _) => Text(v, key: const Key('gs-progress'))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _hideProgress() {
    if (!_progressOpen) return;
    _progressOpen = false;
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _result(String title, String text) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(text, key: const Key('gs-result'))),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    _showProgress('Gesamtsicherung wird erstellt');
    String? title, text;
    try {
      final r = await GesamtsicherungService.createAndSave(status: (s) => _msg.value = s);
      if (r == null) {
        title = 'Abgebrochen';
        text = 'Es wurde nichts gespeichert.';
      } else {
        title = 'Gesamtsicherung erstellt und geprüft';
        text = '${r.manifest.files.length} Dateien, ${(r.manifest.totalBytes / 1048576).toStringAsFixed(1)} MB (unverschlüsselt gerechnet).\nOrt: ${r.where}';
      }
    } on Object catch (e) {
      title = 'Sicherung fehlgeschlagen';
      text = '${e is FederCryptoException ? e.message : e}';
    } finally {
      _hideProgress();
      if (mounted) setState(() => _busy = false);
    }
    await _result(title, text);
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked == null || picked.isEmpty ? null : picked.first.path;
    if (path == null || !mounted) return;
    final zip = File(path);
    try {
      await Gesamtsicherung.readVault(zip);
    } on FederCryptoException catch (e) {
      await _result('Keine Gesamtsicherung', e.message);
      return;
    }
    if (!mounted) return;
    final secret = await _askSecret();
    if (secret == null || !mounted) return;
    setState(() => _busy = true);
    _showProgress('Sicherung wird geöffnet');
    _msg.value = 'Schlüssel wird geprüft (kann einige Sekunden dauern) …';
    ({SecretKey master, SicherungManifest manifest})? u;
    String? failure;
    try {
      u = await GesamtsicherungService.unlock(zip, password: secret.useKey ? null : secret.text, recoveryKey: secret.useKey ? secret.text : null);
    } on Object catch (e) {
      failure = '${e is FederCryptoException ? e.message : e}';
    } finally {
      _hideProgress();
    }
    if (u == null) {
      if (mounted) setState(() => _busy = false);
      await _result('Öffnen fehlgeschlagen', failure ?? 'Unbekannter Fehler.');
      return;
    }
    if (!mounted) return;
    final mode = await _askMode(u.manifest);
    if (mode == null || !mounted) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    _showProgress('Sicherung wird eingespielt');
    String title, text;
    try {
      final r = await GesamtsicherungService.restore(zip, u.master, u.manifest, mode, status: (s) => _msg.value = s);
      title = 'Fertig';
      text = '${r.restored} Dateien wiederhergestellt, ${r.skipped} übersprungen.';
    } on Object catch (e) {
      title = 'Einspielen fehlgeschlagen';
      text = '${e is FederCryptoException ? e.message : e}';
    } finally {
      _hideProgress();
      if (mounted) setState(() => _busy = false);
    }
    await _result(title, text);
  }

  Future<({bool useKey, String text})?> _askSecret() {
    var useKey = false;
    final c = TextEditingController();
    return showDialog<({bool useKey, String text})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Sicherung öffnen'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Es gilt das Passwort bzw. der Wiederherstellungsschlüssel vom Tag der Sicherung.'),
              const SizedBox(height: 12),
              TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('gs-secret'),
                controller: c,
                obscureText: !useKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(labelText: useKey ? 'Wiederherstellungsschlüssel' : 'Passwort', border: const OutlineInputBorder()),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Wiederherstellungsschlüssel statt Passwort'),
                value: useKey,
                onChanged: (v) => set(() => useKey = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, (useKey: useKey, text: c.text)), child: const Text('Öffnen')),
          ],
        ),
      ),
    );
  }

  Future<RestoreMode?> _askMode(SicherungManifest m) {
    var mode = RestoreMode.newer;
    final when = m.created.toLocal().toString().substring(0, 16);
    return showDialog<RestoreMode>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final p = GesamtsicherungService.plan(m, mode);
          return AlertDialog(
            title: const Text('Was soll eingespielt werden?'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sicherung vom $when mit ${m.files.length} Dateien.'),
                  const SizedBox(height: 8),
                  RadioGroup<RestoreMode>(
                    groupValue: mode,
                    onChanged: (v) => set(() => mode = v ?? mode),
                    child: const Column(
                      children: [
                        RadioListTile<RestoreMode>(value: RestoreMode.missing, title: Text('Nur Fehlendes ergänzen')),
                        RadioListTile<RestoreMode>(value: RestoreMode.newer, title: Text('Fehlendes und Neueres aus der Sicherung')),
                        RadioListTile<RestoreMode>(value: RestoreMode.all, title: Text('Alles ersetzen')),
                      ],
                    ),
                  ),
                  Text('${p.restore} Dateien werden geschrieben (${p.overwrite} davon überschrieben), ${p.skip} bleiben unverändert.', key: const Key('gs-plan')),
                  if (p.localNewer > 0)
                    Text(
                      'Achtung: ${p.localNewer} Dateien sind auf diesem Gerät neuer als in der Sicherung und würden auf den älteren Stand zurückgesetzt.',
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  if (mode != RestoreMode.missing) const Text('Vorher wird der jetzige Stand automatisch lokal gesichert.'),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
              FilledButton(onPressed: p.restore == 0 ? null : () => Navigator.pop(ctx, mode), child: const Text('Einspielen')),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!(stows.loggedIn && FederSession.isUnlocked)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([stows.gesamtDir, stows.gesamtLast]),
      builder: (context, _) {
        final last = stows.gesamtLast.value;
        final dir = stows.gesamtDir.value;
        return Column(
          children: [
            SettingsButton(
              title: 'Verschlüsselte Gesamtsicherung erstellen',
              subtitle: _busy
                  ? 'Läuft …'
                  : 'Alle Dateien, Namen und Inhalte verschlüsselt (ZIP). Öffnet sich mit Passwort oder Wiederherstellungsschlüssel, '
                        'die zum Zeitpunkt der Sicherung galten.${last.isEmpty ? '' : '\nZuletzt: ${last.substring(0, 16).replaceFirst('T', ' ')} UTC'}',
              icon: Icons.enhanced_encryption,
              onPressed: _busy ? null : _create,
            ),
            SettingsButton(
              title: 'Gesamtsicherung einspielen',
              subtitle: 'Öffnet eine verschlüsselte Gesamtsicherung mit Passwort oder Wiederherstellungsschlüssel und prüft sie vollständig, bevor etwas geschrieben wird.',
              icon: Icons.unarchive,
              onPressed: _busy ? null : _restore,
            ),
            ListenableBuilder(
              listenable: stows.gesamtRemindDays,
              builder: (context, _) => SettingsButton(
                title: 'Erinnerung an die Gesamtsicherung',
                subtitle: '${GesamtsicherungReminder.label(stows.gesamtRemindDays.value)} (beim Start, höchstens einmal am Tag)',
                icon: Icons.notifications_active_outlined,
                onPressed: () async {
                  final v = await showDialog<int>(
                    context: context,
                    builder: (c) => SimpleDialog(
                      title: const Text('Erinnern'),
                      children: [
                        for (final d in GesamtsicherungReminder.choices)
                          SimpleDialogOption(key: Key('gs-remind-$d'), onPressed: () => Navigator.pop(c, d), child: Text(GesamtsicherungReminder.label(d))),
                      ],
                    ),
                  );
                  if (v != null) stows.gesamtRemindDays.value = v;
                },
              ),
            ),
            SettingsButton(
              title: 'Ordner für die Gesamtsicherung',
              subtitle: dir.isEmpty ? 'Nicht gewählt: bei jeder Sicherung wird nach dem Ziel gefragt.' : dir,
              icon: Icons.folder,
              onPressed: _busy ? null : () => GesamtsicherungService.chooseFolder(),
            ),
          ],
        );
      },
    );
  }
}
