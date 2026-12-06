import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/voice_notes.dart';

/// Ein angefangener Film, eine angefangene Serie oder ein angefangenes PDF.
class ResumeItem {
  const ResumeItem({required this.key, required this.title, required this.body, required this.extra, required this.recent, this.hour = ResumeReminders.hour});

  /// `k:<Eintrag>` (Kino) oder `p:<Buch>` (PDF); zugleich der Schlüssel für „abgeschaltet“.
  final String key;
  final String title, body;
  final Map<String, Object?> extra;

  /// Zeitpunkt der letzten Benutzung (für die Reihenfolge).
  final int recent;

  /// Uhrzeit der täglichen Meldung (Filme/PDFs 20, Schnellaufnahmen 19).
  final int hour;

  Map<String, Object?> toJson() => {'k': key, 't': title, 'b': body, 'x': extra, 'r': recent, 'h': hour};

  static ResumeItem? tryFromJson(Object? j) {
    if (j is! Map) return null;
    final k = j['k'], t = j['t'], b = j['b'], r = j['r'], h = j['h'];
    if (k is! String || t is! String || b is! String || r is! num || h is! num) return null;
    final x = j['x'];
    return ResumeItem(
      key: k,
      title: t,
      body: b,
      extra: x is Map ? x.cast<String, Object?>() : const {},
      recent: r.toInt(),
      hour: h.toInt(),
    );
  }
}

/// „Weiterschauen“/„Weiterlesen“: täglich um 20:00 Uhr eine Meldung je angefangener Sache,
/// bis sie fertig ist oder die Erinnerung dafür abgeschaltet wird. Der Schalter liegt je Gerät in
/// `/_Meldungen/resume.<Gerät>.json` und gilt auf allen Geräten (je Schlüssel gewinnt der neuere Stand).
class ResumeReminders extends ChangeNotifier {
  ResumeReminders({this.dirName = '_Meldungen', String? deviceId}) : _device = deviceId;

  static final instance = ResumeReminders();
  static final _log = Logger('ResumeReminders');
  static final _name = RegExp(r'^resume\.([A-Za-z0-9]+)\.json$');

  static const hour = 20;
  static const days = 14;
  static const maxPerDay = 5;

  final String dirName;
  final String? _device;
  String get device => _device ?? PdfStateSync.deviceId;

  /// Schlüssel -> (abgeschaltet, Zeitpunkt der Änderung).
  final Map<String, ({bool off, int t})> _all = {};

  /// Nach jeder Änderung (Meldungen neu planen).
  Future<void> Function()? onChanged;

  bool isOff(String key) => _all[key]?.off ?? false;

  void _merge(String key, bool off, int t) {
    final mine = _all[key];
    if (mine == null || t > mine.t) _all[key] = (off: off, t: t);
  }

  @visibleForTesting
  void put(String key, bool off, int t) => _merge(key, off, t);

  Future<void> setOff(String key, bool off, {DateTime? now}) async {
    _merge(key, off, (now ?? DateTime.now()).millisecondsSinceEpoch);
    notifyListeners();
    await save();
    try {
      await onChanged?.call();
    } on Object catch (e) {
      _log.warning('Weiter-Erinnerungen nach Änderung nicht neu geplant: $e');
    }
  }

  Future<void> load() async {
    final dir = Directory('${FileManager.documentsDirectory}/$dirName');
    if (!dir.existsSync()) return;
    for (final f in dir.listSync().whereType<File>()) {
      final base = f.path.split(Platform.pathSeparator).last;
      if (!_name.hasMatch(base)) continue;
      try {
        final bytes = await FileManager.readFile('/$dirName/$base');
        if (bytes == null || bytes.isEmpty) continue;
        final j = jsonDecode(utf8.decode(bytes));
        if (j is! Map) continue;
        j.forEach((k, v) {
          if (k is String && v is List && v.length == 2) _merge(k, v[0] == 1, (v[1] as num).toInt());
        });
      } on Object catch (e) {
        _log.warning('Weiter-Erinnerungen von $base nicht lesbar: $e');
      }
    }
  }

