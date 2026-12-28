import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odp_io.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

/// Office- und OpenDocument-Dateien, die in ihrem eigenen Format bearbeitet werden:
/// Zum Bearbeiten entsteht eine Arbeitsform von Feder, gespeichert wird wieder im Format der Datei.
abstract class AblageOffice {
  static String extOf(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  static FederKind? kindOf(String name) => switch (extOf(name)) {
    'docx' || 'odt' => FederKind.doc,
    'xlsx' || 'ods' => FederKind.sheet,
    'pptx' || 'odp' => FederKind.pres,
    _ => null,
  };

  /// Liest die Datei in die Arbeitsform; [notes] nennt, was Feder dabei auffällt.
  static ({Uint8List feder, List<String> notes}) read(String name, Uint8List bytes) {
    switch (extOf(name)) {
      case 'docx':
        final r = DocxImport.parse(bytes);
        return (feder: r.doc.toBytes(), notes: r.notes);
      case 'odt':
        final r = OdtImport.parse(bytes);
        return (feder: r.doc.toBytes(), notes: r.notes);
      case 'xlsx':
        final r = XlsxImport.parse(bytes);
        return (feder: _sheet(r.workbook), notes: r.notes);
      case 'ods':
        final r = OdsImport.parse(bytes);
        return (feder: _sheet(r.workbook), notes: r.notes);
      case 'pptx':
        final deck = PptxImport.parse(bytes);
        return (feder: PresCodec.encodeBytes(deck), notes: [...deck.notes, _presNote]);
      case 'odp':
        final deck = OdpImport.parse(bytes);
        return (feder: PresCodec.encodeBytes(deck), notes: [...deck.notes, _presNote]);
    }
    throw ArgumentError('Kein Office-Format: $name');
  }

  static const _presNote = 'Animationen, Videos und Folienvorlagen werden nicht übernommen; Übergänge werden vereinfacht.';

  static Uint8List _sheet(Workbook wb) => Uint8List.fromList(utf8.encode(wb.toJsonString()));

  /// Schreibt die Arbeitsform wieder im Format von [name].
  static Uint8List write(String name, Uint8List feder) => switch (extOf(name)) {
    'docx' => DocxExport.bytes(FederDoc.fromBytes(feder)),
    'odt' => OdtExport.build(FederDoc.fromBytes(feder)),
    'xlsx' => XlsxExport.build(Workbook.fromJsonString(utf8.decode(feder))),
    'ods' => OdsExport.build(Workbook.fromJsonString(utf8.decode(feder))),
    'pptx' => PptxExport.build(PresCodec.decodeBytes(feder)),
    'odp' => OdpExport.build(PresCodec.decodeBytes(feder)),
    _ => throw ArgumentError('Kein Office-Format: $name'),
  };

  /// Ob vor dem ersten Überschreiben das Original aufgehoben wird: immer, wenn beim Lesen etwas auffiel,
  /// und bei Text und Folien auch sonst, weil Feder dort nicht jeden Verlust erkennt.
  static bool keepOriginal(String name, List<String> notes) => notes.isNotEmpty || kindOf(name) != FederKind.sheet;

  /// Handschrift passt in keines der Formate.
  static bool hasInk(String name, Uint8List feder) => kindOf(name) == FederKind.doc && FederDoc.fromBytes(feder).ink.values.any((s) => s.isNotEmpty);
}
