import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_office.dart';
import 'package:saber/data/ablage/office_carry.dart';
import 'package:saber/data/ablage/ablage_store.dart';

/// Zugriff auf Feder-Dokumente und -Tabellen (logische Pfade wie `/Dokumente/Ordner/Name.fdoc`).
/// In der App ist das der Dateimanager von Feder; in Tests ein Speicher.
abstract class FederFiles {
  Future<Uint8List?> read(String path);
  Future<void> write(String path, Uint8List bytes);
  Future<void> delete(String path);
  bool exists(String path);
}

enum FederKind {
  doc('Dokumente', '.fdoc'),
  sheet('Tabellen', '.ftab'),
  pres('Präsentationen', '.fpres');

  const FederKind(this.root, this.extension);

  /// Name des Bereichs in Feder und Standardordner in der Ablage.
  final String root;
  final String extension;

  static FederKind? ofName(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.fdoc')) return FederKind.doc;
    if (n.endsWith('.ftab')) return FederKind.sheet;
    if (n.endsWith('.fpres')) return FederKind.pres;
    return null;
  }
}

/// Eine laufende Bearbeitung eines Ablage-Dokuments in Feder (Arbeitskopie im Bereich „Dokumente“ oder „Tabellen“).
class AblageEdit {
  const AblageEdit({required this.workPath, required this.kind, required this.docId, required this.blob, required this.name, required this.startSha, this.office = false, this.keep = false, this.notes = const []});

  /// Logischer Pfad der Arbeitskopie mit Endung.
  final String workPath;
  final FederKind kind;
  final String docId;

  /// Inhaltskennung, die beim Start aktuell war (zum Erkennen von Änderungen auf anderen Geräten).
  final String blob;

  /// Name des Dokuments in der Ablage.
  final String name;

  /// SHA-256 der Arbeitskopie direkt nach dem Anlegen.
  final String startSha;

  /// Die Datei bleibt in ihrem Office-Format; bearbeitet wird eine Arbeitsform.
  final bool office;

  /// Vor dem ersten Überschreiben das Original daneben aufheben.
  final bool keep;

  /// Hinweise vom Einlesen (nur direkt nach dem Öffnen).
  final List<String> notes;

  Map<String, Object?> toJson() => {'w': workPath, 'k': kind.name, 'i': docId, 'b': blob, 'n': name, 's': startSha, if (office) 'o': 1, if (keep) 'p': 1};

  static AblageEdit fromJson(Map<String, dynamic> j) => AblageEdit(
    workPath: j['w'] as String,
    kind: FederKind.values.byName(j['k'] as String),
    docId: j['i'] as String,
    blob: j['b'] as String,
    name: j['n'] as String,
    startSha: j['s'] as String,
    office: j['o'] == 1,
    keep: j['p'] == 1,
  );
}

/// Merkzettel der laufenden Bearbeitungen (überlebt einen Neustart der App).
class AblageEdits {
  AblageEdits(this.file);
  final File? file;
  final _mem = <String, AblageEdit>{};
  var _loaded = false;

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final f = file;
    if (f == null || !f.existsSync()) return;
    try {
      for (final e in jsonDecode(await f.readAsString()) as List<dynamic>) {
        final x = AblageEdit.fromJson(e as Map<String, dynamic>);
        _mem[x.workPath] = x;
      }
    } on Object {
      // beschädigter Merkzettel: die Arbeitskopien bleiben in Feder erhalten, nichts geht verloren
    }
  }

  Future<List<AblageEdit>> all() async {
    await _load();
    return _mem.values.toList();
  }

  Future<void> put(AblageEdit e) async {
    await _load();
    _mem[e.workPath] = e;
    await _save();
  }

  Future<void> remove(String workPath) async {
    await _load();
    _mem.remove(workPath);
    await _save();
  }

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final e in _mem.values) e.toJson()]), flush: true);
    await tmp.rename(f.path);
  }
}

enum EditOutcome { unchanged, saved, savedAsCopy, savedAsNew, workCopyMissing, alreadyDone }

class EditResult {
  const EditResult(this.outcome, [this.doc]);
  final EditOutcome outcome;
  final AblageDoc? doc;
}

/// Brücke zwischen Feder (Dokumente, Tabellen) und der Ablage. Feder-Formate werden unverändert abgelegt (keine Umwandlung).
abstract class AblageFeder {
  /// Ordner in Feder, in dem Arbeitskopien aus der Ablage liegen.
  static const workFolder = 'Aus der Ablage';

  static String _sha(List<int> b) => sha256.convert(b).toString();

  /// Anlegen und Zurückschreiben nie gleichzeitig: Zwei parallele Läufe für
  /// dasselbe Dokument erzeugten Konflikt-Kopien.
  static Future<void>? _busy;

