import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/file_actions.dart';
import 'package:saber/components/open_docs_bar.dart';
import 'package:saber/data/open_docs.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/components/ribbon.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
import 'package:saber/components/page_jump.dart';
import 'package:saber/data/app_restart.dart';
import 'package:saber/data/photo_sources.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:saber/data/pptx/pres_fonts.dart';
import 'package:saber/data/pptx/pres_links.dart';
import 'package:saber/data/pptx/pres_ops.dart';
import 'package:saber/data/pptx/pres_rich_text.dart';
import 'package:saber/data/pptx/pres_sources_app.dart';
import 'package:saber/data/presentations.dart';
import 'package:saber/pages/pptx/pptx_present_page.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';
import 'package:saber/pages/pptx/pres_dialogs.dart';
import 'package:saber/pages/pptx/pres_export_ui.dart';
import 'package:saber/pages/pptx/pres_link_dialog.dart';
import 'package:saber/pages/pptx/pres_search.dart';
import 'package:saber/pages/pptx/pres_text_field.dart';

/// Editor für Feder-Präsentationen. Speichert von selbst.
class PresEditorPage extends StatefulWidget {
  const PresEditorPage({super.key, required this.path, this.load = Presentations.load, this.save = Presentations.save, this.sources = const AppPresSources()});

  /// Logischer Pfad ohne Endung.
  final String path;
  final Future<PptxDeck> Function(String path) load;
  final Future<void> Function(String path, PptxDeck deck) save;

  /// Quellen verknüpfter Dokumente und Tabellen.
  final PresSources sources;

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

typedef _State = ({List<PptxSlide> slides, int page, PptxSlide? master, bool editingMaster});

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

  static const _speeds = <int, String>{
    0: 'Tempo: normal',
    300: 'Dauer 0,3 s',
    1000: 'Dauer 1 s',
    2000: 'Dauer 2 s',
    3000: 'Dauer 3 s',
  };

  static const _transitions = <String, String>{
    '': 'Kein Übergang',
    'fade': 'Überblenden',
    'push': 'Schieben',
    'wipe': 'Wischen',
    'cube': '3D-Würfel',
    'page': 'Umblättern',
    'fallin': 'Reinfallen',
    'fallout': 'Rausfallen',
  };

  static const _anims = <String, String>{
    '': 'Keine Animation',
    'appear': 'Erscheinen',
    'fade': 'Einblenden',
    'fly': 'Von links hereinfliegen',
    'rise': 'Von unten hereinfliegen',
    'zoom': 'Vergrößern',
    'pixel': 'Pixel-Aufbau',
  };

  /// Das Objekt, dessen Text gerade auf der Folie bearbeitet wird.
  int? _editing;
  PresRichController? _rich;
  TextSelection? _marked;
  final _textFocus = FocusNode();
  var _seenRevision = 0;
  var _editRemembered = false;

  double _width = 960, _height = 540;
  var _slides = <PptxSlide>[];
  var _page = 0;
  int? _selected;
  PptxSlide? _masterSlide;
  var _editingMaster = false;
  int? _dragFrom;
  Offset? _pressAt;
  var _pressMoved = 0.0;
  final _undo = <_State>[];
  final _notes = TextEditingController();
  Timer? _timer;
  var _dirty = false;
  var _loaded = false;
  var _notesTyping = false;
  String? _error;

  PptxSlide get _slide => _editingMaster ? _masterSlide! : _slides[_page];
  PptxShape? get _shape => _selected == null || _selected! >= _slide.shapes.length ? null : _slide.shapes[_selected!];
  PptxDeck get _deck => PptxDeck(width: _width, height: _height, slides: List.of(_slides), master: _masterSlide);

