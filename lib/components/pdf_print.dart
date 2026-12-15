import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';

/// Drucken und Teilen von PDFs mit Auswahl der Seiten (Mail-Anhänge, Notizen, Lesestube).
/// Der Druck selbst läuft über den Android-Druckdialog (Drucker, Kopien, Papier).
abstract class PdfPrint {
  /// „1-3, 5, 8-“ → Seitennummern ab 0, aufsteigend und ohne Doppelte; `null` bei unbrauchbarer Eingabe.
  /// Offene Enden: „8-“ heißt bis zur letzten Seite, „-3“ bis Seite 3.
  static List<int>? parseRange(String text, int total) {
    if (total < 1) return null;
    final out = <int>{};
    for (final raw in text.split(RegExp(r'[,;]'))) {
      final part = raw.trim();
      if (part.isEmpty) continue;
      final m = RegExp(r'^(\d*)\s*(-)?\s*(\d*)$').firstMatch(part);
      if (m == null) return null;
      final a = m.group(1)!, dash = m.group(2) != null, b = m.group(3)!;
      if (a.isEmpty && b.isEmpty) return null;
      int from, to;
      if (!dash) {
        if (b.isNotEmpty) return null;
        from = to = int.parse(a);
      } else {
        from = a.isEmpty ? 1 : int.parse(a);
        to = b.isEmpty ? total : int.parse(b);
      }
      if (from < 1 || to < from || to > total) return null;
      for (var p = from; p <= to; p++) {
        out.add(p - 1);
      }
    }
    if (out.isEmpty) return null;
    return out.toList()..sort();
  }

  static Future<int> pageCount(Uint8List bytes) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      return doc.pages.length;
    } finally {
      await doc.dispose();
    }
  }

  /// Fragt, welche Seiten gebraucht werden. `null` = abgebrochen, sonst die Seiten ab 0 (alle = ganze Liste).
  static Future<List<int>?> askPages(BuildContext context, {required int total, int? current, required String action}) {
    return showDialog<List<int>>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _PagesDialog(total: total, current: current, action: action),
    );
  }

  /// Auszug der gewählten Seiten als neue PDF. Ganze PDF bleibt unverändert; ein Auszug wird als Bilder (200 dpi) gesetzt.
  static Future<Uint8List> extract(Uint8List bytes, List<int> pages, int total) async {
    if (pages.length == total) return bytes;
    final doc = pw.Document();
    await for (final r in Printing.raster(bytes, pages: pages, dpi: 200)) {
      final png = await r.toPng();
      final fmt = PdfPageFormat(r.width * 72 / 200, r.height * 72 / 200);
      doc.addPage(pw.Page(pageFormat: fmt, margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill)));
    }
    return doc.save();
  }

  static Future<void> printPdf(BuildContext context, Uint8List bytes, String name, {int? current}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final total = await pageCount(bytes);
      if (!context.mounted) return;
      final pages = total <= 1 ? [0] : await askPages(context, total: total, current: current, action: 'Drucken');
      if (pages == null) return;
      final out = await extract(bytes, pages, total);
      await Printing.layoutPdf(name: _clean(name), onLayout: (_) async => out);
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Drucken fehlgeschlagen: $e')));
    }
  }

  static Future<void> sharePdf(BuildContext context, Uint8List bytes, String name, {int? current}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final total = await pageCount(bytes);
      if (!context.mounted) return;
      final pages = total <= 1 ? [0] : await askPages(context, total: total, current: current, action: 'Teilen');
      if (pages == null) return;
      final out = await extract(bytes, pages, total);
      await Printing.sharePdf(bytes: out, filename: '${_clean(name)}.pdf');
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Teilen fehlgeschlagen: $e')));
    }
  }

  static String _clean(String n) => n.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

class _PagesDialog extends StatefulWidget {
  const _PagesDialog({required this.total, required this.current, required this.action});

  final int total;
  final int? current;
  final String action;

  @override
  State<_PagesDialog> createState() => _PagesDialogState();
}

class _PagesDialogState extends State<_PagesDialog> {
  var _mode = 0; // 0 alle, 1 aktuelle, 2 Bereich
  final _ctl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _ok() {
    if (_mode == 0) return Navigator.of(context).pop(List.generate(widget.total, (i) => i));
    if (_mode == 1) return Navigator.of(context).pop([widget.current!]);
    final r = PdfPrint.parseRange(_ctl.text, widget.total);
    if (r == null) {
      setState(() => _error = 'Bitte so eingeben: 1-3, 5 (Seiten 1 bis ${widget.total}).');
      return;
    }
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.action}: Seiten wählen'),
      content: RadioGroup<int>(
        groupValue: _mode,
        onChanged: (v) => setState(() => _mode = v ?? 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RadioListTile<int>(key: const Key('pages-all'), value: 0, title: Text('Alle Seiten (${widget.total})')),
            if (widget.current != null) RadioListTile<int>(key: const Key('pages-current'), value: 1, title: Text('Aktuelle Seite (${widget.current! + 1})')),
            const RadioListTile<int>(key: Key('pages-range'), value: 2, title: Text('Seiten …')),
            if (_mode == 2)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const Key('pages-field'),
                  contextMenuBuilder: federContextMenu,
                  controller: _ctl,
                  autofocus: true,
                  keyboardType: TextInputType.text,
                  decoration: InputDecoration(hintText: 'z. B. 1-3, 5', errorText: _error),
                  onSubmitted: (_) => _ok(),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(key: const Key('pages-ok'), onPressed: _ok, child: Text(widget.action)),
      ],
    );
  }
}
