/// Import der Vertragsdaten als CSV: Verträge, Fristen, Preise, Abschläge und
/// Boni. Geplant wird nur; gespeichert wird erst nach „Übernehmen“.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/usage/usage_csv.dart';
import 'package:saber/data/usage/usage_data.dart';
import 'package:saber/data/usage/usage_model.dart';
import 'package:saber/data/usage/usage_tariff.dart';

const _head = 'Satzart';

/// Erkennt die Dateiart an der Kopfzeile.
bool isContractCsv(Uint8List bytes) {
  final rows = csvRows(decodeCsv(bytes));
  return rows.isNotEmpty &&
      rows.first.length > 3 &&
      rows.first.first.trim() == _head;
}

class _Row {
  _Row(this.line, this.cells);
  final int line;
  final Map<String, String> cells;

  String operator [](String name) => cells[name] ?? '';
  String get kind => this['Satzart'].toUpperCase();
  String get contract => this['Vertrag'];
  String get name => this['Bezeichnung'];
  String get value => this['Wert'];
  String get unit => this['Einheit'];
  String get status => this['Status'].toLowerCase();
  DateTime? get from => parseCsvDay(this['Von']);
  DateTime? get to => parseCsvDay(this['Bis']);
  double? get number => parseReadingValue(value);
  double? get tax => parseReadingValue(this['Steuer_Prozent']);
  double? get share => parseReadingValue(this['Mengenanteil_Prozent']);

  UsageGroup? get group => switch (this['Gruppe'].toLowerCase()) {
    'strom' => UsageGroup.power,
    'gas' => UsageGroup.gas,
    'wasser' => UsageGroup.water,
    _ => null,
  };

  bool get feed =>
      name.toLowerCase().contains('einspeis') ||
      name.toLowerCase().contains('einliefer');

  UsageMeter? get meter => switch (group) {
    UsageGroup.gas => UsageMeter.gas,
    UsageGroup.water => UsageMeter.water,
    UsageGroup.power => feed ? UsageMeter.feed : UsageMeter.draw,
    null => null,
  };
}

DateTime? parseCsvDay(String text) {
  final m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(text.trim());
  if (m == null) return null;
  final d = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
  final day = usageDay(y, mo, d);
  return day.day == d && day.month == mo ? day : null;
}

/// Eine Abweichung: Feder hat etwas anderes als die Datei.
class ContractConflict {
  ContractConflict(this.contract, this.what, this.apply);
  final String contract, what;

  /// Übernimmt den Wert aus der Datei.
  final void Function() apply;
}

class ContractPlan {
  ContractPlan._(this._state, this._newId, this._importId);
  final MoveState _state;
  final String Function() _newId;
  final String _importId;

  /// Je Vertrag: wie viele Angaben neu sind und wie viele schon da waren.
  final added = <String, int>{};
  final same = <String, int>{};
  final conflicts = <ContractConflict>[];

  /// Fehlerhafte und unbekannte Zeilen, mit Zeilennummer.
  final problems = <String>[];

  /// Hinweise, die keine Fehler sind.
  final notes = <String>[];

  /// Geänderte Einträge (Schlüssel → neuer Wert).
  final _changed = <String, Map<String, Object?>>{};

  Set<String> get contracts => {...added.keys, ...same.keys};
  int get addedTotal => added.values.fold(0, (a, b) => a + b);

