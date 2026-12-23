import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/app_restart.dart';
import 'package:saber/data/photo_sources.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/pptx/pres_ops.dart';
import 'package:saber/data/presentations.dart';
import 'package:saber/pages/pptx/pptx_present_page.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';
import 'package:saber/pages/pptx/pres_dialogs.dart';

/// Editor für Feder-Präsentationen. Speichert von selbst.
class PresEditorPage extends StatefulWidget {
  const PresEditorPage({super.key, required this.path, this.load = Presentations.load, this.save = Presentations.save});

  /// Logischer Pfad ohne Endung.
  final String path;
  final Future<PptxDeck> Function(String path) load;
  final Future<void> Function(String path, PptxDeck deck) save;

  /// Der zuletzt gestartete Speichervorgang: Wer die Datei danach liest, wartet darauf.
  static Future<void> lastSave = Future.value();

  /// Zeigt den Editor und kehrt erst zurück, wenn alles gespeichert ist.
  static Future<void> open(BuildContext context, String path) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PresEditorPage(path: path)));
    await lastSave;
  }

  @override
  State<PresEditorPage> createState() => _PresEditorPageState();
}

typedef _State = ({List<PptxSlide> slides, int page});

class _PresEditorPageState extends State<PresEditorPage> {
  static const _colors = <String, int>{
    'Schwarz': 0xFF000000,
    'Weiß': 0xFFFFFFFF,
    'Grau': 0xFF808080,
    'Rot': 0xFFC00000,
    'Orange': 0xFFED7D31,
    'Gelb': 0xFFFFC000,
    'Grün': 0xFF2E7D32,
    'Blau': 0xFF1F4E99,
    'Nachtblau': 0xFF14213D,
  };

  static const _transitions = <String, String>{'': 'Kein Übergang', 'fade': 'Überblenden', 'push': 'Schieben', 'wipe': 'Wischen'};

  double _width = 960, _height = 540;
  var _slides = <PptxSlide>[];
  var _page = 0;
  int? _selected;
  final _undo = <_State>[];
  final _notes = TextEditingController();
  Timer? _timer;
  var _dirty = false;
  var _loaded = false;
  var _notesTyping = false;
  String? _error;

  PptxSlide get _slide => _slides[_page];
  PptxShape? get _shape => _selected == null || _selected! >= _slide.shapes.length ? null : _slide.shapes[_selected!];
  PptxDeck get _deck => PptxDeck(width: _width, height: _height, slides: List.of(_slides));

  @override
  void initState() {
    super.initState();
    AppRestart.addSaver(_saver);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final deck = await widget.load(widget.path);
      if (!mounted) return;
      setState(() {
        _width = deck.width;
        _height = deck.height;
        _slides = List.of(deck.slides);
        _notes.text = _slides.first.notes;
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    AppRestart.removeSaver(_saver);
    unawaited(_save());
    _notes.dispose();
    super.dispose();
  }

  Future<String?> _saver() async {
    await _save();
    return _dirty ? 'Präsentation' : null;
  }

  Future<void> _save() {
    _timer?.cancel();
    if (!_loaded || !_dirty) return PresEditorPage.lastSave;
    _dirty = false;
    final deck = _deck;
    return PresEditorPage.lastSave = PresEditorPage.lastSave.then((_) async {
      try {
        await widget.save(widget.path, deck);
      } catch (e) {
        _dirty = true;
        if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Nicht gespeichert: $e')));
      }
    });
  }

  void _changed() {
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), () => unawaited(_save()));
  }

  void _remember() {
    _notesTyping = false;
    _undo.add((slides: List.of(_slides), page: _page));
    if (_undo.length > 100) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final s = _undo.removeLast();
    setState(() {
      _slides = List.of(s.slides);
      _page = s.page;
      _selected = null;
      _notesTyping = false;
      _notes.text = _slide.notes;
    });
    _changed();
  }

  void _goto(int i) => setState(() {
    _page = i;
    _selected = null;
    _notesTyping = false;
    _notes.text = _slide.notes;
  });

  void _setSlide(PptxSlide s) {
    setState(() => _slides[_page] = s);
    _changed();
  }

  void _setShape(int i, PptxShape shape) => _setSlide(_slide.copyWith(shapes: List.of(_slide.shapes)..[i] = shape));

