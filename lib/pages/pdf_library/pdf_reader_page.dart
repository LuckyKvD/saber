import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:go_router/go_router.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/pdf_library/pdf_split_page.dart';
import 'package:saber/components/canvas/book_flip_painter.dart';
import 'package:saber/components/canvas/page_curl_painter.dart';
import 'package:saber/pages/pdf_library/pdf_form_fields.dart';
import 'package:saber/data/pdf_lab/pdf_append.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/pdf_library/pdf_annot_saver.dart';
import 'package:saber/data/pdf_library/pdf_cover_cache.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/pages/attachment_viewer.dart' show pdfToLibrary;
import 'package:saber/data/pdf_library/pdf_perf_log.dart';
import 'package:saber/components/pdf_pip.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/pages/mail/mail_send_file.dart';
import 'package:saber/pages/pdf_library/pdf_cover.dart';
import 'package:saber/pages/pdf_library/pdf_pages_page.dart';

/// Einfacher Leser (nur lesend): horizontal blättern oder vertikal scrollen,
/// Zoom per Zwei-Finger-Geste, „zuletzt gelesene Seite“ wird gemerkt.
/// Phase 1, Zwischenstand: Umblätter-Effekt, Doppelblatt und Geräusch folgen.
class PdfReaderPage extends StatefulWidget {
  const PdfReaderPage({super.key, required this.bookKey, this.embedded = false, this.onClose});

  final String bookKey;

