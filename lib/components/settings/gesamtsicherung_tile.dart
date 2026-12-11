import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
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
