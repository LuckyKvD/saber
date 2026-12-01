import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/page_curl_painter.dart';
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

class _PdfReaderPageState extends State<PdfReaderPage> with SingleTickerProviderStateMixin {
  final lib = PdfLibrary.instance;
  PdfBook? _book;
  PdfOpened? _opened;
  Object? _error;
  var _page = 0;
  var _vertical = false;
  final _tc = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  ui.Image? _curlImage;
  var _curlForward = true;
  var _curlRect = Rect.zero;
  var _curlBusy = false;
  var _box = Size.zero;
  static const _soundChannel = MethodChannel('de.luckykvd.feder/sound');
  final _sc = ScrollController();
  var _chrome = true;

  @override
  void initState() {
    super.initState();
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
    _anim.dispose();
    _tc.dispose();
    _curlImage?.dispose();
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
      _tc.value = Matrix4.identity();
    }
  }

  /// Rendert die Seite [idx] in der Größe, in der sie angezeigt wird (für den Umblätter-Effekt).
  Future<({ui.Image image, Rect rect})?> _capture(int idx) async {
    final o = _opened;
    if (o == null || _box.isEmpty) return null;
    final pg = o.document.pages[idx];
    final scale = math.min(_box.width / pg.width, _box.height / pg.height);
    final w = pg.width * scale;
    final h = pg.height * scale;
    final dpr = math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    final pw = (w * dpr).round().clamp(50, 2400);
    final ph = (h * dpr).round().clamp(50, 3400);
    final img = await pg.render(width: pw, height: ph, fullWidth: pw.toDouble(), fullHeight: ph.toDouble());
    if (img == null) return null;
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(img.pixels, img.width, img.height, ui.PixelFormat.bgra8888, c.complete);
    final ui1 = await c.future;
    img.dispose();
    return (image: ui1, rect: Rect.fromLTWH((_box.width - w) / 2, (_box.height - h) / 2, w, h));
  }

  /// Blättert um [delta] Seiten mit dem Seitenwelleneffekt (wie bei Notizen).
  Future<void> _turn(int delta) async {
    final o = _opened;
    if (o == null || _vertical || _curlBusy) return;
    final n = o.document.pages.length;
    final to = (_page + delta).clamp(0, n - 1);
    if (to == _page) return;
    _curlBusy = true;
    final from = _page;
    final forward = to > from;
    if (lib.flipSound) {
      try {
        _soundChannel.invokeMethod<void>('pageFlip').catchError((_) {});
      } on Object {
        // Geräusch ist nur Zugabe.
      }
    }
    try {
      final cap = await _capture(forward ? from : to);
      if (!mounted) {
        cap?.image.dispose();
        return;
      }
      if (cap == null) {
        setState(() => _page = to);
        return;
      }
      _tc.value = Matrix4.identity();
      _anim.value = 0;
      setState(() {
        _curlImage = cap.image;
        _curlRect = cap.rect;
        _curlForward = forward;
        if (forward) _page = to; // darunter liegt schon die neue Seite
      });
      try {
        await _anim.forward(from: 0).orCancel;
      } on TickerCanceled {
        // Seite wurde verlassen.
      }
      if (!mounted) return;
      setState(() {
        _page = to;
        _curlImage?.dispose();
        _curlImage = null;
      });
    } finally {
      _curlBusy = false;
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
                    tooltip: lib.flipSound ? 'Blättergeräusch aus' : 'Blättergeräusch an',
                    icon: Icon(lib.flipSound ? Icons.volume_up : Icons.volume_off),
                    onPressed: () async {
                      await lib.setFlipSound(!lib.flipSound);
                      if (mounted) setState(() {});
                    },
                  ),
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
                          _tc.value = Matrix4.identity();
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
                  child: _vertical
                      ? GestureDetector(onTap: () => setState(() => _chrome = !_chrome), child: _verticalView(o))
                      : _horizontalView(o),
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

  final _ptr = <int, Offset>{};
  Offset _down = Offset.zero;
  var _downAt = DateTime.now();
  var _maxPtr = 0;

  void _pointerUp(PointerUpEvent e) {
    final single = _maxPtr == 1 && _ptr.length == 1;
    _ptr.remove(e.pointer);
    if (_ptr.isEmpty) {
      final wasSingle = single;
      _maxPtr = 0;
      if (!wasSingle) return;
      final d = e.position - _down;
      final ms = DateTime.now().difference(_downAt).inMilliseconds;
      final zoomed = _tc.value.getMaxScaleOnAxis() > 1.05;
      if (d.distance < 14 && ms < 350) {
        final x = _down.dx / (_box.width == 0 ? 1 : _box.width);
        if (x < 0.3) {
          _turn(-1);
        } else if (x > 0.7) {
          _turn(1);
        } else {
          setState(() => _chrome = !_chrome);
        }
      } else if (!zoomed && d.dx.abs() > 70 && d.dx.abs() > 2 * d.dy.abs()) {
        _turn(d.dx < 0 ? 1 : -1);
      }
    }
  }

  Widget _horizontalView(PdfOpened o) {
    return LayoutBuilder(
      builder: (c, box) {
        _box = box.biggest;
        final pg = o.document.pages[_page.clamp(0, o.document.pages.length - 1)];
        return Listener(
          onPointerDown: (e) {
            _ptr[e.pointer] = e.position;
            if (_ptr.length == 1) {
              _down = e.position;
              _downAt = DateTime.now();
              _maxPtr = 1;
            } else {
              _maxPtr = 2;
            }
          },
          onPointerUp: _pointerUp,
          onPointerCancel: (e) {
            _ptr.remove(e.pointer);
            if (_ptr.isEmpty) _maxPtr = 0;
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: _tc,
                  maxScale: 6,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: pg.width / pg.height,
                      child: PdfPageView(key: ValueKey(_page), document: o.document, pageNumber: _page + 1),
                    ),
                  ),
                ),
              ),
              if (_curlImage != null)
                Positioned.fromRect(
                  rect: _curlRect,
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: PageCurlPainter(image: _curlImage!, animation: _anim, forward: _curlForward),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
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