  static Future<T> _alone<T>(Future<T> Function() run) async {
    while (_busy != null) {
      await _busy;
    }
    final done = Completer<void>();
    _busy = done.future;
    try {
      return await run();
    } finally {
      _busy = null;
      done.complete();
    }
  }

  /// Legt ein Feder-Dokument oder eine -Tabelle in die Ablage ([folder], Standard: „Dokumente“ bzw. „Tabellen“).
  /// Gibt das abgelegte (geprüfte) Dokument zurück. Optional kommt eine Kopie als Word/Excel dazu ([officeName], [officeBytes]).
  /// Es wird nichts überschrieben: gleiche Namen bekommen „(2)“.
  static Future<({AblageDoc native, AblageDoc? office})> put(
    AblageStore store, {
    required String name,
    required Uint8List bytes,
    required String folder,
    required List<AblageDoc> existing,
    int? modified,
    String? officeName,
    Uint8List? officeBytes,
    void Function(int done, int total)? onProgress,
  }) async {
    final taken = <String>[for (final d in existing) if (d.folder == folder) d.name];
    final nat = AblageBrowse.uniqueName(taken, name);
    taken.add(nat);
    final stamp = modified ?? DateTime.now().millisecondsSinceEpoch;
    final doc = await store.add(name: nat, folder: folder, source: BytesSource(bytes), modified: stamp, onProgress: onProgress);
    AblageDoc? off;
    if (officeName != null && officeBytes != null) {
      try {
        off = await store.add(name: AblageBrowse.uniqueName(taken, officeName), folder: folder, source: BytesSource(officeBytes), modified: stamp);
      } on Object {
        // die Kopie ist nur Zugabe; das Original ist sicher abgelegt
      }
    }
    return (native: doc, office: off);
  }

  /// Arbeitskopie eines Ablage-Dokuments in Feder anlegen (im Ordner „Aus der Ablage“ des Bereichs) und merken.
  /// Der Inhalt wird vollständig entschlüsselt und gegen die Prüfsumme des Metas geprüft.
  static Future<AblageEdit> startEdit(AblageStore store, AblageDoc doc, FederFiles files, AblageEdits edits) =>
      _alone(() => _startEdit(store, doc, files, edits));

  static Future<AblageEdit> _startEdit(AblageStore store, AblageDoc doc, FederFiles files, AblageEdits edits) async {
    final own = FederKind.ofName(doc.name);
    final kind = own ?? AblageOffice.kindOf(doc.name);
    if (kind == null) throw const AblageException('Diese Datei kann Feder nicht bearbeiten.');
    // Eine Konflikt-Kopie ist keine eigene Datei; sie zu bearbeiten erzeugte immer eine weitere Kopie.
    if (doc.conflictCopy) throw const AblageException('Zu dieser Datei gibt es zwei Fassungen. Bitte zuerst den Konflikt lösen.');
    // Läuft schon eine Bearbeitung dieses Dokuments, wird sie fortgesetzt statt eine zweite Kopie anzulegen.
    for (final e in await edits.all()) {
      if (e.docId == doc.id && e.blob == doc.blob && files.exists(e.workPath)) return e;
    }
    final bytes = await store.readAll(doc);
    if (bytes.length != doc.size || _sha(bytes) != doc.sha256) {
      throw const AblageException('Der entschlüsselte Inhalt passt nicht zur Prüfsumme. Die Datei wird nicht geöffnet.');
    }
    final base = doc.name.substring(0, doc.name.lastIndexOf('.'));
    var content = bytes;
    var notes = const <String>[];
    if (own == null) {
      final r = AblageOffice.read(doc.name, bytes);
      content = r.feder;
      notes = r.notes;
    }
    final contentSha = _sha(content);
    var path = '/${kind.root}/$workFolder/$base${kind.extension}';
    for (var n = 2; files.exists(path); n++) {
      path = '/${kind.root}/$workFolder/$base $n${kind.extension}';
    }
    await files.write(path, content);
    final back = await files.read(path);
    if (back == null || _sha(back) != contentSha) {
      await files.delete(path);
      throw const AblageException('Die Arbeitskopie in Feder konnte nicht geprüft angelegt werden.');
    }
    final edit = AblageEdit(
      workPath: path,
      kind: kind,
      docId: doc.id,
      blob: doc.blob,
      name: doc.name,
      startSha: contentSha,
      office: own == null,
      // Feder erkennt nicht jeden Verlust: das Original wird immer aufgehoben.
      keep: own == null,
      notes: notes,
    );
    await edits.put(edit);
    return edit;
  }

  /// Verwirft eine eben erst angelegte, noch unbearbeitete Arbeitskopie.
  static Future<void> discard(AblageEdit edit, FederFiles files, AblageEdits edits) => _alone(() async {
    await files.delete(edit.workPath);
    await edits.remove(edit.workPath);
  });