  /// Wirft [FormatException] bei falschem Kopf oder unbekannter Version.
  static ContractPlan of(
    Uint8List bytes,
    MoveState state, {
    required String Function() newId,
    required String importId,
  }) {
    final rows = csvRows(decodeCsv(bytes));
    if (rows.isEmpty) throw const FormatException('Die Datei ist leer.');
    final head = [for (final h in rows.first) h.trim()];
    for (final name in const ['Satzart', 'Vertrag', 'Bezeichnung', 'Wert']) {
      if (!head.contains(name)) {
        throw FormatException('Die Spalte „$name“ fehlt.');
      }
    }
    final list = <_Row>[];
    for (var i = 1; i < rows.length; i++) {
      final cells = rows[i];
      if (cells.every((c) => c.trim().isEmpty)) continue;
      list.add(
        _Row(i + 1, {
          for (var c = 0; c < head.length && c < cells.length; c++)
            head[c]: cells[c].trim(),
        }),
      );
    }
    final version = list.where((r) => r.kind == 'FORMAT').firstOrNull;
    if (version == null || version.value != '1') {
      throw const FormatException(
        'Unbekannte Formatversion. Feder liest nur Version 1.',
      );
    }
    final plan = ContractPlan._(state, newId, importId);
    // Verträge zuerst, damit Fristen und Preise ihren Vertrag finden.
    for (final row in list) {
      if (row.kind == 'VERTRAG') plan._contract(row, _earliest(list, row.contract));
    }
    for (final row in list) {
      switch (row.kind) {
        case 'FORMAT' || 'VERTRAG':
          break;
        case 'FRIST':
          plan._term(row);
        case 'PREIS':
          plan._price(row);
        case 'UMRECHNUNG':
          break;
        case 'ABSCHLAG':
          plan._payment(row);
        case 'BONUS':
          plan._bonus(row);
        case 'WECHSEL':
          plan._swap(row);
        case 'ABLESUNG':
          plan._reading(row);
        default:
          plan._bad(row, 'unbekannte Satzart');
      }
    }
    plan._factors([
      for (final r in list)
        if (r.kind == 'UMRECHNUNG') r,
    ]);
    plan._contractNotes(list);
    return plan;
  }

  void _bad(_Row row, String why) =>
      problems.add('Zeile ${row.line}: $why, wird ausgelassen.');

  void _count(Map<String, int> map, String contract) =>
      map[contract] = (map[contract] ?? 0) + 1;

  /// Kennung des Tarifs zu einem Vertrag.
  static String keyOf(String contract) =>
      't/csv-${contract.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}';

  Map<String, Object?>? _current(String key) {
    final changed = _changed[key];
    if (changed != null) return changed;
    final value = _state.value(key);
    return value is Map ? _copy(value) : null;
  }

  static Map<String, Object?> _copy(Map<Object?, Object?> m) =>
      (jsonDecode(jsonEncode(m)) as Map).cast<String, Object?>();

  Map<String, Object?>? _tariff(_Row row) {
    final t = _current(keyOf(row.contract));
    if (t == null) _bad(row, 'kein Vertrag „${row.contract}“');
    return t;
  }

  /// Vergleicht einen Wert: neu, gleich oder abweichend.
  void _merge(
    _Row row,
    String what,
    Object? old,
    Object? next,
    void Function() apply,
  ) {
    final name = row.contract.isEmpty ? row['Gruppe'] : row.contract;
    if (old == null) {
      apply();
      _count(added, name);
    } else if (jsonEncode(old) == jsonEncode(next)) {
      _count(same, name);
    } else {
      conflicts.add(ContractConflict(name, what, apply));
    }
  }

  /// Frühestes Datum der Preise und Zahlungen eines Vertrags.
  static DateTime? _earliest(List<_Row> rows, String contract) {
    DateTime? first;
    for (final r in rows) {
      if (r.contract != contract ||
          !const ['PREIS', 'ABSCHLAG', 'BONUS'].contains(r.kind)) {
        continue;
      }
      final d = r.from;
      if (d != null && (first == null || d.isBefore(first))) first = d;
    }
    return first;
  }