  /// Zwei-Dateien-Ansicht: kein Zurückpfeil, stattdessen [onClose].
  final bool embedded;
  final VoidCallback? onClose;

  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage> with SingleTickerProviderStateMixin {
  final _mirror = ScreenMirror();

  final lib = PdfLibrary.instance;
  PdfBook? _book;
  PdfOpened? _opened;
  Object? _error;
  var _page = 0;
  var _vertical = false;
  // Doppelseitenansicht (Buchansicht, nur Querformat, ohne Anmerkungen).
  var _spread = false;
  int? _holdSlot; // Doppelblatt: linke Seite bleibt beim Umblättern kurz stehen
  int _rightOf(int st) => st == 0 ? 0 : st + 1;
  bool get _isSpread => _spread && !_vertical && !_annot && _box.width > _box.height * 1.1;
  int _slotStart(int p) => p <= 0 ? 0 : (p.isOdd ? p : p - 1);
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

  // Phase 2: Anmerkungen
  var _annot = false;
  var _tool = _AnnotTool.pen;
  var _penColor = 1;
  var _markerColor = 0;
  var _penWidth = 0.0022; // Anteil der Seitenbreite
  var _markerWidth = 0.022;
  var _eraserR = 14.0; // Bildpunkte
  final _strokes = <_Stroke>[];
  _Stroke? _cur;
  // Bereits gespeicherte Feder-Striche je Seite (zum Radieren), zu entfernende Objekte,
  // und Bereiche, in denen das Original ohne Anmerkungen gezeigt wird.
  final _stored = <int, List<PdfStoredStroke>>{};
  final _loadingStored = <int>{};
  final _removed = <int, Set<int>>{};
  final _patch = <int, List<Rect>>{};
  final _patchImages = <int, ui.Image>{};
  final _undo = <_Snap>[];
  bool get _dirty => _strokes.isNotEmpty || _removed.values.any((e) => e.isNotEmpty) || _formVals.isNotEmpty;
  var _drawing = false;
  var _saving = false;
  var _canWrite = false;
  var _expSize = -1;
  var _expMod = -1;
  var _forcePop = false;

  // Formularfelder (AcroForm): geladene Felder und noch nicht gespeicherte Eingaben.
  // Schlüssel: Widget-Objekt (Text, Ankreuzfeld, Auswahl) bzw. Feldobjekt (Auswahlknopf-Gruppe).
  List<PdfBookmark>? _bookmarks;
  List<PdfFormField>? _fields;
  final _formVals = <int, String>{};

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
      final rec = await PdfAnnotSaver.recover();
      if (rec != null && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(rec)));
      }
      final b = lib.byKey(widget.bookKey);
      if (b == null) throw StateError('Datei nicht in der Bibliothek gefunden.');
      try {
        final st = await PdfLabNative.stat(b.uri);
        _expSize = st.size;
        _expMod = st.modified;
        _canWrite = st.canWrite;
      } on Object {
        _canWrite = false;
      }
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
      _fields = null;
      _bookmarks = null;
      _armPrefetch();
      if (_canWrite) unawaited(_loadForm(b));
      unawaited(_loadBookmarks(b));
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

  Future<void> _loadForm(PdfBook b) async {
    try {
      final f = await PdfAnnotSaver.loadForm(b);
      if (mounted) setState(() => _fields = f);
    } on Object catch (e) {
      PdfPerfLog.add('Formularfelder lesen fehlgeschlagen: $e');
      if (mounted) setState(() => _fields = const []);
    }
  }

  Future<void> _loadBookmarks(PdfBook b) async {
    try {
      final m = await PdfAnnotSaver.loadBookmarks(b);
      if (mounted) setState(() => _bookmarks = m);
    } on Object catch (e) {
      PdfPerfLog.add('Lesezeichen lesen fehlgeschlagen: $e');
      if (mounted) setState(() => _bookmarks = const []);
    }
  }

  bool get _hasMark => _bookmarks?.any((m) => m.page == _page) ?? false;

  Future<String?> _askTitle(String title, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Titel')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _toggleBookmark() async {
    if (_dirty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Änderungen speichern oder verwerfen.')));
      return;
    }
    final here = [for (final m in _bookmarks ?? const <PdfBookmark>[]) if (m.page == _page) m];
    if (here.isNotEmpty) {
      await _commit(bookmarkOps: [for (final m in here) PdfBookmarkOp.remove(m.objNum)], message: 'Lesezeichen entfernt.');
      return;
    }
    final t = await _askTitle('Lesezeichen setzen', 'Seite ${_page + 1}');
    if (t == null || t.isEmpty || !mounted) return;
    await _commit(bookmarkOps: [PdfBookmarkOp.add(t, _page)], message: 'Lesezeichen gesetzt.');
  }

  Future<void> _openBookmarks() async {
    final marks = _bookmarks ?? const <PdfBookmark>[];
    final act = await showModalBottomSheet<(String, PdfBookmark)>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (c, sc) => marks.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Keine Lesezeichen in diesem PDF.')))
            : ListView.builder(
                controller: sc,
                itemCount: marks.length,
                itemBuilder: (c, i) {
                  final m = marks[i];
                  return ListTile(
                    contentPadding: EdgeInsets.only(left: 16 + 20.0 * m.depth, right: 4),
                    leading: Icon(m.page == _page ? Icons.bookmark : Icons.bookmark_border),
                    title: Text(m.title.isEmpty ? '(ohne Titel)' : m.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(m.page >= 0 ? 'Seite ${m.page + 1}' : 'Ziel unbekannt'),
                    onTap: m.page >= 0 ? () => Navigator.pop(ctx, ('jump', m)) : null,
                    trailing: _canWrite
                        ? PopupMenuButton<String>(
                            onSelected: (v) => Navigator.pop(ctx, (v, m)),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'rename', child: Text('Umbenennen')),
                              PopupMenuItem(value: 'delete', child: Text('Löschen')),
                            ],
                          )
                        : null,
                  );
                },
              ),
      ),
    );
    if (act == null || !mounted) return;
    final (what, m) = act;
    if (what == 'jump') {
      _jump(m.page);
    } else if (what == 'rename') {
      if (_dirty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Änderungen speichern oder verwerfen.')));
        return;
      }
      final t = await _askTitle('Lesezeichen umbenennen', m.title);
      if (t == null || t.isEmpty || !mounted) return;
      await _commit(bookmarkOps: [PdfBookmarkOp.rename(m.objNum, t)], message: 'Lesezeichen umbenannt.');
    } else if (what == 'delete') {
      if (_dirty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Änderungen speichern oder verwerfen.')));
        return;
      }
      final ok = await showDialog<bool>(useRootNavigator: false, 
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Lesezeichen löschen?'),
          content: Text(m.title),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
          ],
        ),
      );
      if (ok == true && mounted) await _commit(bookmarkOps: [PdfBookmarkOp.remove(m.objNum)], message: 'Lesezeichen gelöscht.');
    }
  }

  List<PdfFormChange> _formChanges() {
    final fs = _fields ?? const <PdfFormField>[];
    final out = <PdfFormChange>[];
    final seenGroups = <int>{};
    for (final f in fs) {
      if (f.kind == 'radio') {
        final v = _formVals[f.fieldObj];
        if (v == null || !seenGroups.add(f.fieldObj)) continue;
        out.add(PdfFormChange(f.widgetObj, f.fieldObj, 'radio', on: true, onState: v));
        continue;
      }
      final v = _formVals[f.widgetObj];
      if (v == null) continue;
      if (f.kind == 'check') {
        out.add(PdfFormChange(f.widgetObj, f.fieldObj, 'check', on: v == 'on', onState: f.onState));
      } else {
        out.add(PdfFormChange(f.widgetObj, f.fieldObj, f.kind, text: v));
      }
    }
    return out;
  }

  @override
  void dispose() {
    _mirror.dispose();
    final b = _book;
    if (b != null) lib.markOpened(b, _page, total: _opened?.document.pages.length);
    _anim.dispose();
    _tc.dispose();
    _prefetchTimer?.cancel();
    _dropOverlays();
    for (final i in _imgs.values) {
      i.dispose();
    }
    _imgs.clear();
    for (final i in _patchImages.values) {
      i.dispose();
    }
    _sc.dispose();
    _opened?.dispose();
    PdfCoverCache.instance.resume();
    super.dispose();
  }

  void _pushUndo() {
    _undo.add(
      _Snap(
        List<_Stroke>.of(_strokes),
        {for (final e in _removed.entries) e.key: Set<int>.of(e.value)},
        {for (final e in _patch.entries) e.key: List<Rect>.of(e.value)},
        {for (final e in _stored.entries) e.key: List<PdfStoredStroke>.of(e.value)},
      ),
    );
    if (_undo.length > 60) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final sn = _undo.removeLast();
    setState(() {
      _strokes
        ..clear()
        ..addAll(sn.strokes);
      _removed
        ..clear()
        ..addAll(sn.removed);
      _patch
        ..clear()
        ..addAll(sn.patch);
      _stored
        ..clear()
        ..addAll(sn.stored);
    });
  }

  void _resetEdits() {
    _formVals.clear();
    _strokes.clear();
    _removed.clear();
    _patch.clear();
    _stored.clear();
    _loadingStored.clear();
    _undo.clear();
    for (final i in _patchImages.values) {
      i.dispose();
    }
    _patchImages.clear();
  }

  /// Lädt die bereits gespeicherten Feder-Striche der aktuellen Seite (für den Radierer).
  void _ensureStored() {
    final b = _book;
    final pg = _page;
    if (b == null || !_annot || _stored.containsKey(pg) || _loadingStored.contains(pg)) return;
    _loadingStored.add(pg);
    PdfAnnotSaver.loadStrokes(b, pg)
        .then((r) {
          if (mounted) setState(() => _stored[pg] = r.$1);
        })
        .catchError((Object e) {
          PdfPerfLog.add('Gespeicherte Striche lesen fehlgeschlagen (Seite ${pg + 1}): $e');
          if (mounted) setState(() => _stored[pg] = []);
        })
        .whenComplete(() => _loadingStored.remove(pg));
  }

  /// Original ohne Anmerkungen rendern: darüber werden umgewandelte Striche neu gezeichnet.
  Future<void> _ensurePatchImage(int pg) async {
    final o = _opened;
    if (o == null || _patchImages.containsKey(pg) || _box.isEmpty) return;
    final page = o.document.pages[pg];
    final scale = math.min(_box.width / page.width, _box.height / page.height);
    final dpr = math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    final pw = (page.width * scale * dpr).round().clamp(50, 2400);
    final ph = (page.height * scale * dpr).round().clamp(50, 3400);
    final img = await page.render(
      width: pw,
      height: ph,
      fullWidth: pw.toDouble(),
      fullHeight: ph.toDouble(),
      annotationRenderingMode: PdfAnnotationRenderingMode.none,
    );
    if (img == null) return;
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(img.pixels, img.width, img.height, ui.PixelFormat.bgra8888, c.complete);
    final out = await c.future;
    img.dispose();
    if (!mounted || !identical(_opened, o)) {
      out.dispose();
      return;
    }
    setState(() => _patchImages[pg] = out);
  }

  static bool _isPen(PointerDeviceKind k) =>
      k == PointerDeviceKind.stylus || k == PointerDeviceKind.invertedStylus || k == PointerDeviceKind.mouse;

  static const _penColors = [Color(0xFF111111), Color(0xFF1E4FCC), Color(0xFFCC1A1A), Color(0xFF1B8A3A)];
  static const _markerColors = [Color(0xFFFFEB3B), Color(0xFF8BE36B), Color(0xFFFF8FC8), Color(0xFFFFAB40)];

  Widget _formBar() {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              const Icon(Icons.edit_note),
              const SizedBox(width: 8),
              Expanded(child: Text('Formular geändert (${_formVals.length})')),
              TextButton(onPressed: _saving ? null : () => setState(_formVals.clear), child: const Text('Verwerfen')),
              const SizedBox(width: 8),
              FilledButton(onPressed: _saving ? null : _saveAnnotations, child: Text(_saving ? 'Speichert …' : 'Speichern')),
            ],
          ),
        ),
      ),
    );
  }

  /// Eingabeelemente über den Formularfeldern der aktuellen Seite.
  Widget _formLayer(PdfPage pg) {
    final fs = _fields;
    if (fs == null || fs.isEmpty) return const SizedBox.shrink();
    final mine = [for (final f in fs) if (f.page == _page) f];
    if (mine.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (c, b) {
        final size = b.biggest;
        final scale = size.width / pg.width;
        String? radioSel(int fieldObj) {
          if (_formVals.containsKey(fieldObj)) return _formVals[fieldObj];
          for (final f in fs) {
            if (f.kind == 'radio' && f.fieldObj == fieldObj && f.isOn) return f.onState;
          }
          return null;
        }

        void put(int key, String v, String original) {
          setState(() {
            if (v == original) {
              _formVals.remove(key);
            } else {
              _formVals[key] = v;
            }
          });
        }

        return Stack(
          children: [
            for (final f in mine)
              Positioned(
                left: f.l * size.width,
                top: f.t * size.height,
                width: f.w * size.width,
                height: f.h * size.height,
                child: switch (f.kind) {
                  'text' => PdfFormTextInput(
                    key: ValueKey('ff-${f.widgetObj}'),
                    field: f,
                    value: _formVals[f.widgetObj] ?? f.value,
                    scale: scale,
                    onChanged: (v) => put(f.widgetObj, v, f.value),
                  ),
                  'check' => PdfFormToggle(
                    field: f,
                    on: (_formVals[f.widgetObj] ?? (f.isOn ? 'on' : 'off')) == 'on',
                    onTap: () => put(f.widgetObj, (_formVals[f.widgetObj] ?? (f.isOn ? 'on' : 'off')) == 'on' ? 'off' : 'on', f.isOn ? 'on' : 'off'),
                  ),
                  'radio' => PdfFormToggle(
                    field: f,
                    on: radioSel(f.fieldObj) == f.onState,
                    onTap: () {
                      final orig = fs.where((x) => x.kind == 'radio' && x.fieldObj == f.fieldObj && x.isOn).map((x) => x.onState).firstOrNull;
                      put(f.fieldObj, f.onState, orig ?? '');
                    },
                  ),
                  _ => PdfFormChoice(
                    field: f,
                    value: _formVals[f.widgetObj] ?? f.value,
                    scale: scale,
                    onPick: (v) => put(f.widgetObj, v, f.value),
                  ),
                },
              ),
          ],
        );
      },
    );
  }

  Widget _strokeLayer() {
    return LayoutBuilder(
      builder: (c, b) {
        final size = b.biggest;
        Offset norm(Offset l) => Offset((l.dx / size.width).clamp(0.0, 1.0), (l.dy / size.height).clamp(0.0, 1.0));
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            if (!_annot || _saving || !_isPen(e.kind)) return;
            _pushUndo();
            if (_tool == _AnnotTool.eraser || e.kind == PointerDeviceKind.invertedStylus) {
              _erase(norm(e.localPosition), size);
              setState(() => _drawing = true);
              return;
            }
            final marker = _tool == _AnnotTool.marker;
            final col = marker ? _markerColors[_markerColor] : _penColors[_penColor];
            setState(() {
              _drawing = true;
              _cur = _Stroke(_page, [norm(e.localPosition)], col, marker ? _markerWidth : _penWidth, marker ? 0.4 : 1.0);
            });
          },
          onPointerMove: (e) {
            if (!_annot || !_drawing) return;
            if (_tool == _AnnotTool.eraser || e.kind == PointerDeviceKind.invertedStylus) {
              _erase(norm(e.localPosition), size);
              return;
            }
            final cur = _cur;
            if (cur == null) return;
            final q = norm(e.localPosition);
            if ((q - cur.pts.last).distance < 0.0007) return;
            setState(() => cur.pts.add(q));
          },
          onPointerUp: (e) {
            if (!_drawing) return;
            setState(() {
              final cur = _cur;
              if (cur != null) _strokes.add(cur);
              _cur = null;
              _drawing = false;
            });
          },
          onPointerCancel: (e) {
            if (!_drawing) return;
            setState(() {
              _cur = null;
              _drawing = false;
            });
          },
          child: CustomPaint(
            size: size,
            painter: _StrokePainter(
              [
                for (final st in _strokes)
                  if (st.page == _page) st,
                if (_cur != null && _cur!.page == _page) _cur!,
              ],
              _patchImages[_page],
              _patch[_page] ?? const [],
            ),
          ),
        );
      },
    );
  }

  /// Radiert in der Nähe von [q] (0..1): gespeicherte Striche werden dabei erst in
  /// bearbeitbare umgewandelt; Striche werden an der Radierstelle geteilt.
  void _erase(Offset q, Size size) {
    final r = _eraserR / size.width;
    bool near(double x, double y) {
      final dx = x - q.dx;
      final dy = (y - q.dy) * size.height / size.width;
      return dx * dx + dy * dy < r * r;
    }

    List<Offset> dense(List<Offset> pts) {
      final out = <Offset>[];
      for (var i = 0; i < pts.length; i++) {
        if (i > 0) {
          final a = pts[i - 1], b = pts[i];
          final n = ((b - a).distance / 0.0015).floor();
          for (var k = 1; k <= n; k++) {
            out.add(Offset.lerp(a, b, k / (n + 1))!);
          }
        }
        out.add(pts[i]);
      }
      return out;
    }

    var changed = false;
    final st = _stored[_page];
    if (st != null) {
      for (final s in List<PdfStoredStroke>.of(st)) {
        final pts = dense([for (final p in s.points) Offset(p.$1, p.$2)]);
        if (!pts.any((p) => near(p.dx, p.dy))) continue;
        changed = true;
        st.remove(s);
        (_removed[_page] ??= <int>{}).add(s.objNum);
        var l = pts.first.dx, t = pts.first.dy, rr = l, bb = t;
        for (final p in pts) {
          l = math.min(l, p.dx);
          rr = math.max(rr, p.dx);
          t = math.min(t, p.dy);
          bb = math.max(bb, p.dy);
        }
        final pad = s.width;
        (_patch[_page] ??= []).add(Rect.fromLTRB(l - pad, t - pad * 1.5, rr + pad, bb + pad * 1.5));
        _strokes.add(
          _Stroke(
            _page,
            pts,
            Color.from(alpha: 1, red: s.rgb[0], green: s.rgb[1], blue: s.rgb[2]),
            s.width,
            s.alpha,
          ),
        );
        _ensurePatchImage(_page);
      }
    }
    final out = <_Stroke>[];
    for (final s in _strokes) {
      if (s.page != _page) {
        out.add(s);
        continue;
      }
      final pts = dense(s.pts);
      if (!pts.any((p) => near(p.dx, p.dy))) {
        out.add(s);
        continue;
      }
      changed = true;
      var run = <Offset>[];
      for (final p in pts) {
        if (near(p.dx, p.dy)) {
          if (run.length >= 2) out.add(_Stroke(s.page, run, s.color, s.width, s.alpha));
          run = <Offset>[];
        } else {
          run.add(p);
        }
      }
      if (run.length >= 2) out.add(_Stroke(s.page, run, s.color, s.width, s.alpha));
    }
    if (changed) {
      setState(() {
        _strokes
          ..clear()
          ..addAll(out);
      });
    }
  }

  Widget _annotBar() {
    final cs = Theme.of(context).colorScheme;
    final colors = _tool == _AnnotTool.marker ? _markerColors : _penColors;
    final sel = _tool == _AnnotTool.marker ? _markerColor : _penColor;
    Widget toolBtn(_AnnotTool t, IconData icon, String tip) => IconButton.filledTonal(
      tooltip: tip,
      isSelected: _tool == t,
      icon: Icon(icon),
      onPressed: () => setState(() => _tool = t),
    );
    return Material(
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 2,
            children: [
              toolBtn(_AnnotTool.pen, Icons.create, 'Stift'),
              toolBtn(_AnnotTool.marker, Icons.border_color, 'Textmarker'),
              toolBtn(_AnnotTool.eraser, Icons.cleaning_services, 'Radierer (nur ungespeichert)'),
              if (_tool != _AnnotTool.eraser)
                for (var i = 0; i < colors.length; i++)
                  GestureDetector(
                    onTap: () => setState(() {
                      if (_tool == _AnnotTool.marker) {
                        _markerColor = i;
                      } else {
                        _penColor = i;
                      }
                    }),
                    child: Container(
                      width: 30,
                      height: 30,
                      margin: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: colors[i],
                        shape: BoxShape.circle,
                        border: Border.all(color: i == sel ? cs.primary : cs.outlineVariant, width: i == sel ? 3 : 1),
                      ),
                    ),
                  ),
              SizedBox(
                width: 170,
                child: Row(
                  children: [
                    Icon(_tool == _AnnotTool.eraser ? Icons.circle_outlined : Icons.line_weight, size: 18),
                    Expanded(
                      child: Slider(
                        value: _tool == _AnnotTool.eraser
                            ? _eraserR
                            : _tool == _AnnotTool.marker
                            ? _markerWidth
                            : _penWidth,
                        min: _tool == _AnnotTool.eraser ? 6 : (_tool == _AnnotTool.marker ? 0.010 : 0.0008),
                        max: _tool == _AnnotTool.eraser ? 60 : (_tool == _AnnotTool.marker ? 0.060 : 0.012),
                        onChanged: (v) => setState(() {
                          if (_tool == _AnnotTool.eraser) {
                            _eraserR = v;
                          } else if (_tool == _AnnotTool.marker) {
                            _markerWidth = v;
                          } else {
                            _penWidth = v;
                          }
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Rückgängig',
                icon: const Icon(Icons.undo),
                onPressed: _undo.isEmpty ? null : _undoLast,
              ),
              _saving
                  ? const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                  : FilledButton.icon(
                      onPressed: _dirty ? _saveAnnotations : null,
                      icon: const Icon(Icons.save),
                      label: Text('Speichern (${_strokes.length + _removed.values.fold<int>(0, (a, b) => a + b.length)})'),
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _saveAnnotations() => _commit();

  /// Schreibt neue Striche, entfernte Striche und Drehungen sicher ins PDF und lädt es neu.
  Future<bool> _commit({Map<int, int>? rotate, List<PdfBookmarkOp>? bookmarkOps, String? message}) async {
    final b = _book;
    final hasMarks = bookmarkOps != null && bookmarkOps.isNotEmpty;
    if (b == null || _saving || (!_dirty && !hasMarks && (rotate == null || rotate.isEmpty))) return false;
    setState(() => _saving = true);
    try {
      final specs = [
        for (final st in _strokes)
          PdfAnnotSpec.stroke(
            page: st.page,
            points: [for (final q in st.pts) (q.dx, q.dy)],
            rgb: [st.color.r, st.color.g, st.color.b],
            width: st.width,
            alpha: st.alpha,
          ),
      ];
      PdfSaveResult? res;
      if (_formVals.isNotEmpty) {
        res = await PdfAnnotSaver.saveForm(b, _expSize, _expMod, _formChanges());
        _expSize = res.size;
        _expMod = res.modified;
        _formVals.clear();
      }
      final hasEdits = specs.isNotEmpty || _removed.values.any((e) => e.isNotEmpty) || (rotate != null && rotate.isNotEmpty);
      if (hasEdits) res = await PdfAnnotSaver.save(b, _expSize, _expMod, specs, remove: _removed, rotate: rotate);
      if (hasMarks) {
        res = await PdfAnnotSaver.saveBookmarks(b, _expSize, _expMod, bookmarkOps);
        _expSize = res.size;
        _expMod = res.modified;
      }
      final nb = await lib.updateBookMeta(b, res!.size, res.modified);
      lib.markOpened(nb, _page, total: _opened?.document.pages.length);
      final old = _opened;
      setState(() {
        _resetEdits();
        _opened = null;
        _book = nb;
      });
      await old?.dispose();
      if (!mounted) return true;
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message ?? (rotate != null && rotate.isNotEmpty ? 'Seite gedreht und gespeichert.' : 'Änderungen im PDF gespeichert.'))),
        );
      }
      return true;
    } on PdfSaveException catch (e) {
      if (mounted) {
        await showDialog<void>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Speichern nicht möglich'),
            content: Text(e.message),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openOverview() async {
    final o = _opened;
    final b = _book;
    if (o == null || b == null || _saving) return;
    if (_dirty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Anmerkungen speichern oder verwerfen.')));
      return;
    }
    final r = await Navigator.of(context).push<PdfPagesResult>(
      MaterialPageRoute(builder: (_) => PdfPagesPage(opened: o, book: b, current: _page, canWrite: _canWrite)),
    );
    if (!mounted || r == null) return;
    if (r.reload) {
      final old = _opened;
      setState(() => _opened = null);
      await old?.dispose();
      if (mounted) await _load();
      if (mounted && r.page != null) _jump(r.page!);
    } else if (r.page != null) {
      _jump(r.page!);
    } else if (r.rotate != null) {
      await _commit(rotate: r.rotate);
    } else if (r.rewrite != null) {
      await _rewriteFile(r.rewrite!);
    }
  }

  Future<void> _rewriteFile(Uint8List bytes) async {
    final b = _book;
    if (b == null || _saving) return;
    setState(() => _saving = true);
    String? error;
    PdfBook? nb;
    try {
      final res = await PdfAnnotSaver.rewrite(b, _expSize, _expMod, bytes);
      nb = await lib.updateBookMeta(b, res.size, res.modified);
    } on PdfSaveException catch (e) {
      error = e.message;
    } on Object catch (e) {
      error = '$e';
    }
    final old = _opened;
    setState(() {
      _resetEdits();
      _opened = null;
      if (nb != null) _book = nb;
    });
    await old?.dispose();
    if (!mounted) return;
    setState(() => _saving = false);
    await _load();
    if (!mounted) return;
    if (error != null) {
      await showDialog<void>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Neu schreiben nicht möglich'),
          content: Text('$error\n\nDas Original ist unverändert.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF neu geschrieben. Sicherungskopie des Originals liegt 14 Tage im App-Ordner.')));
    }
  }

  /// Aktuelle Seite um [delta] Grad drehen (90 oder -90); offene Änderungen werden mitgespeichert.
  Future<void> _rotateCurrent(int delta) async {
    final o = _opened;
    if (o == null || _saving) return;
    final cur = o.document.pages[_page].rotation.index * 90;
    final target = ((cur + delta) % 360 + 360) % 360;
    await _commit(rotate: {_page: target});
  }

  Future<void> _askLeave() async {
    final r = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ungespeicherte Anmerkungen'),
        content: const Text('Es gibt Änderungen, die noch nicht im PDF gespeichert sind.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'cancel'), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(c, 'discard'), child: const Text('Verwerfen')),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Speichern')),
        ],
      ),
    );
    if (!mounted || r == null || r == 'cancel') return;
    if (r == 'save') {
      if (!await _saveAnnotations()) return;
    } else {
      _resetEdits();
    }
    if (!mounted) return;
    setState(() => _forcePop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  void _jump(int p) {
    final n = _opened!.document.pages.length;
    final t = p.clamp(0, n - 1);
    _dropOverlays();
    setState(() => _page = t);
    if (_vertical) {
      if (_sc.hasClients) _sc.jumpTo(t * _vHeight);
    } else {
      _tc.value = Matrix4.identity();
      _armPrefetch();
    }
  }

  // ---------------------------------------------------------------- Umblättern
  // Wie bei den Notizen: Die Nachbarseiten werden nach kurzer Ruhe vorab als Bild
  // gerendert. Beim Umblättern steht der Effekt dann sofort bereit, und unter dem
  // Blatt liegt die fertige Zielseite (keine leere Seite, kein Aufblitzen).
  final _imgs = <String, ui.Image>{};
  final _inflight = <String, Future<void>>{};
  var _imgSig = '';
  Timer? _prefetchTimer;
  var _prefetchGen = 0;
  Timer? _holdTimer;
  ui.Image? _under;
  var _underRect = Rect.zero;
  ui.Image? _bkFront, _bkBack, _bkBase;
  var _bkBaseRight = true;
  var _bkRect = Rect.zero;
  var _pending = 0;

  double get _dpr => math.min(MediaQuery.devicePixelRatioOf(context), 2.0);

  int _refIdx() {
    final n = _opened?.document.pages.length ?? 1;
    final st = _slotStart(_page);
    return (st == 0 ? 0 : st).clamp(0, n - 1);
  }

  Size _fitSize(PdfPage pg, bool spread) {
    final bw = spread ? _box.width / 2 : _box.width;
    final sc = math.min(bw / pg.width, _box.height / pg.height);
    return Size(pg.width * sc, pg.height * sc);
  }

  String _sig(bool spread) => '${_box.width.round()}x${_box.height.round()}${spread ? 's' : 'p'}';

  Future<void> _ensureImg(int idx, bool spread) {
    final o = _opened;
    if (o == null || _box.isEmpty || idx < 0 || idx >= o.document.pages.length) return Future.value();
    final sig = _sig(spread);
    if (sig != _imgSig) {
      for (final i in _imgs.values) {
        i.dispose();
      }
      _imgs.clear();
      _imgSig = sig;
    }
    if (_imgs.containsKey('$idx')) return Future.value();
    return _inflight['$sig|$idx'] ??= _renderImg(o, idx, spread, sig).whenComplete(() {
      _inflight.remove('$sig|$idx');
    });
  }

  Future<void> _renderImg(PdfOpened o, int idx, bool spread, String sig) async {
    try {
      final ref = o.document.pages[spread ? _refIdx() : idx];
      final sz = _fitSize(ref, spread);
      final dpr = _dpr;
      final pw = (sz.width * dpr).round().clamp(50, 2400);
      final ph = (sz.height * dpr).round().clamp(50, 3400);
      final img = await o.document.pages[idx].render(width: pw, height: ph, fullWidth: pw.toDouble(), fullHeight: ph.toDouble());
      if (img == null) return;
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(img.pixels, img.width, img.height, ui.PixelFormat.bgra8888, c.complete);
      final im = await c.future;
      img.dispose();
      if (!mounted || sig != _imgSig || !identical(o, _opened)) {
        im.dispose();
        return;
      }
      _imgs.remove('$idx')?.dispose();
      _imgs['$idx'] = im;
      while (_imgs.length > 8) {
        final far = _imgs.keys.reduce((a, b) => (int.parse(a) - _page).abs() >= (int.parse(b) - _page).abs() ? a : b);
        _imgs.remove(far)?.dispose();
      }
    } on Object {
      // Vorab-Bild ist nur Zugabe.
    }
  }

  /// Kopie des Seitenbilds (der Aufrufer gibt sie frei) oder null. Wartet höchstens
  /// [ms] Millisekunden; das Blättern darf nie auf ein Bild warten müssen.
  Future<ui.Image?> _cloneImg(int idx, bool spread, {int ms = 450}) async {
    if (!_imgs.containsKey('$idx')) {
      try {
        await _ensureImg(idx, spread).timeout(Duration(milliseconds: ms));
      } on Object {
        // zu langsam: ohne Bild weiter
      }
    }
    return _imgs['$idx']?.clone();
  }

  final _shownKey = GlobalKey();

  /// Bild der gerade angezeigten Seite (sofort, ohne neu zu rendern).
  Future<ui.Image?> _captureShown() async {
    try {
      final obj = _shownKey.currentContext?.findRenderObject();
      if (obj is! RenderRepaintBoundary) return null;
      return await obj.toImage(pixelRatio: _dpr);
    } on Object {
      return null;
    }
  }

  /// Leeres weißes Blatt (z. B. links neben Seite 1) in Seitengröße.
  Future<ui.Image> _blankImg(bool spread) async {
    final o = _opened!;
    final sz = _fitSize(o.document.pages[spread ? _refIdx() : 0], spread);
    final dpr = _dpr;
    final w = (sz.width * dpr).round().clamp(50, 2400);
    final h = (sz.height * dpr).round().clamp(50, 3400);
    final rec = ui.PictureRecorder();
    Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
    return rec.endRecording().toImage(w, h);
  }

  void _armPrefetch() {
    _prefetchTimer?.cancel();
    final gen = ++_prefetchGen;
    _prefetchTimer = Timer(const Duration(milliseconds: 250), () async {
      final o = _opened;
      if (!mounted || o == null || _vertical || _box.isEmpty) return;
      final n = o.document.pages.length;
      final spread = _isSpread;
      final want = <int>[];
      if (spread) {
        final st = _slotStart(_page);
        final next = st == 0 ? 1 : st + 2;
        final prev = st <= 1 ? 0 : st - 2;
        for (final s in [next, prev, st]) {
          if (s != 0) want.add(s);
          want.add(s == 0 ? 0 : s + 1);
        }
      } else {
        want.addAll([_page + 1, _page - 1, _page]);
      }
      for (final i in want) {
        if (gen != _prefetchGen || !mounted) return;
        if (i >= 0 && i < n) await _ensureImg(i, spread);
      }
    });
  }

  /// Zielseite noch kurz als Bild stehen lassen, bis die echte Ansicht fertig ist.
  void _holdOverlays() {
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 450), () {
      _under?.dispose();
      _under = null;
      _bkFront?.dispose();
      _bkBack?.dispose();
      _bkBase?.dispose();
      _bkFront = _bkBack = _bkBase = null;
      if (mounted) setState(() {});
    });
  }

  void _dropOverlays() {
    _holdTimer?.cancel();
    _under?.dispose();
    _under = null;
    _bkFront?.dispose();
    _bkBack?.dispose();
    _bkBase?.dispose();
    _bkFront = _bkBack = _bkBase = null;
    _curlImage?.dispose();
    _curlImage = null;
    _holdSlot = null;
  }

  /// Blättert um [delta] Seiten (Doppelblatt: um ein Blatt) mit Umblätter-Effekt.
  Future<void> _turn(int delta) async {
    final o = _opened;
    if (o == null || _vertical) return;
    if (_curlBusy) {
      // Schnelles Tippen: nicht verschlucken, sondern (höchstens 3) vormerken.
      if ((_pending + delta).abs() <= 3) _pending += delta;
      return;
    }
    final n = o.document.pages.length;
    final spread = _isSpread;
    final int to;
    if (spread) {
      final st0 = _slotStart(_page);
      final t = delta > 0 ? (st0 == 0 ? 1 : st0 + 2) : (st0 <= 1 ? 0 : st0 - 2);
      to = t.clamp(0, n - 1);
      if (to == st0) return;
    } else {
      to = (_page + delta).clamp(0, n - 1);
      if (to == _page) return;
    }
    _curlBusy = true;
    _dropOverlays();
    final from = spread ? _slotStart(_page) : _page;
    final forward = to > from;
    if (lib.flipSound) {
      try {
        _soundChannel.invokeMethod<void>('pageFlip').catchError((_) {});
      } on Object {
        // Geräusch ist nur Zugabe.
      }
    }
    try {
      final ok = await (spread ? _turnSpread(o, from, to, forward) : _turnSingle(o, from, to, forward)).timeout(const Duration(seconds: 4));
      if (!ok) PdfPerfLog.add('Umblättern ohne Effekt (${spread ? 'Doppelblatt' : 'Einzelseite'} $from→$to): Seitenbild nicht rechtzeitig fertig');
      if (!ok && mounted) setState(() => _page = to);
    } on Object catch (e) {
      // Unvorhergesehen (z. B. Seite nicht renderbar): ohne Effekt weiterblättern, nicht abstürzen.
      PdfPerfLog.add('Umblättern fehlgeschlagen ($from→$to): $e');
      _anim.stop();
      _dropOverlays();
      if (mounted) setState(() => _page = to);
    } finally {
      _curlBusy = false;
    }
    _armPrefetch();
    if (mounted && _pending != 0) {
      final d = _pending > 0 ? 1 : -1;
      _pending -= d;
      unawaited(_turn(d));
    }
  }

  Future<bool> _turnSingle(PdfOpened o, int from, int to, bool forward) async {
    final turning = forward ? from : to;
    // Vorwärts klappt die gerade sichtbare Seite weg: ihr Bild gibt es sofort.
    final curl = forward ? (await _captureShown() ?? await _cloneImg(turning, false)) : await _cloneImg(turning, false);
    final under = await _cloneImg(forward ? to : from, false, ms: 250);
    if (!mounted || curl == null) {
      curl?.dispose();
      under?.dispose();
      return false;
    }
    final sz = _fitSize(o.document.pages[turning], false);
    final rect = Rect.fromLTWH((_box.width - sz.width) / 2, (_box.height - sz.height) / 2, sz.width, sz.height);
    _tc.value = Matrix4.identity();
    _anim.value = 0;
    setState(() {
      _curlImage = curl;
      _curlRect = rect;
      _curlForward = forward;
      _under = under;
      _underRect = rect;
      if (forward) _page = to; // darunter liegt schon die neue Seite
    });
    try {
      await _anim.forward(from: 0).orCancel;
    } on TickerCanceled {
      return true; // Seite wurde verlassen.
    }
    if (!mounted) return true;
    // Rückwärts: erst jetzt die Zielseite als Bild unterlegen.
    var fin = under;
    if (!forward) {
      fin = await _cloneImg(to, false);
      under?.dispose();
    }
    setState(() {
      _page = to;
      _under = fin;
      _curlImage?.dispose();
      _curlImage = null;
    });
    _holdOverlays();
    return true;
  }

  Future<bool> _turnSpread(PdfOpened o, int from, int to, bool forward) async {
    final n = o.document.pages.length;
    final low = forward ? from : to;
    final high = forward ? to : from;
    int? rightOf(int s) {
      final i = s == 0 ? 0 : s + 1;
      return i < n ? i : null;
    }

    int? leftOf(int s) => s == 0 ? null : s;
    final fi = rightOf(low);
    final bi = leftOf(high);
    final si = forward ? rightOf(high) : leftOf(low);
    Future<ui.Image?> img(int? i) async => i == null ? await _blankImg(true) : await _cloneImg(i, true);
    final front = await img(fi);
    final back = await img(bi);
    final base = await img(si);
    if (front == null || back == null || base == null) {
      front?.dispose();
      back?.dispose();
      base?.dispose();
      return false;
    }
    if (!mounted) {
      front.dispose();
      back.dispose();
      base.dispose();
      return true;
    }
    final sz = _fitSize(o.document.pages[_refIdx()], true);
    final mid = _box.width / 2;
    _tc.value = Matrix4.identity();
    _anim.value = 0;
    setState(() {
      _bkFront = front;
      _bkBack = back;
      _bkBase = base;
      _bkBaseRight = forward;
      _curlForward = forward;
      _bkRect = Rect.fromLTWH(mid - sz.width - 1, (_box.height - sz.height) / 2, sz.width * 2 + 2, sz.height);
      if (forward) {
        _holdSlot = from; // linke Seite bleibt stehen, bis das Blatt drüben liegt
        _page = to;
      }
    });
    try {
      await _anim.forward(from: 0).orCancel;
    } on TickerCanceled {
      return true;
    }
    if (!mounted) return true;
    setState(() {
      _page = to;
      _holdSlot = null;
    });
    _holdOverlays(); // Schlussbild bleibt kurz stehen
    return true;
  }

  double _vHeight = 800;

  /// Zwei Dateien nebeneinander: zweite Datei wählen und in die Teilansicht wechseln.
  /// Drucken, Teilen oder Mailen der gespeicherten PDF (mit Auswahl der Seiten; ungespeicherte Anmerkungen sind nicht dabei).
  Future<void> _printOrShare(String what) async {
    final b = _book;
    if (b == null) return;
    try {
      final bytes = await PdfLabNative.read(b.uri);
      if (!mounted) return;
      switch (what) {
        case 'print':
          await PdfPrint.printPdf(context, bytes, b.title, current: _page);
        case 'mail':
          await sendFileByMail(context, b.title, bytes);
        case 'library':
          await pdfToLibrary(context, b.title, bytes);
        default:
          await PdfPrint.sharePdf(context, bytes, b.title, current: _page);
      }
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fehlgeschlagen: $e')));
    }
  }

  Future<void> _openSplit() async {
    if (_dirty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Anmerkungen speichern oder verwerfen.')));
      return;
    }
    final other = await pickPdfBook(context, excludeKey: widget.bookKey);
    if (other == null || !mounted) return;
    final b = _book;
    if (b != null) lib.markOpened(b, _page, total: _opened?.document.pages.length);
    context.pushReplacement(RoutePaths.pdfSplitKeys(widget.bookKey, other));
  }

  @override
  Widget build(BuildContext context) {
    final o = _opened;
    final cs = Theme.of(context).colorScheme;
    return PopScope<Object?>(
      canPop: !_dirty || _forcePop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askLeave();
      },
      child: Scaffold(
      backgroundColor: cs.surfaceContainerLowest,
      appBar: _chrome
          ? AppBar(
              automaticallyImplyLeading: !widget.embedded,
              title: Text(_book?.title ?? 'PDF', maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [ScrollActions(children: [
                if (o != null) _mirror.button(),
                if (!widget.embedded && o != null && _book != null)
                  IconButton(
                    key: const Key('reader-pip'),
                    tooltip: 'Als schwebendes Fenster',
                    icon: const Icon(Icons.picture_in_picture_alt_outlined),
                    onPressed: () {
                      final b = _book!;
                      if (_dirty) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Anmerkungen speichern oder verwerfen.')));
                        return;
                      }
                      lib.markOpened(b, _page, total: o.document.pages.length);
                      if (PdfPip.showBook(b, page: _page)) {
                        Navigator.of(context).maybePop();
                      }
                    },
                  ),
                if (!widget.embedded && o != null)
                  IconButton(tooltip: 'Zweite Datei daneben öffnen', icon: const Icon(Icons.vertical_split), onPressed: _openSplit),
                if (widget.embedded && widget.onClose != null)
                  IconButton(tooltip: 'Diese Seite schließen', icon: const Icon(Icons.close), onPressed: widget.onClose),
                if (o != null && _book != null)
                  PopupMenuButton<String>(
                    key: const Key('reader-print-menu'),
                    tooltip: 'Teilen, Drucken, Mailen',
                    icon: const Icon(Icons.share_outlined),
                    onSelected: (c) => unawaited(_printOrShare(c)),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'library', child: ListTile(leading: Icon(Icons.local_library_outlined), title: Text('In Lesestube-Ordner kopieren …'))),
                      PopupMenuItem(value: 'print', child: ListTile(leading: Icon(Icons.print_outlined), title: Text('Drucken …'))),
                      PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.share_outlined), title: Text('Teilen …'))),
                      PopupMenuItem(value: 'mail', child: ListTile(leading: Icon(Icons.forward_to_inbox_outlined), title: Text('Per E-Mail senden …'))),
                    ],
                  ),
                if (o != null)
                  IconButton(
                    tooltip: lib.flipSound ? 'Blättergeräusch aus' : 'Blättergeräusch an',
                    icon: Icon(lib.flipSound ? Icons.volume_up : Icons.volume_off),
                    onPressed: () async {
                      await lib.setFlipSound(!lib.flipSound);
                      if (mounted) setState(() {});
                    },
                  ),
                if (o != null && _canWrite)
                  IconButton(
                    tooltip: _hasMark ? 'Lesezeichen dieser Seite entfernen' : 'Lesezeichen setzen',
                    icon: Icon(_hasMark ? Icons.bookmark : Icons.bookmark_add_outlined),
                    onPressed: _toggleBookmark,
                  ),
                if (o != null)
                  IconButton(tooltip: 'Lesezeichen', icon: const Icon(Icons.bookmarks_outlined), onPressed: _openBookmarks),
                if (o != null)
                  IconButton(
                    tooltip: 'Seitenübersicht',
                    icon: const Icon(Icons.grid_view),
                    onPressed: _openOverview,
                  ),
                if (o != null && !_vertical && !_annot)
                  IconButton(
                    tooltip: _spread ? 'Einzelseite' : 'Doppelseitenansicht (Querformat)',
                    icon: Icon(_spread ? Icons.crop_portrait : Icons.auto_stories),
                    onPressed: () {
                      final s = !_spread;
                      setState(() {
                        _spread = s;
                        _tc.value = Matrix4.identity();
                      });
                      _armPrefetch();
                      if (s && _box.width <= _box.height * 1.1) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                            content: Text('Doppelseiten erscheinen im Querformat – Gerät drehen.')));
                      }
                    },
                  ),
                if (o != null && _canWrite && !_vertical && !_isSpread) ...[
                  IconButton(
                    tooltip: 'Seite nach links drehen',
                    icon: const Icon(Icons.rotate_left),
                    onPressed: () => _rotateCurrent(-90),
                  ),
                  IconButton(
                    tooltip: 'Seite nach rechts drehen',
                    icon: const Icon(Icons.rotate_right),
                    onPressed: () => _rotateCurrent(90),
                  ),
                ],
                if (o != null && _canWrite && !_vertical)
                  IconButton(
                    tooltip: _annot ? 'Anmerkungen beenden' : 'Anmerkungen machen',
                    icon: Icon(_annot ? Icons.edit_off : Icons.edit),
                    onPressed: () {
                      setState(() => _annot = !_annot);
                      _ensureStored();
                    },
                  ),
                if (o != null)
                  IconButton(
                    tooltip: _vertical ? 'Horizontal blättern' : 'Vertikal scrollen',
                    icon: Icon(_vertical ? Icons.swap_horiz : Icons.swap_vert),
                    onPressed: () {
                      if (_dirty) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst die Anmerkungen speichern oder verwerfen.')));
                        return;
                      }
                      final p = _page;
                      setState(() {
                        _vertical = !_vertical;
                        _annot = false;
                      });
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
              ])],
            )
          : null,
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Konnte nicht geöffnet werden:\n$_error', textAlign: TextAlign.center)))
          : o == null
          ? _loadingView()
          : Column(
              children: [
                Expanded(
                  child: _mirror.area(
                    _vertical
                        ? GestureDetector(onTap: () => setState(() => _chrome = !_chrome), child: _verticalView(o))
                        : _horizontalView(o),
                  ),
                ),
                if (_formVals.isNotEmpty && !_annot) _formBar(),
                if (_annot)
                  _annotBar()
                else if (_chrome)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Text(_isSpread
                            ? (_slotStart(_page) == 0
                                ? '1 / ${o.document.pages.length}'
                                : '${_slotStart(_page) + 1}–${math.min(_slotStart(_page) + 2, o.document.pages.length)} / ${o.document.pages.length}')
                            : '${_page + 1} / ${o.document.pages.length}'),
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
    if (_annot && _isPen(e.kind)) {
      // Stift/Maus zeichnen nur; kein Blättern oder Menüwechsel.
      _ptr.remove(e.pointer);
      if (_ptr.isEmpty) _maxPtr = 0;
      return;
    }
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
        if (_isSpread) return _spreadView(o);
        if (_annot && !_stored.containsKey(_page) && !_loadingStored.contains(_page)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _ensureStored();
          });
        }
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
                  panEnabled: !_drawing,
                  scaleEnabled: !_drawing,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: pg.width / pg.height,
                      child: RepaintBoundary(
                        key: _shownKey,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            PdfPageView(key: ValueKey(_page), document: o.document, pageNumber: _page + 1),
                            _strokeLayer(),
                            if (!_annot) _formLayer(pg),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_under != null)
                Positioned.fromRect(
                  rect: _underRect,
                  child: IgnorePointer(child: RawImage(image: _under, fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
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

  Widget _spreadView(PdfOpened o) {
    final n = o.document.pages.length;
    final st = _slotStart(_page);
    final lst = _holdSlot ?? st;
    Widget side(int idx, Alignment al) {
      if (idx < 0 || idx >= n) return const SizedBox.shrink();
      final pg = o.document.pages[idx];
      return Align(
        alignment: al,
        child: AspectRatio(
          aspectRatio: pg.width / pg.height,
          child: PdfPageView(key: ValueKey('sp$idx'), document: o.document, pageNumber: idx + 1),
        ),
      );
    }

    final left = lst == 0 ? -1 : lst;
    final right = st == 0 ? 0 : st + 1;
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
              child: SizedBox.expand(
                child: Row(
                  children: [
                    Expanded(child: side(left, Alignment.centerRight)),
                    Expanded(child: side(right, Alignment.centerLeft)),
                  ],
                ),
              ),
            ),
          ),
          if (_bkFront != null && _bkBack != null && _bkBase != null)
            Positioned.fromRect(
              rect: _bkRect,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: BookFlipPainter(
                    front: _bkFront!,
                    back: _bkBack!,
                    base: _bkBase!,
                    baseOnRight: _bkBaseRight,
                    animation: _anim,
                    forward: _curlForward,
                  ),
                ),
              ),
            ),
        ],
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


