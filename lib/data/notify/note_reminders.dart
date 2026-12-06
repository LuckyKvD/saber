import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/voice_notes.dart';

/// Feder: Erinnerung an eine Notiz (ganzes Notizbuch oder ein markierter Bereich),
/// einmalig oder als Wiedervorlage in festem Abstand.
class NoteReminder {
  NoteReminder({
    required this.id,
    required this.path,
    required this.when,
    this.page,
    this.y,
    this.label = '',
    this.repeatUnit = '',
    this.repeatN = 1,
    this.kind = '',
    int? modified,
    this.deleted = false,
  }) : modified = modified ?? DateTime.now().millisecondsSinceEpoch;

  /// Zufällige Kennung (gleich auf allen Geräten).
  final String id;

  /// Pfad der Notiz ohne Endung (wie bei den Favoriten).
  String path;

  /// Erster Zeitpunkt (Ortszeit, Millisekunden seit 1970).
  int when;

  /// Seite (ab 0) und Oberkante des markierten Bereichs in Seitenmaßen; `null` = Notizbuch von vorn.
  int? page;
  double? y;
  String label;

  /// Wiedervorlage: `''` = einmalig, sonst `d` (Tage), `w` (Wochen), `m` (Monate), `y` (Jahre).
  String repeatUnit;
  int repeatN;

  /// `''` = Notiz, `v` = Sprachaufnahme ([path] ist dann die Datei `/Sprachnotizen/…m4a`).
  String kind;
  bool get isVoice => kind == 'v';

  /// Zeitpunkt der letzten Änderung; je Kennung gewinnt der neuere Stand.
  int modified;
  bool deleted;

  bool get repeats => repeatUnit.isNotEmpty && repeatN > 0;

  String get title {
    if (label.trim().isNotEmpty) return label.trim();
    if (isVoice) {
      final v = VoiceNotes.parse(path.substring(path.lastIndexOf('/') + 1));
      if (v != null) return v.custom.isNotEmpty ? v.custom : '${v.title} ${v.time.day.toString().padLeft(2, '0')}.${v.time.month.toString().padLeft(2, '0')}. ${v.time.hour.toString().padLeft(2, '0')}:${v.time.minute.toString().padLeft(2, '0')}';
    }
    final name = path.contains('/') ? path.substring(path.lastIndexOf('/') + 1) : path;
    return name.isEmpty ? 'Notiz' : name;
  }

  Map<String, Object?> toJson() => {
    'p': path,
    'w': when,
    if (page != null) 'g': page,
    if (y != null) 'y': y,
    if (label.isNotEmpty) 'l': label,
    if (repeats) 'ru': repeatUnit,
    if (repeats) 'rn': repeatN,
    if (kind.isNotEmpty) 'kd': kind,
    't': modified,
    if (deleted) 'x': 1,
  };

