import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/pdf_library/pdf_cover_cache.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_perf_log.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';

/// Einfacher Leser (nur lesend): horizontal blättern oder vertikal scrollen,
/// Zoom per Zwei-Finger-Geste, „zuletzt gelesene Seite“ wird gemerkt.
/// Phase 1, Zwischenstand: Umblätter-Effekt, Doppelblatt und Geräusch folgen.
class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({super.key, required this.bookKey});

  final String bookKey;

  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage> {
  final lib = PdfLibrary.instance;
  PdfBook? _book;
  PdfOpened? _opened;
  Object? _error;
  var _page = 0;
  var _vertical = false;
  late PageController _pc;
  final _sc = ScrollController();
  var _chrome = true;

  @override
  void initState() {
    super.initState();
    _pc = PageController();
    PdfCoverCache.instance.pause();
    PdfCoverCache.instance.init().then((_) {
      if (mounted && _opened == null) setState(() {});
    });
    _load();
  }

  Future<void> _load() async {
    try {
      await lib.load();
      final b = lib.byKey(widget.bookKey);
      if (b == null) throw StateError('Datei nicht in der Bibliothek gefunden.');
      final sw = Stopwatch()..start();
      final o = await PdfOpened.open(b);
      PdfPerfLog.add('Leser öffnet ${b.title}: ${sw.elapsedMilliseconds} ms (${o.how}), ${o.document.pages.length} Seiten, ${(b.size / 1048576).toStringAsFixed(1)} MB');
      final start = (lib.lastPage[b.key] ?? 0).clamp(0, o.document.pages.length - 1);
      if (!mounted) {
        await o.dispose();
        return;
      }
      setState(() {
        _book = b;
        _opened = o;
        _page = start;
        _pc = PageController(initialPage: start);
      });
      // Seitengrößen im Hintergrund nachladen, beginnend bei der aktuellen Seite.
      unawaited(o.document.loadPagesProgressively<void>(
        startPageNumber: start + 1,
        onPageLoadProgress: (loaded, total, _) {
          if (mounted && _vertical) setState(() {});
          return mounted && identical(_opened, o);
        },
      ).then((_) {
        if (mounted) setState(() {});
      }).catchError((Object _) {}));
    } on Object catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    final b = _book;
    if (b != null) lib.markOpened(b, _page);
    _pc.dispose();
    _sc.dispose();
    _opened?.dispose();
    PdfCoverCache.instance.resume();
    super.dispose();
  }

  void _jump(int p) {
    final n = _opened!.document.pages.length;
    final t = p.clamp(0, n - 1);
    setState(() => _page = t);
    if (_vertical) {
      if (_sc.hasClients) _sc.jumpTo(t * _vHeight);
    } else {
      _pc.jumpToPage(t);
    }
  }

  double _vHeight = 800;

  @override
  Widget build(BuildContext context) {
    final o = _opened;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      appBar: _chrome
          ? AppBar(
              title: Text(_book?.title ?? 'PDF', maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (o != null)
                  IconButton(
                    tooltip: _vertical ? 'Horizontal blättern' : 'Vertikal scrollen',
                    icon: Icon(_vertical ? Icons.swap_horiz : Icons.swap_vert),
                    onPressed: () {
                      final p = _page;
                      setState(() => _vertical = !_vertical);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        if (_vertical) {
                          if (_sc.hasClients) _sc.jumpTo(p * _vHeight);
                        } else {
                          _pc = PageController(initialPage: p);
                          setState(() {});
                        }
                      });
                    },
                  ),
              ],
            )
          : null,
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Konnte nicht geöffnet werden:\n$_error', textAlign: TextAlign.center)))
          : o == null
          ? _loadingView()
          : Column(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _chrome = !_chrome),
                    child: _vertical ? _verticalView(o) : _horizontalView(o),
                  ),
                ),
                if (_chrome)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Text('${_page + 1} / ${o.document.pages.length}'),
                        Expanded(
                          child: Slider(
                            value: _page.toDouble(),
                            min: 0,
                            max: (o.document.pages.length - 1).clamp(1, 1 << 30).toDouble(),
                            onChanged: (v) => _jump(v.round()),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  /// Während das PDF öffnet: sofort die gemerkte Vorschau der ersten Seite zeigen.
  Widget _loadingView() {
    final b = lib.byKey(widget.bookKey);
    final f = b == null ? null : PdfCoverCache.instance.cached(b);
    return Stack(
      alignment: Alignment.center,
      children: [
        if (f != null) Positioned.fill(child: Image.file(f, fit: BoxFit.contain)),
        const CircularProgressIndicator(),
      ],
    );
  }

  Widget _horizontalView(PdfOpened o) {
    return PageView.builder(
      controller: _pc,
      itemCount: o.document.pages.length,
      onPageChanged: (i) => setState(() => _page = i),
      itemBuilder: (c, i) => InteractiveViewer(
        maxScale: 6,
        child: Center(child: PdfPageView(document: o.document, pageNumber: i + 1)),
      ),
    );
  }

  Widget _verticalView(PdfOpened o) {
    return LayoutBuilder(
      builder: (c, box) {
        final first = o.document.pages.first;
        _vHeight = box.maxWidth * first.height / first.width;
        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (_vHeight > 0) {
              final p = (n.metrics.pixels / _vHeight).round().clamp(0, o.document.pages.length - 1);
              if (p != _page) setState(() => _page = p);
            }
            return false;
          },
          child: ListView.builder(
            controller: _sc,
            itemCount: o.document.pages.length,
            itemBuilder: (c, i) {
              final pg = o.document.pages[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 0),
                child: AspectRatio(aspectRatio: pg.width / pg.height, child: PdfPageView(document: o.document, pageNumber: i + 1)),
              );
            },
          ),
        );
      },
    );
  }
}
