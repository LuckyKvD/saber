import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Phase 0 des Kalender-Auftrags: kleine Prüfungen gegen den eigenen Nextcloud-Server
/// und das Gerät. Es werden nur Test-Termine („Feder-Labor …“) angelegt; nichts davon
/// wird gespeichert oder irgendwohin gesendet außer an den eigenen Server.
class CalendarLabPage extends StatefulWidget {
  const CalendarLabPage({super.key});

  @override
  State<CalendarLabPage> createState() => _CalendarLabPageState();
}

class _CalendarLabPageState extends State<CalendarLabPage> {
  List<DavCollection> _calendars = [];
  DavCollection? _calendar;
  String? _uid;
  final _attendee = TextEditingController();
  final _log = <String>[];
  var _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _attendee.dispose();
    super.dispose();
  }

  void _say(String s) => setState(() => _log.insert(0, '${TimeOfDay.now().format(context)}  $s'));

  Future<void> _run(String what, Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } on Object catch (e) {
      _say('$what: FEHLER $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run('Kalender laden', () async {
    final c = await NextcloudDav.fetchCollections(NcKind.event);
    setState(() {
      _calendars = c;
      _calendar = c.isEmpty ? null : c.first;
    });
    _say('${c.length} Kalender gefunden.');
  });

  String _newUid() {
    final r = Random.secure();
    return 'feder-labor-${List.generate(10, (_) => r.nextInt(16).toRadixString(16)).join()}';
  }

  /// (a) Test-Termin mit fester UID anlegen.
  Future<void> _create() => _run('Anlegen', () async {
    final cal = _calendar;
    if (cal == null) return _say('Kein Kalender gewählt.');
    final uid = _newUid();
    final start = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day, DateTime.now().hour + 1);
    final r = await NextcloudDav.labPutEvent(
      calendar: cal,
      uid: uid,
      summary: 'Feder-Labor UID-Test',
      start: start,
    );
    final ok = r.status == 201 || r.status == 204;
    final when = '${start.day}.${start.month}. um ${TimeOfDay.fromDateTime(start).format(context)}';
    if (!ok) return _say('Server hat den Termin NICHT angenommen (Status ${r.status}) in „${cal.name}“.');
    setState(() => _uid = uid);
    // Gegenprobe: vom Server zurücklesen.
    final back = await NextcloudDav.labFindUid([cal], uid);
    _say('Server nahm an (Status ${r.status}). Zurückgelesen: ${back.isEmpty ? 'NEIN, nicht auffindbar' : 'ja'}. '
        'Kalender „${cal.name}“, Termin am $when (1 Stunde).');
    _say('Sieh in Nextcloud-Web im Kalender „${cal.name}“ nach (er muss dort eingeblendet sein). '
        'Dann den Titel ändern und/oder in einen anderen Kalender verschieben, danach „UID suchen“.');
  });

  /// (a) Nach der Bearbeitung in Nextcloud-Web wiederfinden.
  Future<void> _find() => _run('Suchen', () async {
    final uid = _uid;
    if (uid == null) return _say('Erst „Test-Termin anlegen“.');
    final hits = await NextcloudDav.labFindUid(_calendars, uid);
    if (hits.isEmpty) return _say('UID NICHT gefunden. Die UID bleibt bei dieser Bearbeitung nicht erhalten (oder der Termin wurde gelöscht).');
    for (final h in hits) {
      _say('UID gefunden in „${h.calendar}“, Titel „${h.summary}“.');
    }
  });

  /// (b) Einladung: Adressen des Nutzers lesen, Termin mit Teilnehmer anlegen.
  Future<void> _invite() => _run('Einladung', () async {
    final cal = _calendar;
    final att = _attendee.text.trim();
    if (cal == null) return _say('Kein Kalender gewählt.');
    if (!att.contains('@')) return _say('Bitte eine Test-Adresse eintragen, an die du selbst kommst.');
    final mine = await NextcloudDav.labUserAddresses();
    if (mine.isEmpty) return _say('Der Server nennt keine eigene Adresse (calendar-user-address-set leer). Ohne sie plant er keine Einladungen.');
    final organizer = mine.first.replaceFirst(RegExp('^mailto:', caseSensitive: false), '');
    final uid = _newUid();
    final r = await NextcloudDav.labPutEvent(
      calendar: cal,
      uid: uid,
      summary: 'Feder-Labor Einladungstest',
      start: DateTime.now().add(const Duration(days: 2)),
      organizer: organizer,
      attendee: att,
    );
    _say('Angelegt (Status ${r.status}). Schedule-Tag: ${r.scheduleTag ?? 'keiner'}. '
        'Prüfe das Postfach von $att: Kommt in einigen Minuten eine Einladung?');
  });

  /// (c) Exakter Alarm in 2 Minuten, App schließen und Gerät sperren.
  Future<void> _alarm() => _run('Alarm', () async {
    final n = Notices.instance;
    await n.init();
    if (!await n.platform.enabled() && !await n.platform.requestPermission()) {
      return _say('Meldungen sind für Feder in Android blockiert.');
    }
    final exact = await n.platform.canScheduleExact();
    final when = DateTime.now().add(const Duration(minutes: 2));
    await n.platform.schedule(
      NoticeRequest(
        id: 3,
        title: 'Feder-Labor: Alarm',
        body: 'Geplant für ${TimeOfDay.fromDateTime(when).format(context)}',
        channel: NoticeChannel.calendar,
      ),
      when,
    );
    _say('Exakte Alarme erlaubt: ${exact == null ? 'unbekannt' : (exact ? 'ja' : 'NEIN')}. Alarm für '
        '${TimeOfDay.fromDateTime(when).format(context)} gesetzt. Jetzt Feder aus der Übersicht wegwischen, '
        'Bildschirm sperren und die Uhr im Blick behalten.');
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kalender-Labor (Phase 0)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Kurze Prüfungen für den neuen Kalender. Angelegt werden nur Termine mit dem Titel '
            '„Feder-Labor …“; lösche sie danach in Nextcloud.',
          ),
          const SizedBox(height: 12),
          if (_calendars.isNotEmpty)
            DropdownButton<DavCollection>(
              isExpanded: true,
              value: _calendar,
              items: [for (final c in _calendars) DropdownMenuItem(value: c, child: Text(c.name))],
              onChanged: (c) => setState(() => _calendar = c),
            ),
          const Divider(),
          const Text('a) UID bleibt erhalten?', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(onPressed: _busy ? null : _create, child: const Text('Test-Termin anlegen')),
              OutlinedButton(onPressed: _busy ? null : _find, child: const Text('UID suchen')),
            ],
          ),
          const Divider(),
          const Text('b) Verschickt der Server Einladungen?', style: TextStyle(fontWeight: FontWeight.bold)),
          TextField(
            controller: _attendee,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Test-Teilnehmer (eigene zweite Adresse)'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: _busy ? null : _invite, child: const Text('Termin mit Teilnehmer anlegen')),
          ),
          const Divider(),
          const Text('c) Exakter Alarm bei geschlossener App', style: TextStyle(fontWeight: FontWeight.bold)),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: _busy ? null : _alarm, child: const Text('Alarm in 2 Minuten')),
          ),
          const Divider(),
          Text('Ergebnisse', style: Theme.of(context).textTheme.titleSmall),
          if (_busy) const LinearProgressIndicator(),
          for (final l in _log) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: SelectableText(l)),
        ],
      ),
    );
  }
}