  Future<void> save() async {
    final ks = _all.keys.toList()..sort();
    final json = jsonEncode({for (final k in ks) k: [_all[k]!.off ? 1 : 0, _all[k]!.t]});
    final path = '/$dirName/resume.$device.json';
    final old = await FileManager.readFile(path);
    if (old != null && utf8.decode(old, allowMalformed: true) == json) return;
    await FileManager.writeFile(path, utf8.encode(json), awaitWrite: true);
  }

  /// Meldungen: je Tag zur Uhrzeit der Sache die [maxPerDay] zuletzt benutzten, ohne abgeschaltete.
  List<PlannedNotice> plan({required DateTime now, required List<ResumeItem> items}) {
    final out = <PlannedNotice>[];
    for (final h in {for (final i in items) i.hour}) {
      final active = [for (final i in items) if (i.hour == h && !isOff(i.key)) i]..sort((a, b) => b.recent.compareTo(a.recent));
      final top = active.length > maxPerDay ? active.sublist(0, maxPerDay) : active;
      for (var d = 0; d < days; d++) {
        final at = DateTime(now.year, now.month, now.day + d, h);
        if (!at.isAfter(now)) continue;
        final day = '${at.year}${at.month.toString().padLeft(2, '0')}${at.day.toString().padLeft(2, '0')}';
        for (final i in top) {
          final key = 'w:${i.key}|$day';
          out.add(
            PlannedNotice(
              key: key,
              id: ReminderPlanner.idFor(key),
              when: at,
              title: i.title,
              body: i.body,
              isTask: false,
              extra: {'k': 'w', 'ik': i.key, ...i.extra},
            ),
          );
        }
      }
    }
    return out;
  }

  /// Angefangene Filme/Serien und PDFs des Geräts.
  static List<ResumeItem> collect() {
    final out = <ResumeItem>[];
    final kino = KinoLibrary.instance;
    for (final s in kino.started) {
      final f = s.file;
      final ep = s.entry.isSeries
          ? 'S${(f.name.season ?? 0).toString().padLeft(2, '0')}E${(f.name.episode ?? 0).toString().padLeft(2, '0')}'
          : '';
      final at = s.posMs > 0 ? 'ab ${s.posMs ~/ 60000} von ${(s.durMs / 60000).round()} Min.' : 'nächste Folge';
      out.add(
        ResumeItem(
          key: 'k:${s.entry.key}',
          title: 'Weiterschauen: ${kino.titleOf(s.entry)}',
          body: ep.isEmpty ? at : '$ep · $at',
          extra: {'kind': 'kino', 'entry': s.entry.key},
          recent: s.ts,
        ),
      );
    }
    final pdf = PdfLibrary.instance;
    for (final b in pdf.books) {
      final fr = pdf.readFraction(b);
      if (fr == null || fr >= 0.97) continue;
      out.add(
        ResumeItem(
          key: 'p:${b.key}',
          title: 'Weiterlesen: ${b.title}',
          body: pdf.readLabel(b) ?? '',
          extra: {'kind': 'pdf', 'book': b.key},
          recent: pdf.lastOpened[b.key] ?? 0,
        ),
      );
    }
    // Schnellaufnahmen (ohne Notiz, nicht archiviert): täglich 19:00.
    if (VoiceNotes.supported) {
      for (final v in VoiceNotes.list()) {
        if (v.note.isNotEmpty || v.folder.isNotEmpty) continue;
        out.add(
          ResumeItem(
            key: voiceKey(v),
            title: 'Schnellaufnahme vom ${v.time.day.toString().padLeft(2, '0')}.${v.time.month.toString().padLeft(2, '0')}. um ${v.time.hour.toString().padLeft(2, '0')}:${v.time.minute.toString().padLeft(2, '0')}',
            body: v.custom.isNotEmpty ? v.custom : 'Angehört, abgelegt oder noch zu erledigen?',
            extra: {'kind': 'voice'},
            recent: v.time.millisecondsSinceEpoch,
            hour: voiceHour,
          ),
        );
      }
    }
    return out;
  }

  static const voiceHour = 19;

  /// Bleibt beim Umbenennen und Archivieren gleich (die Zeit steckt im Dateinamen).
  static String voiceKey(VoiceNote v) => 'v:${v.time.millisecondsSinceEpoch}';
}