  void _contract(_Row row, DateTime? earliest) {
    final group = row.group;
    if (row.contract.isEmpty || group == null) {
      return _bad(row, 'Vertrag ohne Kennung oder Gruppe');
    }
    // Ohne bekannten Beginn gilt der Tarif ab dem ersten Preis bzw. Abschlag.
    final from = row.from ?? earliest ?? usageDay(2000, 1, 1);
    if (row.from == null) {
      notes.add(
        '${row.contract}: Vertragsbeginn nicht angegeben, gerechnet wird ab ${usageDate(from)}.',
      );
    }
    final key = keyOf(row.contract);
    final next = [group.name, row.value, dayKey(from), _dayOrNull(row.to)];
    final t = _current(key);
    if (t == null &&
        _state.tariffs.any(
          (x) =>
              x.group == group &&
              !x.id.startsWith('csv-') &&
              x.activeOn(from),
        )) {
      notes.add(
        '${row.contract}: Für ${group.label} gibt es schon einen selbst angelegten Tarif. Er bleibt stehen.',
      );
    }
    final old = t == null ? null : [t['g'], t['p'], t['f'], t['to']];
    _merge(row, 'Vertrag (Anbieter und Laufzeit)', old, next, () {
      final m =
          _current(key) ??
          <String, Object?>{
            'x': [
              [null, group == UsageGroup.water ? 7 : 19],
            ],
          };
      m['g'] = group.name;
      m['p'] = row.value;
      m['f'] = dayKey(from);
      final to = row.to;
      if (to == null) {
        m.remove('to');
      } else {
        m['to'] = dayKey(to);
      }
      _changed[key] = m;
    });
  }

  static String? _dayOrNull(DateTime? d) => d == null ? null : dayKey(d);

  /// Datum einer Frist: im Feld „Wert“, sonst „Bis“ oder „Von“.
  DateTime? _termDay(_Row row) =>
      parseCsvDay(row.value) ?? row.to ?? row.from;

  static String? _unitCode(String unit, {bool open = false}) {
    final u = unit.toLowerCase();
    if (u.startsWith('tag')) return 'd';
    if (u.startsWith('woche')) return 'w';
    if (u.startsWith('monat')) return 'm';
    if (open && u.startsWith('unbefristet')) return 'u';
    return null;
  }

  void _term(_Row row) {
    final t = _tariff(row);
    if (t == null) return;
    final key = keyOf(row.contract);
    void field(String what, Map<String, Object?> set, {bool root = false}) {
      final now = _current(key)!;
      final target = root
          ? now
          : (now['v'] as Map?)?.cast<String, Object?>() ??
                <String, Object?>{};
      // Voreingestellte Einheiten zählen erst mit der Zahl dazu.
      final main = set.keys.first;
      final old = target[main] == null
          ? null
          : [for (final k in set.keys) target[k]];
      _merge(row, what, old, set.values.toList(), () {
        final m = _current(key)!;
        if (root) {
          m.addAll(set);
        } else {
          m['v'] = {
            ...?(m['v'] as Map?)?.cast<String, Object?>(),
            ...set,
          };
        }
        _changed[key] = m;
      });
    }

    final name = row.name.toLowerCase();
    if (name.startsWith('mindestlaufzeit')) {
      final months = row.number?.round(), start = row.from;
      if (months == null || start == null) return _bad(row, 'Angabe fehlt');
      field('Mindestlaufzeit', {'mm': months, 's': dayKey(start)});
    } else if (name.startsWith('vertragsende')) {
      final day = _termDay(row);
      if (day == null) return _bad(row, 'Datum fehlt');
      field('Vertragsende', {'e': dayKey(day)});
    } else if (name.startsWith('kündigungsfrist')) {
      final n = row.number?.round(), unit = _unitCode(row.unit);
      if (n == null || unit == null) return _bad(row, 'Frist unklar');
      field('Kündigungsfrist', {'n': n, 'nu': unit});
    } else if (name.startsWith('verlängerung')) {
      final open = row.value.toLowerCase().startsWith('unbefristet');
      final unit = open ? 'u' : _unitCode(row.unit, open: true);
      if (unit == null) return _bad(row, 'Verlängerung unklar');
      field('Verlängerung', {'r': row.number?.round() ?? 0, 'ru': unit});
    } else if (name.startsWith('preisgarantie')) {
      final day = _termDay(row);
      if (day == null) return _bad(row, 'Datum fehlt');
      field('Preisgarantie', {'pu': dayKey(day)});
    } else if (name.contains('jahresabrechnung')) {
      final day = _termDay(row);
      if (day == null) return _bad(row, 'Datum fehlt');
      field('Abrechnungsstichtag', {'bd': dayKey(day)}, root: true);
    } else {
      _bad(row, 'unbekannte Frist');
    }
  }

