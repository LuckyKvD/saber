import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/prefs.dart';

/// Vom Nutzer gewählte Ordner: Neue PDFs darin werden übernommen und beurteilt.
/// Die Dateien im Ordner bleiben unverändert.
abstract class HealthFolders {
  /// In Tests ersetzbar.
  static Future<List<Map<Object?, Object?>>> Function(String uri) listFiles = (uri) => PdfLabNative.listTree(uri);
  static Future<Uint8List> Function(String uri) readFile = PdfLabNative.read;

  static ValueNotifier<String> stow(FindingKind k) => switch (k) {
    FindingKind.labor => stows.healthFolderLab,
    FindingKind.ekg => stows.healthFolderEkg,
    FindingKind.arzt => stows.healthFolderDoc,
  };

  /// Was beim letzten Einlesen übersprungen oder nicht beurteilt wurde.
  static final problems = ValueNotifier<List<String>>(const []);

  /// Zählt hoch, wenn neue oder neu beurteilte Befunde da sind.
  static final changed = ValueNotifier(0);
  static Future<int>? _run;

  /// Offene Beurteilungen: Kennung → Fehlversuche.
  static Map<String, int> _pending() => {
    for (final e in stows.healthPending.value.split(','))
      if (e.contains(':')) e.split(':').first: int.tryParse(e.split(':').last) ?? 0,
  };

  static void _setTries(String id, int? tries) {
    final next = _pending();
    tries == null ? next.remove(id) : next[id] = tries;
    stows.healthPending.value = [for (final e in next.entries) '${e.key}:${e.value}'].join(',');
  }

  static Future<bool> choose(FindingKind k) async {
    final r = await PdfLabNative.pickTree();
    if (r == null) return false;
    stow(k).value = '${r.uri}\n${r.name}';
    return true;
  }

  static ({String uri, String name})? folder(FindingKind k) {
    final v = stow(k).value.split('\n');
    return v.length < 2 || v.first.isEmpty ? null : (uri: v.first, name: v[1]);
  }

  /// Übernimmt neue PDFs und lässt bis zu [limit] noch offene Befunde beurteilen.
  /// Läuft schon ein Durchgang, wartet der Aufrufer auf dessen Ergebnis.
  static Future<int> scan({int limit = 5}) => _run ??= _scan(limit).whenComplete(() => _run = null);

  static Future<int> _scan(int limit) async {
    final issues = <String>[];
    var added = 0;
    try {
      final known = await HealthFindings.hashes();
      for (final kind in FindingKind.values) {
        final dir = folder(kind);
        if (dir == null) continue;
        try {
          for (final f in await listFiles(dir.uri)) {
            final name = '${f['name'] ?? f['rel']}';
            final size = (f['size'] as num?)?.toInt() ?? 0;
            if (size > HealthFindings.maxBytes) {
              issues.add('$name ist größer als 15 MB und wurde nicht übernommen.');
              continue;
            }
            // Unveränderte Dateien nicht bei jedem Öffnen neu lesen.
            final mark = '${kind.name}|${f['uri']}|$size|${f['modified']}';
            final seen = stows.healthSeen.value.split('\n').toSet();
            if (seen.contains(mark)) continue;
            final bytes = await readFile(f['uri']! as String);
            final problem = HealthFindings.check(bytes);
            if (problem != null) {
              issues.add('$name: $problem');
              continue;
            }
            final hash = '${sha256.convert(bytes)}';
            stows.healthSeen.value = (seen..add(mark)).where((e) => e.isNotEmpty).join('\n');
            if (!known.add(hash)) continue;
            final modified = (f['modified'] as num?)?.toInt() ?? 0;
            final date = modified > 0 ? DateTime.fromMillisecondsSinceEpoch(modified) : DateTime.now();
            final finding = await HealthFindings.add(kind, date, bytes);
            _setTries(finding.id, 0);
            added++;
            changed.value++;
          }
        } on Object {
          issues.add('Der Ordner „${dir.name}“ ist nicht lesbar. Bitte neu wählen.');
        }
      }
      var tries = 0;
      for (final f in await HealthFindings.list()) {
        final failed = _pending()[f.id];
        if (failed == null || tries >= limit) continue;
        tries++;
        try {
          if (f.text.isEmpty) await HealthFindings.assess(f);
          _setTries(f.id, null);
          changed.value++;
        } on Object catch (e) {
          // Nach drei Fehlversuchen nicht weiter von selbst anfragen.
          _setTries(f.id, failed >= 2 ? null : failed + 1);
          issues.add('${f.title}: noch nicht beurteilt ($e).');
          break;
        }
      }
    } finally {
      problems.value = issues;
    }
    return added;
  }
}
