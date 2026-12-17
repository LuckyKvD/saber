import 'dart:convert';
import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/feder_link.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/mail/mail_extract.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/calendar/event_editor.dart';

/// Wohin eine Mail übernommen wird.
enum FederTarget { task, event, doc, sheet }

/// Kopf (Von, Datum, Betreff) und Text einer Mail als reiner Text, begrenzt auf 20 000 Zeichen.
String mailAsText(MailContent c, {bool withHeader = true}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final d = c.header.date;
  final head = 'Von: ${c.from}\nDatum: ${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}\nBetreff: ${c.header.subject}\n\n';
  var body = c.text.trim();
  if (body.length > 20000) body = '${body.substring(0, 20000)}\n[… gekürzt]';
  return withHeader ? '$head$body' : body;
}

/// Quill-Delta für ein neues Feder-Dokument aus einer Mail: Betreff fett und groß, Kopfzeilen kursiv, dann der Text.
List<Map<String, dynamic>> mailToDocDelta(MailContent c) {
  String two(int n) => n.toString().padLeft(2, '0');
  final d = c.header.date;
  final subject = c.header.subject.isEmpty ? '(kein Betreff)' : c.header.subject;
  var body = c.text.trim();
  if (body.length > 20000) body = '${body.substring(0, 20000)}\n[… gekürzt]';
  return [
    {'insert': subject, 'attributes': {'bold': true, 'size': '18'}},
    {'insert': '\n'},
    {'insert': 'Von: ${c.from}\nDatum: ${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}', 'attributes': {'italic': true}},
    {'insert': '\n\n$body\n'},
  ];
}

Future<({bool text, List<MailAttachment> attachments})?> _askParts(BuildContext context, MailContent c, FederTarget target) {
  var text = true;
  final picked = {for (final a in c.attachments) a: true};
  return showDialog<({bool text, List<MailAttachment> attachments})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(switch (target) {
          FederTarget.task => 'Als Aufgabe übernehmen',
          FederTarget.event => 'Als Termin übernehmen',
          FederTarget.doc => 'Als Dokument übernehmen',
          FederTarget.sheet => 'Als Tabelle übernehmen',
        }),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(target == FederTarget.doc ? 'Mailtext' : 'Mailtext in die Beschreibung'),
                value: text,
                onChanged: (v) => setState(() => text = v ?? true),
              ),
              if (target != FederTarget.doc && c.attachments.isNotEmpty) ...[
                const Align(alignment: Alignment.centerLeft, child: Text('Anhänge (verschlüsselt in Feder abgelegt und verknüpft):')),
                for (final a in c.attachments)
                  CheckboxListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis), value: picked[a], onChanged: (v) => setState(() => picked[a] = v ?? false)),
              ],
              if (target == FederTarget.doc && c.attachments.isNotEmpty)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('Anhänge bleiben bei der Mail. Zum Ablegen in Feder wähle „Aufgabe“ oder „Termin“.', style: TextStyle(fontSize: 12))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, (text: text, attachments: [for (final e in picked.entries) if (e.value) e.key])), child: const Text('Weiter')),
        ],
      ),
    ),
  );
}

