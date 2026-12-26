import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/painting.dart' show FileImage, MemoryImage;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';

/// Was exportiert wird.
enum DiaryExportScope {
  /// Ein PDF mit allen Einträgen des angezeigten Monats.
  month,

  /// Das komplette Tagebuch, chronologisch (bei sehr vielen Seiten in mehreren PDFs als ZIP).
  all,

  /// Ein PDF pro Tag (ZIP), alle Tage chronologisch.
  perDay,

  /// Alle Einträge eines frei gewählten Zeitraums (von – bis, beide Tage eingeschlossen),
  /// chronologisch; bei sehr vielen Seiten mehrere PDFs als ZIP.
  range,
}

/// Tagebuch als PDF. Handschrift, Texte und Stempel kommen wie beim normalen Export aus
/// dem Notizbuch. Fotos der Bildleiste hängen als Fotoseite hinter dem Eintrag. Videos
/// lassen sich in einem PDF nicht darstellen und fehlen.
abstract class DiaryExport {
  static final _log = Logger('DiaryExport');

  /// Höchstzahl Notizbuchseiten pro PDF (der Speicher wäre sonst bei langen Tagebüchern knapp).
  static const maxPagesPerPdf = 60;

  /// Die Tageszeile als Text. Die PDF-Grundschrift kennt nur westeuropäische Zeichen.
  static String dayText(DayLog log, {bool health = true}) {
    final parts = [
      for (final (_, _, t) in dayFacts(log, health: health)) t,
      if (health && log.awarded.isNotEmpty) 'Pokale: ${log.awarded.map((t) => t.title).join(', ')}',
    ];
    final text = parts.join('  |  ').replaceAll('…', '...').replaceAll('–', '-');
    return String.fromCharCodes(text.runes.map((c) => c < 256 ? c : 63));
  }

  /// Liefert Dateiname und Bytes (PDF oder ZIP). Null, wenn nichts zu exportieren ist.
  static Future<({String name, Uint8List bytes})?> build(
    BuildContext context, {
    required DiaryExportScope scope,
    required List<String> entries,
    required String label,
    void Function(int done, int total)? onProgress,
  }) async {
    if (entries.isEmpty) return null;
    final total = entries.length;
    var done = 0;

    Future<Uint8List> pdfFor(List<String> paths) async {
      final doc = pw.Document();
      // Die Tageszeile steht je Tag einmal, beim ersten Eintrag.
      final noted = <String>{};
      for (final path in paths) {
        if (!context.mounted) break;
        try {
          String? footer;
          final day = Diary.dayFromName(Diary.baseName(path));
          if (day != null && noted.add('${day.year}-${day.month}-${day.day}')) {
            final log = await DayLogs.read(day);
            if (log != null) footer = dayText(log, health: stows.healthShow.value);
          }
          if (!context.mounted) break;
          await _addEntry(doc, context, path, footer == null || footer.isEmpty ? null : footer);
        } on Object catch (e, st) {
          _log.warning('Eintrag $path nicht exportierbar: $e', e, st);
        }
        onProgress?.call(++done, total);
      }
      return Uint8List.fromList(await doc.save());
    }

    switch (scope) {
      case DiaryExportScope.month:
      case DiaryExportScope.all:
      case DiaryExportScope.range:
        final parts = Diary.chunks(entries, _entriesPerPart(entries.length, scope));
        if (parts.length == 1) {
          return (name: 'Tagebuch $label.pdf', bytes: await pdfFor(parts.single));
        }
        final zip = Archive();
        for (var i = 0; i < parts.length; i++) {
          final bytes = await pdfFor(parts[i]);
          zip.addFile(ArchiveFile('Tagebuch $label Teil ${i + 1}.pdf', bytes.length, bytes));
        }
        return (name: 'Tagebuch $label.zip', bytes: Uint8List.fromList(ZipEncoder().encode(zip)));
      case DiaryExportScope.perDay:
        final byDay = <String, List<String>>{};
        for (final e in entries) {
          final d = Diary.dayFromName(Diary.baseName(e))!;
          final key = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
          (byDay[key] ??= []).add(e);
        }
        final zip = Archive();
        for (final key in byDay.keys.toList()..sort()) {
          final bytes = await pdfFor(byDay[key]!);
          zip.addFile(ArchiveFile('$key.pdf', bytes.length, bytes));
        }
        return (name: 'Tagebuch $label (je Tag).zip', bytes: Uint8List.fromList(ZipEncoder().encode(zip)));
    }
  }

  /// Nur die Einträge, deren Tag zwischen [from] und [to] liegt (beide eingeschlossen, nur das Datum zählt).
  /// Dateien ohne erkennbares Datum fallen heraus.
  static List<String> inRange(Iterable<String> entries, DateTime from, DateTime to) {
    final a = DateTime(from.year, from.month, from.day);
    final b = DateTime(to.year, to.month, to.day);
    final lo = a.isBefore(b) ? a : b;
    final hi = a.isBefore(b) ? b : a;
    final out = <String>[];
    for (final e in entries) {
      final d = Diary.dayFromName(Diary.baseName(e));
      if (d == null) continue;
      final day = DateTime(d.year, d.month, d.day);
      if (!day.isBefore(lo) && !day.isAfter(hi)) out.add(e);
    }
    return out;
  }

  /// Einträge pro PDF. Ein Eintrag hat meist 1 bis 3 Seiten; daher grob [maxPagesPerPdf] / 2.
  static int _entriesPerPart(int count, DiaryExportScope scope) => scope == DiaryExportScope.month ? count : maxPagesPerPdf ~/ 2;

  static Future<void> _addEntry(pw.Document doc, BuildContext context, String path, String? footer) async {
    final core = await EditorCoreInfo.loadFromFilePath(path);
    if (!context.mounted) return;
    await EditorExporter.generatePdf(core, context, into: doc, footer: footer);
    final photos = <pw.MemoryImage>[];
    for (final page in core.pages) {
      for (final img in page.images) {
        if (!img.inStrip || img.stamp) continue;
        final bytes = await _bytesOf(img);
        if (bytes == null) continue;
        try {
          photos.add(pw.MemoryImage(bytes));
        } on Object catch (e) {
          _log.info('Foto nicht darstellbar: $e');
        }
      }
    }
    if (photos.isEmpty) return;
    final day = Diary.dayFromName(Diary.baseName(path));
    final title = day == null ? 'Fotos' : 'Fotos vom ${day.day.toString().padLeft(2, '0')}.${day.month.toString().padLeft(2, '0')}.${day.year}';
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          pw.Text(title, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 10),
          pw.Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (final p in photos) pw.Image(p, width: 250, fit: pw.BoxFit.contain)],
          ),
        ],
      ),
    );
  }

  static Future<Uint8List?> _bytesOf(EditorImage img) async {
    if (img is! PngEditorImage) return null;
    final p = img.imageProvider;
    try {
      if (p is MemoryImage) return p.bytes;
      if (p is FileImage) return await FileManager.readBytes(p.file);
    } on Object catch (e) {
      _log.info('Foto nicht lesbar: $e');
    }
    return null;
  }
}
