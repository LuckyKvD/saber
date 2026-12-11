import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/gesamtsicherung.dart';
import 'package:saber/data/gesamtsicherung_service.dart';
import 'package:saber/data/prefs.dart';

/// Einstellungen: verschlüsselte Gesamtsicherung erstellen und Zielordner wählen.
class GesamtsicherungTile extends StatefulWidget {
  const GesamtsicherungTile({super.key});

  @override
  State<GesamtsicherungTile> createState() => _GesamtsicherungTileState();
}

class _GesamtsicherungTileState extends State<GesamtsicherungTile> {
  var _busy = false;
  String _status = '';

  Future<void> _create() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _status = 'Start …';
    });
    try {
      final r = await GesamtsicherungService.createAndSave(
        status: (s) {
          if (mounted) setState(() => _status = s);
        },
      );
      if (r == null) {
        messenger.showSnackBar(const SnackBar(content: Text('Abgebrochen. Es wurde nichts gespeichert.')));
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text('Gesamtsicherung erstellt und geprüft: ${r.manifest.files.length} Dateien. Ort: ${r.where}')),
        );
      }
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Sicherung fehlgeschlagen: ${e is FederCryptoException ? e.message : e}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked == null || picked.isEmpty ? null : picked.first.path;
    if (path == null || !mounted) return;
    final zip = File(path);
    try {
      await Gesamtsicherung.readVault(zip);
    } on FederCryptoException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    final secret = await _askSecret();
    if (secret == null || !mounted) return;
    setState(() {
      _busy = true;
      _status = 'Sicherung wird geöffnet …';
    });
    try {
      final u = await GesamtsicherungService.unlock(zip, password: secret.useKey ? null : secret.text, recoveryKey: secret.useKey ? secret.text : null);
      if (!mounted) return;
      setState(() => _busy = false);
      final mode = await _askMode(u.manifest);
      if (mode == null || !mounted) return;
      setState(() {
        _busy = true;
        _status = 'Start …';
      });
      final r = await GesamtsicherungService.restore(
        zip,
        u.master,
        u.manifest,
        mode,
        status: (s) {
          if (mounted) setState(() => _status = s);
        },
      );
      messenger.showSnackBar(SnackBar(content: Text('${r.restored} Dateien wiederhergestellt, ${r.skipped} übersprungen.')));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Einspielen fehlgeschlagen: ${e is FederCryptoException ? e.message : e}')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
              TextField(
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
                  ? _status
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
