import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_reminder.dart';

/// Ampelgrenzen, Überlauf und Erinnerung.
class UsageSettingsPage extends StatefulWidget {
  const UsageSettingsPage({super.key, required this.repo});
  final MoveRepo repo;

  @override
  State<UsageSettingsPage> createState() => _UsageSettingsPageState();
}

class _UsageSettingsPageState extends State<UsageSettingsPage> {
  String? _hint;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    try {
      final platform = Notices.instance.platform;
      await platform.init();
      final allowed = await platform.enabled();
      final exact = await platform.canScheduleExact();
      if (!mounted) return;
      setState(
        () => _hint = !allowed
            ? 'Feder darf keine Meldungen zeigen. Bitte in den Android-Einstellungen erlauben.'
            : exact == false
            ? 'Ohne die Erlaubnis für exakte Alarme kann die Erinnerung einige Minuten später kommen.'
            : null,
      );
    } on Object {
      // ohne Plattform (Tests): kein Hinweis
    }
  }

  Future<void> _edit(UsageMeter m) async {
    final old = widget.repo.state.meterSettings(m);
    String text(double v) => usageNumber(v).replaceAll('.', '');
    final digits = TextEditingController(text: old.digits == 0 ? '' : '${old.digits}');
    final yellow = TextEditingController(text: text(old.yellow));
    final red = TextEditingController(text: text(old.red));
    final trivial = TextEditingController(text: text(old.trivialOf(m)));
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (d) {
        Widget field(TextEditingController c, String label) => TextField(
          controller: c,
          contextMenuBuilder: federContextMenu,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
        );
        return AlertDialog(
          title: Text(m.label),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                field(yellow, 'Gelb ab Mehrverbrauch in %'),
                field(red, 'Rot ab Mehrverbrauch in %'),
                field(trivial, 'Bagatellgrenze in ${m.unit} je Tag'),
                field(digits, 'Vorkommastellen des Zählers (für den Überlauf)'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Speichern')),
          ],
        );
      },
    );
    if (ok == true) {
      final y = parseReadingValue(yellow.text) ?? old.yellow;
      final r = parseReadingValue(red.text) ?? old.red;
      final b = parseReadingValue(trivial.text);
      final n = int.tryParse(digits.text.trim()) ?? 0;
      await widget.repo.saveMeterSettings(
        m,
        MeterSettings(digits: n < 0 || n > 12 ? 0 : n, yellow: y, red: r < y ? y : r, trivial: b == m.trivial ? null : b),
      );
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final minute = UsageReminder.minuteOf(widget.repo.state);
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    return Scaffold(
      appBar: AppBar(title: const Text('Verbrauch: Einstellungen')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          if (_hint != null)
            ListTile(
              leading: const Icon(Icons.warning_amber_outlined),
              title: Text(_hint!),
              trailing: TextButton(onPressed: openAppSettings, child: const Text('Einstellungen öffnen')),
            ),
          SwitchListTile(
            title: const Text('Erinnerung zum Monatsende'),
            subtitle: const Text('Am letzten Tag und dann täglich bis zum 5., solange etwas fehlt.'),
            value: stows.noticeUsage.value,
            onChanged: (v) async {
              setState(() => stows.noticeUsage.value = v);
              if (v) await Notices.instance.platform.requestPermission();
              unawaited(_check());
            },
          ),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('Uhrzeit'),
            trailing: Text(time.format(context)),
            onTap: () async {
              final t = await showTimePicker(useRootNavigator: false, context: context, initialTime: time);
              if (t == null) return;
              await widget.repo.set('remind', t.hour * 60 + t.minute);
              if (mounted) setState(() {});
            },
          ),
          SwitchListTile(
            title: const Text('Fenster: Zählerstände'),
            subtitle: const Text('„Nicht stören“ unterdrückt nur das Fenster, nicht die Meldung.'),
            value: stows.popupUsage.value,
            onChanged: (v) => setState(() => stows.popupUsage.value = v),
          ),
          ListTile(leading: const Icon(Icons.notifications_active_outlined), title: const Text('Testmeldung senden'), onTap: () => unawaited(UsageReminder.test())),
          const Divider(),
          for (final m in UsageMeter.values)
            ListTile(
              title: Text(m.label),
              subtitle: Text('Gelb ab ${usageNumber(widget.repo.state.meterSettings(m).yellow)} %, Rot ab ${usageNumber(widget.repo.state.meterSettings(m).red)} %'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => unawaited(_edit(m)),
            ),
        ],
      ),
    );
  }
}
