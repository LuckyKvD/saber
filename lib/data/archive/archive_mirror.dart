import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_import.dart';

/// „Ordner abgleichen“: nur Richtung Quellordner → Archiv. Gelöscht wird nie von selbst.
class ArchiveMirrorPlan {
  /// Neue und geänderte Dateien.
  final todo = <ArchiveCandidate>[];
  var fresh = 0, changed = 0, unchanged = 0;

  /// In der Quelle umbenannt oder verschoben (gleicher Inhalt).
  final moves = <({ArchiveDoc doc, ArchiveCandidate file, String folder, String oldRel})>[];

  /// In der Quelle nicht mehr vorhanden; nur nach Auswahl in den Papierkorb.
  final gone = <({String rel, ArchiveDoc doc})>[];

  /// Kein PDF gefunden: leerer, falscher oder nicht lesbarer Ordner. Dann passiert nichts.
  var empty = false;

  bool get nothing => todo.isEmpty && moves.isEmpty && gone.isEmpty;

  static Future<ArchiveMirrorPlan> build(ArchiveCatalog catalog, String tree, List<ArchiveCandidate> files, {String target = '', bool keep = true}) async {
    final plan = ArchiveMirrorPlan();
    final pdfs = [for (final f in files) if (f.isPdf) f];
    if (pdfs.isEmpty) return plan..empty = true;
    final present = {for (final f in pdfs) f.rel};
    final missing = <({String rel, ArchiveDoc doc})>[];
    final used = <String>{};
    for (final s in catalog.sourcesOf(tree)) {
      if (present.contains(s.rel)) {
        used.add(s.doc);
      } else {
        final d = catalog.byId(s.doc);
        if (d != null) missing.add((rel: s.rel, doc: d));
      }
    }
    for (final f in pdfs) {
      if (f.size <= 0) continue;
      final known = catalog.source(tree, f.rel);
      final doc = known == null ? null : catalog.byId(known.doc);
      if (doc != null) {
        if (known!.size == f.size && known.mtime == f.modified) {
          plan.unchanged++;
        } else {
          // Neue Fassung dort, wo das Dokument im Archiv liegt, auch wenn es dort verschoben wurde.
          plan.todo.add(f.replacing(doc.id));
          plan.changed++;
        }
        continue;
      }
      final same = [for (final m in missing) if (m.doc.size == f.size && !used.contains(m.doc.id)) m];
      if (same.isNotEmpty) {
        final sha = await sourceSha256(f.open());
        final hit = same.where((m) => m.doc.sha256 == sha).firstOrNull;
        if (hit != null) {
          used.add(hit.doc.id);
          plan.moves.add((doc: hit.doc, file: f, folder: ArchivePlan.folderFor(f, target, keep), oldRel: hit.rel));
          continue;
        }
      }
      plan.todo.add(f);
      plan.fresh++;
    }
    final seen = <String>{};
    for (final m in missing) {
      if (!used.contains(m.doc.id) && seen.add(m.doc.id)) plan.gone.add(m);
    }
    return plan;
  }

  /// Zieht Umbenennungen und Verschiebungen im Katalog nach.
  void applyMoves(ArchiveCatalog catalog, String tree) {
    for (final m in moves) {
      catalog.place(m.doc.id, m.folder, m.file.name);
      catalog.forgetSource(tree, m.oldRel);
      catalog.rememberSource(tree, m.file.rel, m.file.size, m.file.modified, m.doc.id);
    }
  }
}
