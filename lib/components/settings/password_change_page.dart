import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/nextcloud/enc_login_step.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/crypto/recovery_renewal.dart';
import 'package:saber/data/crypto/vault_store.dart';

/// Einstellungen → „Verschlüsselungs-Passwort ändern“.
Future<void> showPasswordChangePage(BuildContext context, {PasswordChange? change}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PasswordChangePage(change: change)));

class PasswordChangePage extends StatefulWidget {
  const PasswordChangePage({super.key, this.change});

  /// Für Tests austauschbar.
  final PasswordChange? change;

  @override
  State<PasswordChangePage> createState() => _PasswordChangePageState();
}

class _PasswordChangePageState extends State<PasswordChangePage> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  var _busy = false;
  var _done = false;
  var _hide = true;
  String? _error;

  late final PasswordChange _change = widget.change ?? PasswordChange(NextcloudVaultStore(), FederSession.masterKey);

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_old.text.isEmpty) {
      setState(() => _error = 'Bitte das aktuelle Passwort eingeben.');
      return;
    }
    if (_new.text.length < EncLoginStep.minPasswordLength) {
      setState(() => _error = 'Das neue Passwort braucht mindestens ${EncLoginStep.minPasswordLength} Zeichen.');
      return;
    }
    if (_new.text != _again.text) {
      setState(() => _error = 'Die beiden neuen Passwörter sind nicht gleich.');
      return;
    }
    if (_new.text == _old.text) {
      setState(() => _error = 'Das neue Passwort muss sich vom alten unterscheiden.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _change.change(oldPassword: _old.text, newPassword: _new.text);
      if (mounted) setState(() => _done = true);
    } on Object catch (e) {
      if (mounted) {
        final m = e is FederCryptoException ? e.message : (e is VaultConflictException ? e.toString() : 'Fehler: $e');
        setState(() => _error = '$m Das bisherige Passwort gilt unverändert weiter.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(Key key, TextEditingController c, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(contextMenuBuilder: federContextMenu, 
      key: key,
      controller: c,
      obscureText: _hide,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Passwort ändern')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: _done
              ? [
                  const Text('Das neue Passwort gilt. Es wurde gespeichert und geprüft. Der Wiederherstellungsschlüssel und alle Dateien bleiben unverändert.', key: Key('pw-done')),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fertig')),
                ]
              : [
                  const Text('Das Passwort schützt den Tresor. Es wird nicht gespeichert. Andere Geräte bleiben angemeldet und brauchen das neue Passwort erst bei einer neuen Anmeldung.'),
                  const SizedBox(height: 16),
                  _field(const Key('pw-old'), _old, 'Aktuelles Passwort'),
                  _field(const Key('pw-new'), _new, 'Neues Passwort (mindestens ${EncLoginStep.minPasswordLength} Zeichen)'),
                  _field(const Key('pw-again'), _again, 'Neues Passwort wiederholen'),
                  FilledButton(
                    key: const Key('pw-save'),
                    onPressed: _busy ? null : _save,
                    child: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Passwort ändern'),
                  ),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, key: const Key('pw-error'), style: TextStyle(color: cs.error))),
                ],
        ),
      ),
    );
  }
}