  static NoteReminder? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final p = j['p'], w = j['w'], t = j['t'];
    if (p is! String || w is! num || t is! num) return null;
    return NoteReminder(
      id: id,
      path: p,
      when: w.toInt(),
      page: (j['g'] as num?)?.toInt(),
      y: (j['y'] as num?)?.toDouble(),
      label: (j['l'] as String?) ?? '',
      repeatUnit: (j['ru'] as String?) ?? '',
      repeatN: (j['rn'] as num?)?.toInt() ?? 1,
      kind: (j['kd'] as String?) ?? '',
      modified: t.toInt(),
      deleted: j['x'] == 1,
    );
  }

  /// Schlüssel einer einzelnen Auslösung (für „gesehen“ zwischen Geräten).
  String fireKey(DateTime d) => 'r:$id|${d.millisecondsSinceEpoch}';

  static DateTime _advance(DateTime base, String unit, int n, int steps) {
    switch (unit) {
      case 'd':
        return DateTime(base.year, base.month, base.day + n * steps, base.hour, base.minute);
      case 'w':
        return DateTime(base.year, base.month, base.day + 7 * n * steps, base.hour, base.minute);
      case 'm':
        return _addMonths(base, n * steps);
      case 'y':
        return _addMonths(base, 12 * n * steps);
    }
    return base;
  }

  /// Monate addieren; ein 31. wird im kürzeren Monat zum letzten Tag.
  static DateTime _addMonths(DateTime d, int months) {
    final total = d.year * 12 + (d.month - 1) + months;
    final y = total ~/ 12, m = total % 12 + 1;
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > last ? last : d.day, d.hour, d.minute);
  }

  /// Alle Auslösungen im Zeitraum (`after`, `until`].
  List<DateTime> fires(DateTime after, DateTime until) {
    final base = DateTime.fromMillisecondsSinceEpoch(when);
    final out = <DateTime>[];
    if (!repeats) {
      if (base.isAfter(after) && !base.isAfter(until)) out.add(base);
      return out;
    }
    for (var i = 0; i < 5000; i++) {
      final d = _advance(base, repeatUnit, repeatN, i);
      if (d.isAfter(until)) break;
      if (d.isAfter(after)) out.add(d);
    }
    return out;
  }

  /// Nächste Auslösung ab [from] (für die Liste), `null` wenn keine mehr kommt.
  DateTime? next(DateTime from) {
    final base = DateTime.fromMillisecondsSinceEpoch(when);
    if (!repeats) return base.isAfter(from) ? base : null;
    for (var i = 0; i < 20000; i++) {
      final d = _advance(base, repeatUnit, repeatN, i);
      if (d.isAfter(from)) return d;
    }
    return null;
  }

  String get repeatText {
    if (!repeats) return 'einmalig';
    if (repeatN == 1) return switch (repeatUnit) {
      'd' => 'jeden Tag',
      'w' => 'jede Woche',
      'm' => 'jeden Monat',
      _ => 'jedes Jahr',
    };
    const names = {'d': 'Tage', 'w': 'Wochen', 'm': 'Monate', 'y': 'Jahre'};
    return 'alle $repeatN ${names[repeatUnit] ?? ''}';
  }
}

/// Alle Notiz-Erinnerungen. Jedes Gerät schreibt nur seine eigene Datei
/// `/_Meldungen/rem.<Gerät>.json` (gesamter bekannter Stand) und liest die der anderen;
/// je Kennung gilt der Eintrag mit der neueren Änderungszeit. Gelöschte Einträge bleiben
/// als Markierung erhalten, damit das Löschen auf allen Geräten ankommt.
class NoteReminders extends ChangeNotifier {
  NoteReminders({this.dirName = '_Meldungen', String? deviceId}) : _device = deviceId;

  static final instance = NoteReminders();
  static final _log = Logger('NoteReminders');
  static final _name = RegExp(r'^rem\.([A-Za-z0-9]+)\.json$');

  /// Gelöschte Einträge werden nach dieser Zeit endgültig vergessen.
  static const keepDeleted = Duration(days: 60);

  final String dirName;
  final String? _device;
  String get device => _device ?? PdfStateSync.deviceId;

  final Map<String, NoteReminder> _all = {};
  bool _dirty = false;

  /// Wird nach jeder Änderung aufgerufen (z. B. um Meldungen neu zu planen).
  Future<void> Function()? onChanged;

  List<NoteReminder> get active => [for (final r in _all.values) if (!r.deleted) r]..sort((a, b) => a.when.compareTo(b.when));

  bool get hasAny => _all.values.any((r) => !r.deleted);

  @visibleForTesting
  void put(NoteReminder r) => _merge(r);

  List<NoteReminder> forPath(String path) => [for (final r in active) if (r.path == path) r];

  static String newId() {
    final r = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final s = (DateTime.now().millisecondsSinceEpoch * 7919 % 1679616).toRadixString(36);
    return '$r$s';
  }

  void _merge(NoteReminder r) {
    final mine = _all[r.id];
    if (mine == null || r.modified > mine.modified) _all[r.id] = r;
  }

  /// Liest die Dateien aller Geräte und mischt sie in den eigenen Stand.
  Future<void> load({DateTime? now}) async {
    final dir = Directory('${FileManager.documentsDirectory}/$dirName');
    if (!dir.existsSync()) return;
    var changed = false;
    for (final f in dir.listSync().whereType<File>()) {
      final base = f.path.split(Platform.pathSeparator).last;
      if (!_name.hasMatch(base)) continue;
      try {
        final bytes = await FileManager.readFile('/$dirName/$base');
        if (bytes == null || bytes.isEmpty) continue;
        final j = jsonDecode(utf8.decode(bytes));
        if (j is! Map) continue;
        j.forEach((k, v) {
          if (k is! String) return;
          final r = NoteReminder.fromJson(k, v);
          if (r == null) return;
          final before = _all[k]?.modified;
          _merge(r);
          if (_all[k]!.modified != before) changed = true;
        });
      } on Object catch (e) {
        _log.warning('Erinnerungen von $base nicht lesbar: $e');
      }
    }
    final cutoff = (now ?? DateTime.now()).subtract(keepDeleted).millisecondsSinceEpoch;
    _all.removeWhere((_, r) => r.deleted && r.modified < cutoff);
    if (changed) notifyListeners();
  }

