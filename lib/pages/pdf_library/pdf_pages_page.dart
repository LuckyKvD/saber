import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/pdf_lab/pdf_append.dart';
import 'package:saber/data/pdf_lab/pdf_fd_reader.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_perf_log.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';

/// Ergebnis der Seitenübersicht.
class PdfPagesResult {
  const PdfPagesResult.jump(this.page) : rotate = null, rewrite = null, pageCount = 0, reload = false;
  const PdfPagesResult.reload(this.page) : rotate = null, rewrite = null, pageCount = 0, reload = true;
  const PdfPagesResult.rotate(this.rotate) : page = null, rewrite = null, pageCount = 0, reload = false;
  const PdfPagesResult.rewrite(this.rewrite, this.pageCount) : page = null, rotate = null, reload = false;

  /// Das geöffnete Dokument wurde im Speicher verändert; neu aus der Datei laden.
  final bool reload;

  /// Zu dieser Seite springen (ab 0).
  final int? page;

  /// Nur Drehungen: Seite -> neue Drehung (0, 90, 180, 270); wird angehängt.
  final Map<int, int>? rotate;

  /// Neu geschriebenes PDF (Seiten gelöscht, eingefügt, umsortiert).
  final Uint8List? rewrite;
  final int pageCount;
}

class _Item {
  _Item.original(this.src, this.rot, this.w, this.h) : blank = false;
  _Item.blank(this.w, this.h) : src = -1, rot = 0, blank = true;
  _Item.copyOf(_Item o)
    : src = o.src,
      rot = o.rot,
      w = o.w,
      h = o.h,
      blank = o.blank;

  final int src; // Seite im Original (ab 0), -1 = leere Seite
  int rot; // zusätzliche Viertelumdrehungen im Uhrzeigersinn
  final double w;
  final double h;
  final bool blank;
  var selected = false;
}

/// Seiten mit Anmerkungen (Isolate; liest über den Dateideskriptor nur das Nötige).
Future<List<int>> _annotatedInIsolate(int fd, int size) =>
    Isolate.run(() => PdfAppender.annotatedPages(size, PdfFdReader(fd).read));

/// Eigenes Top-Level, damit der Isolate-Closure nichts vom Widget-Zustand einfängt.
Future<Uint8List> _rewriteInIsolate(TransferableTypedData t, List<PdfRewriteItem> items) =>
    Isolate.run(() => PdfRewriter.build(t.materialize().asUint8List(), items));

/// Minimales PDF mit einer leeren Seite (für „Leerseite einfügen“).
Uint8List blankPagePdf(double w, double h) {
  final objs = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)}] /Resources << >> >>',
  ];
  final b = StringBuffer('%PDF-1.4\n');
  final offs = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offs.add(b.length);
    b.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final x = b.length;
  b.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offs) {
    b.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(b.toString()));
}

/// Seitenübersicht: auswählen, drehen, löschen, einfügen, umsortieren, extrahieren, kopieren.
/// Änderungen werden erst mit „Fertig“ ins PDF geschrieben.
class PdfPagesPage extends StatefulWidget {
  const PdfPagesPage({super.key, required this.opened, required this.book, required this.current, required this.canWrite});

  final PdfOpened opened;
  final PdfBook book;
  final int current;
  final bool canWrite;

  @override
  State<PdfPagesPage> createState() => _PdfPagesPageState();
}