  void _addShape(PptxShape shape) {
    _remember();
    _setSlide(_slide.copyWith(shapes: [..._slide.shapes, shape]));
    setState(() => _selected = _slide.shapes.length - 1);
  }

  // Folien

  void _addSlide() {
    _remember();
    setState(() => _slides.insert(_page + 1, PresCodec.contentSlide(background: _slide.background)));
    _goto(_page + 1);
    _changed();
  }

  void _slideAction(int i, String action) {
    _remember();
    var target = i;
    setState(() {
      switch (action) {
        case 'copy':
          _slides.insert(i + 1, _slides[i]);
          target = i + 1;
        case 'up':
          _slides.insert(i - 1, _slides.removeAt(i));
          target = i - 1;
        case 'down':
          _slides.insert(i + 1, _slides.removeAt(i));
          target = i + 1;
        case 'delete':
          _slides.removeAt(i);
          target = i >= _slides.length ? _slides.length - 1 : i;
      }
    });
    _goto(target);
    _changed();
  }

  // Objekte

  Future<void> _editText(int i) async {
    final shape = _slide.shapes[i];
    final old = PresOps.editText(shape.paras);
    final text = await showDialog<String>(useRootNavigator: false, context: context, builder: (_) => PresTextDialog(text: old));
    if (!mounted || text == null || text == old) return;
    _remember();
    _setShape(i, shape.copyWith(paras: PresOps.applyText(shape.paras, text)));
  }

  Future<void> _editTable(int i) async {
    final shape = _slide.shapes[i];
    final table = await showDialog<PptxTable>(useRootNavigator: false, context: context, builder: (_) => PresTableDialog(table: shape.table!));
    if (!mounted || table == null) return;
    _remember();
    _setShape(i, shape.copyWith(table: table, w: table.colWidths.fold<double>(0, (a, b) => a + b), h: table.rows.fold<double>(0, (a, r) => a + r.height)));
  }

  Future<void> _insertTable() async {
    final size = await showDialog<(int, int)>(useRootNavigator: false, context: context, builder: (_) => const PresTableSizeDialog());
    if (!mounted || size == null) return;
    _addShape(PresOps.table(size.$1, size.$2, slideWidth: _width, slideHeight: _height));
  }

  void _list(List<PptxPara> Function(List<PptxPara>) change) {
    final i = _selected, s = _shape;
    if (i == null || s == null) return;
    _remember();
    _setShape(i, s.copyWith(paras: change(s.paras)));
  }

  void _transition(String value) {
    _remember();
    setState(() {
      if (value.startsWith('all:')) {
        _slides = [for (final s in _slides) s.copyWith(transition: value.substring(4))];
      } else {
        _slides[_page] = _slide.copyWith(transition: value);
      }
    });
    _changed();
  }

  /// Ändert das Aussehen aller Abschnitte des gewählten Textfelds.
  void _style({PptxRun Function(PptxRun)? run, int Function(int)? align}) {
    final i = _selected, s = _shape;
    if (i == null || s == null) return;
    _remember();
    List<PptxPara> paras(List<PptxPara> list) => [
      for (final p in list)
        PptxPara([for (final r in p.runs) run?.call(r) ?? r], align: align?.call(p.align) ?? p.align, bullet: p.bullet, level: p.level),
    ];
    final t = s.table;
    if (t == null) {
      _setShape(i, s.copyWith(paras: paras(s.paras)));
      return;
    }
    _setShape(
      i,
      s.copyWith(
        table: PptxTable(t.colWidths, [
          for (final r in t.rows) PptxRow(r.height, [for (final c in r.cells) PptxCell(paras(c.paras), fill: c.fill, span: c.span, skip: c.skip)]),
        ]),
      ),
    );
  }

  static PptxRun _with(PptxRun r, {bool? bold, bool? italic, double? size, int? color}) =>
      PptxRun(r.text, bold: bold ?? r.bold, italic: italic ?? r.italic, underline: r.underline, size: size ?? r.size, color: color ?? r.color);

  PptxRun get _firstRun {
    final t = _shape?.table;
    final paras = t == null ? _shape?.paras ?? const <PptxPara>[] : [for (final r in t.rows) for (final c in r.cells) ...c.paras];
    for (final p in paras) {
      if (p.runs.isNotEmpty) return p.runs.first;
    }
    return const PptxRun('');
  }

