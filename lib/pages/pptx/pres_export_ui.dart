import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/data/odf/odp_io.dart';
import 'package:saber/data/pptx/pptx_export.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';
import 'package:share_plus/share_plus.dart';

/// Export, Druck und Import von Präsentationen.
abstract class PresFiles {
  /// Dateien, aus denen Folien übernommen werden können.
  static const importable = ['pptx', 'odp', 'pdf'];

  static const maxPdfPages = 200;

  /// Nur für Tests: ersetzt die Dateiauswahl.
  static Future<(String, Uint8List)?> Function()? debugPick;

  /// Folien als PDF (ein Bild je Seite). `null` = abgebrochen.
  static Future<Uint8List?> buildPdf(BuildContext context, PptxDeck deck) async {
    final pages = await showDialog<List<Uint8List>>(
      useRootNavigator: false,
      context: context,
      barrierDismissible: false,
      builder: (_) => _RenderDialog(deck),
    );
    if (pages == null) return null;
    final doc = pw.Document();
    final format = PdfPageFormat(deck.width, deck.height);
    for (final png in pages) {
      doc.addPage(pw.Page(pageFormat: format, margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill)));
    }
    return doc.save();
  }

  /// PDF → je Seite eine Folie mit dem Seitenbild.
  static Future<PptxDeck> fromPdf(Uint8List bytes) async {
    const dpi = 144.0;
    final slides = <PptxSlide>[];
    var width = 0.0, height = 0.0;
    var more = false;
    await for (final page in Printing.raster(bytes, dpi: dpi)) {
      if (slides.length >= maxPdfPages) {
        more = true;
        break;
      }
      final w = page.width * 72 / dpi, h = page.height * 72 / dpi;
      if (slides.isEmpty) {
        width = w;
        height = h;
      }
      // Abweichende Seiten werden eingepasst.
      final k = (width / w) < (height / h) ? width / w : height / h;
      slides.add(
        PptxSlide(shapes: [PptxShape(kind: PptxKind.image, x: (width - w * k) / 2, y: (height - h * k) / 2, w: w * k, h: h * k, image: await page.toPng())]),
      );
    }
    if (slides.isEmpty) throw const FormatException('Die PDF enthält keine Seiten.');
    return PptxDeck(width: width, height: height, slides: slides, notes: [if (more) 'Nur die ersten $maxPdfPages Seiten übernommen.']);
  }

  static Future<PptxDeck> parse(String name, Uint8List bytes) async => switch (name.toLowerCase().split('.').last) {
    'pptx' => PptxImport.parse(bytes),
    'odp' => OdpImport.parse(bytes),
    'pdf' => await fromPdf(bytes),
    _ => throw const FormatException('Unterstützt werden .pptx, .odp und PDF.'),
  };

  /// Folie einer anderen Datei auf die eigene Folienfläche einpassen.
  static PptxSlide fit(PptxDeck from, PptxSlide slide, double width, double height) {
    final s = from.effective(slide);
    final k = (width / from.width) < (height / from.height) ? width / from.width : height / from.height;
    final dx = (width - from.width * k) / 2, dy = (height - from.height * k) / 2;
    PptxPara para(PptxPara p) => PptxPara([for (final r in p.runs) r.copyWith(size: r.size * k)], align: p.align, bullet: p.bullet, level: p.level);
    return PptxSlide(
      shapes: [
        for (final o in s.shapes)
          o.copyWith(
            x: dx + o.x * k,
            y: dy + o.y * k,
            w: o.w * k,
            h: o.h * k,
            paras: (k - 1).abs() < 0.01 ? null : [for (final p in o.paras) para(p)],
            table: o.table == null || (k - 1).abs() < 0.01
                ? null
                : PptxTable([for (final w in o.table!.colWidths) w * k], [
                    for (final r in o.table!.rows)
                      PptxRow(r.height * k, [for (final c in r.cells) PptxCell([for (final p in c.paras) para(p)], fill: c.fill, span: c.span, skip: c.skip)]),
                  ]),
          ),
      ],
      background: s.background,
      backgroundImage: s.backgroundImage,
      notes: s.notes,
      transition: s.transition,
    );
  }

  static Future<(String, Uint8List)?> pick() async {
    final fake = debugPick;
    if (fake != null) return fake();
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: importable);
    if (file == null) return null;
    return (file.name, await file.readAsBytes());
  }

  /// Exportierte Dateien sind nicht verschlüsselt: vorher bestätigen lassen.
  static Future<bool> _confirmPlain(BuildContext context, String kind) async {
    final ok = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.lock_open),
        title: const Text('Datei wird unverschlüsselt'),
        content: Text('Die $kind-Datei verlässt den geschützten Bereich von Feder und ist nicht verschlüsselt. Sie enthält alle Folien, Bilder und Notizen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          TextButton(key: const Key('pres-plain-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Weiter')),
        ],
      ),
    );
    return ok == true;
  }

  /// Nur die gewählten Folien.
  static PptxDeck only(PptxDeck deck, List<int> pages) =>
      PptxDeck(width: deck.width, height: deck.height, slides: [for (final i in pages) deck.slides[i]], master: deck.master);

  /// Fragt die Folien ab (bei einer Folie nicht). `null` = abgebrochen.
  static Future<PageChoice?> askSlides(BuildContext context, PptxDeck deck, {required String action, int? current, bool twoUpOption = true}) async {
    if (deck.slides.length <= 1) return (pages: const [0], twoUp: false);
    return PdfPrint.askPages(context, total: deck.slides.length, current: current, action: action, twoUpOption: twoUpOption);
  }

  /// PDF der gewählten Folien, auf Wunsch zwei je Blatt.
  static Future<Uint8List?> buildChosenPdf(BuildContext context, PptxDeck deck, PageChoice choice) async {
    final pdf = await buildPdf(context, only(deck, choice.pages));
    if (pdf == null) return null;
    return PdfPrint.extract(pdf, List.generate(choice.pages.length, (i) => i), choice.pages.length, twoUp: choice.twoUp);
  }

  /// [what]: 'print', 'pdf', 'pptx' oder 'odp'.
  static Future<void> export(BuildContext context, PptxDeck deck, String name, String what, {int? current}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    try {
      // Drucken geht an den Android-Druckdialog, ohne eigene Datei.
      if (what != 'print' && !await _confirmPlain(context, switch (what) { 'pdf' => 'PDF', 'odp' => 'OpenDocument', _ => '.pptx' })) return;
      if (!context.mounted) return;
      final paged = what == 'print' || what == 'pdf';
      final choice = await askSlides(context, deck, action: what == 'print' ? 'Drucken' : 'Exportieren', current: current, twoUpOption: paged);
      if (choice == null || !context.mounted) return;
      final Uint8List bytes;
      if (paged) {
        final pdf = await buildChosenPdf(context, deck, choice);
        if (pdf == null) return;
        bytes = pdf;
      } else {
        final chosen = only(deck, choice.pages);
        bytes = what == 'odp' ? OdpExport.build(chosen) : PptxExport.build(chosen);
      }
      if (what == 'print') {
        await Printing.layoutPdf(name: safe, onLayout: (_) async => bytes);
        return;
      }
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/$safe.$what');
      await file.writeAsBytes(bytes, flush: true);
      await shareOrMail(context, ShareParams(files: [XFile(file.path)]));
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Export fehlgeschlagen: $e')));
    }
  }
}

