import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/components/settings/reject_replies_dialog.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/data/missed_reminder.dart';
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
  bool _missedOn = true;
  bool _hiddenOn = true;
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
    final mo = await MissedReminder.enabled();
    final hi = await _phone.hiddenCallsAccepted();
    if (mounted) {
      setState(() {
        _held = h;
        _overlay = o;
        _missedOn = mo;
        _hiddenOn = hi;
      });
    }
    unawaited(_phone.loadNative());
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

  Future<void> _editReplies() async {
    final old = await _phone.rejectReplies();
    if (!mounted) return;
    if (old == null) {
      setState(() => _message = 'Die Texte ließen sich nicht laden.');
      return;
    }
    final texts = await showDialog<List<String>>(
      useRootNavigator: false,
      context: context,
      builder: (_) => RejectRepliesDialog(texts: old),
    );
    if (texts == null) return;
    final ok = await _phone.saveRejectReplies(texts);
    if (mounted) setState(() => _message = ok ? 'Texte gespeichert.' : 'Die Texte ließen sich nicht speichern.');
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
        SwitchListTile(
          key: const Key('phone-hidden-calls'),
          secondary: const Icon(Icons.visibility_off_outlined),
          title: const Text('Anrufe ohne Rufnummer annehmen'),
          subtitle: const Text(
            'An: Sie klingeln und erscheinen wie jeder Anruf. Aus: kein Klingeln und kein Anrufbildschirm, abgewiesen wird nicht. Nach einem Notruf klingelt es trotzdem. Sperrt Android selbst unbekannte Anrufer (siehe „Gesperrte und unbekannte Anrufer“), erreicht der Anruf Feder gar nicht.',
          ),
          value: _hiddenOn,
          onChanged: (v) async {
            final ok = await _phone.setHiddenCallsAccepted(v);
            if (!mounted) return;
            setState(() {
              if (ok) {
                _hiddenOn = v;
              } else {
                _message = 'Die Einstellung ließ sich nicht speichern.';
              }
            });
          },
        ),
        SettingsButton(
          key: const Key('phone-replies'),
          title: 'SMS beim Ablehnen',
          subtitle: 'Fünf eigene Texte. Bei einem eingehenden Anruf erscheint „Mit SMS ablehnen“, wenn die SMS-App das unterstützt. Es gelten die SMS-Kosten deines Tarifs.',
          icon: Icons.sms_outlined,
          onPressed: _editReplies,
        ),
        SettingsButton(
          key: const Key('phone-blocked'),
          title: 'Gesperrte und unbekannte Anrufer',
          subtitle: 'Öffnet Androids Sperrliste. Ist dort das Sperren unbekannter Anrufer an, klingelt es bei unterdrückter Rufnummer nicht.',
          icon: Icons.block_outlined,
          onPressed: () async {
            final ok = await _phone.openBlockedNumbers();
            if (!ok && mounted) setState(() => _message = 'Die Sperrliste lässt sich nur öffnen, wenn Feder die Telefon-App ist.');
          },
        ),
        SettingsButton(
          key: const Key('phone-call-settings'),
          title: 'Anrufeinstellungen des Telefons',
          subtitle: 'Eigene Nummer dauerhaft anzeigen oder unterdrücken, Rufumleitung, Anklopfen. Was dort angeboten wird, hängt von Gerät und Netz ab.',
          icon: Icons.settings_phone_outlined,
          onPressed: () async {
            final ok = await _phone.openCallSettings();
            if (!ok && mounted) setState(() => _message = 'Dieses Gerät bietet die Seite nicht an.');
          },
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