/// Übernimmt eine Mail als Feder-Aufgabe, -Termin oder -Dokument. Aufgabe und Termin öffnen den
/// jeweiligen Editor mit Vorgaben (Betreff, Mailtext, verknüpfte Anhänge), nichts wird ungefragt angelegt.
Future<void> convertMailToFeder(BuildContext context, MailContent c, FederTarget target) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  final parts = await _askParts(context, c, target);
  if (parts == null || !context.mounted) return;
  final subject = c.header.subject.isEmpty ? '(kein Betreff)' : c.header.subject;
  try {
    if (target == FederTarget.doc) {
      final name = Attachments.clean(subject).replaceAll(RegExp(r'\s+'), ' ');
      final path = Documents.uniquePath(Documents.root, name.length > 60 ? name.substring(0, 60).trim() : name);
      final delta = parts.text
          ? mailToDocDelta(c)
          : [
              {'insert': subject, 'attributes': {'bold': true, 'size': '18'}},
              {'insert': '\n'},
            ];
      await Documents.save(path, FederDoc(delta: delta));
      final router = GoRouter.of(context);
      messenger.showSnackBar(SnackBar(persist: false, content: Text('Dokument „${Documents.baseName(path)}“ angelegt.'), action: SnackBarAction(label: 'Öffnen', onPressed: () => router.push(RoutePaths.docPath(path)))));
      return;
    }
    final links = <String>[];
    for (final a in parts.attachments) {
      final bytes = c.attachmentBytes(a);
      if (bytes == null) continue;
      final p = await Attachments.add(a.name, bytes);
      links.add(FederLink(p).uri);
    }
    final desc = parts.text ? mailAsText(c) : null;
    if (!context.mounted) return;
    if (target == FederTarget.task) {
      await NextcloudDav.waitReady();
      final reason = NextcloudDav.notReadyReason();
      if (reason != null) {
        say('Aufgaben sind nicht bereit: $reason');
        return;
      }
      final lists = await NextcloudDav.fetchCollections(NcKind.task);
      if (lists.isEmpty) {
        say('Keine Aufgabenliste in Nextcloud gefunden.');
        return;
      }
      if (!context.mounted) return;
      final ok = await showFullTaskEditor(context, lists: lists, initialText: subject, initialDesc: desc, initialLinks: links);
      if (ok) say('Aufgabe angelegt.');
    } else {
      if (CalRepo.instance.calendars.where((x) => !x.readOnly).isEmpty) {
        say('Kein beschreibbarer Kalender vorhanden. Öffne einmal den Kalender und gleiche ihn ab.');
        return;
      }
      final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => EventEditorPage(initialTitle: subject, initialDesc: desc, initialLinks: links, day: DateTime.now())));
      if (ok == true) say('Termin angelegt.');
    }
  } catch (e) {
    say('Übernehmen fehlgeschlagen: $e');
  }
}


String _ext(String name) => name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';

/// Text aus den Seiten einer PDF-Datei (nur Text-PDFs; gescannte Seiten ohne Textebene liefern nichts).
Future<String> pdfPlainText(Uint8List bytes) async {
  final doc = await PdfDocument.openData(bytes);
  try {
    final b = StringBuffer();
    for (final page in doc.pages) {
      final t = await page.loadText();
      final s = t?.fullText.trim() ?? '';
      if (s.isNotEmpty) b.writeln('$s\n');
    }
    return b.toString().trim();
  } finally {
    await doc.dispose();
  }
}

String _utf8(Uint8List b) => utf8.decode(b, allowMalformed: true);

String _safeName(String raw) {
  final name = Attachments.clean(raw).replaceAll(RegExp(r'\s+'), ' ');
  return (name.length > 60 ? name.substring(0, 60).trim() : name).replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '');
}

/// Mailtext als Tabelle: HTML-Tabellen der Mail (je Blatt eine) oder, ohne HTML-Tabelle, erkannte
/// Spalten im Text (Tabulator, Semikolon, mehrere Leerzeichen).
List<List<List<String>>> mailTables(MailContent c) {
  final fromHtml = c.html == null ? const <List<List<String>>>[] : tablesFromHtml(c.html!);
  if (fromHtml.isNotEmpty) return fromHtml;
  final t = tableFromText(c.text);
  return t == null ? const [] : [t];
}

/// Legt aus der Mail eine Feder-Tabelle an (HTML-Tabellen oder Spalten im Text).
Future<void> convertMailToSheet(BuildContext context, MailContent c) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  try {
    final tables = mailTables(c);
    if (tables.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('In dieser Mail ist keine Tabelle erkennbar (weder HTML-Tabelle noch Spalten mit Tabulator, Semikolon oder Mehrfach-Leerzeichen).')));
      return;
    }
    final wb = workbookFromTables(tables);
    final path = Sheets.uniquePath(Sheets.root, _safeName(c.header.subject.isEmpty ? 'Mail-Tabelle' : c.header.subject));
    await Sheets.save(path, wb);
    messenger.showSnackBar(SnackBar(persist: false, content: Text('Tabelle „${Sheets.baseName(path)}“ angelegt (${tables.length} ${tables.length == 1 ? 'Blatt' : 'Blätter'}).'), action: SnackBarAction(label: 'Öffnen', onPressed: () => router.push(RoutePaths.sheetPath(path)))));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Übernehmen fehlgeschlagen: $e')));
  }
}