/// Zeichnet die Folien nacheinander und nimmt jede als Bild auf.
class _RenderDialog extends StatefulWidget {
  const _RenderDialog(this.deck);
  final PptxDeck deck;

  @override
  State<_RenderDialog> createState() => _RenderDialogState();
}

class _RenderDialogState extends State<_RenderDialog> {
  final _boundary = GlobalKey();
  var _page = 0;
  var _cancel = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final out = <Uint8List>[];
    try {
      final deck = widget.deck;
      for (var i = 0; i < deck.slides.length && !_cancel; i++) {
        setState(() => _page = i);
        final slide = deck.effective(deck.slides[i]);
        // Erst alle Bilder laden, sonst fehlen sie auf dem Abbild.
        for (final bytes in [?slide.backgroundImage, for (final s in slide.shapes) ?s.image]) {
          if (!mounted) return;
          await precacheImage(MemoryImage(bytes), context, onError: (_, __) {});
        }
        await WidgetsBinding.instance.endOfFrame;
        await WidgetsBinding.instance.endOfFrame;
        final box = _boundary.currentContext?.findRenderObject();
        if (!mounted || box is! RenderRepaintBoundary) return;
        final image = await box.toImage(pixelRatio: 1600 / box.size.width);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          out.add(data!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      }
      if (mounted) Navigator.pop(context, _cancel ? null : out);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Folie ${_page + 1} ließ sich nicht zeichnen: $e')));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Folie ${_page + 1} von ${widget.deck.slides.length} wird aufbereitet …'),
    content: SizedBox(
      width: 320,
      height: 320 * widget.deck.height / widget.deck.width,
      child: RepaintBoundary(
        key: _boundary,
        child: PptxSlideView(deck: widget.deck, slide: widget.deck.slides[_page]),
      ),
    ),
    actions: [TextButton(onPressed: () => _cancel = true, child: const Text('Abbrechen'))],
  );
}
