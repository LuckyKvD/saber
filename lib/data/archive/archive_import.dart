import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/archive/archive_text.dart';

/// Eine Datei aus einer Quelle.
class ArchiveCandidate {
  const ArchiveCandidate({required this.source, required this.rel, required this.size, required this.modified, required this.open, this.sha, this.replaces});

  /// Kennung der Quelle (gewählter Ordner bzw. die einzelne Datei).
  final String source;

  /// Pfad ab dem Quellordner, mit `/`.
  final String rel;
  final int size;
  final int modified;
  final AblageSource Function() open;

  /// Erwartete Prüfsumme (beim Zurückholen).
  final String? sha;

  /// Kennung des Dokuments, dessen neue Fassung dies ist (Ordnerabgleich).
  final String? replaces;

  ArchiveCandidate replacing(String doc) => ArchiveCandidate(source: source, rel: rel, size: size, modified: modified, open: open, sha: sha, replaces: doc);

  String get name => rel.substring(rel.lastIndexOf('/') + 1);
  String get folder => rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
  bool get isPdf => rel.toLowerCase().endsWith('.pdf');
}

enum PlanState { fresh, changed, present, unreadable }

/// Vorschau vor dem Import.
class ArchivePlan {
  ArchivePlan(this.items, this.others);
  final List<({ArchiveCandidate file, PlanState state})> items;

  /// Dateien, die keine PDF sind (werden nicht angefasst).
  final int others;

  int count(PlanState s) => items.where((e) => e.state == s).length;

  List<ArchiveCandidate> get todo => [for (final e in items) if (e.state == PlanState.fresh || e.state == PlanState.changed) e.file];

  int get bytes => todo.fold(0, (a, f) => a + f.size);

  /// Grob: Dokumente verschlüsselt (kaum größer) plus Seitentexte im Katalog.
  int get needed => bytes + bytes ~/ 20 + 20 * 1024 * 1024;

  /// Gleicher Name, auch mit dem Zusatz „ (2)“, den [ArchiveCatalog.freeName] vergibt.
  static bool sameName(String stored, String source) {
    if (stored == source) return true;
    final dot = source.lastIndexOf('.');
    final stem = dot > 0 ? source.substring(0, dot) : source;
    final ext = dot > 0 ? source.substring(dot) : '';
    return RegExp('^${RegExp.escape(stem)} \\(\\d+\\)${RegExp.escape(ext)}\$').hasMatch(stored);
  }

  static String folderFor(ArchiveCandidate f, String target, bool keep) => ArchiveImporter.joinFolder(target, keep ? f.folder : '');

  static ArchivePlan build(ArchiveCatalog catalog, List<ArchiveCandidate> files, {String target = '', bool keep = true}) {
    final out = <({ArchiveCandidate file, PlanState state})>[];
    var others = 0;
    for (final f in files) {
      if (!f.isPdf) {
        others++;
        continue;
      }
      var known = catalog.source(f.source, f.rel);
      // Nur „vorhanden“, wenn es auch an dieser Stelle liegt; die Ordnerstruktur zählt.
      final doc = known == null ? null : catalog.byId(known.doc);
      if (doc == null || doc.folder != folderFor(f, target, keep) || !sameName(doc.name, f.name)) known = null;
      final state = f.size <= 0
          ? PlanState.unreadable
          : known == null
          ? PlanState.fresh
          : known.size == f.size && known.mtime == f.modified
          ? PlanState.present
          : PlanState.changed;
      out.add((file: f, state: state));
    }
    return ArchivePlan(out, others);
  }
}

enum ImportResult { added, version, duplicate, failed }

class ArchiveImportReport {
  final lines = <String>[];
  final failed = <ArchiveCandidate>[];
  var added = 0, versions = 0, duplicates = 0;
  var stopped = false;

  String get title => '$added neu · $versions neue Fassungen · $duplicates schon vorhanden · ${failed.length} fehlgeschlagen${stopped ? ' · angehalten' : ''}';
  String get body => lines.join('\n');
}

/// Liest die Seiten eines PDF.
typedef PageExtractor = Future<List<PageText>> Function(AblageSource pdf);

