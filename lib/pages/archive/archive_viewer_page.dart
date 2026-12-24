import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_platform.dart';
import 'package:saber/data/archive/archive_session.dart';

/// Zeigt ein Dokument direkt aus den verschlüsselten Blöcken. Es entsteht keine
/// Klartextdatei.
class ArchiveViewerPage extends StatefulWidget {
  const ArchiveViewerPage({super.key, required this.session, required this.doc});
  final ArchiveSession session;
  final ArchiveDoc doc;

  @override
  State<ArchiveViewerPage> createState() => _ArchiveViewerPageState();
}

class _ArchiveViewerPageState extends State<ArchiveViewerPage> {
  ArchiveReader? _reader;
  PdfDocument? _pdf;
  String? _error;
  final _pages = PageController();
  var _page = 0;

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
    } on Object {
      if (mounted) setState(() => _error = 'Das Dokument lässt sich nicht öffnen. Ist der Speicher (SD-Karte) verfügbar?');
    }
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

  @override
  Widget build(BuildContext context) {
    final pdf = _pdf;
    final count = pdf?.pages.length ?? 0;
    return Listener(
      onPointerDown: (_) => widget.session.touch(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.doc.name),
          actions: [if (count > 0) TextButton(onPressed: () => _jump(count), child: Text('${_page + 1} / $count'))],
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
                  child: Center(child: PdfPageView(document: pdf, pageNumber: i + 1, maximumDpi: 220)),
                ),
              ),
      ),
    );
  }
}
