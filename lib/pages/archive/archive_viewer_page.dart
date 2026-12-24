import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_query.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/pages/archive/archive_release.dart';
import 'package:saber/pages/archive/archive_widgets.dart';

/// Zeigt ein Dokument direkt aus den verschlüsselten Blöcken. Es entsteht keine
/// Klartextdatei.
class ArchiveViewerPage extends StatefulWidget {
  const ArchiveViewerPage({super.key, required this.session, required this.doc, this.page = 1, this.terms = const []});
  final ArchiveSession session;
  final ArchiveDoc doc;

  /// Hier wird aufgeschlagen (ab 1).
  final int page;

  /// Vereinfachte Suchwörter, die markiert werden.
  final List<String> terms;

  @override
  State<ArchiveViewerPage> createState() => _ArchiveViewerPageState();
}

class _ArchiveViewerPageState extends State<ArchiveViewerPage> with ClosesOnArchiveLock {
  @override
  ArchiveSession get archiveSession => widget.session;

  ArchiveReader? _reader;
  PdfDocument? _pdf;
  String? _error;
  late final PageController _pages = PageController(initialPage: _page);
  late var _page = widget.page > 0 ? widget.page - 1 : 0;

  /// Seiten mit Fundstellen (ab 1).
  var _hits = const <int>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final reader = await widget.session.openReader(widget.doc);
      _reader = reader;
      final pdf = await openPdfSource(reader, name: 'archiv-${widget.doc.blob}-${DateTime.now().microsecondsSinceEpoch}');
      if (!mounted) {
        await pdf.dispose();
        return;
      }
      setState(() => _pdf = pdf);
      unawaited(_findHits());
    } on Object {
      if (mounted) setState(() => _error = 'Das Dokument lässt sich nicht öffnen. Ist der Speicher (SD-Karte) verfügbar?');
    }
  }

  Future<void> _findHits() async {
    if (widget.terms.isEmpty) return;
    try {
      final search = await widget.session.searcher();
      final hits = await search.hitPages(widget.doc.id, widget.terms);
      if (mounted) setState(() => _hits = hits);
    } on Object {
      // Ohne Trefferliste bleibt das Blättern von Hand.
    }
  }

  void _toHit(int direction) {
    final here = _page + 1;
    final next = direction > 0 ? _hits.where((p) => p > here).firstOrNull : _hits.where((p) => p < here).lastOrNull;
    if (next != null && _pages.hasClients) _pages.jumpToPage(next - 1);
  }

  @override
  void dispose() {
    _pdf?.dispose();
    final r = _reader;
    if (r != null) widget.session.closeReader(r);
    _pages.dispose();
    super.dispose();
  }

  Future<void> _jump(int count) async {
    final c = TextEditingController(text: '${_page + 1}');
    final n = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Seite (1–$count)'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (v) => Navigator.pop(context, int.tryParse(v)),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context, int.tryParse(c.text)), child: const Text('Zur Seite'))],
      ),
    );
    if (n != null && mounted && _pages.hasClients) _pages.jumpToPage(n.clamp(1, count) - 1);
  }

  Future<void> _act(ArchiveAction a) async {
    await releaseDocuments(context, widget.session, a, [widget.doc]);
    // Gelöscht: die Seite schließen.
    if (a == ArchiveAction.delete && mounted && widget.session.unlocked && widget.session.catalog.byId(widget.doc.id) == null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pdf = _pdf;
    final count = pdf?.pages.length ?? 0;
    return Listener(
      onPointerDown: (_) => widget.session.touch(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.doc.name),
          actions: [
            if (count > 0) TextButton(onPressed: () => _jump(count), child: Text('${_page + 1} / $count')),
            PopupMenuButton<ArchiveAction>(
              key: const Key('archive-viewer-menu'),
              onSelected: (a) => unawaited(_act(a)),
              itemBuilder: (context) => [
                for (final a in ArchiveAction.values) PopupMenuItem(value: a, child: ListTile(leading: Icon(a.icon), title: Text(a.label))),
              ],
            ),
          ],
        ),
        body: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
            : pdf == null
            ? const Center(child: CircularProgressIndicator())
            : PageView.builder(
                controller: _pages,
                itemCount: count,
                onPageChanged: (p) => setState(() => _page = p),
                itemBuilder: (context, i) => InteractiveViewer(
                  maxScale: 6,
                  child: Center(child: _PageWithMarks(pdf: pdf, number: i + 1, terms: widget.terms)),
                ),
              ),
        bottomNavigationBar: _hits.isEmpty
            ? null
            : SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(key: const Key('archive-hit-prev'), tooltip: 'Vorige Fundstelle', onPressed: () => _toHit(-1), icon: const Icon(Icons.keyboard_arrow_left)),
                    Text(_hits.length == 1 ? 'Fundstelle auf Seite ${_hits.single}' : 'Fundstellen auf ${_hits.length} Seiten'),
                    IconButton(key: const Key('archive-hit-next'), tooltip: 'Nächste Fundstelle', onPressed: () => _toHit(1), icon: const Icon(Icons.keyboard_arrow_right)),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Eine Seite, auf der die Suchwörter farbig hinterlegt sind.
class _PageWithMarks extends StatefulWidget {
  const _PageWithMarks({required this.pdf, required this.number, required this.terms});
  final PdfDocument pdf;
  final int number;
  final List<String> terms;

  @override
  State<_PageWithMarks> createState() => _PageWithMarksState();
}

class _PageWithMarksState extends State<_PageWithMarks> {
  var _marks = const <PdfRect>[];

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    if (widget.terms.isEmpty) return;
    try {
      final text = await widget.pdf.pages[widget.number - 1].loadText();
      if (text == null) return;
      final marks = <PdfRect>[];
      for (final r in Folded.of(text.fullText).ranges(widget.terms)) {
        // Zeichen derselben Zeile zu einem Kästchen zusammenfassen.
        PdfRect? line;
        for (var i = r.start; i < r.end && i < text.charRects.length; i++) {
          final c = text.charRects[i];
          if (c.right <= c.left || c.top <= c.bottom) continue;
          if (line != null && c.top > line.bottom && c.bottom < line.top) {
            line = PdfRect(
              c.left < line.left ? c.left : line.left,
              c.top > line.top ? c.top : line.top,
              c.right > line.right ? c.right : line.right,
              c.bottom < line.bottom ? c.bottom : line.bottom,
            );
          } else {
            if (line != null) marks.add(line);
            line = c;
          }
        }
        if (line != null) marks.add(line);
      }
      if (mounted) setState(() => _marks = marks);
    } on Object {
      // Ohne Markierung bleibt die Seite lesbar.
    }
  }

  @override
  Widget build(BuildContext context) => PdfPageView(
    document: widget.pdf,
    pageNumber: widget.number,
    maximumDpi: 220,
    decorationBuilder: (context, size, page, image) => Center(
      child: AspectRatio(
        aspectRatio: size.width / size.height,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.white),
              ?image,
              for (final m in _marks)
                Positioned.fromRect(
                  rect: m.toRect(page: page, scaledPageSize: box.biggest),
                  child: const IgnorePointer(child: ColoredBox(color: Color(0x66FFD600))),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
