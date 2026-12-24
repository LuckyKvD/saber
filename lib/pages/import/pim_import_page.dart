import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/default_targets.dart';
import 'package:saber/data/import/pim_import.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Vorschau einer .ics- oder .vcf-Datei; übernommen wird erst auf Knopfdruck.
class PimImportPage extends StatefulWidget {
  const PimImportPage({super.key, required this.name, required this.bytes, required this.contacts});
  final String name;
  final Uint8List bytes;
  final bool contacts;

  @override
  State<PimImportPage> createState() => _PimImportPageState();
}

class _Row {
  _Row(this.title, this.subtitle);
  final String title, subtitle;
  var picked = true;
  String? note;
}

class _PimImportPageState extends State<PimImportPage> {
  var _busy = true;
  String? _error;
  String? _result;
  var _rows = <_Row>[];

  var _events = <IcsImportEvent>[];
  var _calendars = <CalCalendar>[];
  CalCalendar? _calendar;

  var _cards = <String>[];
  var _books = <DavCollection>[];
  DavCollection? _book;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final text = PimImport.decode(widget.bytes);
      if (widget.contacts) {
        _cards = PimImport.cards(text, newUid: NextcloudDav.newContactUid);
        if (_cards.isEmpty) return _fail('In der Datei steht kein Kontakt.');
        _books = await NextcloudDav.fetchCollections(NcKind.contact);
        if (_books.isEmpty) return _fail('Kein Adressbuch gefunden. Ist Nextcloud eingerichtet?');
        await _setBook(_books.first);
      } else {
        final read = PimImport.events(text);
        _events = read.events;
        if (_events.isEmpty) return _fail('In der Datei steht kein Termin.');
        final repo = CalRepo.instance;
        await repo.load();
        if (repo.calendars.isEmpty) await repo.sync();
        _calendars = [for (final c in repo.calendars) if (!c.readOnly) c];
        if (_calendars.isEmpty) return _fail('Kein beschreibbarer Kalender gefunden. Ist Nextcloud eingerichtet?');
        final def = DefaultTargets.calendar();
        _calendar = _calendars.where((c) => def != null && DefaultTargets.sameUrl(c.url, def)).firstOrNull ?? _calendars.first;
        _rows = [for (final e in _events) _Row(e.event.title.isEmpty ? '(ohne Titel)' : e.event.title, _when(e))];
      }
    } on Object {
      return _fail('Die Datei ließ sich nicht übernehmen. Prüfe die Verbindung zu Nextcloud.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setBook(DavCollection book) async {
    _book = book;
    List<DavContact> known;
    try {
      known = await NextcloudDav.fetchContacts(book);
    } on Object {
      known = const [];
    }
    String digits(String s) => s.replaceAll(RegExp(r'\D'), '');
    _rows = [
      for (final card in _cards)
        () {
          final c = DavContacts.parse(card).firstOrNull;
          if (c == null) return _Row('(ohne Namen)', 'nicht lesbar')..picked = false;
          final row = _Row(c.name, [...c.phones.map((p) => p.number), ...c.emails].join(' · '));
          final same = known.any(
            (k) =>
                k.name.toLowerCase() == c.name.toLowerCase() &&
                (c.phones.isEmpty && c.emails.isEmpty ||
                    c.phones.any((p) => k.phones.any((q) => digits(p.number) == digits(q.number))) ||
                    c.emails.any((m) => k.emails.any((n) => n.toLowerCase() == m.toLowerCase()))),
          );
          if (same) {
            row
              ..picked = false
              ..note = 'gibt es schon';
          }
          return row;
        }(),
    ];
  }

  void _fail(String text) {
    if (mounted) {
      setState(() {
        _busy = false;
        _error = text;
      });
    }
  }

  static String _when(IcsImportEvent e) {
    String two(int n) => n.toString().padLeft(2, '0');
    final s = e.event.start;
    final day = '${two(s.day)}.${two(s.month)}.${s.year}';
    return [
      if (e.event.allDay) '$day, ganztägig' else '$day, ${two(s.hour)}:${two(s.minute)}',
      if (e.event.rrule != null) 'wiederholt',
      ?e.event.location,
    ].join(' · ');
  }

  Future<void> _start() async {
    setState(() => _busy = true);
    var done = 0, present = 0, failed = 0;
    for (var i = 0; i < _rows.length; i++) {
      if (!_rows[i].picked) continue;
      try {
        if (widget.contacts) {
          final uid = RegExp(r'^UID:(.+)$', multiLine: true).firstMatch(_cards[i])!.group(1)!.trim();
          await NextcloudDav.createFromCard(_book!, uid, _cards[i]);
          done++;
        } else if (await CalRepo.instance.importRaw(_calendar!, _events[i].uid, _events[i].ics)) {
          done++;
        } else {
          present++;
        }
      } on Object {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = '$done übernommen${present > 0 ? ' · $present schon vorhanden' : ''}${failed > 0 ? ' · $failed fehlgeschlagen' : ''}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final picked = _rows.where((r) => r.picked).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.contacts ? 'Kontakte übernehmen' : 'Termine übernehmen')),
      body: _error != null || _result != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error ?? _result!, key: const Key('pim-result'), textAlign: TextAlign.center),
              ),
            )
          : _busy
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: widget.contacts
                      ? DropdownButton<DavCollection>(
                          isExpanded: true,
                          value: _book,
                          items: [for (final b in _books) DropdownMenuItem(value: b, child: Text(b.name))],
                          onChanged: (b) async {
                            if (b == null) return;
                            setState(() => _busy = true);
                            await _setBook(b);
                            if (mounted) setState(() => _busy = false);
                          },
                        )
                      : DropdownButton<CalCalendar>(
                          isExpanded: true,
                          value: _calendar,
                          items: [for (final c in _calendars) DropdownMenuItem(value: c, child: Text(c.name))],
                          onChanged: (c) => setState(() => _calendar = c),
                        ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _rows.length,
                    itemBuilder: (context, i) {
                      final r = _rows[i];
                      return CheckboxListTile(
                        value: r.picked,
                        onChanged: (v) => setState(() => r.picked = v ?? false),
                        title: Text(r.title),
                        subtitle: Text([r.subtitle, ?r.note].where((s) => s.isNotEmpty).join(' · ')),
                      );
                    },
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton(
                      key: const Key('pim-start'),
                      onPressed: picked == 0 ? null : () => unawaited(_start()),
                      child: Text('$picked übernehmen'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
