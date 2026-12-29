import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/health_report_pdf.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/prefs.dart';

/// Gesundheitsakte: je Jahr eine PDF in der Ablage (verschlüsselt, mit abgeglichen),
/// die einmal im Monat als neue Fassung geschrieben wird. Ältere Fassungen bleiben.
abstract class HealthArchive {
  static const folder = 'Gesundheit';
  static String fileName(int year) => 'Gesundheitsakte $year.pdf';
  static String key(int year) => 'health/akte/$year';

  static String _month(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  /// In Tests ersetzbar.
  static bool Function() ready = () => AblageService.unlocked && AblageService.hasLocation;
  static Future<void> Function(String name, Uint8List bytes) write = _write;
  static Future<List<Finding>> Function() findings = HealthFindings.list;

  /// Jahre, zu denen es Werte oder Befunde gibt, und immer das laufende.
  static List<int> years(MoveRepo repo, List<Finding> list, DateTime now) {
    final health = MoveHealth(repo.state);
    return {
      now.year,
      for (final g in MoveGroup.values)
        for (final t in g.types)
          for (final d in health.daysOf(t)) d.year,
      for (final f in list) f.date.year,
    }.where((y) => y <= now.year).toList()..sort();
  }

  /// Das laufende Jahr einmal je Monat, ein vergangenes einmal nach seinem Ende.
  static bool due(MoveRepo repo, int year, DateTime now) {
    final done = repo.state.value(key(year));
    if (done is! String) return true;
    return year == now.year ? done != _month(now) : done.compareTo('${year + 1}-01') < 0;
  }

  static var _running = false;

  /// Schreibt die fälligen Jahre, mit [force] alle. Liefert die Zahl der Dateien.
  static Future<int> run(MoveRepo repo, DateTime now, {bool force = false}) async {
    if (_running || !repo.loaded || !ready()) return 0;
    _running = true;
    try {
      // Beim allerersten Mal auch holen, was Health Connect noch von früher hat.
      if (!List.generate(3, (i) => now.year - i).any((y) => repo.state.value(key(y)) != null)) {
        await MoveHealthService.backfill(repo, months: 24);
      }
      final list = await findings();
      var written = 0;
      for (final year in years(repo, list, now)) {
        if (!force && !due(repo, year, now)) continue;
        await write(fileName(year), await HealthReportPdf.archive(repo, list, year, now));
        await repo.set(key(year), _month(now));
        written++;
      }
      return written;
    } finally {
      _running = false;
    }
  }

  /// Beim Öffnen von Feder, still; ein Fehler wird beim nächsten Mal nachgeholt.
  static Future<void> auto(MoveRepo repo, DateTime now) async {
    if (!stows.healthArchive.value) return;
    try {
      await run(repo, now);
    } on Object {
      // Keine Werte ins Protokoll.
    }
  }

  static Future<void> _write(String name, Uint8List bytes) async {
    final store = await AblageService.open();
    final docs = (await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value)).docs;
    final old = docs.where((d) => d.folder == folder && d.name == name && d.deleted == 0 && !d.conflictCopy).firstOrNull;
    if (old == null) {
      await AblageFeder.put(store, name: name, bytes: bytes, folder: folder, existing: docs);
    } else {
      await store.replaceContent(old, BytesSource(bytes), modified: DateTime.now().millisecondsSinceEpoch);
    }
    AblageAuto.requestSoon();
  }
}