enum _AnnotTool { pen, marker, eraser }

class _Stroke {
  _Stroke(this.page, this.pts, this.color, this.width, this.alpha);
  final int page;
  final List<Offset> pts; // 0..1, Ursprung oben links
  final Color color;
  final double width; // Anteil der Seitenbreite
  final double alpha;
}

class _Snap {
  _Snap(this.strokes, this.removed, this.patch, this.stored);
  final List<_Stroke> strokes;
  final Map<int, Set<int>> removed;
  final Map<int, List<Rect>> patch;
  final Map<int, List<PdfStoredStroke>> stored;
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes, this.patch, this.patchRects);
  final List<_Stroke> strokes;
  final ui.Image? patch;
  final List<Rect> patchRects; // 0..1

  @override
  void paint(Canvas canvas, Size size) {
    final pimg = patch;
    if (pimg != null && patchRects.isNotEmpty) {
      canvas.save();
      final clip = Path();
      for (final r in patchRects) {
        clip.addRect(Rect.fromLTRB(r.left * size.width, r.top * size.height, r.right * size.width, r.bottom * size.height));
      }
      canvas.clipPath(clip);
      canvas.drawImageRect(
        pimg,
        Rect.fromLTWH(0, 0, pimg.width.toDouble(), pimg.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
    }
    for (final st in strokes) {
      final paint = Paint()
        ..color = st.color.withValues(alpha: st.alpha)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = st.width * size.width;
      if (st.pts.length == 1) {
        canvas.drawCircle(Offset(st.pts[0].dx * size.width, st.pts[0].dy * size.height), paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(st.pts[0].dx * size.width, st.pts[0].dy * size.height);
      for (final q in st.pts.skip(1)) {
        path.lineTo(q.dx * size.width, q.dy * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}
