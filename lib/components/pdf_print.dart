import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';

/// Gewählte Seiten (ab 0) und ob zwei auf ein Blatt kommen.
typedef PageChoice = ({List<int> pages, bool twoUp});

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

  /// Papierformat der ersten Seite. Android öffnet seinen Druckdialog sonst immer in A4 hoch
  /// und quetscht Querseiten hinein.
  static Future<PdfPageFormat> pageFormat(Uint8List bytes) async {
    try {
      final doc = await PdfDocument.openData(bytes);
      try {
        final p = doc.pages.first;
        return PdfPageFormat(p.width, p.height);
      } finally {
        await doc.dispose();
      }
    } catch (_) {
      return PdfPageFormat.a4;
    }
  }

  /// Übergibt ein fertiges PDF samt seiner Ausrichtung an den Druckdialog.
  static Future<void> layout(Uint8List bytes, String name) async {
    final format = await pageFormat(bytes);
    await Printing.layoutPdf(name: name, format: format, onLayout: (_) async => bytes);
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
  /// [twoUpOption]: „2 Seiten je Blatt“ anbieten (nur Druck und PDF).
  static Future<PageChoice?> askPages(BuildContext context, {required int total, int? current, required String action, bool twoUpOption = true}) {
    return showDialog<PageChoice>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _PagesDialog(total: total, current: current, action: action, twoUpOption: twoUpOption),
    );
  }

  /// Auszug der gewählten Seiten als neue PDF. Ganze PDF bleibt unverändert; ein Auszug wird als Bilder (200 dpi) gesetzt.
  static Future<Uint8List> extract(Uint8List bytes, List<int> pages, int total, {bool twoUp = false}) async {
    if (pages.length == total && !(twoUp && pages.length > 1)) return bytes;
    final doc = pw.Document();
    if (twoUp && pages.length > 1) {
      final images = <(pw.MemoryImage, bool)>[];
      await for (final r in Printing.raster(bytes, pages: pages, dpi: 150)) {
        images.add((pw.MemoryImage(await r.toPng()), r.width > r.height));
      }
      for (var i = 0; i < images.length; i += 2) {
        // Querformat-Seiten untereinander auf A4 hoch, Hochformat nebeneinander auf A4 quer.
        final wide = images[i].$2;
        pw.Widget half(int n) => pw.Expanded(
          child: n < images.length ? pw.Center(child: pw.Image(images[n].$1, fit: pw.BoxFit.contain)) : pw.SizedBox(),
        );
        final parts = [half(i), pw.SizedBox(width: 18, height: 18), half(i + 1)];
        doc.addPage(
          pw.Page(
            pageFormat: wide ? PdfPageFormat.a4 : PdfPageFormat.a4.landscape,
            margin: const pw.EdgeInsets.all(24),
            build: (_) => wide
                ? pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: parts)
                : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: parts),
          ),
        );
      }
      return doc.save();
    }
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
      final choice = total <= 1 ? (pages: [0], twoUp: false) : await askPages(context, total: total, current: current, action: 'Drucken');
      if (choice == null) return;
      final out = await extract(bytes, choice.pages, total, twoUp: choice.twoUp);
      await layout(out, _clean(name));
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Drucken fehlgeschlagen: $e')));
    }
  }

  static Future<void> sharePdf(BuildContext context, Uint8List bytes, String name, {int? current}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final total = await pageCount(bytes);
      if (!context.mounted) return;
      final choice = total <= 1 ? (pages: [0], twoUp: false) : await askPages(context, total: total, current: current, action: 'Teilen');
      if (choice == null) return;
      final out = await extract(bytes, choice.pages, total, twoUp: choice.twoUp);
      await Printing.sharePdf(bytes: out, filename: '${_clean(name)}.pdf');
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Teilen fehlgeschlagen: $e')));
    }
  }

  static String _clean(String n) => n.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

class _PagesDialog extends StatefulWidget {
  const _PagesDialog({required this.total, required this.current, required this.action, required this.twoUpOption});

  final bool twoUpOption;

  final int total;
  final int? current;
  final String action;

  @override
  State<_PagesDialog> createState() => _PagesDialogState();
}

class _PagesDialogState extends State<_PagesDialog> {
  var _mode = 0; // 0 alle, 1 aktuelle, 2 Bereich
  var _twoUp = false;
  final _ctl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _done(List<int> pages) => Navigator.of(context).pop((pages: pages, twoUp: _twoUp));

  void _ok() {
    if (_mode == 0) return _done(List.generate(widget.total, (i) => i));
    if (_mode == 1) return _done([widget.current!]);
    final r = PdfPrint.parseRange(_ctl.text, widget.total);
    if (r == null) {
      setState(() => _error = 'Bitte so eingeben: 1-3, 5, 8- (Seiten 1 bis ${widget.total}).');
      return;
    }
    _done(r);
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
                  decoration: InputDecoration(hintText: 'z. B. 2-4 (von–bis), 8- (ab), -3 (bis), 1, 5', hintMaxLines: 2, errorText: _error),
                  onSubmitted: (_) => _ok(),
                ),
              ),
            if (widget.twoUpOption)
              CheckboxListTile(
                key: const Key('pages-two-up'),
                value: _twoUp,
                onChanged: (v) => setState(() => _twoUp = v ?? false),
                title: const Text('2 Seiten je Blatt'),
                subtitle: const Text('Seiten werden dabei als Bild gesetzt.'),
                controlAffinity: ListTileControlAffinity.leading,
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