  @override
  void initState() {
    super.initState();
    EditSessions.open(widget.path);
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
        _masterSlide = deck.master;
        _notes.text = _slides.first.notes;
        _loaded = true;
      });
      await _refreshLinks();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    AppRestart.removeSaver(_saver);
    EditSessions.close(widget.path, _save());
    _rich?.dispose();
    _textFocus.dispose();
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
    _undo.add((slides: List.of(_slides), page: _page, master: _masterSlide, editingMaster: _editingMaster));
    if (_undo.length > 100) _undo.removeAt(0);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    _endEdit();
    final s = _undo.removeLast();
    setState(() {
      _slides = List.of(s.slides);
      _page = s.page;
      _masterSlide = s.master;
      _editingMaster = s.editingMaster && s.master != null;
      _selected = null;
      _notesTyping = false;
      _notes.text = _slide.notes;
    });
    _changed();
  }

  void _goto(int i) => setState(() {
    _endEdit();
    _page = i;
    _selected = null;
    _notesTyping = false;
    _notes.text = _slide.notes;
  });

  void _setSlide(PptxSlide s) {
    setState(() {
      if (_editingMaster) {
        _masterSlide = s;
      } else {
        _slides[_page] = s;
      }
    });
    _changed();
  }

  // Masterfolie

  void _openMaster() {
    _endEdit();
    if (_masterSlide == null) {
      _remember();
      final current = _slides[_page];
      setState(() {
        _masterSlide = PptxSlide(background: current.background ?? 0xFFFFFFFF, shapes: const []);
        // Weiße Folien übernehmen ab jetzt den Hintergrund der Masterfolie.
        _slides = [for (final s in _slides) s.background == 0xFFFFFFFF && s.backgroundImage == null ? s.copyWith(clearBackground: true) : s];
      });
      _changed();
    }
    setState(() {
      _editingMaster = true;
      _selected = null;
      _notesTyping = false;
    });
  }

  void _closeMaster() => setState(() {
    _endEdit();
    _editingMaster = false;
    _selected = null;
  });

  void _removeMaster() {
    final m = _masterSlide;
    if (m == null) return;
    _endEdit();
    _remember();
    setState(() {
      _slides = [for (final s in _slides) s.background == null && s.backgroundImage == null ? s.copyWith(background: m.background) : s];
      _masterSlide = null;
      _editingMaster = false;
      _selected = null;
    });
    _changed();
  }

  // Schriften

  void _font(String value) {
    if (value == 'all') {
      final font = _firstRun.font;
      _endEdit();
      _remember();
      PptxPara para(PptxPara p) => PptxPara([for (final r in p.runs) r.copyWith(font: font, clearFont: font == null)], align: p.align, bullet: p.bullet, level: p.level);
      PptxShape shape(PptxShape s) {
        final t = s.table;
        return s.copyWith(
          paras: [for (final p in s.paras) para(p)],
          table: t == null
              ? null
              : PptxTable(t.colWidths, [
                  for (final r in t.rows) PptxRow(r.height, [for (final c in r.cells) PptxCell([for (final p in c.paras) para(p)], fill: c.fill, span: c.span, skip: c.skip)]),
                ]),
        );
      }
      PptxSlide slide(PptxSlide s) => s.copyWith(shapes: [for (final o in s.shapes) shape(o)], background: s.background);
      setState(() {
        // Hintergrundbilder bleiben: nur die Objekte ändern sich.
        _slides = [for (final s in _slides) s.copyWith(shapes: slide(s).shapes)];
        final m = _masterSlide;
        if (m != null) _masterSlide = PptxSlide(shapes: slide(m).shapes, background: m.background, backgroundImage: m.backgroundImage);
      });
      _changed();
      return;
    }
    _style(run: (r) => r.copyWith(font: value.isEmpty ? null : value, clearFont: value.isEmpty));
  }

  Future<void> _saveTemplate() async {
    _endEdit();
    final ctrl = TextEditingController(text: widget.path.substring(widget.path.lastIndexOf('/') + 1));
    final name = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Als Vorlage speichern'),
        content: TextField(key: const Key('pres-template-name'), controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('pres-template-ok'), onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Speichern')),
        ],
      ),
    );
    final clean = name?.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
    if (!mounted || clean == null || clean.isEmpty) return;
    try {
      await widget.save(Presentations.freeTemplatePath(clean), _deck);
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Vorlage gespeichert. Sie steht bei „Neue Präsentation“ zur Wahl.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Vorlage nicht gespeichert: $e')));
    }
  }

  // Folien mit dem Finger verschieben

  void _moveSlide(int from, int to) {
    if (from == to) return;
    _endEdit();
    _remember();
    final current = _slides[_page];
    setState(() {
      _slides.insert(to, _slides.removeAt(from));
    });
    _goto(_slides.indexWhere((s) => identical(s, current)));
    _changed();
  }

  /// Lang gedrückt und nicht gezogen: das Menü der Folie.
  Future<void> _slideMenuAt(int i, Offset at) async {
    final size = MediaQuery.sizeOf(context);
    final action = await showMenu<String>(
      useRootNavigator: false,
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
      items: _slideItems(i),
    );
    if (mounted && action != null) _slideAction(i, action);
  }

  List<PopupMenuEntry<String>> _slideItems(int i) => [
    const PopupMenuItem(value: 'copy', child: Text('Duplizieren')),
    if (i > 0) const PopupMenuItem(value: 'up', child: Text('Nach vorne schieben')),
    if (i < _slides.length - 1) const PopupMenuItem(value: 'down', child: Text('Nach hinten schieben')),
    if (_slides.length > 1) const PopupMenuItem(value: 'delete', child: Text('Folie löschen')),
  ];

  void _setShape(int i, PptxShape shape) => _setSlide(_slide.copyWith(shapes: List.of(_slide.shapes)..[i] = PresOps.fit(shape, _width, _height)));

  // Verknüpfte Dokumente und Tabellen

  /// Holt den aktuellen Stand; [report] meldet auch „schon aktuell“.
  Future<void> _refreshLinks({bool report = false}) async {
    if (![..._slides, ?_masterSlide].any((s) => s.shapes.any((o) => o.link.isNotEmpty))) return;
    final before = _deck;
    final r = await PresLinks.refresh(before, widget.sources);
    if (!mounted) return;
    if (r.changed) {
      // Zwischenzeitlich Geändertes hat Vorrang; dann beim nächsten Mal.
      final untouched = before.slides.length == _slides.length && [for (var i = 0; i < _slides.length; i++) identical(before.slides[i], _slides[i])].every((x) => x) && identical(before.master, _masterSlide);
      if (untouched) {
        _endEdit();
        setState(() {
          _slides = List.of(r.slides);
          _masterSlide = r.master;
          if (_selected != null && _selected! >= _slide.shapes.length) _selected = null;
        });
        _changed();
      }
    }
    final message = r.missing.isNotEmpty
        ? 'Nicht erreichbar, letzter Stand bleibt: ${r.missing.join(', ')}'
        : (report ? (r.changed ? 'Verknüpfungen aktualisiert.' : 'Alles aktuell.') : null);
    if (message != null) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _insertLink(bool sheet) async {
    final link = await askPresLink(context, widget.sources, sheet: sheet);
    if (link == null || !mounted) return;
    final empty = PptxShape(
      kind: sheet ? PptxKind.table : PptxKind.text,
      x: _width * 0.08,
      y: _height * 0.18,
      w: _width * 0.84,
      h: _height * 0.7,
      link: link.encode(),
      paras: sheet ? const [] : const [PptxPara([PptxRun('', size: 20)])],
    );
    PptxShape? shape;
    try {
      final content = await widget.sources.read(link);
      if (content != null) shape = PresLinks.apply(empty, link, content);
    } catch (_) {
      shape = null;
    }
    if (!mounted) return;
    if (shape == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Nichts eingefügt: Die Quelle ist leer, das Blatt fehlt oder sie liegt nur in der Cloud.')));
      return;
    }
    _addShape(shape);
  }

  /// Hängt die Folien einer .pptx-, .odp- oder PDF-Datei hinter die aktuelle.
  Future<void> _importSlides() async {
    _endEdit();
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final picked = await PresFiles.pick();
      if (picked == null || !mounted) return;
      final deck = await PresFiles.parse(picked.$1, picked.$2);
      if (!mounted) return;
      final added = [for (final s in deck.slides) PresFiles.fit(deck, s, _width, _height)];
      _remember();
      setState(() {
        _slides.insertAll(_page + 1, added);
        _page++;
        _selected = null;
      });
      _changed();
      messenger?.showSnackBar(SnackBar(content: Text(['${added.length} Folien eingefügt.', ...deck.notes.take(3)].join(' '))));
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nicht eingefügt: $e')));
    }
  }

  Future<void> _export(String what) async {
    _endEdit();
    await _refreshLinks();
    if (!mounted) return;
    if (what == 'import') return _importSlides();
    final path = widget.path;
    await PresFiles.export(context, _deck, path.substring(path.lastIndexOf('/') + 1), what, current: _page);
  }

  void _unlink() {
    final i = _selected, s = _shape;
    if (i == null || s == null) return;
    _remember();
    _setShape(i, s.copyWith(link: ''));
  }

  Future<void> _jump() async {
    final i = await askPageJump(context, total: _slides.length, current: _page);
    if (i != null && mounted) _goto(i);
  }

  Future<void> _search() async {
    _endEdit();
    final i = await askSlideSearch(context, _slides);
    if (i != null && mounted) _goto(i);
  }

  /// Wischen auf der Folie blättert, solange kein Objekt gewählt ist.
  void _swipe(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v < 0 && _page < _slides.length - 1) _goto(_page + 1);
    if (v > 0 && _page > 0) _goto(_page - 1);
  }

  void _addShape(PptxShape shape) {
    _endEdit();
    _remember();
    _setSlide(_slide.copyWith(shapes: [..._slide.shapes, PresOps.fit(shape, _width, _height)]));
    setState(() => _selected = _slide.shapes.length - 1);
  }

  // Folien

  void _addSlide() {
    _endEdit();
    _remember();
    var next = PresCodec.contentSlide(background: _slide.background);
    if (_masterSlide != null && _slide.background == null) next = next.copyWith(clearBackground: true);
    setState(() => _slides.insert(_page + 1, next));
    _goto(_page + 1);
    _changed();
  }

  void _slideAction(int i, String action) {
    _endEdit();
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

  void _startEdit(int i) {
    if (_editing == i) return;
    if (_slide.shapes[i].link.isNotEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Verknüpft: Der Inhalt wird im Dokument geändert. „Verknüpfung lösen“ macht ihn hier bearbeitbar.')));
      setState(() => _selected = i);
      return;
    }
    _endEdit();
    final rich = PresRichController(_slide.shapes[i].paras)..addListener(_onRich);
    setState(() {
      _selected = i;
      _editing = i;
      _rich = rich;
      _seenRevision = rich.revision;
      _editRemembered = false;
    });
  }

  /// Jede Änderung steht sofort in der Folie und wird von selbst gespeichert.
  void _onRich() {
    final rich = _rich, i = _editing;
    if (rich == null || i == null || !mounted) return;
    if (rich.revision == _seenRevision) {
      setState(() {});
      return;
    }
    _seenRevision = rich.revision;
    if (!_editRemembered) {
      _remember();
      _editRemembered = true;
    }
    _setShape(i, _slide.shapes[i].copyWith(paras: rich.toParas()));
  }

  void _endEdit() {
    final rich = _rich;
    if (rich == null) return;
    rich.removeListener(_onRich);
    _rich = null;
    _editing = null;
    _textFocus.unfocus();
    // Erst freigeben, wenn das Textfeld verschwunden ist.
    WidgetsBinding.instance.addPostFrameCallback((_) => rich.dispose());
    if (mounted) setState(() {});
  }

  void _animate(String value) {
    final i = _selected, s = _shape;
    if (i == null || s == null) return;
    _remember();
    _setShape(i, value.startsWith('ms:') ? s.copyWith(animMs: int.parse(value.substring(3))) : s.copyWith(anim: value));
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
    final rich = _rich;
    if (rich != null) {
      rich.changeLines(change);
      _textFocus.requestFocus();
      return;
    }
    final i = _selected, s = _shape;
    if (i == null || s == null) return;
    _remember();
    _setShape(i, s.copyWith(paras: change(s.paras)));
  }

  void _transition(String value) {
    _remember();
    setState(() {
      if (value.startsWith('ms:')) {
        _slides[_page] = _slide.copyWith(transitionMs: int.parse(value.substring(3)));
      } else if (value.startsWith('all:')) {
        _slides = [for (final s in _slides) s.copyWith(transition: value.substring(4), transitionMs: _slide.transitionMs)];
      } else {
        _slides[_page] = _slide.copyWith(transition: value);
      }
    });
    _changed();
  }

  /// Ändert das Aussehen aller Abschnitte des gewählten Textfelds.
  void _style({PptxRun Function(PptxRun)? run, int Function(int)? align, bool allIfCollapsed = false}) {
    final rich = _rich;
    if (rich != null) {
      // Schrift gilt für die Markierung, die Ausrichtung für deren Absätze.
      if (run != null) rich.applyStyle(run, allIfCollapsed: allIfCollapsed);
      if (align != null) {
        rich.changeLines((paras) => [for (final p in paras) PptxPara(p.runs, align: align(p.align), bullet: p.bullet, level: p.level)]);
      }
      _textFocus.requestFocus();
      return;
    }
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
    final rows = [
      for (final r in t.rows) PptxRow(r.height, [for (final c in r.cells) PptxCell(paras(c.paras), fill: c.fill, span: c.span, skip: c.skip)]),
    ];
    // Größere Schrift braucht höhere Zeilen, sonst verkleinert die Darstellung sie wieder.
    final sized = [for (var n = 0; n < rows.length; n++) PresOps.rowFor(t.colWidths, t.rows[n], rows[n])];
    _setShape(i, s.copyWith(table: PptxTable(t.colWidths, sized), h: sized.fold<double>(0, (a, r) => a + r.height)));
  }

  static PptxRun _with(PptxRun r, {bool? bold, bool? italic, double? size, int? color}) => r.copyWith(bold: bold, italic: italic, size: size, color: color);

  PptxRun get _firstRun {
    if (_rich != null) return _rich!.current;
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
        // Wie in Dokumenten verkleinern (JPEG 85, mit Transparenz PNG); nur übernehmen, wenn es kleiner wird.
        final small = await prepareDocImage(photo.bytes, maxSide: 1920);
        final bytes = small != null && small.data.length < photo.bytes.length ? small.data : photo.bytes;
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final iw = frame.image.width.toDouble(), ih = frame.image.height.toDouble();
        frame.image.dispose();
        codec.dispose();
        if (!mounted || iw <= 0 || ih <= 0) return;
        final scale = [_width * 0.6 / iw, _height * 0.6 / ih].reduce((a, b) => a < b ? a : b);
        final w = iw * scale, h = ih * scale;
        _addShape(PptxShape(kind: PptxKind.image, x: (_width - w) / 2, y: (_height - h) / 2, w: w, h: h, image: bytes));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Bild nicht eingefügt: $e')));
    }
  }

  void _deleteShape() {
    final i = _selected;
    if (i == null) return;
    _endEdit();
    _remember();
    _setSlide(_slide.copyWith(shapes: List.of(_slide.shapes)..removeAt(i)));
    setState(() => _selected = null);
  }

  void _toFront(bool front) {
    final i = _selected;
    if (i == null) return;
    _endEdit();
    _remember();
    final shapes = List.of(_slide.shapes);
    final s = shapes.removeAt(i);
    final at = front ? shapes.length : 0;
    shapes.insert(at, s);
    _setSlide(_slide.copyWith(shapes: shapes));
    setState(() => _selected = at);
  }

  Future<void> _present(bool second) async {
    var start = _page;
    if (_page > 0) {
      final choice = await showDialog<int>(
        useRootNavigator: false,
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Präsentation starten'),
          children: [
            SimpleDialogOption(key: const Key('present-from-here'), onPressed: () => Navigator.pop(c, _page), child: Text('Ab Folie ${_page + 1}')),
            SimpleDialogOption(key: const Key('present-from-start'), onPressed: () => Navigator.pop(c, 0), child: const Text('Von Anfang an')),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      start = choice;
    }
    _endEdit();
    await _refreshLinks();
    await _save();
    if (!mounted) return;
    final last = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(builder: (_) => PptxPresentPage(deck: _deck, start: start, secondScreen: second)),
    );
    if (mounted && last != null) _goto(last);
  }

  // Aufbau

  /// Mit [label] ein großer Knopf mit Beschriftung, sonst nur das Symbol.
  Widget _button(String key, String tip, IconData icon, VoidCallback? onPressed, {bool active = false, String? label}) => label != null
      ? ribbonBig(icon, label, onPressed, key: Key(key))
      : IconButton(key: Key(key), tooltip: tip, icon: Icon(icon), isSelected: active, onPressed: onPressed);

  /// Gesicht eines großen Knopfs mit Auswahlliste.
  Widget _face(IconData icon, String label, {Color? color}) => Container(
    constraints: const BoxConstraints(minWidth: 56),
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22, color: color),
        Text(label, maxLines: 1, style: const TextStyle(fontSize: 11)),
        const Icon(Icons.arrow_drop_down, size: 14),
      ],
    ),
  );

  Widget _colorMenu(String key, String tip, IconData icon, void Function(int?) pick, {bool none = false, String noneLabel = 'Keine Füllung', VoidCallback? onOpened, String? label}) => PopupMenuButton<String>(
    key: Key(key),
    tooltip: tip,
    icon: label == null ? Icon(icon) : null,
    child: label == null ? null : _face(icon, label),
    onOpened: onOpened,
    onSelected: (n) => pick(_colors[n]),
    itemBuilder: (_) => [
      if (none) PopupMenuItem(value: 'keine', child: Text(noneLabel)),
      for (final e in _colors.entries)
        PopupMenuItem(
          value: e.key,
          child: Row(children: [Container(width: 18, height: 18, decoration: BoxDecoration(color: Color(e.value), border: Border.all())), const SizedBox(width: 8), Text(e.key)]),
        ),
    ],
  );

  List<Widget> _insertTools({bool big = false}) => [
          _button('pres-add-text', 'Textfeld einfügen', Icons.text_fields, () => _addShape(PresCodec.textBox(_width * 0.2, _height * 0.4, _width * 0.6, _height * 0.2)), label: big ? 'Textfeld' : null),
          _button('pres-add-image', 'Bild aus der Galerie', Icons.image_outlined, () => _addImage(PhotoSource.gallery), label: big ? 'Bild' : null),
          _button('pres-add-photo', 'Foto aufnehmen', Icons.photo_camera_outlined, () => _addImage(PhotoSource.camera), label: big ? 'Foto' : null),
          _button('pres-add-table', 'Tabelle einfügen', Icons.table_chart_outlined, _insertTable, label: big ? 'Tabelle' : null),
          if (!_editingMaster) PopupMenuButton<bool>(
            key: const Key('pres-add-link'),
            tooltip: 'Dokument oder Tabelle verknüpfen',
            icon: big ? null : const Icon(Icons.add_link),
            child: big ? _face(Icons.add_link, 'Verknüpfen') : null,
            onSelected: _insertLink,
            itemBuilder: (_) => const [
              PopupMenuItem(value: false, child: Text('Feder-Dokument einfügen')),
              PopupMenuItem(value: true, child: Text('Feder-Tabelle einfügen')),
            ],
          ),
  ];

  List<Widget> _slideTools({bool big = false}) => [
          if (!_editingMaster) _button('pres-master', 'Masterfolie', Icons.dashboard_customize_outlined, _openMaster, active: _masterSlide != null, label: big ? 'Master' : null),
          if (!_editingMaster) PopupMenuButton<String>(
            key: const Key('pres-transition'),
            tooltip: 'Übergang',
            icon: big ? null : Icon(_slide.transition.isEmpty ? Icons.animation_outlined : Icons.animation, color: _slide.transition.isEmpty ? null : Colors.blue),
            child: big ? _face(_slide.transition.isEmpty ? Icons.animation_outlined : Icons.animation, 'Übergang', color: _slide.transition.isEmpty ? null : Colors.blue) : null,
            onSelected: _transition,
            itemBuilder: (_) => [
              for (final e in _transitions.entries) CheckedPopupMenuItem(value: e.key, checked: _slide.transition == e.key, child: Text(e.value)),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'all:${_slide.transition}', child: const Text('Auf alle Folien anwenden')),
              const PopupMenuDivider(),
              for (final e in _speeds.entries) CheckedPopupMenuItem(value: 'ms:${e.key}', checked: _slide.transitionMs == e.key, child: Text(e.value)),
            ],
          ),
          _colorMenu('pres-background', 'Folienhintergrund', Icons.format_color_fill, (c) {
            _remember();
            _setSlide(c == null ? _slide.copyWith(clearBackground: true) : _slide.copyWith(background: c));
          }, none: _masterSlide != null && !_editingMaster, noneLabel: 'Wie Masterfolie', label: big ? 'Hintergrund' : null),
  ];

  List<Widget> _textTools(PptxShape s, {required bool text, required bool table, required PptxRun run}) => [
            if (text && _editing == null) _button('pres-edit-text', 'Text bearbeiten', Icons.edit, () => _startEdit(_selected!)),
            if (_editing != null) ...[
              _button('pres-edit-done', 'Text fertig', Icons.check, _endEdit),
              _button('pres-outdent', 'Ausrücken', Icons.format_indent_decrease, () => _rich!.indent(-1)),
              _button('pres-indent', 'Einrücken', Icons.format_indent_increase, () => _rich!.indent(1)),
            ],
            if (table && s.link.isEmpty) _button('pres-edit-table', 'Tabelle bearbeiten', Icons.edit_note, () => _editTable(_selected!)),
            PopupMenuButton<String>(
              key: const Key('pres-font'),
              tooltip: 'Schriftart',
              icon: const Icon(Icons.font_download_outlined),
              onSelected: _font,
              itemBuilder: (_) => [
                CheckedPopupMenuItem(value: '', checked: run.font == null, child: const Text('Standard')),
                for (final e in PresFonts.names.entries)
                  CheckedPopupMenuItem(value: e.key, checked: run.font == e.key, child: Text(e.value, style: TextStyle(fontFamily: e.key))),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'all', child: Text('Diese Schrift für alle Folien')),
              ],
            ),
            _button('pres-smaller', 'Schrift kleiner', Icons.text_decrease, () => _style(run: (r) => _with(r, size: (r.size - 2).clamp(8, 200)))),
            _button('pres-larger', 'Schrift größer', Icons.text_increase, () => _style(run: (r) => _with(r, size: (r.size + 2).clamp(8, 200)))),
            _button('pres-bold', 'Fett', Icons.format_bold, () => _style(run: (r) => _with(r, bold: !run.bold)), active: run.bold),
            _button('pres-italic', 'Kursiv', Icons.format_italic, () => _style(run: (r) => _with(r, italic: !run.italic)), active: run.italic),
            // Ohne Markierung färbt sich das ganze Feld. Die Markierung wird gemerkt,
            // weil das Menü dem Textfeld den Fokus nimmt.
            _colorMenu('pres-color', 'Schriftfarbe', Icons.format_color_text, (c) {
              if (c == null) return;
              final rich = _rich, marked = _marked;
              if (rich != null && marked != null && marked.isValid && marked.end <= rich.text.length) rich.selection = marked;
              _style(run: (r) => _with(r, color: c), allIfCollapsed: true);
            }, onOpened: () => _marked = _rich?.selection),
            _button('pres-align', 'Ausrichtung', Icons.format_align_center, () => _style(align: (a) => (a + 1) % 3)),
            if (text) ...[
              _button('pres-bullets', 'Aufzählung', Icons.format_list_bulleted, () => _list(PresOps.toggleBullets), active: _rich != null ? _rich!.currentLine.bullet != null && !RegExp(r'^\d+\.$').hasMatch(_rich!.currentLine.bullet!) : s.paras.isNotEmpty && s.paras.every(PresOps.isBulleted)),
              _button('pres-numbers', 'Nummerierung', Icons.format_list_numbered, () => _list(PresOps.toggleNumbers), active: _rich != null ? RegExp(r'^\d+\.$').hasMatch(_rich!.currentLine.bullet ?? '') : s.paras.isNotEmpty && s.paras.every(PresOps.isNumbered)),
              _colorMenu('pres-fill', 'Füllfarbe', Icons.square_rounded, (c) {
                _remember();
                _setShape(_selected!, _slide.shapes[_selected!].copyWith(fill: c, clearFill: c == null));
              }, none: true),
            ],

  ];

  List<Widget> _objectTools(PptxShape s) => [
            if (!_editingMaster)
              PopupMenuButton<String>(
                key: const Key('pres-anim'),
                tooltip: 'Animation',
                icon: Icon(Icons.auto_awesome_motion_outlined, color: s.anim.isEmpty ? null : Colors.blue),
                onSelected: _animate,
                itemBuilder: (_) => [
                  for (final e in _anims.entries) CheckedPopupMenuItem(value: e.key, checked: s.anim == e.key, child: Text(e.value)),
                  if (s.anim.isNotEmpty) ...[
                    const PopupMenuDivider(),
                    for (final e in _speeds.entries) CheckedPopupMenuItem(value: 'ms:${e.key}', checked: s.animMs == e.key, child: Text(e.value)),
                  ],
                ],
              ),
            if (s.kind == PptxKind.table)
              PopupMenuButton<String>(
                key: const Key('pres-table-style'),
                tooltip: 'Tabelle gestalten',
                icon: const Icon(Icons.table_rows_outlined),
                onSelected: (v) {
                  final i = _selected, t = _shape?.table;
                  if (i == null || t == null) return;
                  _endEdit();
                  _remember();
                  _setShape(i, _slide.shapes[i].copyWith(table: PresOps.styleTable(t, v)));
                },
                itemBuilder: (_) => [for (final e in PresOps.tableStyles.entries) PopupMenuItem(value: e.key, child: Text(e.value.label))],
              ),
            if (s.link.isNotEmpty) ...[
              _button('pres-link-refresh', 'Verknüpfung aktualisieren', Icons.sync, () => unawaited(_refreshLinks(report: true))),
              _button('pres-unlink', 'Verknüpfung lösen', Icons.link_off, _unlink),
            ],
            _button('pres-front', 'Nach vorne', Icons.flip_to_front, () => _toFront(true)),
            _button('pres-back', 'Nach hinten', Icons.flip_to_back, () => _toFront(false)),
            _button('pres-delete', 'Objekt löschen', Icons.delete_outline, _deleteShape),

  ];

  /// Verteilt Knöpfe auf zwei Zeilen einer Menüband-Gruppe, mit etwas Luft dazwischen.
  static RibbonGroup _two(String label, List<Widget> tools) {
    final spaced = [for (final t in tools) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: t)];
    final half = (spaced.length + 1) ~/ 2;
    return RibbonGroup(label, [spaced.sublist(0, half), if (spaced.length > half) spaced.sublist(half)]);
  }

  static const _paragraphKeys = {'pres-align', 'pres-bullets', 'pres-numbers', 'pres-fill', 'pres-outdent', 'pres-indent'};

  Widget _toolbar() {
    final s = _shape;
    final text = s != null && (s.kind == PptxKind.text || s.kind == PptxKind.shape);
    final table = s != null && s.kind == PptxKind.table;
    final run = _firstRun;
    final chars = text || table ? _textTools(s, text: text, table: table, run: run) : const <Widget>[];
    final object = s != null ? _objectTools(s) : const <Widget>[];
    if (!useRibbon(context)) {
      const gap = SizedBox(height: 24, child: VerticalDivider());
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [..._insertTools(), ..._slideTools(), if (chars.isNotEmpty) gap, ...chars, if (object.isNotEmpty) gap, ...object]),
      );
    }
    // Was zum ausgewählten Objekt gehört, steht vorn.
    return Ribbon(
      id: 'pres',
      quick: slimEditor(context)
          ? [
              _button('pres-search', 'Suchen', Icons.search, _search),
              _button('pres-undo', 'Rückgängig', Icons.undo, _undo.isEmpty ? null : _undoLast),
              _button('pres-present', 'Vollbild-Präsentation', Icons.slideshow, () => _present(false)),
              _button('pres-second', 'Auf zweiten Bildschirm', Icons.cast, () => _present(true)),
            ]
          : const [],
      tabs: [
        RibbonTab('Start', [
          if (chars.isNotEmpty) ...[
            _two('Schrift', [for (final w in chars) if (!_paragraphKeys.contains((w.key as ValueKey<String>?)?.value)) w]),
            _two('Absatz', [for (final w in chars) if (_paragraphKeys.contains((w.key as ValueKey<String>?)?.value)) w]),
          ],
          if (object.isNotEmpty) _two('Objekt', object),
          RibbonGroup('Einfügen', const [], big: _insertTools(big: true)),
          if (!_editingMaster) RibbonGroup('Folie', const [], big: _slideTools(big: true)),
        ]),
        RibbonTab('Datei', [
          if (slimEditor(context))
            RibbonGroup('Datei', const [], big: [
              ribbonBig(Icons.note_add_outlined, 'Neu …', () => unawaited(newEditorFile(context, sheet: false, pres: true, path: widget.path)), key: const Key('rb-new')),
              ribbonBig(Icons.folder_open_outlined, 'Öffnen', () => unawaited(openEditorFile(context, sheet: false, pres: true)), key: const Key('rb-open')),
              ribbonBig(Icons.close, 'Schließen', _closeSelf, key: const Key('rb-close')),
            ]),
          RibbonGroup('Ausgabe', [
            [
              ribbonAction(Icons.print_outlined, 'Drucken', () => _export('print')),
              ribbonAction(Icons.picture_as_pdf_outlined, 'PDF', () => _export('pdf')),
              ribbonAction(Icons.bookmark_add_outlined, 'Als Vorlage', _saveTemplate),
            ],
            [
              ribbonAction(Icons.share_outlined, '.pptx', () => _export('pptx')),
              ribbonAction(Icons.share_outlined, '.odp', () => _export('odp')),
              ribbonAction(Icons.file_open_outlined, 'Folien einfügen', () => _export('import')),
            ],
          ]),
        ]),
        RibbonTab('Einfügen', [RibbonGroup('Einfügen', const [], big: _insertTools(big: true))]),
        RibbonTab('Entwurf', [RibbonGroup('Folie', const [], big: _slideTools(big: true))]),
        RibbonTab('Präsentation', [
          RibbonGroup('Zeigen', [
            [
              ribbonAction(Icons.slideshow, 'Vollbild', () => _present(false)),
              ribbonAction(Icons.cast, 'Zweiter Bildschirm', () => _present(true)),
            ],
          ]),
        ]),
      ],
    );
  }

  void _closeSelf() {
    final f = OpenDocs.files.where((f) => f.path == widget.path && f.pres).firstOrNull;
    if (f != null) closeTab(context, f, current: true);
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
                    onTap: () {
                      _endEdit();
                      setState(() => _selected = null);
                    },
                    child: PptxSlideView(deck: _editingMaster ? PptxDeck(width: _width, height: _height, slides: _slides) : _deck, slide: _shownSlide),
                  ),
                ),
                for (var i = 0; i < _slide.shapes.length; i++) _handle(i, k),
                if (_shape != null && _editing == null) _resizer(_selected!, k),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Die Folie ohne den Text, der gerade im Textfeld steht.
  PptxSlide get _shownSlide {
    final i = _editing;
    if (i == null) return _slide;
    return _slide.copyWith(shapes: List.of(_slide.shapes)..[i] = _slide.shapes[i].copyWith(paras: const []));
  }

  /// Unsichtbare Fläche über einem Objekt: antippen wählt, ziehen verschiebt.
  Widget _handle(int i, double k) {
    final s = _slide.shapes[i];
    final active = i == _selected;
    final empty = s.kind == PptxKind.text && !s.hasText;
    final canText = s.kind == PptxKind.text || s.kind == PptxKind.shape;
    if (i == _editing) {
      return Positioned(
        key: Key('pres-shape-$i'),
        left: s.x * k,
        top: s.y * k,
        width: (s.w * k).clamp(40, double.infinity),
        height: (s.h * k).clamp(24, double.infinity),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: Border.all(color: Colors.blue, width: 2)),
          child: PresTextField(shape: s, controller: _rich!, focus: _textFocus, k: k),
        ),
      );
    }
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
            _startEdit(i);
          } else if (active && s.table != null && s.link.isEmpty) {
            unawaited(_editTable(i));
          } else {
            _endEdit();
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
          final maxW = (_width - now.x).clamp(20.0, _width), maxH = (_height - now.y).clamp(20.0, _height);
          var w = (now.w + d.delta.dx / k).clamp(20.0, maxW);
          var h = (now.h + d.delta.dy / k).clamp(20.0, maxH);
          // Bilder behalten ihr Seitenverhältnis.
          if (now.kind == PptxKind.image && now.w > 0) {
            h = w * now.h / now.w;
            if (h > maxH) {
              w = maxH * now.w / now.h;
              h = maxH;
            }
          }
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
              itemBuilder: (_) => _slideItems(i),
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
          // Lang drücken und ziehen verschiebt, lang drücken und loslassen öffnet das Menü.
          child: Listener(
            onPointerDown: (e) {
              _pressAt = e.position;
              _pressMoved = 0;
            },
            onPointerMove: (e) {
              final from = _pressAt;
              if (from == null) return;
              final d = (e.position - from).distance;
              if (d > _pressMoved) _pressMoved = d;
            },
            child: ReorderableListView.builder(
              scrollDirection: axis,
              buildDefaultDragHandles: false,
              itemCount: _slides.length,
              onReorderItem: _moveSlide,
              onReorderStart: (i) => _dragFrom = i,
              onReorderEnd: (_) {
                final i = _dragFrom, at = _pressAt;
                _dragFrom = null;
                if (i != null && at != null && _pressMoved < 18) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) unawaited(_slideMenuAt(i, at));
                  });
                }
              },
              itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                key: ValueKey((identityHashCode(_slides[i]), i)),
                index: i,
                child: _thumb(i, 150),
              ),
            ),
          ),
        ),
        add,
      ],
    );
  }

  Widget _body() {
    final head = [
        if (_editingMaster)
          Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Row(
              children: [
                const SizedBox(width: 12),
                const Expanded(child: Text('Masterfolie: liegt hinter jeder Folie.')),
                TextButton(key: const Key('pres-master-remove'), onPressed: _removeMaster, child: const Text('Entfernen')),
                FilledButton(key: const Key('pres-master-done'), onPressed: _closeMaster, child: const Text('Fertig')),
                const SizedBox(width: 8),
              ],
            ),
          ),
        _toolbar(),
        if (slimEditor(context)) OpenDocsBar(path: widget.path, sheet: false, pres: true),
    ];
    final content = [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: _selected == null && _editing == null && !_editingMaster ? _swipe : null,
            child: Padding(padding: const EdgeInsets.all(12), child: _canvas()),
          ),
        ),
        if (!_editingMaster && _editing == null)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _button('pres-prev-slide', 'Vorherige Folie', Icons.chevron_left, _page > 0 ? () => _goto(_page - 1) : null),
              TextButton(key: const Key('pres-counter'), onPressed: _jump, child: Text('${_page + 1} / ${_slides.length}')),
              _button('pres-next-slide', 'Nächste Folie', Icons.chevron_right, _page < _slides.length - 1 ? () => _goto(_page + 1) : null),
            ],
          ),
        if (!_editingMaster && _editing == null) Padding(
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
    ];
    final main = Column(children: content);
    return LayoutBuilder(
      builder: (_, box) => Column(
        children: [
          ...head,
          Expanded(
            child: _editingMaster
                ? main
                : box.maxWidth >= 600
                ? Row(children: [SizedBox(width: 160, child: _strip(Axis.vertical)), const VerticalDivider(width: 1), Expanded(child: main)])
                : Column(children: [Expanded(child: main), if (_editing == null) SizedBox(height: 100, child: _strip(Axis.horizontal))]),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.path.substring(widget.path.lastIndexOf('/') + 1);
    return Scaffold(
      appBar: slimEditor(context) && _loaded ? null : AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_loaded) ...[
            _button('pres-search', 'Suchen', Icons.search, _search),
            _button('pres-undo', 'Rückgängig', Icons.undo, _undo.isEmpty ? null : _undoLast),
            _button('pres-present', 'Vollbild-Präsentation', Icons.slideshow, () => _present(false)),
            _button('pres-second', 'Auf zweiten Bildschirm', Icons.cast, () => _present(true)),
            _button('pres-template', 'Als Vorlage speichern', Icons.bookmark_add_outlined, _saveTemplate),
            PopupMenuButton<String>(
              key: const Key('pres-files'),
              tooltip: 'Drucken, exportieren, importieren',
              onSelected: _export,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'print', child: Text('Drucken')),
                PopupMenuItem(value: 'pdf', child: Text('Als PDF exportieren')),
                PopupMenuItem(value: 'pptx', child: Text('Als .pptx exportieren')),
                PopupMenuItem(value: 'odp', child: Text('Als OpenDocument (.odp) exportieren')),
                PopupMenuItem(value: 'import', child: Text('Folien aus Datei einfügen')),
              ],
            ),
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