  Future<void> _addImage(PhotoSource source) async {
    try {
      final picked = await PhotoSources.pick(source, maxSize: 1920);
      for (final photo in picked) {
        final codec = await ui.instantiateImageCodec(photo.bytes);
        final frame = await codec.getNextFrame();
        final iw = frame.image.width.toDouble(), ih = frame.image.height.toDouble();
        frame.image.dispose();
        codec.dispose();
        if (!mounted || iw <= 0 || ih <= 0) return;
        final scale = [_width * 0.6 / iw, _height * 0.6 / ih].reduce((a, b) => a < b ? a : b);
        final w = iw * scale, h = ih * scale;
        _addShape(PptxShape(kind: PptxKind.image, x: (_width - w) / 2, y: (_height - h) / 2, w: w, h: h, image: photo.bytes));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Bild nicht eingefügt: $e')));
    }
  }

  void _deleteShape() {
    final i = _selected;
    if (i == null) return;
    _remember();
    _setSlide(_slide.copyWith(shapes: List.of(_slide.shapes)..removeAt(i)));
    setState(() => _selected = null);
  }

  void _toFront(bool front) {
    final i = _selected;
    if (i == null) return;
    _remember();
    final shapes = List.of(_slide.shapes);
    final s = shapes.removeAt(i);
    final at = front ? shapes.length : 0;
    shapes.insert(at, s);
    _setSlide(_slide.copyWith(shapes: shapes));
    setState(() => _selected = at);
  }

  Future<void> _present(bool second) async {
    await _save();
    if (!mounted) return;
    final last = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(builder: (_) => PptxPresentPage(deck: _deck, start: _page, secondScreen: second)),
    );
    if (mounted && last != null) _goto(last);
  }

  // Aufbau

  Widget _button(String key, String tip, IconData icon, VoidCallback? onPressed, {bool active = false}) =>
      IconButton(key: Key(key), tooltip: tip, icon: Icon(icon), isSelected: active, onPressed: onPressed);

  Widget _colorMenu(String key, String tip, IconData icon, void Function(int?) pick, {bool none = false}) => PopupMenuButton<String>(
    key: Key(key),
    tooltip: tip,
    icon: Icon(icon),
    onSelected: (n) => pick(_colors[n]),
    itemBuilder: (_) => [
      if (none) const PopupMenuItem(value: 'keine', child: Text('Keine Füllung')),
      for (final e in _colors.entries)
        PopupMenuItem(
          value: e.key,
          child: Row(children: [Container(width: 18, height: 18, decoration: BoxDecoration(color: Color(e.value), border: Border.all())), const SizedBox(width: 8), Text(e.key)]),
        ),
    ],
  );

