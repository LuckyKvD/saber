import 'package:saber/data/ablage/ablage_ref.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheets.dart';

enum FederLinkKind { note, diary, doc, sheet, file }

/// Verweis auf einen Feder-Inhalt (Notiz, Tagebuch, Dokument, Tabelle), z. B. aus einer
/// Aufgabe oder einem Termin. Gespeichert als URI `feder://open?path=…&p=…&y=…`.
class FederLink {
  const FederLink(this.path, {this.page, this.y});

  /// Pfad ohne Dateiendung (wie im Dateimanager).
  final String path;

  /// Seite ab 0 (nur Notizen).
  final int? page;

  /// Höhe auf der Seite (nur Notizen).
  final double? y;

  static const scheme = 'feder';

  static bool isFederUri(String s) => s.startsWith('$scheme://');

  static FederLink? tryParse(String s) {
    if (!isFederUri(s)) return null;
    final u = Uri.tryParse(s);
    final path = u?.queryParameters['path'];
    if (u == null || path == null || path.isEmpty) return null;
    return FederLink(
      path,
      page: int.tryParse(u.queryParameters['p'] ?? ''),
      y: double.tryParse(u.queryParameters['y'] ?? ''),
    );
  }

  /// Verweis in den früheren Bereich „Dokumente“ bzw. „Tabellen“ (gibt es nicht mehr).
  bool get isRemoved => path.startsWith('${Documents.root}/') || path.startsWith('${Sheets.root}/');

  FederLinkKind get kind {
    if (AblageRef.isRef(path)) return path.toLowerCase().endsWith('.ftab') ? FederLinkKind.sheet : FederLinkKind.doc;
    if (Attachments.isAttachmentPath(path)) return FederLinkKind.file;
    if (Diary.isDiaryPath(path)) return FederLinkKind.diary;
    if (Documents.isDocPath(path)) return FederLinkKind.doc;
    if (path.startsWith('${Sheets.root}/')) return FederLinkKind.sheet;
    return FederLinkKind.note;
  }

  String get uri =>
      '$scheme://open?path=${Uri.encodeQueryComponent(path)}'
      '${page == null ? '' : '&p=$page'}'
      '${y == null ? '' : '&y=${y!.toStringAsFixed(1)}'}';

  /// Zielroute in der App.
  String get route => switch (kind) {
    FederLinkKind.doc || FederLinkKind.sheet || FederLinkKind.file => '',
    _ => RoutePaths.editFilePathAt(path, page: page, y: y),
  };

  /// Anzeigename: letzter Pfadteil (+ „S. n" bei Seitenangabe).
  String get label {
    if (kind == FederLinkKind.file) return Attachments.originalName(path);
    if (AblageRef.isRef(path)) return AblageRef.title(path);
    final name = path.split('/').where((e) => e.isNotEmpty).lastOrNull ?? path;
    return page == null ? name : '$name · S. ${page! + 1}';
  }
}
