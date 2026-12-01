import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart' as pd;
import 'package:pdfrx/pdfrx.dart';

/// PDF-Labor (Phase 0): Annotationen per PDFium-FFI anlegen und auslesen.
/// Alle Funktionen laufen innerhalb von [PdfDocument.useNativeDocumentHandle],
/// das pdfrx' Worker währenddessen anhält.
abstract class PdfLabOps {
  static pd.PDFium get _lib => pd.getPdfium(modulePath: Pdfrx.pdfiumModulePath);

  static bool _ok(Object? r) => r == true || (r is int && r != 0);

  static Pointer<pd.FPDF_WCHAR> _wide(String s, Allocator a) =>
      s.toNativeUtf16(allocator: a).cast<pd.FPDF_WCHAR>();

  static Pointer<Char> _key(String s, Allocator a) =>
      s.toNativeUtf8(allocator: a).cast<Char>();

  /// Anzahl Signaturen im Dokument (Fakt-Ausgabe für das Protokoll).
  static Future<int> signatureCount(PdfDocument doc) =>
      doc.useNativeDocumentHandle((h) {
        return _lib.FPDF_GetSignatureCount(pd.FPDF_DOCUMENT.fromAddress(h));
      });

  /// Legt auf Seite 1 vier Test-Annotationen an: Ink, Textmarker, FreeText, Stempel.
  /// Gibt Protokollzeilen zurück. Wirft bei Totalausfall.
  static Future<List<String>> annotateFirstPage(
    PdfDocument doc,
    String id, {
    Set<String> kinds = const {'ink', 'highlight', 'freetext', 'stamp'},
    bool generateContent = false,
    void Function(String)? trace,
  }) {
    return doc.useNativeDocumentHandle((h) {
      final lib = _lib;
      final log = <String>[];
      final document = pd.FPDF_DOCUMENT.fromAddress(h);
      final page = lib.FPDF_LoadPage(document, 0);
      if (page == nullptr) throw StateError('Seite 1 nicht ladbar');
      try {
        final pw = lib.FPDF_GetPageWidthF(page);
        final ph = lib.FPDF_GetPageHeightF(page);
        log.add('Seite 1: ${pw.toStringAsFixed(1)} x ${ph.toStringAsFixed(1)} pt');
        final top = ph - 60;
        trace?.call('   Seite geladen, lege Annotationen an …');
        using((arena) {
          void common(pd.FPDF_ANNOTATION a, String kind, double l, double t, double r, double b) {
            final rect = arena<pd.FS_RECTF>();
            rect.ref
              ..left = l
              ..top = t
              ..right = r
              ..bottom = b;
            lib.FPDFAnnot_SetRect(a, rect);
            lib.FPDFAnnot_SetFlags(a, pd.FPDF_ANNOT_FLAG_PRINT);
            lib.FPDFAnnot_SetStringValue(a, _key('NM', arena), _wide('feder:$id:$kind', arena));
            lib.FPDFAnnot_SetStringValue(
              a,
              _key('Feder_Data', arena),
              _wide('{"v":1,"kind":"$kind"}', arena),
            );
          }

          // 1) Ink (Stift)
          if (kinds.contains('ink')) {
          trace?.call('   → Ink: anlegen');
          final ink = lib.FPDFPage_CreateAnnot(page, pd.FPDF_ANNOT_INK);
          if (ink == nullptr) {
            log.add('FEHLER Ink: Anlegen nicht möglich');
          } else {
            lib.FPDFAnnot_SetColor(ink, pd.FPDFANNOT_COLORTYPE.FPDFANNOT_COLORTYPE_Color, 200, 0, 0, 255);
            lib.FPDFAnnot_SetBorder(ink, 0, 0, 3);
            common(ink, 'ink', 50, top, 300, top - 70);
            const n = 40;
            final pts = arena<pd.FS_POINTF>(n);
            for (var i = 0; i < n; i++) {
              pts[i]
                ..x = 60 + i * 6.0
                ..y = top - 35 + 25 * math.sin(i / 3);
            }
            final idx = lib.FPDFAnnot_AddInkStroke(ink, pts, n);
            log.add('Ink angelegt, Strich-Index $idx');
            lib.FPDFPage_CloseAnnot(ink);
          }
          trace?.call('   ← Ink fertig');
          }

          // 2) Textmarker
          if (kinds.contains('highlight')) {
          trace?.call('   → Textmarker: anlegen');
          final hl = lib.FPDFPage_CreateAnnot(page, pd.FPDF_ANNOT_HIGHLIGHT);
          if (hl == nullptr) {
            log.add('FEHLER Textmarker: Anlegen nicht möglich');
          } else {
            lib.FPDFAnnot_SetColor(hl, pd.FPDFANNOT_COLORTYPE.FPDFANNOT_COLORTYPE_Color, 255, 235, 0, 110);
            const l = 50.0, r = 300.0, t = 0.0, b = 0.0;
            final yTop = top - 100;
            final yBot = top - 120;
            common(hl, 'highlight', l, yTop, r, yBot);
            final q = arena<pd.FS_QUADPOINTSF>();
            q.ref
              ..x1 = l
              ..y1 = yTop
              ..x2 = r
              ..y2 = yTop
              ..x3 = l
              ..y3 = yBot
              ..x4 = r
              ..y4 = yBot;
            lib.FPDFAnnot_AppendAttachmentPoints(hl, q);
            log.add('Textmarker angelegt (t=$t b=$b ungenutzt)');
            lib.FPDFPage_CloseAnnot(hl);
          }
          trace?.call('   ← Textmarker fertig');
          }

          // 3) FreeText (ohne eigenen Appearance-Stream: Viewer-Test)
          if (kinds.contains('freetext')) {
          trace?.call('   → FreeText: anlegen');
          final ft = lib.FPDFPage_CreateAnnot(page, pd.FPDF_ANNOT_FREETEXT);
          if (ft == nullptr) {
            log.add('FEHLER FreeText: Anlegen nicht möglich');
          } else {
            common(ft, 'freetext', 50, top - 150, 300, top - 190);
            lib.FPDFAnnot_SetStringValue(ft, _key('Contents', arena), _wide('Feder Test äöü ß', arena));
            lib.FPDFAnnot_SetStringValue(ft, _key('DA', arena), _wide('/Helv 14 Tf 0 0 1 rg', arena));
            log.add('FreeText angelegt (ohne eigenen Appearance-Stream)');
            lib.FPDFPage_CloseAnnot(ft);
          }
          trace?.call('   ← FreeText fertig');
          }

          // 4) Stempel mit Pfad-Objekt (erzeugt Appearance-Stream)
          if (kinds.contains('stamp')) {
          trace?.call('   → Stempel: anlegen');
          final st = lib.FPDFPage_CreateAnnot(page, pd.FPDF_ANNOT_STAMP);
          if (st == nullptr) {
            log.add('FEHLER Stempel: Anlegen nicht möglich');
          } else {
            common(st, 'stamp', 50, top - 220, 150, top - 280);
            final obj = lib.FPDFPageObj_CreateNewRect(50, top - 280, 100, 60);
            lib.FPDFPageObj_SetFillColor(obj, 0, 100, 200, 140);
            lib.FPDFPath_SetDrawMode(obj, 1, 0);
            final ok = _ok(lib.FPDFAnnot_AppendObject(st, obj));
            log.add('Stempel angelegt, Objekt angehängt: ${ok ? "ja" : "NEIN"}');
            lib.FPDFPage_CloseAnnot(st);
          }
          trace?.call('   ← Stempel fertig');
          }
        });
        if (generateContent) {
          trace?.call('   → Seiteninhalt erzeugen');
          lib.FPDFPage_GenerateContent(page);
          trace?.call('   ← Seiteninhalt fertig');
        }
      } finally {
        lib.FPDF_ClosePage(page);
      }
      return log;
    });
  }

