import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/missed_reminder.dart';
import 'package:saber/data/phone_background.dart';
import 'package:saber/data/phone_state.dart';

/// Einstellungen: Feder als Standard-Telefon-App. Dann laufen Anrufe über Feders eigenen
/// Anrufbildschirm (ohne Flutter, im eigenen Prozess). Rückgabe an die alte Telefon-App jederzeit
/// in Androids Standard-Apps.
class PhoneRoleTile extends StatefulWidget {
  const PhoneRoleTile({super.key});

  @override
  State<PhoneRoleTile> createState() => _PhoneRoleTileState();
}

class _PhoneRoleTileState extends State<PhoneRoleTile> with WidgetsBindingObserver {
  final _phone = PhoneState.instance;
  bool? _held;
  bool? _overlay;
  bool _hasBg = false;
  bool _missedOn = true;
  String? _message;

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    final h = await _phone.roleHeld();
    final o = await _phone.overlayAllowed();
    final bg = await PhoneBackground.exists();
    final mo = await MissedReminder.enabled();
    if (mounted) {
      setState(() {
        _held = h;
        _overlay = o;
        _hasBg = bg;
        _missedOn = mo;
      });
    }
    unawaited(_phone.loadNative());
  }

  Future<void> _pickBackground() async {
    String msg;
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif']);
      if (file == null) return;
      final ok = await PhoneBackground.saveFrom(await file.readAsBytes());
      msg = ok ? 'Hintergrundbild gespeichert. Es erscheint beim nächsten Anruf.' : 'Das Bild konnte nicht gelesen werden.';
    } on Object {
      msg = 'Das Bild konnte nicht übernommen werden.';
    }
    if (!mounted) return;
    setState(() => _message = msg);
    await _load();
  }

  Future<void> _removeBackground() async {
    await PhoneBackground.remove();
    if (!mounted) return;
    setState(() => _message = 'Hintergrundbild entfernt.');
    await _load();
  }

  Future<void> _request() async {
    // Ohne diese Rechte sieht Feder weder den Namen noch die SIM, und die Benachrichtigung bleibt aus.
    await _phone.start(ask: true);
    await Permission.notification.request();
    // Für den Gerätenamen (Auto, Headset) in der Anrufansicht; ohne die Freigabe steht nur „Bluetooth“.
    await Permission.bluetoothConnect.request();
    final r = await _phone.requestRole();
    if (!mounted) return;
    setState(() {
      _message = switch (r) {
        PhoneRoleResult.held => 'Feder ist schon deine Telefon-App.',
        PhoneRoleResult.asked => 'Bestätige die Frage von Android. Danach läuft jeder Anruf über Feder.',
        PhoneRoleResult.unavailable => 'Dieses Gerät erlaubt die Telefon-Rolle nicht.',
        PhoneRoleResult.error => 'Android hat die Anfrage nicht angenommen. Versuche es unter Standard-Apps von Hand.',
      };
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) return const SizedBox.shrink();
    final held = _held;
    return Column(
      children: [
        SettingsButton(
          key: const Key('phone-role-set'),
          title: 'Feder als Telefon-App',
          subtitle: held == null
              ? ''
              : held
              ? 'Aktiv. Anrufe laufen über Feders Anrufbildschirm mit Bluetooth und Lautsprecher.'
              : 'Aus. Ein Tipp, dann fragt Android nach der Bestätigung. Notrufe laufen dann auch über Feder.',
          icon: Icons.phone_in_talk_outlined,
          onPressed: held == true ? null : _request,
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(_message!, key: const Key('phone-role-message')),
          ),
        SettingsButton(
          key: const Key('phone-overlay-set'),
          title: 'Mini-Leiste über anderen Apps',
          subtitle: _overlay == null
              ? ''
              : _overlay!
              ? 'Aktiv. Im Gespräch bleibt eine schmale Leiste (Stumm, Lautsprecher, Auflegen) über Feder und anderen Apps. Ziehen verschiebt sie, Tippen öffnet den Anrufbildschirm.'
              : 'Aus. Ein Tipp öffnet Androids Seite „Über anderen Apps einblenden“. Dort Feder erlauben. Falls Android es sperrt: erst unter „Feder-App-Info“ ⋮ „Eingeschränkte Einstellungen zulassen“.',
          icon: Icons.picture_in_picture_alt_outlined,
          onPressed: _phone.openOverlaySettings,
        ),
        SwitchListTile(
          key: const Key('phone-missed-reminder'),
          secondary: const Icon(Icons.phone_missed_outlined),
          title: const Text('Verpasste Anrufe: jede Stunde erinnern'),
          subtitle: const Text(
            'Nach einem verpassten Anruf meldet Feder sich jede Stunde mit einem Fenster (Anrufen, Löschen, Verschieben um 3 Stunden), bis der Eintrag gelöscht oder zurückgerufen ist. Bei „Nicht stören“ kommt kein Fenster. Die Daten bleiben auf diesem Gerät. Ohne den Schalter gibt es nur die einmalige Meldung.',
          ),
          value: _missedOn,
          onChanged: (v) async {
            await MissedReminder.set(on: v);
            if (mounted) setState(() => _missedOn = v);
          },
        ),
        SettingsButton(
          key: const Key('phone-bg-set'),
          title: 'Hintergrundbild für Anrufe',
          subtitle: _hasBg
              ? 'Gesetzt. Es liegt zart über der ganzen Fläche des Anrufbildschirms. Tippen wählt ein anderes Bild.'
              : 'Ein eigenes Bild wählen. Es liegt zart über der ganzen Fläche des Anrufbildschirms. Das Bild bleibt nur auf diesem Gerät (kleiner kopiert).',
          icon: Icons.wallpaper_outlined,
          onPressed: _pickBackground,
        ),
        if (_hasBg)
          SettingsButton(
            key: const Key('phone-bg-remove'),
            title: 'Hintergrundbild entfernen',
            subtitle: 'Der Anrufbildschirm ist danach wieder einfarbig dunkel.',
            icon: Icons.hide_image_outlined,
            onPressed: _removeBackground,
          ),
        SettingsButton(
          key: const Key('phone-role-open-settings'),
          title: 'Telefon-App zurückgeben',
          subtitle: 'Öffnet Androids Standard-Apps. Dort „Telefon-App“ wählen und Samsung Telefon festlegen.',
          icon: Icons.settings_backup_restore,
          onPressed: _phone.openDefaultApps,
        ),
      ],
    );
  }
}