  void _price(_Row row) {
    if (_tariff(row) == null) return;
    final key = keyOf(row.contract);
    final from = row.from, price = row.number;
    final unit = row.unit.toLowerCase();
    final perYear = unit.contains('jahr');
    final cents = unit.startsWith('ct');
    if (from == null ||
        price == null ||
        row.name.isEmpty ||
        !(perYear || unit.contains('/kwh') || unit.contains('/m'))) {
      return _bad(row, 'Preis, Einheit oder Datum fehlt');
    }
    final value = cents ? price / 100 : price;
    final end = row.to;
    final tax = row.tax;
    final share = row.share ?? 100.0;
    Map<String, Object?>? component(Map<String, Object?> t) => [
      for (final c in (t['c'] as List?) ?? const [])
        if (c is Map && c['n'] == row.name) c.cast<String, Object?>(),
    ].firstOrNull;

    List<Object?>? entry(Object? list) => [
      for (final e in (list as List?) ?? const [])
        if (e is List && e.isNotEmpty && e[0] == dayKey(from)) e,
    ].firstOrNull?.cast<Object?>();

    List<Object?> replaced(Object? list, List<Object?> next) => [
      for (final e in (list as List?) ?? const [])
        if (!(e is List && e.isNotEmpty && e[0] == dayKey(from))) e,
      next,
    ];

    final c = component(_current(key)!);
    final have = entry(c?['v']);
    final haveTax = entry(c?['t']);
    final old = have == null
        ? null
        : [
            (have[1] as num).toDouble(),
            have.length > 2 ? have[2] : null,
            (haveTax?[1] as num?)?.toDouble(),
            (c!['s'] as num?)?.toDouble() ?? 100.0,
          ];
    _merge(
      row,
      '${row.name} ab ${usageDate(from)}',
      old,
      [value, _dayOrNull(end), tax, share],
      () {
        final t = _current(key)!;
        final list = [...?(t['c'] as List?)];
        var at = list.indexWhere((x) => x is Map && x['n'] == row.name);
        if (at < 0) {
          list.add(<String, Object?>{
            'n': row.name,
            if (perYear) 'y': true,
            'v': <Object?>[],
          });
          at = list.length - 1;
        }
        final comp = (list[at] as Map).cast<String, Object?>();
        comp['v'] = replaced(comp['v'], [
          dayKey(from),
          value,
          if (end != null) dayKey(end),
        ]);
        if (tax != null) comp['t'] = replaced(comp['t'], [dayKey(from), tax]);
        if (share != 100) comp['s'] = share;
        list[at] = comp;
        t['c'] = list;
        _changed[key] = t;
      },
    );
  }

  void _payment(_Row row) {
    if (_tariff(row) == null) return;
    final key = keyOf(row.contract);
    final from = row.from, amount = row.number;
    if (from == null || amount == null) {
      return _bad(row, 'Betrag oder Datum fehlt');
    }
    final to = row.to ?? from;
    final year = int.tryParse(
      RegExp(r'Abrechnung\D*(\d{4})').firstMatch(row['Notiz'])?.group(1) ?? '',
    );
    final skipped =
        row.status.contains('nicht gezahlt') || row.status.contains('storn');
    final next = Payment(
      from: from,
      to: to,
      amount: amount,
      year: year,
      skipped: skipped,
      name: row.name.isEmpty ? 'Abschlag' : row.name,
    );
    bool sameKey(Object? p) =>
        p is Map && p['f'] == dayKey(from) && p['n'] == next.name;
    final old = [
      for (final p in (_current(key)!['z'] as List?) ?? const [])
        if (sameKey(p)) p,
    ].firstOrNull;
    final normal = old == null
        ? null
        : Payment.list([old]).firstOrNull?.toJson();
    _merge(row, '${next.name} ${usageDate(from)}', normal, next.toJson(), () {
      final t = _current(key)!;
      t['z'] = [
        for (final p in (t['z'] as List?) ?? const [])
          if (!sameKey(p)) p,
        next.toJson(),
      ];
      _changed[key] = t;
    });
  }