  /// Schließt eine Bearbeitung ab: Geänderte Arbeitskopien kommen als neue Fassung in die Ablage, unveränderte werden verworfen.
  /// [current] sind die aktuellen Dokumente der Ablage. Die Arbeitskopie wird erst gelöscht, wenn die Ablage die neue
  /// Fassung geprüft hat.
  static Future<EditResult> finishEdit(
    AblageStore store,
    AblageEdit edit,
    FederFiles files,
    AblageEdits edits,
    List<AblageDoc> current, {
    DateTime? now,
  }) => _alone(() async {
    // Schon von einem anderen Lauf abgeschlossen?
    if (!(await edits.all()).any((e) => e.workPath == edit.workPath)) return const EditResult(EditOutcome.alreadyDone);
    // Der Stand wird erst hier gelesen: eine vorher geholte Liste kann veraltet sein.
    final fresh = (await store.scan(cloudOnlyOk: true)).docs;
    return _finishEdit(store, edit, files, edits, fresh, now: now);
  });

  static Future<EditResult> _finishEdit(
    AblageStore store,
    AblageEdit edit,
    FederFiles files,
    AblageEdits edits,
    List<AblageDoc> current, {
    DateTime? now,
  }) async {
    final work = await files.read(edit.workPath);
    if (work == null) {
      await edits.remove(edit.workPath);
      return const EditResult(EditOutcome.workCopyMissing);
    }
    if (_sha(work) == edit.startSha) {
      await files.delete(edit.workPath);
      await edits.remove(edit.workPath);
      return const EditResult(EditOutcome.unchanged);
    }
    // Office-Dateien gehen wieder in ihrem eigenen Format zurück.
    var bytes = edit.office ? AblageOffice.write(edit.name, work) : work;
    final t = now ?? DateTime.now();
    final stamp = t.millisecondsSinceEpoch;
    final doc = current.where((d) => d.id == edit.docId && !d.conflictCopy).firstOrNull;
    // Eigenschaften und Design aus der bisherigen Datei mitnehmen.
    if (edit.office && doc != null) bytes = OfficeCarry.apply(edit.name, await store.readAll(doc), bytes);
    EditResult res;
    if (doc == null) {
      // Das Dokument ist in der Ablage endgültig verschwunden: nichts verlieren, als neues Dokument im Eingang ablegen.
      final saved = await put(store, name: edit.name, bytes: bytes, folder: AblageBrowse.inbox, existing: current, modified: stamp);
      res = EditResult(EditOutcome.savedAsNew, saved.native);
    } else if (doc.blob != edit.blob && doc.sha256 == _sha(bytes)) {
      // Genau dieser Inhalt liegt schon in der Ablage.
      res = EditResult(EditOutcome.unchanged, doc);
    } else if (doc.blob != edit.blob || current.any((d) => d.id == edit.docId && d.conflictCopy)) {
      // Auch bei einem inzwischen entstandenen Konflikt: als eigene Datei, damit keine Fassung verschwindet.
      // Inzwischen anderswo geändert: beide Fassungen behalten, die Bearbeitung als eigene Datei.
      String two(int v) => v.toString().padLeft(2, '0');
      final dot = edit.name.lastIndexOf('.');
      final mark = ' (Bearbeitung ${two(t.day)}.${two(t.month)}.${t.year})';
      final copy = dot > 0 ? '${edit.name.substring(0, dot)}$mark${edit.name.substring(dot)}' : '${edit.name}$mark';
      final saved = await put(store, name: copy, bytes: bytes, folder: doc.folder, existing: current, modified: stamp);
      res = EditResult(EditOutcome.savedAsCopy, saved.native);
    } else {
      final dot = edit.name.lastIndexOf('.');
      if (edit.keep) {
        final original = '${edit.name.substring(0, dot)} (Original)${edit.name.substring(dot)}';
        if (!current.any((d) => d.folder == doc.folder && d.name == original)) {
          await put(store, name: original, bytes: await store.readAll(doc), folder: doc.folder, existing: current, modified: doc.modified);
        }
      }
      if (edit.office && AblageOffice.hasInk(edit.name, work)) {
        // Handschrift kennt das Office-Format nicht: als Feder-Dokument daneben sichern.
        final ink = '${edit.name.substring(0, dot)} (Handschrift)${FederKind.doc.extension}';
        final old = current.where((d) => d.folder == doc.folder && d.name == ink && !d.conflictCopy).firstOrNull;
        if (old == null) {
          await put(store, name: ink, bytes: work, folder: doc.folder, existing: current, modified: stamp);
        } else {
          await store.replaceContent(old, BytesSource(work), modified: stamp);
        }
      }
      final replaced = await store.replaceContent(doc, BytesSource(bytes), modified: stamp);
      res = EditResult(EditOutcome.saved, replaced);
    }
    await files.delete(edit.workPath);
    await edits.remove(edit.workPath);
    return res;
  }
}