  /// Liest die Annotationen von Seite 1 aus (Anzahl, Typ, NM, Feder_Data, AP-Länge).
  static Future<List<String>> inspectFirstPage(
    PdfDocument doc, {
    bool deep = false,
    void Function(String)? trace,
  }) {
    return doc.useNativeDocumentHandle((h) {
      final lib = _lib;
      final log = <String>[];
      final document = pd.FPDF_DOCUMENT.fromAddress(h);
      final page = lib.FPDF_LoadPage(document, 0);
      if (page == nullptr) throw StateError('Seite 1 nicht ladbar');
      try {
        trace?.call('   Seite 1 geladen, zähle Annotationen …');
        final count = lib.FPDFPage_GetAnnotCount(page);
        trace?.call('   Anzahl: $count');
        log.add('COUNT:$count');
        for (var i = 0; i < count; i++) {
          trace?.call('   → Annotation $i holen');
          final a = lib.FPDFPage_GetAnnot(page, i);
          if (a == nullptr) continue;
          using((arena) {
            final sub = lib.FPDFAnnot_GetSubtype(a);
            trace?.call('   Annotation $i: Typ $sub');
            if (!deep) {
              log.add('  [$i] Typ $sub');
              return;
            }
            trace?.call('   → NM lesen');
            final nm = _readString(lib, a, 'NM', arena);
            trace?.call('   → Feder_Data lesen');
            final fd = _readString(lib, a, 'Feder_Data', arena);
            trace?.call('   → AP-Länge lesen');
            final apLen = _apLength(lib, a, arena);
            trace?.call('   → Objekte zählen');
            final objs = lib.FPDFAnnot_GetObjectCount(a);
            log.add(
              '  [$i] Typ $sub, NM=${nm ?? "-"}, Feder_Data=${fd ?? "-"}, '
              'AP-Länge=$apLen, Objekte=$objs',
            );
          });
          lib.FPDFPage_CloseAnnot(a);
        }
      } finally {
        lib.FPDF_ClosePage(page);
      }
      return log;
    });
  }

  static String? _readString(pd.PDFium lib, pd.FPDF_ANNOTATION a, String key, Arena arena) {
    final k = _key(key, arena);
    if (!_ok(lib.FPDFAnnot_HasKey(a, k))) return null;
    final need = lib.FPDFAnnot_GetStringValue(a, k, nullptr, 0);
    if (need <= 2) return '';
    final buf = arena<Uint8>(need);
    lib.FPDFAnnot_GetStringValue(a, k, buf.cast<pd.FPDF_WCHAR>(), need);
    final units = buf.cast<Uint16>().asTypedList(need ~/ 2 - 1);
    return String.fromCharCodes(units);
  }

  static int _apLength(pd.PDFium lib, pd.FPDF_ANNOTATION a, Arena arena) {
    final need = lib.FPDFAnnot_GetAP(a, pd.FPDF_ANNOT_APPEARANCEMODE_NORMAL, nullptr, 0);
    return need <= 2 ? 0 : need ~/ 2 - 1;
  }

  /// Zählt in einer Zeilenliste das `COUNT:`-Ergebnis von [inspectFirstPage].
  static int countFrom(List<String> log) {
    for (final l in log) {
      if (l.startsWith('COUNT:')) return int.parse(l.substring(6));
    }
    return -1;
  }

  /// Prüft, ob [longer] mit den Bytes von [prefix] beginnt (inkrementelles Speichern).
  static bool startsWith(Uint8List longer, Uint8List prefix) {
    if (longer.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (longer[i] != prefix[i]) return false;
    }
    return true;
  }
}