class _PdfPagesPageState extends State<PdfPagesPage> {
  final _items = <_Item>[];
  List<_Item> _clip = [];
  var _ready = false;
  var _busy = false;
  var _structural = false; // Löschen, Einfügen, Umsortieren, Duplikate
  late final PdfDocument _doc = widget.opened.document;
  var _filter = 0; // 0 alle, 1 mit Anmerkung, 2 mit Lesezeichen
  Set<int>? _annotPages;
  Set<int>? _bookPages;
  var _filterBusy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      await _doc.loadPagesProgressively<void>();
    } on Object catch (e) {
      PdfPerfLog.add('Seitenübersicht: Seitengrößen laden fehlgeschlagen: $e');
    }
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < _doc.pages.length; i++) {
        final p = _doc.pages[i];
        _items.add(_Item.original(i, 0, p.width, p.height));
      }
      _ready = true;
    });
  }

  /// Indizes in [_items], die der Filter zeigt.
  List<int> get _visible {
    if (_filter == 0) return [for (var i = 0; i < _items.length; i++) i];
    final set = _filter == 1 ? _annotPages : _bookPages;
    return [
      for (var i = 0; i < _items.length; i++)
        if (!_items[i].blank && (set?.contains(_items[i].src) ?? false)) i,
    ];
  }

  Future<void> _setFilter(int f) async {
    if (f == _filter) return;
    if (f == 1 && _annotPages == null) {
      setState(() => _filterBusy = true);
      try {
        final fd = await PdfLabNative.openFd(widget.book.uri);
        try {
          _annotPages = (await _annotatedInIsolate(fd, widget.book.size)).toSet();
        } finally {
          await PdfLabNative.closeFd(fd);
        }
      } on Object catch (e) {
        PdfPerfLog.add('Filter Anmerkung fehlgeschlagen: $e');
        _annotPages = null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Anmerkungen konnten nicht gelesen werden: $e')));
          setState(() => _filterBusy = false);
        }
        return;
      }
    } else if (f == 2 && _bookPages == null) {
      setState(() => _filterBusy = true);
      try {
        final pages = <int>{};
        void walk(List<PdfOutlineNode> nodes) {
          for (final n in nodes) {
            final d = n.dest;
            if (d != null) pages.add(d.pageNumber - 1);
            walk(n.children);
          }
        }

        walk(await _doc.loadOutline());
        _bookPages = pages;
      } on Object catch (e) {
        PdfPerfLog.add('Filter Lesezeichen fehlgeschlagen: $e');
        _bookPages = <int>{};
      }
    }
    if (!mounted) return;
    setState(() {
      _filter = f;
      _filterBusy = false;
    });
  }

  List<int> get _sel => [for (var i = 0; i < _items.length; i++) if (_items[i].selected) i];
  bool get _changed => _structural || _items.any((e) => e.rot % 4 != 0);

  void _rotate(int quarter) {
    final sel = _sel;
    if (sel.isEmpty) return;
    setState(() {
      for (final i in sel) {
        _items[i].rot = (_items[i].rot + quarter) % 4;
      }
    });
  }

  void _delete() {
    final sel = _sel;
    if (sel.isEmpty) return;
    if (sel.length == _items.length) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Es muss mindestens eine Seite bleiben.')));
      return;
    }
    setState(() {
      _items.removeWhere((e) => e.selected);
      _structural = true;
    });
  }

  void _insertBlank() {
    final sel = _sel;
    final at = sel.isEmpty ? _items.length : sel.last + 1;
    final ref = _items[(at - 1).clamp(0, _items.length - 1)];
    setState(() {
      for (final e in _items) {
        e.selected = false;
      }
      _items.insert(at, _Item.blank(ref.w, ref.h));
      _structural = true;
    });
  }

  void _move(int dir) {
    final sel = _sel;
    if (sel.isEmpty) return;
    setState(() {
      if (dir < 0) {
        for (final i in sel) {
          if (i == 0 || _items[i - 1].selected) continue;
          final t = _items.removeAt(i);
          _items.insert(i - 1, t);
        }
      } else {
        for (final i in sel.reversed) {
          if (i == _items.length - 1 || _items[i + 1].selected) continue;
          final t = _items.removeAt(i);
          _items.insert(i + 1, t);
        }
      }
      _structural = true;
    });
  }

  void _copy() {
    final sel = _sel;
    if (sel.isEmpty) return;
    setState(() => _clip = [for (final i in sel) _Item.copyOf(_items[i])]);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${sel.length} Seite(n) kopiert.')));
  }

  void _paste() {
    if (_clip.isEmpty) return;
    final sel = _sel;
    final at = sel.isEmpty ? _items.length : sel.last + 1;
    setState(() {
      for (final e in _items) {
        e.selected = false;
      }
      _items.insertAll(at, [for (final c in _clip) _Item.copyOf(c)]);
      _structural = true;
    });
  }

  Future<void> _extract() async {
    final sel = _sel;
    if (sel.isEmpty || _busy) return;
    setState(() => _busy = true);
    PdfDocument? nd;
    try {
      final f = await PdfLabNative.create('${widget.book.title}-Auszug.pdf');
      if (f == null) return;
      nd = await PdfDocument.createNew(sourceName: 'auszug-${DateTime.now().millisecondsSinceEpoch}');
      final list = <PdfPage>[];
      PdfDocument? blankDoc;
      for (final i in sel) {
        final it = _items[i];
        if (it.blank) {
          blankDoc ??= await PdfDocument.openData(blankPagePdf(it.w, it.h), sourceName: 'leer-${DateTime.now().microsecondsSinceEpoch}');
          list.add(blankDoc.pages.first);
        } else {
          var pg = _doc.pages[it.src];
          for (var k = 0; k < it.rot % 4; k++) {
            pg = pg.rotatedCW90();
          }
          list.add(pg);
        }
      }
      nd.pages = list;
      final bytes = await nd.encodePdf();
      await PdfLabNative.write(f.uri, bytes, mode: 'wt');
      await blankDoc?.dispose();
      PdfPerfLog.add('Seiten extrahiert: ${sel.length} Seiten, ${bytes.length} Byte');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${sel.length} Seite(n) in ${f.name} gespeichert.')));
    } on Object catch (e) {
      PdfPerfLog.add('Extrahieren fehlgeschlagen: $e');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Extrahieren fehlgeschlagen: $e')));
    } finally {
      await nd?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _done() async {
    if (!_changed) {
      Navigator.of(context).pop();
      return;
    }
    if (!widget.canWrite) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Die Datei ist schreibgeschützt.')));
      return;
    }
    if (!_structural) {
      final m = <int, int>{
        for (final e in _items)
          if (e.rot % 4 != 0) e.src: ((_doc.pages[e.src].rotation.index + e.rot) % 4) * 90,
      };
      Navigator.of(context).pop(PdfPagesResult.rotate(m));
      return;
    }
    if (widget.book.size > 400 * 1048576) {
      await showDialog<void>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Datei zu groß'),
          content: const Text('Löschen, Einfügen und Umsortieren schreiben die ganze Datei neu und brauchen dafür viel Speicher. Über 400 MB ist das nicht sicher. Drehen ist weiterhin möglich.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      return;
    }
    final kept = _items.where((e) => !e.blank).map((e) => e.src).toSet();
    final removed = _doc.pages.length - kept.length;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('PDF neu schreiben?'),
        content: Text(
          '${removed > 0 ? '$removed Seite(n) werden endgültig entfernt. ' : ''}'
          'Das PDF wird dafür komplett neu geschrieben; entfernte Seiten sind danach nicht mehr in der Datei. '
          'Eine Sicherungskopie des Originals bleibt 14 Tage im App-Ordner. '
          'Lesezeichen und Formulare können dabei verloren gehen.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Neu schreiben')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    PdfDocument? blankDoc;
    PdfDocument? nd;
    try {
      Uint8List? bytes;
      // 1. Eigener Neuschreiber: übernimmt nur, was die behaltenen Seiten brauchen.
      try {
        final fd = await PdfLabNative.openFd(widget.book.uri);
        final Uint8List raw;
        try {
          raw = PdfFdReader(fd).bytesAt(0, widget.book.size);
        } finally {
          await PdfLabNative.closeFd(fd);
        }
        final items = [
          for (final it in _items) it.blank ? PdfRewriteItem.blank(it.w, it.h) : PdfRewriteItem.page(it.src, it.rot),
        ];
        final t = TransferableTypedData.fromList([raw]);
        bytes = await _rewriteInIsolate(t, items);
        PdfPerfLog.add('Neu geschrieben (eigener Schreiber): ${widget.book.size} -> ${bytes.length} Byte, ${_items.length} Seiten');
      } on PdfAppendError catch (e) {
        PdfPerfLog.add('Eigener Schreiber nicht möglich ($e), Rückfall auf PDFium');
        bytes = null;
      }
      // 2. Rückfall (z. B. verschlüsselte Dateien): PDFium in frischem Dokument.
      if (bytes == null) {
        final list = <PdfPage>[];
        for (final it in _items) {
          if (it.blank) {
            blankDoc ??= await PdfDocument.openData(blankPagePdf(it.w, it.h), sourceName: 'leer-${DateTime.now().microsecondsSinceEpoch}');
            list.add(blankDoc.pages.first);
          } else {
            var pg = _doc.pages[it.src];
            for (var k = 0; k < it.rot % 4; k++) {
              pg = pg.rotatedCW90();
            }
            list.add(pg);
          }
        }
        // pdfrx' Seitenumbau überspringt Änderungen, wenn nur hintere Seiten
        // fehlen; Importe aus einem anderen Dokument lösen ihn sicher aus.
        nd = await PdfDocument.createNew(sourceName: 'neu-${DateTime.now().microsecondsSinceEpoch}');
        nd.pages = list;
        bytes = await nd.encodePdf();
        PdfPerfLog.add('Neu geschrieben (PDFium): ${widget.book.size} -> ${bytes.length} Byte');
      }
      // Prüfen, dass das Ergebnis lesbar ist und die erwartete Seitenzahl hat.
      final check = await PdfDocument.openData(bytes, sourceName: 'pruefung-${DateTime.now().microsecondsSinceEpoch}');
      final n = check.pages.length;
      await check.dispose();
      if (n != _items.length) throw StateError('Ergebnis hat $n statt ${_items.length} Seiten');
      if (mounted) Navigator.of(context).pop(PdfPagesResult.rewrite(bytes, n));
    } on Object catch (e) {
      PdfPerfLog.add('Neu schreiben fehlgeschlagen: $e');
      if (mounted) {
        await showDialog<void>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Neu schreiben nicht möglich'),
            content: Text('$e\n\nDie Datei wurde nicht verändert.'),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
    } finally {
      await nd?.dispose();
      await blankDoc?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sel = _sel;
    return PopScope<Object?>(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final r = await showDialog<bool>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Änderungen verwerfen?'),
            content: const Text('Die Änderungen an den Seiten sind noch nicht ins PDF geschrieben.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Weiter bearbeiten')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Verwerfen')),
            ],
          ),
        );
        if (r == true && mounted) {
          setState(() {
            _items.clear();
            _structural = false;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).pop();
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(sel.isEmpty ? 'Seiten (${_items.length})' : '${sel.length} ausgewählt'),
          actions: [
            TextButton(
              onPressed: _ready
                  ? () => setState(() {
                      final vis = _visible;
                      final all = vis.isNotEmpty && vis.every((i) => _items[i].selected);
                      for (final i in vis) {
                        _items[i].selected = !all;
                      }
                    })
                  : null,
              child: Text(_visible.isNotEmpty && _visible.every((i) => _items[i].selected) ? 'Keine' : 'Alle'),
            ),
            TextButton(onPressed: _ready && !_busy ? _done : null, child: Text(_changed ? 'Anwenden' : 'Fertig')),
          ],
        ),
        body: !_ready
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                children: [
                  Column(
                    children: [
                      _toolbar(cs, sel),
                      _filterBar(),
                      const Divider(height: 1),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (c, box) {
                            final cols = (box.maxWidth / 170).floor().clamp(2, 8);
                            final vis = _visible;
                            if (vis.isEmpty) return const Center(child: Text('Keine Seiten gefunden.'));
                            return GridView.builder(
                              padding: const EdgeInsets.all(12),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.72,
                              ),
                              itemCount: vis.length,
                              itemBuilder: (c, k) => _tile(vis[k], cs),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_busy || _filterBusy)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black38,
                        child: Center(
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [const CircularProgressIndicator(), const SizedBox(height: 12), const Text('Bitte warten …')]),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _filterBar() {
    const labels = ['Alle Seiten', 'Mit Anmerkung', 'Mit Lesezeichen'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          for (var f = 0; f < labels.length; f++) ...[
            ChoiceChip(label: Text(labels[f]), selected: _filter == f, onSelected: (_) => _setFilter(f)),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _toolbar(ColorScheme cs, List<int> sel) {
    final has = sel.isNotEmpty;
    Widget b(IconData i, String tip, VoidCallback? f) => IconButton(tooltip: tip, icon: Icon(i), onPressed: f);
    return Material(
      color: cs.surfaceContainer,
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          b(Icons.note_add_outlined, 'Leere Seite einfügen', _insertBlank),
          b(Icons.rotate_left, 'Nach links drehen', has ? () => _rotate(3) : null),
          b(Icons.rotate_right, 'Nach rechts drehen', has ? () => _rotate(1) : null),
          b(Icons.arrow_back, 'Nach vorn schieben', has ? () => _move(-1) : null),
          b(Icons.arrow_forward, 'Nach hinten schieben', has ? () => _move(1) : null),
          b(Icons.file_download_outlined, 'Auswahl als neues PDF speichern', has ? _extract : null),
          b(Icons.copy, 'Kopieren', has ? _copy : null),
          b(Icons.paste, 'Einfügen', _clip.isEmpty ? null : _paste),
          b(Icons.delete_outline, 'Löschen', has ? _delete : null),
        ],
      ),
    );
  }

  Widget _tile(int i, ColorScheme cs) {
    final it = _items[i];
    final turned = it.rot % 2 == 1;
    final w = turned ? it.h : it.w;
    final h = turned ? it.w : it.h;
    final isCurrent = !it.blank && it.src == widget.current && !_structural;
    return GestureDetector(
      onTap: () {
        if (_changed) {
          setState(() => it.selected = !it.selected);
        } else if (_sel.isNotEmpty) {
          setState(() => it.selected = !it.selected);
        } else {
          Navigator.of(context).pop(PdfPagesResult.jump(it.src < 0 ? 0 : it.src));
        }
      },
      onLongPress: () => setState(() => it.selected = !it.selected),
      child: Column(
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: it.selected ? cs.primary : (isCurrent ? cs.tertiary : cs.outlineVariant), width: it.selected || isCurrent ? 3 : 1),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(2),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: w / h,
                        child: it.blank
                            ? const ColoredBox(color: Colors.white)
                            : RotatedBox(
                                quarterTurns: it.rot % 4,
                                child: PdfPageView(document: _doc, pageNumber: it.src + 1, maximumDpi: 60),
                              ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 4,
                    top: 4,
                    child: GestureDetector(
                      onTap: () => setState(() => it.selected = !it.selected),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: it.selected ? cs.primary : Colors.white70,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: cs.outline),
                        ),
                        child: it.selected ? Icon(Icons.check, size: 20, color: cs.onPrimary) : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(it.blank ? '${i + 1} (leer)' : '${i + 1}', style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