/// Text eines Anhangs als Feder-Dokument oder -Tabelle übernehmen (docx, xlsx, pdf, txt, csv, html).
Future<void> convertAttachmentToFeder(BuildContext context, MailContent c, MailAttachment a) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  final choice = await showModalBottomSheet<FederTarget>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text('„${a.name}“ übernehmen als …')),
          ListTile(leading: const Icon(Icons.description_outlined), title: const Text('Feder-Dokument'), onTap: () => Navigator.pop(ctx, FederTarget.doc)),
          ListTile(leading: const Icon(Icons.table_chart_outlined), title: const Text('Feder-Tabelle'), onTap: () => Navigator.pop(ctx, FederTarget.sheet)),
        ],
      ),
    ),
  );
  if (choice == null) return;
  final bytes = c.attachmentBytes(a);
  if (bytes == null) {
    say('Der Anhang ist nicht geladen.');
    return;
  }
  final ext = _ext(a.name);
  final name = _safeName(a.name);
  try {
    // Text des Anhangs (für alles außer docx→Dokument und xlsx→Tabelle, die direkt importiert werden).
    Future<String?> text() async => switch (ext) {
      'pdf' => await pdfPlainText(bytes),
      'txt' || 'md' || 'csv' || 'tsv' || 'log' || 'json' || 'xml' || 'ics' || 'vcf' => _utf8(bytes),
      'html' || 'htm' => htmlToText(_utf8(bytes)),
      _ => null,
    };
    if (choice == FederTarget.doc) {
      FederDoc? doc;
      var note = '';
      if (ext == 'docx') {
        final r = DocxImport.parse(bytes);
        doc = r.doc;
        if (r.notes.isNotEmpty) note = ' (${r.notes.length} Hinweise zum Import)';
      } else if (ext == 'xlsx') {
        final wb = XlsxImport.parse(bytes).workbook;
        final sh = wb.sheets.first;
        final rows = <String>[];
        var maxR = 0, maxC = 0;
        for (final k in sh.cells.keys) {
          final col = Sheet.colOf(k), row = Sheet.rowOf(k);
          if (row > maxR) maxR = row;
          if (col > maxC) maxC = col;
        }
        for (var r = 0; r <= maxR && r < 5000; r++) {
          rows.add([for (var cc = 0; cc <= maxC; cc++) wb.displayAt(0, cc, r)].join('\t'));
        }
        doc = FederDoc(delta: [{'insert': '${rows.join('\n')}\n'}]);
      } else {
        final t = await text();
        if (t == null || t.trim().isEmpty) {
          say(ext == 'pdf' ? 'In dieser PDF-Datei ist kein Text enthalten (vermutlich gescannt; eine Texterkennung ist nicht eingebaut).' : 'Aus diesem Dateityp (.${ext.isEmpty ? '?' : ext}) kann ich keinen Text lesen. Unterstützt: docx, xlsx, pdf, txt, csv, html.');
          return;
        }
        doc = FederDoc(delta: [{'insert': '${t.trim()}\n'}]);
      }
      final path = Documents.uniquePath(Documents.root, name);
      await Documents.save(path, doc);
      messenger.showSnackBar(SnackBar(persist: false, content: Text('Dokument „${Documents.baseName(path)}“ angelegt$note.'), action: SnackBarAction(label: 'Öffnen', onPressed: () => router.push(RoutePaths.docPath(path)))));
    } else {
      Workbook? wb;
      var note = '';
      if (ext == 'xlsx') {
        wb = XlsxImport.parse(bytes).workbook;
      } else if (ext == 'csv' || ext == 'tsv') {
        wb = workbookFromTables([parseCsv(_utf8(bytes))]);
      } else if (ext == 'html' || ext == 'htm') {
        final t = tablesFromHtml(_utf8(bytes));
        if (t.isNotEmpty) wb = workbookFromTables(t);
      } else {
        final t = await text();
        if (t == null || t.trim().isEmpty) {
          say('Aus diesem Dateityp (.${ext.isEmpty ? '?' : ext}) kann ich keinen Text lesen. Unterstützt: xlsx, csv, pdf, txt, html.');
          return;
        }
        final rows = tableFromText(t);
        if (rows != null) {
          wb = workbookFromTables([rows]);
        } else {
          wb = workbookFromTables([
            [for (final l in t.split('\n')) if (l.trim().isNotEmpty) [l]],
          ]);
          note = ' Es waren keine Spalten erkennbar, jede Zeile steht in Spalte A.';
        }
      }
      if (wb == null) {
        say('In dieser Datei ist keine Tabelle erkennbar.');
        return;
      }
      final path = Sheets.uniquePath(Sheets.root, name);
      await Sheets.save(path, wb);
      messenger.showSnackBar(SnackBar(persist: false, content: Text('Tabelle „${Sheets.baseName(path)}“ angelegt.$note'), action: SnackBarAction(label: 'Öffnen', onPressed: () => router.push(RoutePaths.sheetPath(path)))));
    }
  } catch (e) {
    say('Übernehmen fehlgeschlagen: $e');
  }
}