  /// Schreibt die eigene Datei, wenn sich etwas geändert hat.
  Future<void> save() async {
    final path = '/$dirName/rem.$device.json';
    final ids = _all.keys.toList()..sort();
    final json = jsonEncode({for (final k in ids) k: _all[k]!.toJson()});
    if (!_dirty) {
      final old = await FileManager.readFile(path);
      if (old != null && utf8.decode(old, allowMalformed: true) == json) return;
    }
    await FileManager.writeFile(path, utf8.encode(json), awaitWrite: true);
    _dirty = false;
  }

  Future<void> _changed() async {
    _dirty = true;
    notifyListeners();
    await save();
    try {
      await onChanged?.call();
    } on Object catch (e) {
      _log.warning('Meldungen nach Änderung nicht neu geplant: $e');
    }
  }

  Future<NoteReminder> add({
    required String path,
    required DateTime when,
    int? page,
    double? y,
    String label = '',
    String repeatUnit = '',
    int repeatN = 1,
    String kind = '',
  }) async {
    final r = NoteReminder(
      id: newId(),
      path: path,
      when: when.millisecondsSinceEpoch,
      page: page,
      y: y,
      label: label,
      repeatUnit: repeatUnit,
      repeatN: repeatN,
      kind: kind,
    );
    _all[r.id] = r;
    await _changed();
    return r;
  }

  Future<void> update(NoteReminder r) async {
    r.modified = DateTime.now().millisecondsSinceEpoch;
    _all[r.id] = r;
    await _changed();
  }

  Future<void> remove(String id) async {
    final r = _all[id];
    if (r == null) return;
    r.deleted = true;
    r.modified = DateTime.now().millisecondsSinceEpoch;
    await _changed();
  }

  /// Notiz wurde umbenannt oder verschoben: Erinnerungen mitnehmen.
  Future<void> moved(String from, String to) async {
    var any = false;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in _all.values) {
      if (r.deleted) continue;
      if (r.path == from) {
        r.path = to;
        r.modified = now;
        any = true;
      } else if (r.path.startsWith('$from/')) {
        r.path = '$to${r.path.substring(from.length)}';
        r.modified = now;
        any = true;
      }
    }
    if (any) await _changed();
  }

  /// Meldungen für den Planer: Auslösungen im Zeitraum, noch nicht bestätigt.
  List<PlannedNotice> plan({
    required DateTime now,
    required bool Function(String key) acked,
  }) {
    final out = <PlannedNotice>[];
    final until = now.add(ReminderPlanner.horizon);
    for (final r in active) {
      for (final d in r.fires(now, until)) {
        final key = r.fireKey(d);
        if (acked(key)) continue;
        final where = r.page == null ? 'Notizbuch' : 'Seite ${r.page! + 1}';
        final name = r.path.contains('/') ? r.path.substring(r.path.lastIndexOf('/') + 1) : r.path;
        out.add(
          PlannedNotice(
            key: key,
            id: ReminderPlanner.idFor(key),
            when: d,
            title: r.title,
            body: r.isVoice ? 'Aufnahme' : (r.label.trim().isEmpty ? 'Notiz · $where' : '$name · $where'),
            isTask: false,
            extra: {'k': 'r', if (r.isVoice) 'kind': 'v', 'path': r.path, if (r.page != null) 'page': r.page, if (r.y != null) 'y': r.y},
          ),
        );
      }
    }
    return out;
  }

  /// Hört auf Änderungen anderer Geräte (neue/aktualisierte Dateien im Meldungsordner).
  StreamSubscription<FileOperation>? _sub;
  Timer? _timer;

  void start() {
    _sub ??= FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/$dirName/rem.') && !op.filePath.contains('.$device.')) {
        _timer?.cancel();
        _timer = Timer(const Duration(seconds: 3), () async {
          await load();
          try {
            await onChanged?.call();
          } on Object catch (_) {}
        });
      }
    });
  }
}