  void _bonus(_Row row) {
    if (_tariff(row) == null) return;
    final key = keyOf(row.contract);
    final day = row.from, amount = row.number;
    if (day == null || amount == null) {
      return _bad(row, 'Betrag oder Datum fehlt');
    }
    final onBill = row.status.contains('verrechn');
    final next = Bonus(
      amount: amount,
      day: day,
      onBill: onBill,
      received: row.status == 'verrechnet' || row.status == 'erhalten',
      name: row.name,
    );
    bool sameKey(Object? b) =>
        b is Map && b['d'] == dayKey(day) && (b['n'] ?? '') == row.name;
    final old = [
      for (final b in (_current(key)!['bo'] as List?) ?? const [])
        if (sameKey(b)) b as Map,
    ].firstOrNull;
    final normal = old == null
        ? null
        : Bonus(
            amount: (old['a'] as num).toDouble(),
            day: day,
            onBill: old['b'] == true,
            received: old['r'] == true,
            name: row.name,
          ).toJson();
    _merge(row, '${row.name} ${usageDate(day)}', normal, next.toJson(), () {
      final t = _current(key)!;
      t['bo'] = [
        for (final b in (t['bo'] as List?) ?? const [])
          if (!sameKey(b)) b,
        next.toJson(),
      ];
      _changed[key] = t;
    });
  }

  void _swap(_Row row) {
    final meter = row.meter, day = row.from, value = row.number;
    if (meter == null || day == null || value == null) {
      return _bad(row, 'Gruppe, Datum oder Stand fehlt');
    }
    final name = row.name.toLowerCase();
    final field = name.startsWith('endstand')
        ? 'e'
        : (name.startsWith('anfangsstand') ? 's' : null);
    if (field == null) return _bad(row, 'unbekannte Angabe zum Wechsel');
    final key = 'pswap/${meter.name}/${dayKey(day)}';
    final old = _current(key)?[field];
    _merge(
      row,
      '${meter.label}: ${row.name} ${usageDate(day)}',
      (old as num?)?.toDouble(),
      value,
      () => _changed[key] = {...?_current(key), 'd': dayKey(day), field: value},
    );
  }

  void _reading(_Row row) {
    final meter = row.meter, day = row.from, value = row.number;
    if (meter == null || day == null || value == null) {
      return _bad(row, 'Gruppe, Datum oder Stand fehlt');
    }
    final there = _state.readings
        .where((r) => r.meter == meter && r.day == day)
        .firstOrNull;
    final key = 'r/${there?.id ?? _newId()}';
    _merge(
      row,
      '${meter.label} am ${usageDate(day)}',
      there?.value,
      value,
      () => _changed[key] = there != null
          ? there.copyWith(value: value).toJson()
          : Reading(
              id: key.substring(2),
              meter: meter,
              day: day,
              value: value,
              note: row['Notiz'],
              imported: _importId,
            ).toJson(),
    );
  }

