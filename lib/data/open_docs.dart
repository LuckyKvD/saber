import 'dart:async';

import 'package:flutter/widgets.dart' show BuildContext;

/// Ein Reiter. Dateien der Ablage werden über ihre Kennung geführt: Die Arbeitskopie verschwindet
/// nach dem Zurückschreiben, deshalb merkt sich der Reiter, wie er die Datei neu öffnet.
class OpenDoc {
  const OpenDoc({required this.sheet, required this.path, required this.id, this.folder, this.reopen, this.pres = false});

  final bool sheet;

  /// Präsentation (dann ist [sheet] falsch).
  final bool pres;

  /// Pfad ohne Endung, unter dem der Editor gerade arbeitet.
  final String path;
  final String id;
  final String? folder;
  final Future<void> Function(BuildContext context)? reopen;

  String get title => path.split('/').last;
}

/// Die in dieser Sitzung geöffneten Dokumente, Tabellen und Präsentationen (für die Reiter im Editor).
/// Nur im Speicher: Nach einem Neustart ist die Liste leer.
abstract class OpenDocs {
  static const max = 8;
  static final files = <OpenDoc>[];
  static final _pending = <String, ({String id, String? folder, Future<void> Function(BuildContext) reopen})>{};

  /// Die Ablage meldet vor dem Öffnen, zu welcher Datei die Arbeitskopie [path] gehört.
  static void bind(String path, {required String id, String? folder, required Future<void> Function(BuildContext) reopen}) =>
      _pending[path] = (id: id, folder: folder, reopen: reopen);

  static OpenDoc add(String path, {required bool sheet, bool pres = false}) {
    final b = _pending[path];
    final f = OpenDoc(sheet: sheet, pres: pres, path: path, id: b?.id ?? path, folder: b?.folder, reopen: b?.reopen);
    final i = files.indexWhere((x) => x.id == f.id && x.sheet == sheet && x.pres == pres);
    if (i >= 0) {
      files[i] = f;
    } else {
      files.add(f);
      if (files.length > max) files.removeAt(0);
    }
    return f;
  }

  /// Schließt einen Reiter und liefert den Nachbarn, auf den gewechselt werden kann.
  static OpenDoc? remove(String id, {required bool sheet, bool pres = false}) {
    final i = files.indexWhere((f) => f.id == id && f.sheet == sheet && f.pres == pres);
    if (i < 0) return null;
    files.removeAt(i);
    return files.isEmpty ? null : files[i < files.length ? i : files.length - 1];
  }

  static void clear() {
    files.clear();
    _pending.clear();
  }
}