/// Übernimmt Dateien als Kopie ins Archiv. Die Quelle bleibt unangetastet.
class ArchiveImporter {
  ArchiveImporter(this.catalog, this.files, this.key, this.extract, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final ArchiveCatalog catalog;
  final ArchiveFiles files;
  final List<int> key;
  final PageExtractor extract;
  final DateTime Function() _clock;

  static String joinFolder(String a, String b) => [a, b].where((x) => x.isNotEmpty).join('/');

  Future<ArchiveImportReport> run(
    List<ArchiveCandidate> items, {
    String target = '',
    bool keepStructure = true,
    void Function(int done, int total)? onProgress,
    bool Function()? stop,
  }) async {
    final report = ArchiveImportReport();
    // Eigene Kopie: der Import läuft auch nach dem Sperren weiter.
    final keyBytes = Uint8List.fromList(key);
    for (var i = 0; i < items.length; i++) {
      if (stop?.call() ?? false) {
        report.stopped = true;
        break;
      }
      onProgress?.call(i, items.length);
      final f = items[i];
      try {
        await _one(f, joinFolder(target, keepStructure ? f.folder : ''), report, keyBytes);
      } on Object catch (e) {
        report.failed.add(f);
        report.lines.add('FEHLER  ${f.rel}: ${e is AblageException ? e.message : 'nicht lesbar oder nicht speicherbar'}');
      }
    }
    keyBytes.fillRange(0, keyBytes.length, 0);
    onProgress?.call(items.length, items.length);
    catalog.addReport(_clock().millisecondsSinceEpoch, report.title, report.body);
    return report;
  }

  Future<void> _one(ArchiveCandidate f, String folder, ArchiveImportReport report, Uint8List keyBytes) async {
    final source = f.open();
    final sha = await sourceSha256(source);
    if (f.sha != null && f.sha != sha) throw const AblageException('Die Prüfsumme passt nicht.');
    // Doppelt ist nur derselbe Inhalt mit demselben Namen im selben Ordner.
    final replaced = f.replaces == null ? null : catalog.byId(f.replaces!);
    final same = replaced != null
        ? (replaced.sha256 == sha ? replaced : null)
        : catalog.withSha(sha, folder).where((d) => ArchivePlan.sameName(d.name, f.name)).firstOrNull;
    if (same != null) {
      catalog.rememberSource(f.source, f.rel, f.size, f.modified, same.id);
      report.duplicates++;
      report.lines.add('SCHON DA  ${f.rel} → ${same.path}');
      return;
    }
    final List<PageText> pages;
    try {
      pages = await extract(source);
    } on Object {
      throw const AblageException('PDF lässt sich nicht öffnen (beschädigt oder mit Passwort)');
    }
    final blob = hex(ArchiveKeys.randomBytes(16));
    await files.writeContent(keyBytes, blob, source, sha);
    final known = catalog.source(f.source, f.rel);
    var old = known == null ? null : catalog.byId(known.doc);
    if (old != null && (old.folder != folder || !ArchivePlan.sameName(old.name, f.name))) old = null;
    old = replaced ?? old;
    final cls = ArchiveText.classify(pages);
    final doc = ArchiveDoc(
      id: old?.id ?? blob,
      blob: blob,
      folder: old?.folder ?? folder,
      name: old?.name ?? catalog.freeName(folder, f.name),
      size: f.size,
      sha256: sha,
      modified: f.modified,
      added: _clock().millisecondsSinceEpoch,
      pages: pages.length,
      withText: cls.withText,
      cls: cls.cls,
      version: (old?.version ?? 0) + 1,
    );
    try {
      await files.writeMeta(keyBytes, blob, {
        'v': 1,
        'doc': doc.id,
        'name': doc.name,
        'folder': doc.folder,
        'size': doc.size,
        'sha256': doc.sha256,
        'mod': doc.modified,
        'added': doc.added,
        'version': doc.version,
      });
      catalog.put(doc, pages);
    } on Object {
      await files.delete(blob);
      rethrow;
    }
    catalog.rememberSource(f.source, f.rel, f.size, f.modified, doc.id);
    if (old == null) {
      report.added++;
      report.lines.add('NEU  ${doc.path}');
    } else {
      report.versions++;
      report.lines.add('NEUE FASSUNG ${doc.version}  ${doc.path}');
    }
  }
}