  void _factors(List<_Row> rows) {
    if (rows.isEmpty) return;
    final heat = <DateTime, double>{}, state = <DateTime, double>{};
    final line = <DateTime, _Row>{};
    for (final row in rows) {
      final from = row.from, v = row.number;
      final name = row.name.toLowerCase();
      final target = name.startsWith('brennwert')
          ? heat
          : (name.startsWith('zustandszahl') ? state : null);
      if (from == null || v == null || target == null) {
        _bad(row, 'Umrechnung unvollständig');
        continue;
      }
      target[from] = v;
      line[from] = row;
    }
    final have = {for (final f in _state.gasFactors) f.from: f};
    final all = {...have};
    for (final day in line.keys.toList()..sort()) {
      final earlier =
          (all.values.where((f) => f.from.isBefore(day)).toList()
                ..sort((a, b) => a.from.compareTo(b.from)))
              .lastOrNull;
      final old = have[day];
      final h = heat[day] ?? old?.heat ?? earlier?.heat;
      final s = state[day] ?? old?.state ?? earlier?.state;
      if (h == null || s == null) {
        _bad(line[day]!, 'Brennwert oder Zustandszahl fehlt');
        continue;
      }
      final next = GasFactor(day, h, s);
      all[day] = next;
      _merge(
        line[day]!,
        'Gas-Umrechnung ab ${usageDate(day)}',
        old?.toJson(),
        next.toJson(),
        () {
          final list = GasFactor.list(
            _changed['gasf']?['list'] ?? _state.value('gasf'),
          ).where((f) => f.from != day).toList()..add(next);
          _changed['gasf'] = {
            'list': [for (final f in list) f.toJson()],
          };
        },
      );
    }
  }

  /// Notizen aus Vertrag, Fristen und Boni gehen in die Notiz des Vertrags.
  void _contractNotes(List<_Row> rows) {
    final byContract = <String, List<String>>{};
    for (final r in rows) {
      if (!const ['VERTRAG', 'FRIST', 'BONUS'].contains(r.kind)) continue;
      final text = r['Notiz'];
      if (text.isEmpty || r.contract.isEmpty) continue;
      final label = r.kind == 'VERTRAG' ? '' : '${r.name}: ';
      byContract.putIfAbsent(r.contract, () => []).add('$label$text');
    }
    for (final e in byContract.entries) {
      final key = keyOf(e.key);
      final t = _current(key);
      if (t == null) continue;
      final v = (t['v'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
      final old = '${v['no'] ?? ''}';
      // Nur ergänzen, was noch nicht dasteht; Eigenes bleibt.
      final more = [
        for (final line in e.value)
          if (!old.contains(line)) line,
      ];
      if (more.isEmpty) continue;
      t['v'] = {...v, 'no': [if (old.isNotEmpty) old, ...more].join('\n')};
      _changed[key] = t;
      _count(added, e.key);
    }
  }

  /// Was gespeichert wird, samt Merker für „Zurücknehmen“.
  Map<String, Object?> finish() {
    final next = <String, Object?>{
      for (final e in _changed.entries)
        e.key: e.key == 'gasf' ? e.value['list'] : e.value,
    };
    if (next.isEmpty) return next;
    return {
      ...next,
      undoKey: {
        'before': {for (final key in next.keys) key: _state.value(key)},
        'after': {...next},
      },
    };
  }

  static const undoKey = 'import/contracts';

  /// Setzt den letzten Vertragsimport zurück. Was seitdem von Hand geändert
  /// wurde, bleibt, wie es ist.
  static (Map<String, Object?>, int kept) undo(MoveState state) {
    final record = state.value(undoKey);
    if (record is! Map) return (const {}, 0);
    final before = record['before'] as Map, after = record['after'] as Map;
    final out = <String, Object?>{undoKey: null};
    var kept = 0;
    for (final key in after.keys.cast<String>()) {
      if (_canon(state.value(key)) == _canon(after[key])) {
        out[key] = before[key];
      } else {
        kept++;
      }
    }
    return (out, kept);
  }

  static String _canon(Object? v) => jsonEncode(_sorted(v));

  static Object? _sorted(Object? v) => switch (v) {
    final Map<Object?, Object?> m => {
      for (final k in m.keys.map((k) => '$k').toList()..sort())
        k: _sorted(m[k]),
    },
    final List<Object?> l => [for (final e in l) _sorted(e)],
    final num n => n.toDouble(),
    _ => v,
  };
}