  Widget _toolbar() {
    final s = _shape;
    final text = s != null && (s.kind == PptxKind.text || s.kind == PptxKind.shape);
    final table = s != null && s.kind == PptxKind.table;
    final run = _firstRun;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _button('pres-add-text', 'Textfeld einfügen', Icons.text_fields, () => _addShape(PresCodec.textBox(_width * 0.2, _height * 0.4, _width * 0.6, _height * 0.2))),
          _button('pres-add-image', 'Bild aus der Galerie', Icons.image_outlined, () => _addImage(PhotoSource.gallery)),
          _button('pres-add-photo', 'Foto aufnehmen', Icons.photo_camera_outlined, () => _addImage(PhotoSource.camera)),
          _button('pres-add-table', 'Tabelle einfügen', Icons.table_chart_outlined, _insertTable),
          PopupMenuButton<String>(
            key: const Key('pres-transition'),
            tooltip: 'Übergang',
            icon: Icon(_slide.transition.isEmpty ? Icons.animation_outlined : Icons.animation, color: _slide.transition.isEmpty ? null : Colors.blue),
            onSelected: _transition,
            itemBuilder: (_) => [
              for (final e in _transitions.entries) CheckedPopupMenuItem(value: e.key, checked: _slide.transition == e.key, child: Text(e.value)),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'all:${_slide.transition}', child: const Text('Auf alle Folien anwenden')),
            ],
          ),
          _colorMenu('pres-background', 'Folienhintergrund', Icons.format_color_fill, (c) {
            if (c == null) return;
            _remember();
            _setSlide(_slide.copyWith(background: c));
          }),
          if (text || table) ...[
            const SizedBox(height: 24, child: VerticalDivider()),
            if (text) _button('pres-edit-text', 'Text bearbeiten', Icons.edit, () => _editText(_selected!)),
            if (table) _button('pres-edit-table', 'Tabelle bearbeiten', Icons.edit_note, () => _editTable(_selected!)),
            _button('pres-smaller', 'Schrift kleiner', Icons.text_decrease, () => _style(run: (r) => _with(r, size: (r.size - 2).clamp(8, 200)))),
            _button('pres-larger', 'Schrift größer', Icons.text_increase, () => _style(run: (r) => _with(r, size: (r.size + 2).clamp(8, 200)))),
            _button('pres-bold', 'Fett', Icons.format_bold, () => _style(run: (r) => _with(r, bold: !run.bold)), active: run.bold),
            _button('pres-italic', 'Kursiv', Icons.format_italic, () => _style(run: (r) => _with(r, italic: !run.italic)), active: run.italic),
            _colorMenu('pres-color', 'Schriftfarbe', Icons.format_color_text, (c) {
              if (c != null) _style(run: (r) => _with(r, color: c));
            }),
            _button('pres-align', 'Ausrichtung', Icons.format_align_center, () => _style(align: (a) => (a + 1) % 3)),
            if (text) ...[
              _button('pres-bullets', 'Aufzählung', Icons.format_list_bulleted, () => _list(PresOps.toggleBullets), active: s.paras.isNotEmpty && s.paras.every(PresOps.isBulleted)),
              _button('pres-numbers', 'Nummerierung', Icons.format_list_numbered, () => _list(PresOps.toggleNumbers), active: s.paras.isNotEmpty && s.paras.every(PresOps.isNumbered)),
              _colorMenu('pres-fill', 'Füllfarbe', Icons.square_rounded, (c) {
                _remember();
                _setShape(_selected!, s.copyWith(fill: c, clearFill: c == null));
              }, none: true),
            ],
          ],
          if (s != null) ...[
            const SizedBox(height: 24, child: VerticalDivider()),
            _button('pres-front', 'Nach vorne', Icons.flip_to_front, () => _toFront(true)),
            _button('pres-back', 'Nach hinten', Icons.flip_to_back, () => _toFront(false)),
            _button('pres-delete', 'Objekt löschen', Icons.delete_outline, _deleteShape),
          ],
        ],
      ),
    );
  }

  Widget _canvas() {
    return Center(
      child: AspectRatio(
        aspectRatio: _width / _height,
        child: LayoutBuilder(
          builder: (context, box) {
            final k = box.maxWidth / _width;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: () => setState(() => _selected = null),
                    child: PptxSlideView(deck: _deck, slide: _slide),
                  ),
                ),
                for (var i = 0; i < _slide.shapes.length; i++) _handle(i, k),
                if (_shape != null) _resizer(_selected!, k),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Unsichtbare Fläche über einem Objekt: antippen wählt, ziehen verschiebt.
  Widget _handle(int i, double k) {
    final s = _slide.shapes[i];
    final active = i == _selected;
    final empty = s.kind == PptxKind.text && !s.hasText;
    final canText = s.kind == PptxKind.text || s.kind == PptxKind.shape;
    return Positioned(
      key: Key('pres-shape-$i'),
      left: s.x * k,
      top: s.y * k,
      width: (s.w * k).clamp(12, double.infinity),
      height: (s.h * k).clamp(12, double.infinity),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (active && canText) {
            unawaited(_editText(i));
          } else if (active && s.table != null) {
            unawaited(_editTable(i));
          } else {
            setState(() => _selected = i);
          }
        },
        onPanStart: active ? (_) => _remember() : null,
        onPanUpdate: active
            ? (d) {
                final now = _slide.shapes[i];
                _setShape(i, now.copyWith(x: now.x + d.delta.dx / k, y: now.y + d.delta.dy / k));
              }
            : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: active
                ? Border.all(color: Colors.blue, width: 2)
                : empty
                ? Border.all(color: const Color(0x66808080))
                : null,
          ),
          child: empty ? const Center(child: Text('Tippen für Text', style: TextStyle(color: Color(0xFF808080), fontSize: 12))) : null,
        ),
      ),
    );
  }

  Widget _resizer(int i, double k) {
    final s = _slide.shapes[i];
    return Positioned(
      left: (s.x + s.w) * k - 16,
      top: (s.y + s.h) * k - 16,
      width: 32,
      height: 32,
      child: GestureDetector(
        key: const Key('pres-resize'),
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => _remember(),
        onPanUpdate: (d) {
          final now = _slide.shapes[i];
          var w = (now.w + d.delta.dx / k).clamp(20.0, _width * 2);
          var h = (now.h + d.delta.dy / k).clamp(20.0, _height * 2);
          // Bilder behalten ihr Seitenverhältnis.
          if (now.kind == PptxKind.image && now.w > 0) h = w * now.h / now.w;
          final t = now.table;
          _setShape(i, now.copyWith(w: w, h: h, table: t == null || now.w <= 0 || now.h <= 0 ? null : PresOps.scaleTable(t, w / now.w, h / now.h)));
        },
        child: const Icon(Icons.open_in_full, color: Colors.blue, size: 20),
      ),
    );
  }

  Widget _thumb(int i, double width) {
    final active = i == _page;
    return SizedBox(
      width: width,
      child: Stack(
        children: [
          GestureDetector(
            key: Key('pres-thumb-$i'),
            onTap: () => _goto(i),
            child: Container(
              margin: const EdgeInsets.all(4),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(border: Border.all(color: active ? Colors.blue : const Color(0x55808080), width: active ? 3 : 1)),
              child: IgnorePointer(child: PptxSlideView(deck: _deck, slide: _slides[i])),
            ),
          ),
          Positioned(left: 8, bottom: 6, child: Text('${i + 1}', style: const TextStyle(color: Color(0xFF808080), fontSize: 12))),
          Positioned(
            right: 0,
            top: 0,
            child: PopupMenuButton<String>(
              key: Key('pres-slide-menu-$i'),
              tooltip: 'Folie',
              padding: EdgeInsets.zero,
              iconSize: 18,
              onSelected: (a) => _slideAction(i, a),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'copy', child: Text('Duplizieren')),
                if (i > 0) const PopupMenuItem(value: 'up', child: Text('Nach vorne schieben')),
                if (i < _slides.length - 1) const PopupMenuItem(value: 'down', child: Text('Nach hinten schieben')),
                if (_slides.length > 1) const PopupMenuItem(value: 'delete', child: Text('Folie löschen')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _strip(Axis axis) {
    final add = IconButton(key: const Key('pres-add-slide'), tooltip: 'Neue Folie', icon: const Icon(Icons.add_box_outlined), onPressed: _addSlide);
    return Flex(
      direction: axis,
      children: [
        Expanded(
          child: ListView.builder(
            scrollDirection: axis,
            itemCount: _slides.length,
            itemBuilder: (_, i) => _thumb(i, 150),
          ),
        ),
        add,
      ],
    );
  }

  Widget _body() {
    final main = Column(
      children: [
        _toolbar(),
        Expanded(child: Padding(padding: const EdgeInsets.all(12), child: _canvas())),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            key: const Key('pres-notes'),
            controller: _notes,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notizen zum Vortrag', border: OutlineInputBorder(), isDense: true),
            onChanged: (v) {
              if (!_notesTyping) {
                _remember();
                _notesTyping = true;
              }
              _setSlide(_slide.copyWith(notes: v));
            },
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth >= 600
          ? Row(children: [SizedBox(width: 160, child: _strip(Axis.vertical)), const VerticalDivider(width: 1), Expanded(child: main)])
          : Column(children: [Expanded(child: main), SizedBox(height: 100, child: _strip(Axis.horizontal))]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.path.substring(widget.path.lastIndexOf('/') + 1);
    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_loaded) ...[
            _button('pres-undo', 'Rückgängig', Icons.undo, _undo.isEmpty ? null : _undoLast),
            _button('pres-present', 'Vollbild-Präsentation', Icons.slideshow, () => _present(false)),
            _button('pres-second', 'Auf zweiten Bildschirm', Icons.cast, () => _present(true)),
          ],
        ],
      ),
      body: SafeArea(
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
            : !_loaded
            ? const Center(child: CircularProgressIndicator())
            : _body(),
      ),
    );
  }
}
