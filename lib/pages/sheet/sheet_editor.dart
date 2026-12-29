import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/data/extern/extern_files.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'package:saber/data/text_find.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:saber/data/sheet/sheet_filter.dart';
import 'package:saber/data/sheet/sheet_link.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:saber/components/open_docs_bar.dart';
import 'package:saber/components/file_actions.dart';
import 'package:saber/components/scroll_rail.dart';
import 'package:saber/data/open_docs.dart';
import 'package:saber/components/ribbon.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';
import 'package:saber/pages/sheet/pivot_dialog.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/pages/document/doc_image_picker.dart';
import 'package:saber/data/sheet/sheet_spell.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/data/ai/ai_rework.dart';
import 'package:saber/data/ai/ai_tasks.dart';
import 'package:saber/pages/ai/ai_create_dialog.dart';
import 'package:saber/pages/ai/ai_dialog.dart';
import 'package:saber/pages/ai/ai_rework_dialog.dart';
import 'package:saber/pages/sheet/validation_dialog.dart';
import 'package:saber/data/sheet/sheet_validation.dart';
import 'package:saber/pages/sheet/chart_dialog.dart';
import 'package:saber/data/sheet/sheet_pdf.dart';
import 'package:saber/data/sheet/sheet_series.dart';
import 'package:saber/pages/sheet/cond_dialog.dart';
import 'package:saber/pages/sheet/print_dialog.dart';
import 'package:saber/pages/sheet/sheet_grid.dart';
import 'package:saber/pages/sheet/sort_filter_dialogs.dart';
import 'package:saber/pages/sheet/spell_dialog.dart';

class _ClipCell {
  const _ClipCell(this.raw, this.style, [this.val = '']);
  final String raw;
  final CellStyle style;

  /// Berechneter Wert als eintippbarer Text (für „Nur Werte“).
  final String val;
}

class _Clip {
  const _Clip(this.cells, this.c1, this.r1);
  final List<List<_ClipCell>> cells;
  final int c1, r1;
}

const _palette = <int>[
  0xFFFFFFFF, 0xFFEEEEEE, 0xFFBDBDBD, 0xFF757575, 0xFF212121,
  0xFFFFCDD2, 0xFFEF5350, 0xFFB71C1C, 0xFFFFE0B2, 0xFFFF9800,
  0xFFFFF59D, 0xFFFFEB3B, 0xFFC8E6C9, 0xFF43A047, 0xFF1B5E20,
  0xFFB3E5FC, 0xFF29B6F6, 0xFF0D47A1, 0xFFD1C4E9, 0xFF7E57C2,
];

/// Editor für Feder-Tabellen: Gitter, Formelleiste, Blätter, Formate.
class SheetEditorPage extends StatefulWidget {
  const SheetEditorPage({
    super.key,
    required this.path,
    this.initial,
    this.persist = true,
  });

  final String path;

  /// Für Tests: vorgegebene Arbeitsmappe statt Laden, ohne Speichern.
  final Workbook? initial;
  final bool persist;

  @override
  State<SheetEditorPage> createState() => _SheetEditorPageState();
}

class _SheetEditorPageState extends State<SheetEditorPage> {
  final _mirror = ScreenMirror();

  Workbook? _wb;
  var _si = 0;

  // Auswahl: Anker (_ac,_ar) und bewegliche Ecke (_ec,_er)
  var _ac = 0, _ar = 0, _ec = 0, _er = 0;
  var _cols = 26, _rows = 60;
  var _zoom = 1.0;

  final _hc = ScrollController();
  final _vc = ScrollController();
  final _fx = TextEditingController();
  late final _fxFocus = FocusNode(onKeyEvent: _onFxKey);
  final _keys = FocusNode();
  var _editing = false;
  var _editSheet = 0;
  var _lastRefStart = -1, _lastRefEnd = -1;

  Timer? _timer;
  var _dirty = false;
  var _saving = false;

  /// Letzter laufende Schreibvorgang.
  Future<void> _written = Future.value();
  final _undo = <String>[];
  final _redo = <String>[];
  var _vp = Size.zero;

  GridGeom? _g;
  var _gRev = -1;
  var _gSi = -1;

  _Clip? _clip;
  var _clipText = '';
  CellRange? _drag;

  // Diagramme: Auswahl und Ziehen
  int? _chartSel;
  int? _imageSel;
  ({int hx, int hy, bool turn, Offset start, Rect orig})? _imageDrag;

  /// Fläche des Gitters, um Fingerpositionen umzurechnen.
  final _gridKey = GlobalKey();

  /// Bilddaten der Rückgängig-Schritte, jedes Bild nur einmal.
  final _imagePool = <Uint8List>[];
  ({bool resize, Offset start, Rect orig})? _chartDrag;
  ({int c, int r})? _dragAnchor;
  Timer? _autoTimer;
  var _lastPtr = Offset.zero;

  String get _title => widget.path.split('/').last;

  @override
  void initState() {
    super.initState();
    EditSessions.open(widget.path);
    _hc.addListener(_onScroll);
    _vc.addListener(_onScroll);
    // Text und Cursor bestimmen, ob gerade ein Bezug eingefügt werden kann.
    _fx.addListener(() {
      if (mounted && _editing && _formulaMode) setState(() {});
    });
    _fxFocus.addListener(() {
      if (_fxFocus.hasFocus && !_editing && _wb != null) {
        if (_deny((c1: _ac, r1: _ar, c2: _ac, r2: _ar))) {
          // Gesperrte Zelle: kein Bearbeitungsmodus, Tastatur wieder weg.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_editing) _fxFocus.unfocus();
          });
          return;
        }
        setState(() {
          _editing = true;
          _editSheet = _si;
        });
      }
    });
    _load();
  }

  Future<void> _load() async {
    final wb = widget.initial ?? await Sheets.load(widget.path);
    if (!mounted) return;
    setState(() {
      _wb = wb;
      _si = wb.active >= 0 && wb.active < wb.sheets.length ? wb.active : 0;
      _fitSize();
      _syncField();
    });
    _scheduleSpell();
  }

  void _fitSize() {
    final sh = _wb!.sheets[_si];
    _cols = math.max(26, sh.maxCol + 8);
    _rows = math.max(60, sh.maxRow + 30);
  }

  @override
  void dispose() {
    _mirror.dispose();
    _timer?.cancel();
    _spellTimer?.cancel();
    _autoTimer?.cancel();
    if (_editing && _wb != null) _applyEdit();
    if (_dirty && _wb != null && widget.persist) {
      final write = Sheets.save(widget.path, _wb!).then((_) {}, onError: (Object _) {});
      _written = Future.wait([_written, write]);
    }
    EditSessions.close(widget.path, _written);
    _hc.dispose();
    _vc.dispose();
    _fx.dispose();
    _fxFocus.dispose();
    _keys.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ Speichern

  void _touch() {
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), _save);
    _scheduleSpell();
  }

  // ------------------------------------------------ Rechtschreibung (Wellenlinien)

  Map<int, ({String raw, List<SpellIssue> issues})> _spell = const {};
  var _spellLive = true;
  var _spellSi = -1;
  var _spellGen = 0;
  var _spellBusy = false;
  Timer? _spellTimer;

  void _scheduleSpell() {
    if (!_spellLive || _wb == null) return;
    _spellTimer?.cancel();
    _spellTimer = Timer(const Duration(milliseconds: 700), _runSpell);
  }

  Future<void> _runSpell() async {
    final wb = _wb;
    if (wb == null || !mounted || !_spellLive) return;
    final gen = ++_spellGen;
    final si = _si;
    final items = [
      for (final e in wb.sheets[si].cells.entries)
        if (isSpellText(e.value.raw)) (e.key, e.value.raw),
    ];
    final out = <int, ({String raw, List<SpellIssue> issues})>{};
    _spellBusy = true;
    try {
      for (final it in items.take(1500)) {
        final issues = await SpellCheck.check(it.$2);
        if (gen != _spellGen || !mounted) return;
        if (issues.isNotEmpty) out[it.$1] = (raw: it.$2, issues: issues);
      }
    } catch (_) {
      // Wörterbuch nicht ladbar: keine Wellenlinien, aber auch kein Absturz
    } finally {
      _spellBusy = false;
    }
    if (gen != _spellGen || !mounted) return;
    setState(() {
      _spell = out;
      _spellSi = si;
    });
  }

  Future<void> _save() async {
    final wb = _wb;
    if (wb == null || !_dirty || _saving) return;
    if (!widget.persist) {
      _dirty = false;
      if (mounted) setState(() {});
      return;
    }
    _saving = true;
    _dirty = false;
    try {
      final write = Sheets.save(widget.path, wb);
      _written = write.then((_) {}, onError: (Object _) {});
      await write;
    } finally {
      _saving = false;
    }
    if (_dirty) unawaited(_save());
    if (mounted) setState(() {});
  }

  void _pushUndo() {
    _undo.add(_wb!.toJsonString(imagePool: _imagePool));
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _undoRedo(bool undo) {
    final from = undo ? _undo : _redo;
    final to = undo ? _redo : _undo;
    if (from.isEmpty) return;
    _cancelEdit();
    to.add(_wb!.toJsonString(imagePool: _imagePool));
    final wb = Workbook.fromJsonString(from.removeLast(), imagePool: _imagePool);
    _imageSel = null;
    setState(() {
      _wb = wb;
      if (_si >= wb.sheets.length) _si = wb.sheets.length - 1;
      _fitSize();
      _syncField();
    });
    _touch();
  }

  void _snack(String text) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
  }

  // ------------------------------------------------------------ Geometrie

  GridGeom get _geom {
    final wb = _wb!;
    final g = _g;
    if (g == null ||
        _gRev != wb.rev ||
        _gSi != _si ||
        g.cols != _cols ||
        g.rows != _rows ||
        g.zoom != _zoom) {
      _g = GridGeom(wb, _si, _cols, _rows, _zoom);
      _gRev = wb.rev;
      _gSi = _si;
    }
    return _g!;
  }

  CellRange get _rng => (
    c1: math.min(_ac, _ec),
    r1: math.min(_ar, _er),
    c2: math.max(_ac, _ec),
    r2: math.max(_ar, _er),
  );

  /// Eine einzelne Zelle (auch eine verbundene) ist ausgewählt.
  bool get _single {
    if (_ac == _ec && _ar == _er) return true;
    final m = _wb?.sheets[_si].mergeAt(_ac, _ar);
    return m != null && m.c1 == _rng.c1 && m.r1 == _rng.r1 && m.c2 == _rng.c2 && m.r2 == _rng.r2;
  }

  void _onScroll() {
    if (!_vc.hasClients || !_hc.hasClients || _wb == null) return;
    var grow = false;
    if (_vc.position.pixels > _vc.position.maxScrollExtent - 200 && _rows < 20000) {
      _rows += 40;
      grow = true;
    }
    if (_hc.position.pixels > _hc.position.maxScrollExtent - 200 && _cols < 702) {
      _cols += 6;
      grow = true;
    }
    if (grow) setState(() {});
  }

  void _ensureSize(int c, int r) {
    if (c >= _cols - 3) _cols = math.min(702, c + 8);
    if (r >= _rows - 5) _rows = r + 30;
  }

  void _ensureVisible([int? col, int? row]) {
    if (!_hc.hasClients || !_vc.hasClients || _vp == Size.zero) return;
    final g = _geom;
    final ec = col ?? _ec;
    final er = row ?? _er;
    final viewW = _vp.width - g.headW - g.fw;
    final viewH = _vp.height - g.headH - g.fh;
    final left = g.colPos[math.min(ec, g.cols)] - g.fw;
    final right = g.colPos[math.min(ec + 1, g.cols)] - g.fw;
    final top = g.rowPos[math.min(er, g.rows)] - g.fh;
    final bottom = g.rowPos[math.min(er + 1, g.rows)] - g.fh;
    var ox = _hc.offset;
    var oy = _vc.offset;
    if (ec >= g.fc) {
      if (left < ox) {
        ox = left;
      } else if (right > ox + viewW) {
        ox = right - viewW;
      }
    }
    if (er >= g.fr) {
      if (top < oy) {
        oy = top;
      } else if (bottom > oy + viewH) {
        oy = bottom - viewH;
      }
    }
    if (ox != _hc.offset) _hc.jumpTo(ox.clamp(0.0, _hc.position.maxScrollExtent));
    if (oy != _vc.offset) _vc.jumpTo(oy.clamp(0.0, _vc.position.maxScrollExtent));
  }

  // ------------------------------------------------------------ Auswahl

  String get _rangeName {
    final r = _rng;
    if (_single) return cellName(_ac, _ar);
    return '${cellName(r.c1, r.r1)}:${cellName(r.c2, r.r2)}';
  }

  void _syncField() {
    final wb = _wb;
    if (wb == null) return;
    _fx.text = wb.rawAt(_si, _ac, _ar);
  }

  void _select(int c, int r, {bool extend = false}) {
    c = c.clamp(0, 16383);
    r = r.clamp(0, 1048575);
    _ensureSize(c, r);
    setState(() {
      if (extend) {
        _ec = c;
        _er = r;
      } else {
        _ac = _ec = c;
        _ar = _er = r;
        final m = _wb?.sheets[_si].mergeAt(c, r);
        if (m != null) {
          _ac = m.c1;
          _ar = m.r1;
          _ec = m.c2;
          _er = m.r2;
        }
        _syncField();
      }
    });
    _ensureVisible();
  }

  // ------------------------------------------------------------ Bearbeiten

  void _applyEdit() {
    final wb = _wb!;
    final text = _closeParens(_fx.text);
    if (_editSheet < wb.sheets.length && text != wb.rawAt(_editSheet, _ac, _ar)) {
      final bad = wb.validateInput(_editSheet, _ac, _ar, text);
      if (bad != null) {
        final v = wb.validationAt(_editSheet, _ac, _ar);
        if (v != null && v.stop) {
          _snack(bad);
          _editing = false;
          _resetPointer();
          return;
        }
        final sheet = _editSheet, col = _ac, row = _ar;
        final m = ScaffoldMessenger.of(context);
        m.hideCurrentSnackBar();
        m.showSnackBar(
          SnackBar(persist: false, 
            content: Text(bad),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: 'Trotzdem übernehmen',
              onPressed: () {
                if (!mounted || sheet >= wb.sheets.length) return;
                _pushUndo();
                wb.setInput(sheet, col, row, text);
                _touch();
                setState(_syncField);
              },
            ),
          ),
        );
        _editing = false;
        _resetPointer();
        return;
      }
      _pushUndo();
      wb.setInput(_editSheet, _ac, _ar, text);
      _touch();
    }
    _editing = false;
    _resetPointer();
  }

  /// Ergänzt fehlende schließende Klammern am Ende einer Formel (wie Excel).
  static String _closeParens(String t) {
    if (!t.startsWith('=')) return t;
    var open = 0;
    var inStr = false;
    for (var i = 0; i < t.length; i++) {
      final ch = t[i];
      if (ch == '"') {
        inStr = !inStr;
      } else if (!inStr) {
        if (ch == '(') open++;
        if (ch == ')' && open > 0) open--;
      }
    }
    return inStr || open == 0 ? t : t + ')' * open;
  }

  void _commit({bool moveDown = false}) {
    if (!_editing) return;
    _applyEdit();
    _fxFocus.unfocus();
    _si = math.min(_editSheet, _wb!.sheets.length - 1);
    if (moveDown) {
      _select(_ac, _ar + 1);
    } else {
      setState(_syncField);
    }
    _keys.requestFocus();
  }

  void _cancelEdit() {
    if (!_editing) return;
    _editing = false;
    _fxFocus.unfocus();
    _si = math.min(_editSheet, _wb!.sheets.length - 1);
    setState(_syncField);
  }

  void _startEdit({String? initial}) {
    if (_wb == null) return;
    if (_deny((c1: _ac, r1: _ar, c2: _ac, r2: _ar))) return;
    setState(() {
      _editing = true;
      _editSheet = _si;
      _lastRefStart = _lastRefEnd = -1;
      _resetPointer();
      if (initial != null) {
        _fx.value = TextEditingValue(
          text: initial,
          selection: TextSelection.collapsed(offset: initial.length),
        );
      } else {
        _fx.selection = TextSelection.collapsed(offset: _fx.text.length);
      }
    });
    _fxFocus.requestFocus();
  }

  bool get _formulaMode => _editing && _fx.text.startsWith('=');

  /// Steht der Cursor an einer Stelle, an der ein Bezug stehen kann?
  bool get _refSlot {
    if (!_formulaMode) return false;
    final sel = _fx.selection;
    if (!sel.isValid) return false;
    if (_lastRefEnd == sel.start && _lastRefStart >= 0) return true;
    final t = _fx.text;
    var j = sel.start - 1;
    while (j >= 0 && t[j] == ' ') {
      j--;
    }
    if (j < 0) return false;
    return '=+-*/^(;:<>&,'.contains(t[j]);
  }

  void _insertRef(String ref) {
    final t = _fx.text;
    final sel = _fx.selection;
    var start = sel.start;
    if (_lastRefEnd == sel.start && _lastRefStart >= 0) start = _lastRefStart;
    final end = sel.start;
    final text = t.replaceRange(start, end, ref);
    _lastRefStart = start;
    _lastRefEnd = start + ref.length;
    _fx.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: _lastRefEnd),
    );
    setState(() {});
  }

  String _refFor(int c, int r) {
    final n = cellName(c, r);
    if (_si == _editSheet) return n;
    return '${quoteSheetName(_wb!.sheets[_si].name)}!$n';
  }

  void _onFieldChanged(String _) {
    _lastRefStart = _lastRefEnd = -1;
    _resetPointer();
  }

  // ------------------------------------------------ Zeigen mit der Tastatur

  ({int c, int r})? _ptr, _ptrAnchor;
  var _ptrFree = false;

  void _resetPointer() {
    _ptr = _ptrAnchor = null;
    _ptrFree = false;
    if (_drag != null && _dragAnchor == null) _drag = null;
  }

  CellRange get _ptrRange {
    final a = _ptrAnchor ?? _ptr!;
    final b = _ptr!;
    return (
      c1: math.min(a.c, b.c),
      r1: math.min(a.r, b.r),
      c2: math.max(a.c, b.c),
      r2: math.max(a.r, b.r),
    );
  }

  String _rangeRef(CellRange r) {
    final a = _refFor(r.c1, r.r1);
    return r.c1 == r.c2 && r.r1 == r.r2 ? a : '$a:${cellName(r.c2, r.r2)}';
  }

  /// Pfeiltasten in einer Formel: Zeiger bewegen (Umschalt = Bereich aufziehen,
  /// Strg = Zeiger frei bewegen, Enter fügt ihn dann als neues Argument ein).
  void _pointMove(int dc, int dr, {required bool shift, required bool ctrl}) {
    final base = _ptr ?? (c: _ac, r: _ar);
    final np = (c: math.max(0, base.c + dc), r: math.max(0, base.r + dr));
    _ensureSize(np.c, np.r);
    if (ctrl) _ptrFree = true;
    _ptrAnchor = shift ? (_ptrAnchor ?? base) : np;
    _ptr = np;
    _drag = _ptrRange;
    if (!_ptrFree) {
      _insertRef(_rangeRef(_ptrRange));
    } else {
      setState(() {});
    }
    _ensureVisible(np.c, np.r);
  }

  /// Enter bei frei bewegtem Zeiger: Bezug als neues Argument einsetzen.
  void _pointAccept() {
    final ref = _rangeRef(_ptrRange);
    final t = _fx.text;
    final at = _fx.selection.isValid ? _fx.selection.start : t.length;
    var j = at - 1;
    while (j >= 0 && t[j] == ' ') {
      j--;
    }
    final needSep = j >= 0 && !'=+-*/^(;:<>&,'.contains(t[j]);
    final ins = (needSep ? ';' : '') + ref;
    _lastRefStart = at + (needSep ? 1 : 0);
    _lastRefEnd = at + ins.length;
    _fx.value = TextEditingValue(
      text: t.replaceRange(at, at, ins),
      selection: TextSelection.collapsed(offset: _lastRefEnd),
    );
    _ptrFree = false;
    setState(() {});
  }

  KeyEventResult _onFxKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || _wb == null || !_refMode) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final hk = HardwareKeyboard.instance;
    var dc = 0, dr = 0;
    if (key == LogicalKeyboardKey.arrowDown) {
      dr = 1;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      dr = -1;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      dc = -1;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      dc = 1;
    } else if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) &&
        _ptrFree &&
        _ptr != null) {
      _pointAccept();
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.escape && _ptrFree) {
      setState(_resetPointer);
      return KeyEventResult.handled;
    } else {
      return KeyEventResult.ignored;
    }
    _pointMove(
      dc,
      dr,
      shift: hk.isShiftPressed,
      ctrl: hk.isControlPressed || hk.isMetaPressed,
    );
    return KeyEventResult.handled;
  }

  // ------------------------------------------------------------ Gesten

  double get _ox => _hc.hasClients ? _hc.offset : 0.0;
  double get _oy => _vc.hasClients ? _vc.offset : 0.0;

  /// Inhaltskoordinate zu einer Bildschirmkoordinate (fixierte Streifen scrollen nicht).
  double _cx(double sx) {
    final v = sx - _geom.headW;
    return v < _geom.fw ? v : v + _ox;
  }

  double _cy(double sy) {
    final v = sy - _geom.headH;
    return v < _geom.fh ? v : v + _oy;
  }

  /// Bildschirmkoordinaten der Kanten von Spalte `c` bzw. Zeile `r`.
  double _sxL(int c) => _geom.headW + _geom.colPos[c] - (c < _geom.fc ? 0 : _ox);
  double _sxR(int c) => _geom.headW + _geom.colPos[c + 1] - (c < _geom.fc ? 0 : _ox);
  double _syT(int r) => _geom.headH + _geom.rowPos[r] - (r < _geom.fr ? 0 : _oy);
  double _syB(int r) => _geom.headH + _geom.rowPos[r + 1] - (r < _geom.fr ? 0 : _oy);

  ({int c, int r})? _cellAt(Offset p) {
    final g = _geom;
    if (p.dx < g.headW || p.dy < g.headH) return null;
    return (c: g.colAt(_cx(p.dx)), r: g.rowAt(_cy(p.dy)));
  }

  Rect _chartRect(SheetChart ch) {
    final g = _geom;
    final ox = _hc.hasClients ? _hc.offset : 0.0;
    final oy = _vc.hasClients ? _vc.offset : 0.0;
    return Rect.fromLTWH(g.headW + ch.x * _zoom - ox, g.headH + ch.y * _zoom - oy, ch.w * _zoom, ch.h * _zoom);
  }

  int? _chartAt(Offset p) {
    final g = _geom;
    if (p.dx < g.headW || p.dy < g.headH) return null;
    final charts = _wb!.sheets[_si].charts;
    for (var i = charts.length - 1; i >= 0; i--) {
      if (_chartRect(charts[i]).inflate(i == _chartSel ? 10 : 0).contains(p)) return i;
    }
    return null;
  }

  void _chartLongStart(int i, Offset p) {
    final ch = _wb!.sheets[_si].charts[i];
    final rect = _chartRect(ch);
    _pushUndo();
    HapticFeedback.selectionClick();
    setState(() {
      _chartSel = i;
      _chartDrag = (
        resize: (rect.bottomRight - p).distance < 36,
        start: p,
        orig: Rect.fromLTWH(ch.x, ch.y, ch.w, ch.h),
      );
    });
  }

  void _chartMove(Offset p) {
    final d = _chartDrag;
    final i = _chartSel;
    if (d == null || i == null || i >= _wb!.sheets[_si].charts.length) return;
    final ch = _wb!.sheets[_si].charts[i];
    final delta = (p - d.start) / _zoom;
    if (d.resize) {
      ch.w = math.max(120, d.orig.width + delta.dx);
      ch.h = math.max(90, d.orig.height + delta.dy);
    } else {
      ch.x = math.max(0, d.orig.left + delta.dx);
      ch.y = math.max(0, d.orig.top + delta.dy);
    }
    _wb!.chartChanged();
    setState(() {});
  }

  void _chartEnd() {
    if (_chartDrag == null) return;
    setState(() => _chartDrag = null);
    _touch();
  }

  Future<void> _insertChart() async {
    _commit();
    final wb = _wb!;
    final r = _rng;
    if (_single) {
      _snack('Markiere zuerst die Zellen mit den Daten (z. B. A1:C6).');
      return;
    }
    bool isText(int c, int rr) => wb.valueAt(_si, c, rr) is String;
    var header = false;
    for (var c = r.c1 + 1; c <= r.c2; c++) {
      if (isText(c, r.r1)) header = true;
    }
    var labels = false;
    for (var rr = r.r1 + 1; rr <= r.r2; rr++) {
      if (isText(r.c1, rr)) labels = true;
    }
    final ox = _hc.hasClients ? _hc.offset : 0.0;
    final oy = _vc.hasClients ? _vc.offset : 0.0;
    final ch = await showChartEditor(
      context,
      SheetChart(
        type: 'column',
        c1: r.c1,
        r1: r.r1,
        c2: r.c2,
        r2: r.r2,
        header: header,
        labels: labels,
        x: ox / _zoom + 24,
        y: oy / _zoom + 24,
      ),
      isNew: true,
    );
    if (ch == null) return;
    _pushUndo();
    wb.addChart(_si, ch);
    _touch();
    setState(() => _chartSel = wb.sheets[_si].charts.length - 1);
  }

  Future<void> _editChart() async {
    final i = _chartSel;
    if (i == null || i >= _wb!.sheets[_si].charts.length) return;
    final wb = _wb!;
    final old = wb.sheets[_si].charts[i];
    final ch = await showChartEditor(context, old, isNew: false);
    if (ch == null) return;
    _pushUndo();
    wb.sheets[_si].charts[i] = ch;
    wb.chartChanged();
    _touch();
    setState(() {});
  }

  void _deleteChart() {
    final i = _chartSel;
    if (i == null || i >= _wb!.sheets[_si].charts.length) return;
    _pushUndo();
    _wb!.removeChart(_si, i);
    _touch();
    setState(() => _chartSel = null);
  }

  // ------------------------------------------------------------ Bilder

  Rect _imageRect(SheetImage i) {
    final g = _geom;
    final ox = _hc.hasClients ? _hc.offset : 0.0;
    final oy = _vc.hasClients ? _vc.offset : 0.0;
    return Rect.fromLTWH(g.headW + i.x * _zoom - ox, g.headH + i.y * _zoom - oy, i.w * _zoom, i.h * _zoom);
  }

  int? _imageAt(Offset p) {
    final g = _geom;
    if (p.dx < g.headW || p.dy < g.headH) return null;
    final images = _wb!.sheets[_si].images;
    for (var i = images.length - 1; i >= 0; i--) {
      final rect = _imageRect(images[i]);
      final local = _turn(p - rect.center, -images[i].rot * math.pi / 180);
      if (local.dx.abs() <= rect.width / 2 && local.dy.abs() <= rect.height / 2) return i;
    }
    return null;
  }

  static Offset _turn(Offset o, double a) => Offset(o.dx * math.cos(a) - o.dy * math.sin(a), o.dx * math.sin(a) + o.dy * math.cos(a));

  SheetImage? get _selectedImage {
    final i = _imageSel;
    final images = _wb!.sheets[_si].images;
    return i == null || i >= images.length ? null : images[i];
  }

  /// Beginn eines Ziehens: verschieben, an einer Seite/Ecke verzerren ([hx], [hy] = -1, 0, 1) oder drehen.
  void _imageDragStart(Offset global, {int hx = 0, int hy = 0, bool turn = false}) {
    final image = _selectedImage;
    if (image == null) return;
    _pushUndo();
    HapticFeedback.selectionClick();
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    setState(() {
      _imageDrag = (hx: hx, hy: hy, turn: turn, start: box?.globalToLocal(global) ?? global, orig: Rect.fromLTWH(image.x, image.y, image.w, image.h));
    });
  }

  void _imageDragTo(Offset global) {
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    _imageMove(box?.globalToLocal(global) ?? global);
  }

  void _imageLongStart(int i, Offset p) {
    _pushUndo();
    HapticFeedback.selectionClick();
    final image = _wb!.sheets[_si].images[i];
    setState(() {
      _imageSel = i;
      _chartSel = null;
      _imageDrag = (hx: 0, hy: 0, turn: false, start: p, orig: Rect.fromLTWH(image.x, image.y, image.w, image.h));
    });
  }

  void _imageMove(Offset p) {
    final d = _imageDrag;
    final image = _selectedImage;
    if (d == null || image == null) return;
    final delta = (p - d.start) / _zoom;
    if (d.turn) {
      final v = p - _imageRect(image).center;
      var deg = (math.atan2(v.dy, v.dx) * 180 / math.pi + 90) % 360;
      // Nahe 0°, 90°, 180°, 270° rastet es ein.
      final near = (deg / 90).round() * 90.0;
      if ((deg - near).abs() < 5) deg = near % 360;
      image.rot = deg;
    } else if (d.hx == 0 && d.hy == 0) {
      image.x = math.max(0, d.orig.left + delta.dx);
      image.y = math.max(0, d.orig.top + delta.dy);
    } else {
      final a = image.rot * math.pi / 180;
      final local = _turn(delta, -a);
      final w = math.max(20.0, d.orig.width + d.hx * local.dx);
      final h = math.max(20.0, d.orig.height + d.hy * local.dy);
      // Die gegenüberliegende Seite bleibt stehen.
      final center = d.orig.center + _turn(Offset(d.hx * (w - d.orig.width) / 2, d.hy * (h - d.orig.height) / 2), a);
      image
        ..w = w
        ..h = h
        ..x = center.dx - w / 2
        ..y = center.dy - h / 2;
    }
    _wb!.chartChanged();
    setState(() {});
  }

  void _rotateImage() {
    final image = _selectedImage;
    if (image == null) return;
    _pushUndo();
    image.rot = ((image.rot / 90).floor() * 90 + 90) % 360;
    _wb!.chartChanged();
    _touch();
    setState(() {});
  }

  void _imageEnd() {
    if (_imageDrag == null) return;
    setState(() => _imageDrag = null);
    _touch();
  }

  Future<void> _insertImage() async {
    _commit();
    final picked = await pickDocImage(context, maxWidthPt: 300);
    if (picked == null || !mounted) return;
    final ox = _hc.hasClients ? _hc.offset : 0.0;
    final oy = _vc.hasClients ? _vc.offset : 0.0;
    final images = _wb!.sheets[_si].images;
    _pushUndo();
    images.add(SheetImage(bytes: picked.data, ext: picked.ext, x: ox / _zoom + 24, y: oy / _zoom + 24, w: 300, h: 300 * picked.hPt / math.max(1, picked.wPt)));
    _wb!.chartChanged();
    _touch();
    setState(() {
      _imageSel = images.length - 1;
      _chartSel = null;
    });
  }

  void _deleteImage() {
    final i = _imageSel;
    if (i == null || i >= _wb!.sheets[_si].images.length) return;
    _pushUndo();
    _wb!.sheets[_si].images.removeAt(i);
    _wb!.chartChanged();
    _touch();
    setState(() => _imageSel = null);
  }

  Widget _imageBar(ColorScheme cs) => Material(
    color: cs.secondaryContainer,
    child: Row(
      children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('Bild')),
        TextButton.icon(key: const Key('sheet-image-delete'), onPressed: _deleteImage, icon: const Icon(Icons.delete_outline), label: const Text('Löschen')),
        IconButton(key: const Key('sheet-image-rotate90'), tooltip: 'Um 90° drehen', onPressed: _rotateImage, icon: const Icon(Icons.rotate_90_degrees_cw_outlined)),
        const Expanded(child: Text('Punkte: Größe · Kreis oben: drehen', style: TextStyle(fontSize: 11), maxLines: 2)),
        IconButton(tooltip: 'Auswahl aufheben', icon: const Icon(Icons.close), onPressed: () => setState(() => _imageSel = null)),
      ],
    ),
  );

  Widget _picture(SheetImage i, ColorScheme cs) {
    if (!i.drawable) return ColoredBox(color: cs.surfaceContainerHighest, child: Center(child: Text('Bild (.${i.ext}) bleibt erhalten', textAlign: TextAlign.center)));
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth / math.max(0.05, 1 - i.cropL - i.cropR);
        final h = box.maxHeight / math.max(0.05, 1 - i.cropT - i.cropB);
        Widget child = ClipRect(
          child: Stack(
            children: [
              Positioned(
                left: -i.cropL * w,
                top: -i.cropT * h,
                width: w,
                height: h,
                child: Image.memory(i.bytes, fit: BoxFit.fill, gaplessPlayback: true, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
              ),
            ],
          ),
        );
        if (i.flipH || i.flipV) child = Transform.flip(flipX: i.flipH, flipY: i.flipV, child: child);
        return child;
      },
    );
  }

  Widget _imageLayer(GridGeom g, ColorScheme cs) {
    final images = _wb!.sheets[_si].images;
    return ClipRect(
      clipper: _BodyClip(g.headW, g.headH),
      child: Stack(
        children: [
          for (final (n, i) in images.indexed)
            Positioned.fromRect(
              rect: _imageRect(i),
              child: Transform.rotate(
                angle: i.rot * math.pi / 180,
                child: DecoratedBox(
                  key: Key('sheet-image-$n'),
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(border: n == _imageSel ? Border.all(color: cs.primary, width: 2) : null),
                  child: _picture(i, cs),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Anfasser des ausgewählten Bildes: acht Punkte, Drehgriff und ✕.
  Widget _imageHandles(GridGeom g, ColorScheme cs) {
    final image = _selectedImage;
    if (image == null || _editing) return const SizedBox.shrink();
    final rect = _imageRect(image);
    final a = image.rot * math.pi / 180;
    Offset at(double dx, double dy) => rect.center + _turn(Offset(dx, dy), a);
    final hw = rect.width / 2, hh = rect.height / 2;

    Widget spot(Offset c, Key key, Widget child, {GestureTapCallback? onTap, int hx = 0, int hy = 0, bool turn = false, double size = 36}) => Positioned(
      key: key,
      left: c.dx - size / 2,
      top: c.dy - size / 2,
      width: size,
      height: size,
      child: _EagerDrag(
        onTap: onTap,
        onStart: onTap != null ? null : (p) => _imageDragStart(p, hx: hx, hy: hy, turn: turn),
        onUpdate: onTap != null ? null : _imageDragTo,
        onEnd: onTap != null ? null : _imageEnd,
        child: Center(child: child),
      ),
    );

    Widget dot() => Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: cs.surface, shape: BoxShape.circle, border: Border.all(color: cs.primary, width: 3)),
    );
    Widget round(IconData icon, Color back, Color front) => Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(color: back, shape: BoxShape.circle),
      child: Icon(icon, size: 18, color: front),
    );
    // Drehgriff über dem Bild, am oberen Blattrand darunter; das ✕ bleibt immer im sichtbaren Teil.
    var turnAt = at(0, -hh - 36);
    if (turnAt.dy < g.headH + 16) turnAt = at(0, hh + 36);
    final corner = at(hw + 26, -hh - 26);
    return LayoutBuilder(
      builder: (_, box) => ClipRect(
        clipper: _BodyClip(g.headW, g.headH),
        child: Stack(
          children: [
            // Ziehen im Bild selbst verschiebt das ausgewählte Bild sofort.
            Positioned.fromRect(
              rect: rect,
              child: Transform.rotate(
                angle: a,
                child: _EagerDrag(onStart: _imageDragStart, onUpdate: _imageDragTo, onEnd: _imageEnd, child: const SizedBox.expand()),
              ),
            ),
            for (final (hx, hy) in const [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)])
              spot(at(hx * hw, hy * hh), Key('sheet-image-handle-$hx-$hy'), dot(), hx: hx, hy: hy),
            spot(turnAt, const Key('sheet-image-turn'), round(Icons.rotate_right, cs.primary, cs.onPrimary), turn: true, size: 40),
            spot(
              Offset(corner.dx.clamp(g.headW + 18, math.max(g.headW + 18, box.maxWidth - 18)), corner.dy.clamp(g.headH + 18, math.max(g.headH + 18, box.maxHeight - 18))),
              const Key('sheet-image-x'),
              round(Icons.close, cs.error, cs.onError),
              onTap: _deleteImage,
              size: 40,
            ),
          ],
        ),
      ),
    );
  }

  Widget _chartBar(ColorScheme cs) => Material(
    color: cs.secondaryContainer,
    child: Row(
      children: [
        const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('Diagramm')),
        TextButton.icon(onPressed: _editChart, icon: const Icon(Icons.edit_outlined), label: const Text('Ändern')),
        TextButton.icon(onPressed: _deleteChart, icon: const Icon(Icons.delete_outline), label: const Text('Löschen')),
        const Expanded(child: Text('Lang drücken und ziehen: verschieben, Ecke: Größe', style: TextStyle(fontSize: 11), maxLines: 2)),
        IconButton(tooltip: 'Auswahl aufheben', icon: const Icon(Icons.close), onPressed: () => setState(() => _chartSel = null)),
      ],
    ),
  );

  void _onTap(Offset p) {
    if (_wb == null) return;
    if (!_editing) {
      final ii = _imageAt(p);
      if (ii != null) {
        setState(() {
          _imageSel = ii;
          _chartSel = null;
        });
        return;
      }
      if (_imageSel != null) setState(() => _imageSel = null);
      final ci = _chartAt(p);
      if (ci != null) {
        setState(() => _chartSel = ci);
        return;
      }
      if (_chartSel != null) setState(() => _chartSel = null);
    }
    final g = _geom;
    if (p.dx < g.headW && p.dy < g.headH) {
      _commit();
      setState(() {
        _ac = 0;
        _ar = 0;
        _ec = _cols - 1;
        _er = _rows - 1;
        _syncField();
      });
      return;
    }
    if (p.dy < g.headH) {
      _commit();
      final c = g.colAt(_cx(p.dx));
      setState(() {
        _ac = c;
        _ar = 0;
        _ec = c;
        _er = _rows - 1;
        _syncField();
      });
      return;
    }
    if (p.dx < g.headW) {
      _commit();
      final r = g.rowAt(_cy(p.dy));
      setState(() {
        _ac = 0;
        _ar = r;
        _ec = _cols - 1;
        _er = r;
        _syncField();
      });
      return;
    }
    final cell = _cellAt(p)!;
    final flt = _wb!.sheets[_si].filter;
    if (!_editing &&
        flt != null &&
        cell.r == flt.r1 &&
        cell.c >= flt.c1 &&
        cell.c <= flt.c2 &&
        p.dx >= _sxR(cell.c) - math.min(24.0 * _zoom, (_sxR(cell.c) - _sxL(cell.c)) * 0.5) - 2) {
      _filterDialog(cell.c);
      return;
    }
    if (!_editing &&
        _single &&
        cell.c == _ac &&
        cell.r == _ar &&
        (_wb!.validationAt(_si, _ac, _ar)?.isList ?? false) &&
        p.dx >= _sxR(cell.c) - math.min(24.0 * _zoom, (_sxR(cell.c) - _sxL(cell.c)) * 0.5) - 2) {
      _pickList();
      return;
    }
    if (_editing) {
      if (_refSlot) {
        _insertRef(_refFor(cell.c, cell.r));
        return;
      }
      _commit();
    }
    final cm = _wb!.sheets[_si].mergeAt(cell.c, cell.r);
    final tc = cm?.c1 ?? cell.c;
    final tr = cm?.r1 ?? cell.r;
    if (_single && tc == _ac && tr == _ar) {
      _startEdit();
    } else {
      _select(cell.c, cell.r);
    }
  }

  /// Fingerzug wählt einen Bereich, solange in einer Formel ein Bezug stehen kann.
  bool get _refMode => _editing && _refSlot;

  void _startAuto() {
    _autoTimer?.cancel();
    _autoTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      // Kein Finger mehr auf dem Blatt: Das Scrollen am Rand darf nie weiterlaufen
      // (z. B. wenn der Griff beim Ziehen aus dem Bild gescrollt und entfernt wurde).
      if (_dragAnchor == null || _pointers.isEmpty) {
        _dragAnchor = null;
        _autoTimer?.cancel();
        return;
      }
      _onLongMove(_lastPtr);
    });
  }

  void _onDragCancel() {
    _autoTimer?.cancel();
    _dragAnchor = null;
    if (_drag != null) setState(() => _drag = null);
  }

  void _onLongStart(Offset p) {
    if (_wb == null) return;
    final cell = _cellAt(p);
    if (cell == null) return;
    _dragAnchor = cell;
    _lastPtr = p;
    _startAuto();
    if (_editing) {
      if (_refSlot) {
        setState(() => _drag = (c1: cell.c, r1: cell.r, c2: cell.c, r2: cell.r));
        return;
      }
      _commit();
    }
    HapticFeedback.selectionClick();
    setState(() {
      _ac = cell.c;
      _ar = cell.r;
      _ec = cell.c;
      _er = cell.r;
      _syncField();
    });
  }

  void _onLongMove(Offset p) {
    final a = _dragAnchor;
    if (a == null) return;
    _lastPtr = p;
    final head = _headDrag;
    if (head != null) {
      const edge = 36.0;
      final h = head ? _hc : _vc;
      final pos = head ? p.dx : p.dy;
      final end = head ? _vp.width : _vp.height;
      final start = head ? _geom.headW + _geom.fw : _geom.headH + _geom.fh;
      if (h.hasClients) {
        if (pos > end - edge) h.jumpTo(math.min(h.position.maxScrollExtent, h.offset + 14));
        if (pos < start + edge && h.offset > 0) h.jumpTo(math.max(0, h.offset - 14));
      }
      final g = _geom;
      setState(() {
        if (head) {
          _ec = g.colAt(_cx(math.max(p.dx, g.headW + 1)));
        } else {
          _er = g.rowAt(_cy(math.max(p.dy, g.headH + 1)));
        }
      });
      return;
    }
    // am Rand weiterscrollen
    const edge = 36.0;
    if (_hc.hasClients && _vc.hasClients) {
      if (p.dx > _vp.width - edge) _hc.jumpTo(math.min(_hc.position.maxScrollExtent, _hc.offset + 14));
      if (p.dx < _geom.headW + _geom.fw + edge && _hc.offset > 0) _hc.jumpTo(math.max(0, _hc.offset - 14));
      if (p.dy > _vp.height - edge) _vc.jumpTo(math.min(_vc.position.maxScrollExtent, _vc.offset + 14));
      if (p.dy < _geom.headH + _geom.fh + edge && _vc.offset > 0) _vc.jumpTo(math.max(0, _vc.offset - 14));
    }
    final cell = _cellAt(Offset(math.max(p.dx, _geom.headW + 1), math.max(p.dy, _geom.headH + 1)));
    if (cell == null) return;
    setState(() {
      if (_drag != null) {
        _drag = (
          c1: math.min(a.c, cell.c),
          r1: math.min(a.r, cell.r),
          c2: math.max(a.c, cell.c),
          r2: math.max(a.r, cell.r),
        );
      } else {
        _ec = cell.c;
        _er = cell.r;
      }
    });
  }

  void _onLongEnd() {
    final d = _drag;
    _dragAnchor = null;
    _autoTimer?.cancel();
    if (d != null) {
      final single = d.c1 == d.c2 && d.r1 == d.r2;
      final ref = single
          ? _refFor(d.c1, d.r1)
          : '${_refFor(d.c1, d.r1)}:${cellName(d.c2, d.r2)}';
      setState(() => _drag = null);
      if (_formulaMode) _insertRef(ref);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (_wb == null || _editing || e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (ctrl) {
      if (key == LogicalKeyboardKey.keyC) {
        unawaited(_copy());
      } else if (key == LogicalKeyboardKey.keyX) {
        unawaited(_copy(cut: true));
      } else if (key == LogicalKeyboardKey.keyV) {
        unawaited(_paste());
      } else if (key == LogicalKeyboardKey.keyZ) {
        _undoRedo(!shift);
      } else if (key == LogicalKeyboardKey.keyY) {
        _undoRedo(false);
      } else if (key == LogicalKeyboardKey.keyB) {
        _toggleBold();
      } else if (key == LogicalKeyboardKey.keyI) {
        _toggleItalic();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    int dc = 0, dr = 0;
    if (key == LogicalKeyboardKey.arrowDown) {
      dr = 1;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      dr = -1;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      dc = -1;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      dc = 1;
    } else if (key == LogicalKeyboardKey.tab) {
      dc = shift ? -1 : 1;
    }
    if (dc != 0 || dr != 0) {
      final ext = shift && key != LogicalKeyboardKey.tab;
      final m = ext || !_single ? null : _wb?.sheets[_si].mergeAt(_ac, _ar);
      final tc = (ext ? _ec : (m != null && dc > 0 ? m.c2 : _ac)) + dc;
      var tr = (ext ? _er : (m != null && dr > 0 ? m.r2 : _ar)) + dr;
      final hid = _wb?.hiddenRowSet(_si) ?? const <int>{};
      while (dr != 0 && hid.contains(tr) && tr > 0 && tr < _rows - 1) {
        tr += dr;
      }
      _select(math.max(0, tc), math.max(0, tr), extend: ext);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.f2) {
      _startEdit();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      _clearSelection();
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 32 && ch.codeUnitAt(0) != 127) {
      _startEdit(initial: ch);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ Aktionen

  void _clearSelection({bool formats = false}) {
    _commit();
    if (_deny()) return;
    final r = _rng;
    _pushUndo();
    _wb!.clearRange(_si, r.c1, r.r1, r.c2, r.r2, formats: formats);
    _touch();
    setState(_syncField);
  }

  Future<void> _copy({bool cut = false}) async {
    _commit();
    final wb = _wb!;
    final r = _rng;
    final cells = <List<_ClipCell>>[];
    final lines = <String>[];
    for (var row = r.r1; row <= r.r2; row++) {
      final line = <_ClipCell>[];
      final texts = <String>[];
      for (var c = r.c1; c <= r.c2; c++) {
        line.add(_ClipCell(wb.rawAt(_si, c, row), wb.styleAt(_si, c, row), _valText(wb.valueAt(_si, c, row))));
        texts.add(wb.displayAt(_si, c, row));
      }
      cells.add(line);
      lines.add(texts.join('\t'));
    }
    _clip = _Clip(cells, r.c1, r.r1);
    _clipText = lines.join('\n');
    await Clipboard.setData(ClipboardData(text: _clipText));
    if (cut) _clearSelection();
    if (mounted) _snack(cut ? 'Ausgeschnitten.' : 'Kopiert.');
  }

  static String _valText(Object? v) {
    if (v == null || v is SheetError) return '';
    if (v is bool) return v ? 'WAHR' : 'FALSCH';
    if (v is num) {
      if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
      return v.toString().replaceAll('.', ',');
    }
    return v.toString();
  }

  /// [mode]: `all`, `values` (nur Werte) oder `format` (nur Format).
  Future<void> _paste({String mode = 'all'}) async {
    _commit();
    if (_deny()) return;
    final wb = _wb!;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty || !mounted) return;
    _pushUndo();
    final sel = _rng;
    final clip = _clip;
    var lastC = sel.c1, lastR = sel.r1;
    if (clip != null && text == _clipText) {
      final h = clip.cells.length;
      final w = clip.cells.first.length;
      // Eine einzelne Zelle füllt die ganze Auswahl.
      final fillAll = h == 1 && w == 1 && !_single;
      final rows = fillAll ? sel.r2 - sel.r1 + 1 : h;
      final cols = fillAll ? sel.c2 - sel.c1 + 1 : w;
      for (var dr = 0; dr < rows; dr++) {
        for (var dc = 0; dc < cols; dc++) {
          final src = clip.cells[fillAll ? 0 : dr][fillAll ? 0 : dc];
          final c = sel.c1 + dc;
          final r = sel.r1 + dr;
          if (mode == 'values') {
            wb.setInput(_si, c, r, src.val);
            if (src.style.fmt != null && wb.styleAt(_si, c, r).fmt == null) {
              wb.setStyle(_si, c, r, wb.styleAt(_si, c, r).copyWith(fmt: src.style.fmt));
            }
          } else {
            if (mode == 'all') {
              wb.setRaw(_si, c, r, Workbook.shiftRaw(src.raw, c - (clip.c1 + (fillAll ? 0 : dc)), r - (clip.r1 + (fillAll ? 0 : dr))));
            }
            wb.setStyle(_si, c, r, src.style);
          }
          lastC = c;
          lastR = r;
        }
      }
    } else if (mode == 'format') {
      _snack('Zum Einfügen des Formats erst Zellen in Feder kopieren.');
    } else {
      final lines = text.split(RegExp(r'\r?\n'));
      if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
      for (var dr = 0; dr < lines.length; dr++) {
        final fields = lines[dr].split('\t');
        for (var dc = 0; dc < fields.length; dc++) {
          final c = sel.c1 + dc;
          final r = sel.r1 + dr;
          wb.setInput(_si, c, r, fields[dc]);
          lastC = math.max(lastC, c);
          lastR = math.max(lastR, r);
        }
      }
    }
    _touch();
    _ensureSize(lastC, lastR);
    setState(() {
      _ec = lastC;
      _er = lastR;
      _syncField();
    });
  }

  void _fill({required bool down}) {
    _commit();
    if (_deny()) return;
    final wb = _wb!;
    final r = _rng;
    _pushUndo();
    if (down) {
      for (var c = r.c1; c <= r.c2; c++) {
        final raw = wb.rawAt(_si, c, r.r1);
        final style = wb.styleAt(_si, c, r.r1);
        for (var row = r.r1 + 1; row <= r.r2; row++) {
          wb.setRaw(_si, c, row, Workbook.shiftRaw(raw, 0, row - r.r1));
          wb.setStyle(_si, c, row, style);
        }
      }
    } else {
      for (var row = r.r1; row <= r.r2; row++) {
        final raw = wb.rawAt(_si, r.c1, row);
        final style = wb.styleAt(_si, r.c1, row);
        for (var c = r.c1 + 1; c <= r.c2; c++) {
          wb.setRaw(_si, c, row, Workbook.shiftRaw(raw, c - r.c1, 0));
          wb.setStyle(_si, c, row, style);
        }
      }
    }
    _touch();
    setState(() {});
  }

  /// Setzt die Anfangswerte der Markierung logisch fort (Monate, Zahlen, Daten …).
  void _series({required bool down}) {
    _commit();
    if (_deny()) return;
    final wb = _wb!;
    final r = _rng;
    final lines = down ? r.c2 - r.c1 + 1 : r.r2 - r.r1 + 1;
    final len = down ? r.r2 - r.r1 + 1 : r.c2 - r.c1 + 1;
    if (len < 2) {
      _snack(
        'Markiere den Anfangswert und darunter bzw. daneben die leeren Zellen, '
        'die gefüllt werden sollen (z. B. A1:A10), dann „Reihe fortsetzen“.',
      );
      return;
    }
    _pushUndo();
    for (var l = 0; l < lines; l++) {
      int cOf(int i) => down ? r.c1 + l : r.c1 + i;
      int rOf(int i) => down ? r.r1 + i : r.r1 + l;
      var n = 0;
      while (n < len && wb.rawAt(_si, cOf(n), rOf(n)).trim().isNotEmpty) {
        n++;
      }
      if (n == 0) continue;
      if (n >= len) n = len > 2 ? 2 : 1;
      final seeds = [for (var i = 0; i < n; i++) wb.rawAt(_si, cOf(i), rOf(i))];
      final out = continueSeries(
        seeds,
        len - n,
        shift: (raw, st) => Workbook.shiftRaw(raw, down ? 0 : st, down ? st : 0),
      );
      final style = wb.styleAt(_si, cOf(n - 1), rOf(n - 1));
      for (var i = 0; i < out.length; i++) {
        wb.setRaw(_si, cOf(n + i), rOf(n + i), out[i]);
        wb.setStyle(_si, cOf(n + i), rOf(n + i), style);
      }
    }
    _touch();
    setState(() {});
  }

  void _autoSum() {
    _commit();
    final wb = _wb!;
    final sh = wb.sheets[_si];
    // Zahlen oberhalb, sonst links
    var r = _ar - 1;
    while (r >= 0 && wb.valueAt(_si, _ac, r) is double) {
      r--;
    }
    String? formula;
    if (r < _ar - 1) {
      formula = '=SUMME(${cellName(_ac, r + 1)}:${cellName(_ac, _ar - 1)})';
    } else {
      var c = _ac - 1;
      while (c >= 0 && wb.valueAt(_si, c, _ar) is double) {
        c--;
      }
      if (c < _ac - 1) formula = '=SUMME(${cellName(c + 1, _ar)}:${cellName(_ac - 1, _ar)})';
    }
    if (formula == null) {
      _startEdit(initial: '=SUMME(');
      return;
    }
    _pushUndo();
    wb.setInput(_si, _ac, _ar, formula);
    sh.dirty();
    _touch();
    setState(_syncField);
  }

  // ------------------------------------------------------------ Formate

  void _restyle(CellStyle Function(CellStyle s) f) {
    if (_wb != null && _deny()) return;
    _commit();
    final r = _rng;
    _pushUndo();
    _wb!.restyle(_si, r.c1, r.r1, r.c2, r.r2, f);
    _touch();
    setState(() {});
  }

  /// Verbindet die Auswahl oder hebt eine bestehende Verbindung auf.
  void _toggleMerge() {
    _commit();
    if (_wb!.sheets[_si].protected) {
      _snack('Das Blatt ist geschützt.');
      return;
    }
    final wb = _wb!;
    final r = _rng;
    final sh = wb.sheets[_si];
    final m = sh.mergeAt(_ac, _ar);
    var lost = false;
    for (var rr = r.r1; rr <= r.r2; rr++) {
      for (var cc = r.c1; cc <= r.c2; cc++) {
        if ((cc != r.c1 || rr != r.r1) && wb.rawAt(_si, cc, rr).isNotEmpty) lost = true;
      }
    }
    _pushUndo();
    if (m != null && sh.merges.any((x) => x.overlaps(r.c1, r.r1, r.c2, r.r2))) {
      wb.unmerge(_si, r.c1, r.r1, r.c2, r.r2);
    } else if (!wb.merge(_si, r.c1, r.r1, r.c2, r.r2)) {
      _undo.removeLast();
      _snack('Markiere mindestens zwei Zellen zum Verbinden.');
      return;
    } else if (lost) {
      _snack('Nur der Inhalt oben links bleibt erhalten (Rückgängig stellt ihn wieder her).');
    }
    _touch();
    setState(() {
      _ac = r.c1;
      _ar = r.r1;
      _ec = r.c2;
      _er = r.r2;
      _ensureSize(_ec, _er);
      _syncField();
    });
  }

  /// Rahmen für die Auswahl setzen: all, outer, thick, top, bottom, left, right, none.
  void _setBorder(String how) {
    _commit();
    final r = _rng;
    _pushUndo();
    final wb = _wb!;
    final w = how == 'thick' ? 3 : 1;
    for (var rr = r.r1; rr <= r.r2; rr++) {
      for (var cc = r.c1; cc <= r.c2; cc++) {
        var st = wb.styleAt(_si, cc, rr);
        switch (how) {
          case 'none':
            st = st.copyWith(border: 0, borderColor: null);
          case 'all':
            for (final sd in [CellStyle.top, CellStyle.right, CellStyle.bottom, CellStyle.left]) {
              st = st.withSide(sd, 1);
            }
          case 'outer' || 'thick':
            if (rr == r.r1) st = st.withSide(CellStyle.top, w);
            if (cc == r.c2) st = st.withSide(CellStyle.right, w);
            if (rr == r.r2) st = st.withSide(CellStyle.bottom, w);
            if (cc == r.c1) st = st.withSide(CellStyle.left, w);
          case 'top':
            if (rr == r.r1) st = st.withSide(CellStyle.top, 1);
          case 'bottom':
            if (rr == r.r2) st = st.withSide(CellStyle.bottom, 1);
          case 'left':
            if (cc == r.c1) st = st.withSide(CellStyle.left, 1);
          case 'right':
            if (cc == r.c2) st = st.withSide(CellStyle.right, 1);
        }
        wb.setStyle(_si, cc, rr, st);
      }
    }
    _touch();
    setState(() {});
  }

  Future<void> _condMenu() async {
    _commit();
    await showCondManager(
      context,
      wb: _wb!,
      si: _si,
      sel: _rng,
      pickColor: _pickColor,
      before: _pushUndo,
      after: () {
        _touch();
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _pickBorderColor() async {
    final c = await _pickColor('Rahmenfarbe');
    if (c == null) return;
    _restyle((s) => s.copyWith(borderColor: c == -1 ? null : c));
  }

  CellStyle get _activeStyle => _wb!.styleAt(_si, _ac, _ar);

  void _setAlign(int a) {
    final cur = _activeStyle.align;
    _restyle((s) => s.copyWith(align: cur == a ? 0 : a));
  }

  void _toggleBold() {
    final v = !_activeStyle.bold;
    _restyle((s) => s.copyWith(bold: v));
  }

  void _toggleWrap() {
    final v = !_activeStyle.wrap;
    _restyle((s) => s.copyWith(wrap: v));
  }

  void _insertNewline() {
    final sel = _fx.selection;
    final t = _fx.text;
    final at = sel.isValid ? sel.start : t.length;
    final end = sel.isValid ? sel.end : t.length;
    _fx.value = TextEditingValue(
      text: t.replaceRange(at, end, '\n'),
      selection: TextSelection.collapsed(offset: at + 1),
    );
    _fxFocus.requestFocus();
  }

  void _toggleUnderline() {
    final v = (_activeStyle.underline + 1) % 3;
    _restyle((s) => s.copyWith(underline: v));
  }

  void _toggleStrike() {
    final v = !_activeStyle.strike;
    _restyle((s) => s.copyWith(strike: v));
  }

  static const _fontChoices = <String?, String>{
    null: 'Standard',
    'LiberationSans': 'Arial',
    'LiberationSerif': 'Times New Roman',
    'LiberationMono': 'Courier New',
  };

  static const _sizeChoices = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 36, 48, 72];

  void _setFont(String? f) => _restyle((s) => s.copyWith(font: f));

  void _setSize(double? pt) => _restyle((s) => s.copyWith(size: pt));

  void _toggleItalic() {
    final v = !_activeStyle.italic;
    _restyle((s) => s.copyWith(italic: v));
  }

  Future<int?> _pickColor(String title) {
    return showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 320,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final col in _palette)
                InkWell(
                  onTap: () => Navigator.of(c).pop(col),
                  child: Container(
                    width: 48,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Color(col),
                      border: Border.all(color: Colors.black26),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop(-1), child: const Text('Keine Farbe')),
        ],
      ),
    );
  }

  Future<void> _pickFill() async {
    final c = await _pickColor('Hintergrundfarbe');
    if (c == null) return;
    _restyle((s) => s.withFill(c == -1 ? null : c));
  }

  Future<void> _pickTextColor() async {
    final c = await _pickColor('Schriftfarbe');
    if (c == null) return;
    _restyle((s) => s.withColor(c == -1 ? null : c));
  }

  void _setFmt(NumFmt? f) => _restyle((s) => s.withFmt(f));

  Future<void> _currencyMenu() async {
    final code = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Währung')),
            for (final cur in sheetCurrencies)
              ListTile(
                title: Text('${cur.name} (${cur.code})'),
                trailing: Text(cur.symbol),
                onTap: () => Navigator.of(c).pop(cur.code),
              ),
          ],
        ),
      ),
    );
    if (code == null) return;
    _setFmt(NumFmt(FmtKind.currency, currency: code));
  }

  void _decimals(int delta) {
    final wb = _wb!;
    final cur = _activeStyle.fmt;
    NumFmt next;
    if (cur == null || cur.kind == FmtKind.general || cur.kind == FmtKind.date) {
      final shown = wb.displayAt(_si, _ac, _ar);
      final i = shown.indexOf(',');
      final n = i < 0 ? 0 : shown.length - i - 1;
      next = NumFmt(FmtKind.number, decimals: math.max(0, n + delta), thousands: false);
    } else {
      next = cur.withDecimals(cur.decimals + delta);
    }
    _setFmt(next);
  }

  Future<double?> _askNumber(String title, double initial, double min, double max) {
    var v = initial.clamp(min, max);
    return showDialog<double>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text('$title: ${v.round()}'),
          content: Slider(
            min: min,
            max: max,
            value: v,
            onChanged: (x) => set(() => v = x),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
            TextButton(onPressed: () => Navigator.of(c).pop(v), child: const Text('OK')),
          ],
        ),
      ),
    );
  }

  Future<void> _colWidth() async {
    final r = _rng;
    final cur = _wb!.sheets[_si].colWidths[r.c1] ?? GridGeom.defColW;
    final w = await _askNumber('Spaltenbreite', cur, 30, 400);
    if (w == null) return;
    _pushUndo();
    for (var c = r.c1; c <= r.c2; c++) {
      _wb!.setColWidth(_si, c, w.roundToDouble());
    }
    _touch();
    setState(() {});
  }

  Future<void> _rowHeight() async {
    final r = _rng;
    final cur = _wb!.sheets[_si].rowHeights[r.r1] ?? GridGeom.defRowH;
    final h = await _askNumber('Zeilenhöhe', cur, 16, 200);
    if (h == null) return;
    _pushUndo();
    for (var row = r.r1; row <= r.r2; row++) {
      _wb!.setRowHeight(_si, row, h.roundToDouble());
    }
    _touch();
    setState(() {});
  }

  void _autoFit() {
    final wb = _wb!;
    final sh = wb.sheets[_si];
    final r = _rng;
    _pushUndo();
    for (var c = r.c1; c <= r.c2 && c <= math.max(sh.maxCol, r.c1); c++) {
      var w = 40.0;
      for (var row = 0; row <= sh.maxRow; row++) {
        final cell = sh.at(c, row);
        if (cell == null || cell.raw.isEmpty || sh.mergeAt(c, row) != null) continue;
        final tp = TextPainter(
          text: TextSpan(
            text: wb.displayAt(_si, c, row),
            style: GridGeom.textStyle(cell.style, 1),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        w = math.max(w, tp.width + 16);
      }
      wb.setColWidth(_si, c, math.min(900, w.ceilToDouble()));
    }
    _touch();
    setState(() {});
  }

  /// Optimale Höhe der markierten Zeilen nach dem höchsten Inhalt.
  void _autoFitRows() {
    final wb = _wb!;
    final sh = wb.sheets[_si];
    final r = _rng;
    _pushUndo();
    for (var row = r.r1; row <= r.r2 && row <= math.max(sh.maxRow, r.r1); row++) {
      var h = GridGeom.defRowH;
      for (var c = 0; c <= sh.maxCol; c++) {
        final cell = sh.at(c, row);
        if (cell == null || cell.raw.isEmpty || sh.mergeAt(c, row) != null) continue;
        final wrap = cell.style.wrap;
        final tp = TextPainter(
          text: TextSpan(text: wb.displayAt(_si, c, row), style: GridGeom.textStyle(cell.style, 1)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: wrap ? math.max(16, (sh.colWidths[c] ?? GridGeom.defColW) - 8) : double.infinity);
        h = math.max(h, tp.height + 10);
      }
      wb.setRowHeight(_si, row, math.min(900, h.ceilToDouble()));
    }
    _touch();
    setState(() {});
  }

  PopupMenuItem<String> _mi(String value, IconData? icon, String text, {bool enabled = true, Key? key}) {
    return PopupMenuItem<String>(
      key: key,
      value: value,
      enabled: enabled,
      height: 40,
      child: Row(
        children: [
          SizedBox(width: 32, child: icon == null ? null : Icon(icon, size: 20)),
          Flexible(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }

  Future<String?> _popup(Offset global, List<PopupMenuEntry<String>> items) {
    final box = Overlay.of(context).context.findRenderObject() as RenderBox;
    return showMenu<String>(context: context, position: RelativeRect.fromRect(Rect.fromPoints(global, global), Offset.zero & box.size), items: items);
  }

  var _canPaste = true;

  /// Fragt nebenbei, ob etwas zum Einfügen da ist; das Menü wartet nicht darauf.
  void _checkClipboard() {
    unawaited(Clipboard.hasStrings().then((v) => _canPaste = v).catchError((Object _) => _canPaste = true));
  }

  List<PopupMenuEntry<String>> _clipItems(bool canPaste) => [
    _mi('cut', Icons.content_cut, 'Ausschneiden'),
    _mi('copy', Icons.copy, 'Kopieren', key: const Key('cell-copy')),
    _mi('paste', Icons.paste, 'Einfügen', enabled: canPaste),
    _mi('erase', null, 'Selektiv löschen  ▸'),
  ];

  /// Gemeinsame Einträge des Zell- und des Kopfmenüs; `true`, wenn [v] erledigt ist.
  Future<bool> _commonAction(String v, Offset global) async {
    switch (v) {
      case 'copy':
        await _copy();
      case 'cut':
        await _copy(cut: true);
      case 'paste':
        await _paste();
      case 'erase':
        final what = await _popup(global, [_mi('v', null, 'Inhalte'), _mi('f', null, 'Formate'), _mi('a', null, 'Inhalte und Formate')]);
        if (what != null && mounted) _erase(what);
      case 'cellfmt':
        await _cellDialog();
      case 'charfmt':
        await _charDialog();
      default:
        return false;
    }
    return true;
  }

  void _erase(String what) {
    _commit();
    if (_deny()) return;
    final r = _rng;
    final wb = _wb!;
    _pushUndo();
    if (what == 'v') wb.clearRange(_si, r.c1, r.r1, r.c2, r.r2);
    if (what == 'a') wb.clearRange(_si, r.c1, r.r1, r.c2, r.r2, formats: true);
    if (what == 'f') {
      for (final k in wb.sheets[_si].cells.keys.toList()) {
        final c = Sheet.colOf(k), row = Sheet.rowOf(k);
        if (c >= r.c1 && c <= r.c2 && row >= r.r1 && row <= r.r2) wb.setStyle(_si, c, row, CellStyle.none);
      }
    }
    _touch();
    setState(_syncField);
  }

  Future<String?> _choose(String title, Map<String, String> entries) {
    return showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(title),
        children: [for (final e in entries.entries) SimpleDialogOption(onPressed: () => Navigator.pop(c, e.key), child: Text(e.value))],
      ),
    );
  }

  Future<void> _cellDialog() async {
    final v = await _choose('Zelle', const {
      'g': 'Zahlenformat: Standard',
      'n': 'Zahlenformat: Zahl (1.234,00)',
      'c': 'Zahlenformat: Währung Euro',
      'p': 'Zahlenformat: Prozent',
      'd': 'Zahlenformat: Datum',
      'l': 'Linksbündig',
      'm': 'Zentriert',
      'r': 'Rechtsbündig',
      'w': 'Zeilenumbruch ein/aus',
      'box': 'Alle Rahmenlinien',
      'nobox': 'Kein Rahmen',
      'fill': 'Hintergrundfarbe …',
      'merge': 'Zellen verbinden / aufheben',
    });
    if (v == null || !mounted) return;
    switch (v) {
      case 'g':
        _setFmt(null);
      case 'n':
        _setFmt(const NumFmt(FmtKind.number));
      case 'c':
        _setFmt(const NumFmt(FmtKind.currency));
      case 'p':
        _setFmt(const NumFmt(FmtKind.percent, decimals: 0));
      case 'd':
        _setFmt(const NumFmt(FmtKind.date));
      case 'l':
        _setAlign(1);
      case 'm':
        _setAlign(2);
      case 'r':
        _setAlign(3);
      case 'w':
        _toggleWrap();
      case 'box':
        _setBorder('all');
      case 'nobox':
        _setBorder('none');
      case 'fill':
        _pickFill();
      case 'merge':
        _toggleMerge();
    }
  }

  Future<void> _charDialog() async {
    final v = await _choose('Zeichen', const {
      'b': 'Fett ein/aus',
      'i': 'Kursiv ein/aus',
      'u': 'Unterstrichen (einfach, doppelt, aus)',
      's': 'Durchgestrichen ein/aus',
      'font': 'Schriftart …',
      'size': 'Schriftgröße …',
      'color': 'Schriftfarbe …',
    });
    if (v == null || !mounted) return;
    switch (v) {
      case 'b':
        _toggleBold();
      case 'i':
        _toggleItalic();
      case 'u':
        _toggleUnderline();
      case 's':
        _toggleStrike();
      case 'color':
        _pickTextColor();
      case 'font':
        final f = await _choose('Schriftart', {for (final e in _fontChoices.entries) e.key ?? '': e.value});
        if (f != null && mounted) _setFont(f == '' ? null : f);
      case 'size':
        final z = await _choose('Schriftgröße', {for (final z in _sizeChoices) '$z': '$z'});
        if (z != null && mounted) _setSize(z == '11' ? null : double.parse(z));
    }
  }

  /// Menü zu den markierten Zellen (nach langem Druck), wie das Kontextmenü am Rechner.
  Future<void> _cellMenu(Offset global) async {
    final v = await _popup(global, [
      ..._clipItems(_canPaste),
      const PopupMenuDivider(),
      _mi('ins', Icons.add_box_outlined, 'Zellen einfügen …', key: const Key('cell-insert')),
      _mi('del', Icons.indeterminate_check_box_outlined, 'Zellen löschen …', key: const Key('cell-delete')),
      const PopupMenuDivider(),
      _mi('rowh', Icons.height, 'Zeilenhöhe …'),
      _mi('fitr', null, 'Optimale Höhe'),
      _mi('colw', Icons.width_normal_outlined, 'Spaltenbreite …'),
      _mi('fitc', null, 'Optimale Breite'),
      const PopupMenuDivider(),
      _mi('cellfmt', Icons.crop_square, 'Zelle …'),
      _mi('charfmt', Icons.text_fields, 'Zeichen …'),
    ]);
    if (v == null || !mounted) return;
    if (await _commonAction(v, global) || !mounted) return;
    switch (v) {
      case 'rowh':
        await _rowHeight();
      case 'colw':
        await _colWidth();
      case 'fitc':
        _autoFit();
      case 'fitr':
        _autoFitRows();
      case 'ins' || 'del':
        await _shiftDialog(v == 'ins');
    }
  }

  Future<void> _shiftDialog(bool insert) async {
    final r = _rng;
    final rows = r.r2 - r.r1 + 1, cols = r.c2 - r.c1 + 1;
    final v = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(insert ? 'Zellen einfügen' : 'Zellen löschen'),
        children: [
          SimpleDialogOption(key: const Key('shift-h'), onPressed: () => Navigator.pop(c, 'h'), child: Text(insert ? 'Zellen nach rechts schieben' : 'Zellen nach links schieben')),
          SimpleDialogOption(key: const Key('shift-v'), onPressed: () => Navigator.pop(c, 'v'), child: Text(insert ? 'Zellen nach unten schieben' : 'Zellen nach oben schieben')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'r'), child: Text('Ganze Zeilen ($rows)')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'c'), child: Text('Ganze Spalten ($cols)')),
        ],
      ),
    );
    if (v == null || !mounted) return;
    if (v == 'r') return _applyStructure(true, insert, r.r1, rows);
    if (v == 'c') return _applyStructure(false, insert, r.c1, cols);
    _pushUndo();
    if (!_wb!.shiftCells(_si, r.c1, r.r1, r.c2, r.r2, down: v == 'v', insert: insert)) {
      _undo.removeLast();
      _snack('Das geht hier nicht: Blattschutz, verbundene Zellen oder Blattrand sind im Weg.');
      return;
    }
    _touch();
    setState(_syncField);
  }

  // Ziehen über die Spalten- bzw. Zeilenköpfe markiert ganze Spalten/Zeilen.
  bool? _headDrag;

  void _headStart(bool col, Offset p) {
    final g = _geom;
    _commit();
    final idx = col ? g.colAt(_cx(p.dx)) : g.rowAt(_cy(p.dy));
    _headDrag = col;
    _dragAnchor = col ? (c: idx, r: 0) : (c: 0, r: idx);
    _lastPtr = p;
    _startAuto();
    HapticFeedback.selectionClick();
    setState(() {
      _ac = col ? idx : 0;
      _ar = col ? 0 : idx;
      _ec = col ? idx : _cols - 1;
      _er = col ? _rows - 1 : idx;
      _syncField();
    });
  }

  void _headEnd() {
    _headDrag = null;
    _dragAnchor = null;
    _autoTimer?.cancel();
  }

  // ------------------------------------------------------------ Blätter

  void _selectSheet(int i) {
    final wb = _wb!;
    if (i == _si || i < 0 || i >= wb.sheets.length) return;
    if (_editing && !_formulaMode) _commit();
    wb.active = i;
    setState(() {
      _si = i;
      _chartSel = null;
      _imageSel = null;
      if (!_editing) {
        _ac = _ec = 0;
        _ar = _er = 0;
        _syncField();
      }
      _fitSize();
    });
    if (_hc.hasClients) _hc.jumpTo(0);
    if (_vc.hasClients) _vc.jumpTo(0);
  }

  void _addSheet() {
    _commit();
    _pushUndo();
    final i = _wb!.addSheet();
    _touch();
    _selectSheet(i);
  }

  Future<String?> _askText(String title, String initial) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(
            onPressed: () => Navigator.of(c).pop(controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _sheetMenu(int i) async {
    final wb = _wb!;
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(wb.sheets[i].name, style: Theme.of(c).textTheme.titleMedium)),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Umbenennen'),
              onTap: () => Navigator.of(c).pop('rename'),
            ),
            if (i > 0)
              ListTile(
                leading: const Icon(Icons.arrow_back),
                title: const Text('Nach links verschieben'),
                onTap: () => Navigator.of(c).pop('left'),
              ),
            if (i < wb.sheets.length - 1)
              ListTile(
                leading: const Icon(Icons.arrow_forward),
                title: const Text('Nach rechts verschieben'),
                onTap: () => Navigator.of(c).pop('right'),
              ),
            if (wb.sheets.length > 1)
              ListTile(
                leading: const Icon(Icons.delete_forever),
                title: const Text('Blatt löschen'),
                onTap: () => Navigator.of(c).pop('delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    _commit();
    switch (choice) {
      case 'rename':
        final name = await _askText('Blatt umbenennen', wb.sheets[i].name);
        if (name == null || name.isEmpty) return;
        _pushUndo();
        final err = wb.renameSheet(i, name);
        if (err != null) {
          _undo.removeLast();
          _snack(err);
          return;
        }
      case 'left':
        _pushUndo();
        wb.moveSheet(i, i - 1);
        _si = i - 1;
      case 'right':
        _pushUndo();
        wb.moveSheet(i, i + 1);
        _si = i + 1;
      case 'delete':
        final ok = await showDialog<bool>(useRootNavigator: false, 
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Blatt löschen?'),
            content: Text('„${wb.sheets[i].name}“ wird gelöscht. Formeln, die darauf verweisen, zeigen danach #BEZUG!.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
              TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Löschen')),
            ],
          ),
        );
        if (ok != true) return;
        _pushUndo();
        wb.removeSheet(i);
        _si = math.min(_si, wb.sheets.length - 1);
        _ac = _ec = 0;
        _ar = _er = 0;
        _fitSize();
    }
    _touch();
    setState(_syncField);
  }

  Future<void> _insertFunction() async {
    final name = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (c, sc) => ListView(
          controller: sc,
          children: [
            const ListTile(title: Text('Funktion einfügen')),
            for (final f in sheetFunctionHelp)
              ListTile(
                dense: true,
                title: Text(f.$1),
                subtitle: Text(f.$2),
                onTap: () => Navigator.of(c).pop(f.$1),
              ),
          ],
        ),
      ),
    );
    if (name == null || !mounted) return;
    if (!_editing) {
      _startEdit(initial: '=$name(');
      return;
    }
    final t = _fx.text;
    final sel = _fx.selection;
    var text = t;
    var pos = sel.isValid ? sel.start : t.length;
    if (!t.startsWith('=')) {
      text = '=$t';
      pos++;
    }
    final ins = '$name(';
    text = text.replaceRange(pos, pos, ins);
    _fx.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: pos + ins.length));
    _fxFocus.requestFocus();
  }

  // ------------------------------------------------------------ Aufbau

  @override
  Widget build(BuildContext context) {
    if (_spellLive && _wb != null && _spellSi != _si && !_spellBusy && !(_spellTimer?.isActive ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleSpell();
      });
    }
    final wb = _wb;
    final cs = Theme.of(context).colorScheme;
    // Tablets (kürzere Seite ≥ 480 dp, z. B. 8"-Tablets): Formatleiste oben statt unten; Rückgängig, Wiederholen
    // und KI bleiben in der Titelleiste.
    final barOnTop = useRibbon(context);
    final slim = slimEditor(context);
    return Scaffold(
      appBar: slim ? null : AppBar(
        title: Text(
          (wb?.sheets[_si].protected ?? false) ? '$_title · geschützt' : _title,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [ScrollActions(children: [
          _mirror.button(),
          IconButton(
            tooltip: 'Rückgängig',
            icon: const Icon(Icons.undo),
            onPressed: _undo.isEmpty ? null : () => _undoRedo(true),
          ),
          IconButton(
            tooltip: 'Wiederholen',
            icon: const Icon(Icons.redo),
            onPressed: _redo.isEmpty ? null : () => _undoRedo(false),
          ),
          if (wb != null)
            IconButton(
              key: const Key('sheet-find-btn'),
              tooltip: 'Suchen und Ersetzen',
              icon: const Icon(Icons.search),
              onPressed: _findReplace,
            ),
          if (wb != null)
            IconButton(
              key: const Key('sheet-ai-btn'),
              tooltip: 'KI',
              icon: const Icon(Icons.auto_awesome),
              onPressed: () => _subMenu('KI', [
                ('ai', Icons.fact_check_outlined, 'Auswahl prüfen, erklären, Formel …'),
                ('ai-new', Icons.table_chart_outlined, 'Tabelle erstellen …'),
              ]),
            ),
          if (wb != null)
            PopupMenuButton<String>(
              onSelected: _onMenu,
              itemBuilder: (_) => [
                // Gleiche Reihenfolge wie in Dokumente: Suchen, Kommentare,
                // Änderungen, Bearbeiten, Prüfen/KI, Ausgabe.
                const PopupMenuItem(value: 'find', child: Text('Suchen und Ersetzen …')),
                const PopupMenuItem(value: 'note', child: Text('Kommentar …')),
                const PopupMenuItem(value: 'notes', child: Text('Alle Kommentare …')),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(value: 'track', checked: _wb?.tracking ?? false, child: const Text('Änderungen aufzeichnen')),
                const PopupMenuItem(value: 'changes', child: Text('Änderungen prüfen …')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'link', child: Text('Hyperlink …')),
                if (_wb?.linkAt(_si, _ac, _ar) != null) const PopupMenuItem(value: 'link-open', child: Text('Hyperlink öffnen')),
                const PopupMenuItem(value: 'saveas', child: Text('Speichern unter (Kopie) …')),
                const PopupMenuItem(value: 'image', child: Text('Bild einfügen …')),
                const PopupMenuItem(value: 'm-fill', child: Text('Ausfüllen …')),
                const PopupMenuItem(value: 'pastesp', child: Text('Einfügen speziell …')),
                const PopupMenuItem(value: 'sort', child: Text('Sortieren …')),
                const PopupMenuItem(value: 'filter', child: Text('Filter ein/aus')),
                const PopupMenuItem(value: 'pivot', child: Text('Pivot-Tabelle …')),
                const PopupMenuItem(value: 'valid', child: Text('Datenüberprüfung / Dropdown …')),
                const PopupMenuItem(value: 'names', child: Text('Benannte Bereiche …')),
                const PopupMenuItem(value: 'm-prot', child: Text('Schutz …')),
                const PopupMenuItem(value: 'freeze', child: Text('Fenster fixieren …')),
                const PopupMenuItem(value: 'm-size', child: Text('Spaltenbreite / Zeilenhöhe …')),
                const PopupMenuItem(value: 'm-zoom', child: Text('Zoom …')),
                const PopupMenuItem(value: 'm-clear', child: Text('Löschen …')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'spell', child: Text('Rechtschreibung prüfen …')),
                const PopupMenuItem(value: 'ai', child: Text('KI: Auswahl prüfen …')),
                const PopupMenuItem(value: 'ai-new', child: Text('KI: Tabelle erstellen …')),
                const PopupMenuItem(value: 'ai-rework', child: Text('KI: Tabelle umarbeiten …')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'm-out', child: Text('Drucken / Exportieren …')),
              ],
            ),
        ])],
      ),
      body: wb == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              bottom: false,
              child: Column(
              children: [
                ExternalOriginalBar(
                  path: widget.path,
                  content: () {
                    if (_editing) _applyEdit();
                    return wb.toJsonString();
                  },
                ),
                if (barOnTop) _ribbon(wb),
                if (slim && widget.persist) OpenDocsBar(path: widget.path, sheet: true),
                if (wb.sheets[_si].protected) _protectBanner(cs),
                _formulaBar(cs),
                _linkBar(cs),
                _noteBar(cs),
                _suggestBar(cs),
                Expanded(
                  child: !barOnTop
                      ? _mirror.area(_grid(wb, cs))
                      : Column(
                          children: [
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: _mirror.area(_grid(wb, cs))),
                                  ScrollRail(key: const Key('sheet-rail-v'), controller: _vc, axis: Axis.vertical),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: ScrollRail.size),
                              child: ScrollRail(key: const Key('sheet-rail-h'), controller: _hc, axis: Axis.horizontal),
                            ),
                          ],
                        ),
                ),
                if (_chartSel != null && _chartSel! < wb.sheets[_si].charts.length) _chartBar(cs),
                if (_imageSel != null && _imageSel! < wb.sheets[_si].images.length) _imageBar(cs),
                if (!barOnTop) _formatBar(cs),
                _tabs(wb, cs),
                if (barOnTop) _statusBar(wb, cs),
              ],
            )),
    );
  }

  /// Meldet und blockiert Änderungen an gesperrten Zellen eines geschützten Blatts.
  bool _deny([CellRange? r]) {
    final rg = r ?? _rng;
    if (_wb!.rangeLocked(_si, rg.c1, rg.r1, rg.c2, rg.r2)) {
      _snack('Das Blatt ist geschützt, die Zelle ist gesperrt. Entsperre die Zelle oder hebe den Schutz auf (Menü).');
      HapticFeedback.heavyImpact();
      return true;
    }
    return false;
  }

  // ------------------------------------------------------------ Pivot-Tabelle

  Future<void> _pivotMenu() async {
    _commit();
    final wb = _wb!;
    if (wb.pivotAt(_si, _ac, _ar) != null) {
      return _subMenu('Pivot-Tabelle', const [
        ('pivot-refresh', Icons.refresh, 'Aktualisieren'),
        ('pivot-edit', Icons.tune, 'Felder ändern …'),
        ('pivot-remove', Icons.delete_outline, 'Entfernen'),
      ]);
    }
    final area = _single ? _block(_ac, _ar) : _rng;
    if (area.r2 <= area.r1) {
      _snack('Markiere zuerst die Daten samt Überschriftenzeile.');
      return;
    }
    final next = await showPivotDialog(
      context,
      wb,
      SheetPivot(source: wb.sheets[_si].name, c1: area.c1, r1: area.r1, c2: area.c2, r2: area.r2, col: 0, row: 0, rows: [0], values: [PivotValue(area.c2 - area.c1)]),
    );
    if (next == null || !mounted) return;
    _pushUndo();
    final si = wb.addSheet(wb.uniqueSheetName('Pivot'));
    final error = wb.putPivot(si, next);
    if (error != null) {
      wb.removeSheet(si);
      _undo.removeLast();
      _snack(error);
      return;
    }
    _selectSheet(si);
    _touch();
    setState(_fitSize);
  }

  /// Der zusammenhängend gefüllte Block um eine Zelle.
  CellRange _block(int col, int row) {
    final sh = _wb!.sheets[_si];
    bool used(int c, int r) => (sh.at(c, r)?.raw ?? '').isNotEmpty;
    var c1 = col, c2 = col, r1 = row, r2 = row;
    var grown = true;
    bool column(int c) => c >= 0 && [for (var r = r1; r <= r2; r++) r].any((r) => used(c, r));
    bool line(int r) => r >= 0 && [for (var c = c1; c <= c2; c++) c].any((c) => used(c, r));
    while (grown) {
      grown = false;
      if (column(c1 - 1)) (c1, grown) = (c1 - 1, true);
      if (column(c2 + 1)) (c2, grown) = (c2 + 1, true);
      if (line(r1 - 1)) (r1, grown) = (r1 - 1, true);
      if (line(r2 + 1)) (r2, grown) = (r2 + 1, true);
    }
    return (c1: c1, r1: r1, c2: c2, r2: r2);
  }

  Future<void> _pivotEdit() async {
    final old = _wb!.pivotAt(_si, _ac, _ar);
    if (old == null) return;
    final next = await showPivotDialog(context, _wb!, old);
    if (next == null || !mounted) return;
    _pivotApply(old, next);
  }

  void _pivotApply(SheetPivot? old, [SheetPivot? next]) {
    if (old == null) return;
    _pushUndo();
    final error = _wb!.putPivot(_si, next ?? old.copy(), old: old);
    if (error != null) {
      _undo.removeLast();
      _snack(error);
      return;
    }
    _wb!.chartChanged();
    _touch();
    setState(() {
      _fitSize();
      _syncField();
    });
  }

  void _pivotRemove() {
    final p = _wb!.pivotAt(_si, _ac, _ar);
    if (p == null) return;
    _pushUndo();
    if (!_wb!.removePivot(_si, p)) {
      _undo.removeLast();
      _snack('Das Blatt ist geschützt.');
      return;
    }
    _wb!.chartChanged();
    _touch();
    setState(_syncField);
  }

  /// Untermenü als Auswahlblatt; wählt der Nutzer einen Eintrag, läuft er wie ein Menüpunkt.
  Future<void> _subMenu(String title, List<(String, IconData, String)> items) async {
    final v = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(title)),
              for (final e in items)
                ListTile(leading: Icon(e.$2), title: Text(e.$3), onTap: () => Navigator.of(c).pop(e.$1)),
            ],
          ),
        ),
      ),
    );
    if (v == null || !mounted) return;
    _onMenu(v);
  }

  void _onMenu(String v) {
    switch (v) {
      case 'spell':
        _subMenu('Rechtschreibung', [
          ('spelldlg', Icons.spellcheck, 'Prüfen und korrigieren …'),
          (
            'spelllive',
            _spellLive ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            _spellLive ? 'Rote Wellenlinien ausschalten' : 'Rote Wellenlinien einschalten',
          ),
        ]);
      case 'spelllive':
        setState(() {
          _spellLive = !_spellLive;
          _spell = const {};
          _spellSi = -1;
        });
        _scheduleSpell();
      case 'spelldlg':
        _commit();
        final r = _rng;
        final multi = r.c1 != r.c2 || r.r1 != r.r2;
        showSheetSpell(
          context,
          wb: _wb!,
          si: _si,
          range: multi ? r : null,
          beforeChange: _pushUndo,
          changed: () {
            _wb!.chartChanged();
            _touch();
            setState(() {});
          },
        );
      case 'm-zoom':
        _subMenu('Zoom ${(_zoom * 100).round()} %', const [
          ('zin', Icons.zoom_in, 'Vergrößern'),
          ('zout', Icons.zoom_out, 'Verkleinern'),
          ('z100', Icons.search, 'Zoom 100 %'),
        ]);
      case 'm-fill':
        _subMenu('Ausfüllen', const [
          ('down', Icons.arrow_downward, 'Nach unten kopieren (gleicher Inhalt)'),
          ('right', Icons.arrow_forward, 'Nach rechts kopieren (gleicher Inhalt)'),
          ('sdown', Icons.format_list_numbered, 'Reihe nach unten fortsetzen (Zählen)'),
          ('sright', Icons.format_list_numbered_rtl, 'Reihe nach rechts fortsetzen (Zählen)'),
        ]);
      case 'm-prot':
        final prot = _wb?.sheets[_si].protected ?? false;
        _subMenu('Schutz', [
          ('lock', Icons.lock_open, 'Zellen sperren/entsperren'),
          ('protect', prot ? Icons.lock_open : Icons.lock, prot ? 'Blattschutz aufheben' : 'Blatt schützen'),
          if ((_wb?.sheets.length ?? 0) > 1)
            (
              'protectall',
              (_wb?.sheets.every((x) => x.protected) ?? false) ? Icons.lock_open : Icons.lock_outline,
              (_wb?.sheets.every((x) => x.protected) ?? false)
                  ? 'Schutz aller Blätter aufheben'
                  : 'Alle Blätter schützen',
            ),
        ]);
      case 'm-clear':
        _subMenu('Löschen', const [
          ('clear', Icons.backspace_outlined, 'Inhalt löschen'),
          ('clearfmt', Icons.format_clear, 'Inhalt und Formate löschen'),
        ]);
      case 'm-size':
        _subMenu('Spaltenbreite / Zeilenhöhe', const [
          ('colw', Icons.swap_horiz, 'Spaltenbreite …'),
          ('fit', Icons.width_normal, 'Optimale Spaltenbreite'),
          ('rowh', Icons.swap_vert, 'Zeilenhöhe …'),
        ]);
      case 'm-out':
        _subMenu('Drucken / Exportieren', const [
          ('print', Icons.print_outlined, 'Drucken / als PDF …'),
          ('xlsx', Icons.table_view, 'Als Excel-Datei (.xlsx) exportieren'),
          ('ods', Icons.table_view, 'Als OpenDocument-Datei (.ods) exportieren'),
        ]);
      case 'zin':
        setState(() => _zoom = math.min(3.0, _zoom + 0.15));
      case 'zout':
        setState(() => _zoom = math.max(0.5, _zoom - 0.15));
      case 'z100':
        setState(() => _zoom = 1.0);
      case 'down':
        _fill(down: true);
      case 'right':
        _fill(down: false);
      case 'sdown':
        _series(down: true);
      case 'sright':
        _series(down: false);
      case 'pivot':
        unawaited(_pivotMenu());
      case 'pivot-refresh':
        _pivotApply(_wb!.pivotAt(_si, _ac, _ar));
      case 'pivot-edit':
        unawaited(_pivotEdit());
      case 'pivot-remove':
        _pivotRemove();
      case 'ai':
        _aiSheet();
      case 'ai-new':
        unawaited(_aiCreateSheet());
      case 'ai-rework':
        unawaited(_aiReworkSheet());
      case 'names':
        _namesDialog();
      case 'lock':
        _toggleLock();
      case 'protect':
        _toggleProtect();
      case 'protectall':
        _toggleProtectAll();
      case 'freeze':
        _freezeDialog();
      case 'sort':
        _sortDialog();
      case 'filter':
        _toggleFilter();
      case 'saveas':
        _commit();
        unawaited(saveCopyAs(context, title: _title, kind: FederKind.sheet, bytes: Uint8List.fromList(utf8.encode(_wb!.toJsonString())), outside: () => XlsxExport.build(_wb!)));
      case 'image':
        unawaited(_insertImage());
      case 'valid':
        _validDialog();
      case 'note':
        unawaited(_noteDialog());
      case 'notes':
        unawaited(_noteList());
      case 'track':
        unawaited(_toggleTracking());
      case 'changes':
        unawaited(_reviewChanges());
      case 'link':
        unawaited(_linkDialog());
      case 'link-open':
        final t = _wb?.linkAt(_si, _ac, _ar);
        if (t != null) unawaited(_openLink(t));
      case 'pastesp':
        _subMenu('Einfügen speziell', [
          ('paste-values', Icons.pin_outlined, 'Nur Werte (Formeln werden zu Zahlen)'),
          ('paste-format', Icons.format_paint_outlined, 'Nur Format'),
          ('paste-all', Icons.content_paste, 'Alles'),
        ]);
      case 'paste-values':
        unawaited(_paste(mode: 'values'));
      case 'paste-format':
        unawaited(_paste(mode: 'format'));
      case 'paste-all':
        unawaited(_paste());
      case 'find':
        _findReplace();
      case 'clear':
        _clearSelection();
      case 'clearfmt':
        _clearSelection(formats: true);
      case 'insr' || 'delr' || 'insc' || 'delc':
        _structure(v);
      case 'colw':
        _colWidth();
      case 'fit':
        _autoFit();
      case 'rowh':
        _rowHeight();
      case 'xlsx':
        _exportXlsx();
      case 'ods':
        _exportXlsx(ods: true);
      case 'print':
        _print();
    }
  }

  /// KI-Vorschlag zur Auswahl. Geschrieben wird erst nach „Einsetzen/Übernehmen“ (rückgängig machbar).
  Future<void> _aiSheet() async {
    _commit();
    final wb = _wb!;
    final r = _rng;
    if ((r.r2 - r.r1 + 1) * (r.c2 - r.c1 + 1) > 2000) {
      _snack('Auswahl zu groß für die KI (höchstens 2000 Zellen).');
      return;
    }
    final lines = <String>[];
    for (var row = r.r1; row <= r.r2; row++) {
      final texts = <String>[];
      for (var c = r.c1; c <= r.c2; c++) {
        final raw = wb.rawAt(_si, c, row);
        texts.add(raw.replaceAll('\t', ' ').replaceAll('\n', ' '));
      }
      lines.add(texts.join('\t'));
    }
    final first = wb.rawAt(_si, r.c1, r.r1);
    final target = cellName(r.c1, r.r1);
    final out = await showAiTaskDialog(
      context,
      text: lines.join('\n'),
      tasks: sheetTasks,
      canApply: true,
      initialTaskId: first.startsWith('=') ? 'fix' : 'explain',
      wishLabel: 'Wunsch, z. B. „Summe der Spalte B bilden“ (optional)',
      formulaContext:
          'Die Auswahl ist ${cellName(r.c1, r.r1)}:${cellName(r.c2, r.r2)}; die erste gelieferte Zelle ist $target.',
      applyLabel: (t) => switch (t.kind) {
        AiKind.formula => 'In $target einsetzen',
        AiKind.cells => 'In Auswahl übernehmen',
        AiKind.text => 'Übernehmen',
      },
      formulaPreview: (f) => _previewFormula(f, r.c1, r.r1),
    );
    if (out == null || !mounted) return;
    switch (out.task.kind) {
      case AiKind.formula:
        _applyAiFormula(out.text, r.c1, r.r1);
      case AiKind.cells:
        _applyAiCells(out.text, r);
      case AiKind.text:
        break;
    }
  }

  /// Ergebnis (oder Fehlercode) der Formel in einer Kopie der Arbeitsmappe; null bei Problemen.
  String? _previewFormula(String formula, int col, int row) {
    try {
      final copy = Workbook.fromJsonString(_wb!.toJsonString());
      copy.sheets[_si].protected = false;
      copy.setInput(_si, col, row, formula);
      final v = copy.valueAt(_si, col, row);
      return v is SheetError ? v.code : copy.displayAt(_si, col, row);
    } catch (_) {
      return null;
    }
  }

  /// Setzt die vom Nutzer bestätigte Formel in die Zelle (rückgängig machbar).
  void _applyAiFormula(String formula, int col, int row) {
    if (_deny((c1: col, r1: row, c2: col, r2: row))) return;
    _pushUndo();
    _wb!.setInput(_si, col, row, formula);
    _touch();
    setState(() {
      _fitSize();
      _syncField();
    });
    _snack('Formel in ${cellName(col, row)} eingesetzt. Rückgängig über den Pfeil oben.');
  }

  /// Schreibt korrigierte Textzellen zurück, nur wenn die Antwort genau zur Auswahl passt.
  void _applyAiCells(String answer, CellRange r) {
    final rows = [
      for (final l in answer.replaceAll('\r\n', '\n').split('\n')) l.split('\t'),
    ];
    while (rows.isNotEmpty && rows.last.length == 1 && rows.last.first.trim().isEmpty) {
      rows.removeLast();
    }
    final h = r.r2 - r.r1 + 1, w = r.c2 - r.c1 + 1;
    if (rows.length != h || rows.any((x) => x.length != w)) {
      _snack('Die Antwort passt nicht zur Auswahl ($h × $w Zellen). Es wurde nichts geändert; du kannst sie kopieren.');
      return;
    }
    if (_deny(r)) return;
    final wb = _wb!;
    var changed = 0;
    _pushUndo();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final old = wb.rawAt(_si, r.c1 + x, r.r1 + y);
        final now = rows[y][x];
        if (old.startsWith('=') || old == now) continue;
        wb.setInput(_si, r.c1 + x, r.r1 + y, now);
        changed++;
      }
    }
    if (changed == 0) {
      _undo.removeLast();
      _snack('Keine Änderung nötig.');
      return;
    }
    _touch();
    setState(() {
      _fitSize();
      _syncField();
    });
    _snack('$changed Zelle${changed == 1 ? '' : 'n'} geändert. Rückgängig über den Pfeil oben.');
  }

  /// KI erstellt eine Tabelle. Nach Vorschau und Bestätigung als neues Blatt oder
  /// ab der markierten Zelle (nur in leere Zellen, es wird nie etwas überschrieben).
  Future<void> _aiCreateSheet() async {
    _commit();
    final wb = _wb!;
    final r = _rng;
    var selection = '';
    final cells = (r.r2 - r.r1 + 1) * (r.c2 - r.c1 + 1);
    if (cells > 1 && cells <= 2000) {
      final lines = <String>[
        for (var row = r.r1; row <= r.r2; row++)
          [
            for (var c = r.c1; c <= r.c2; c++)
              wb.rawAt(_si, c, row).replaceAll('\t', ' ').replaceAll('\n', ' '),
          ].join('\t'),
      ];
      selection = lines.join('\n');
    }
    final choice = await showAiTableDialog(
      context,
      insertLabel: 'Ab ${cellName(r.c1, r.r1)} einfügen',
      selection: selection,
    );
    if (choice == null || !mounted) return;
    _applyAiTable(choice, r.c1, r.r1);
  }

  /// KI arbeitet die Auswahl (bei einer einzelnen Zelle: das ganze Blatt) um. Nach Vorschau und
  /// Bestätigung als neues Blatt oder anstelle der Auswahl (rückgängig machbar).
  Future<void> _aiReworkSheet() async {
    _commit();
    final wb = _wb!;
    final sel = _rng;
    final whole = sel.r1 == sel.r2 && sel.c1 == sel.c2;
    final c1 = whole ? 0 : sel.c1, r1 = whole ? 0 : sel.r1;
    final c2 = whole ? wb.maxCol(_si) : sel.c2, r2 = whole ? wb.maxRow(_si) : sel.r2;
    final h = r2 - r1 + 1, w = c2 - c1 + 1;
    if (h < 1 || w < 1 || wb.sheets[_si].cells.isEmpty) {
      _snack('Das Blatt ist leer. Zum Anlegen einer neuen Tabelle nimm „KI: Tabelle erstellen“.');
      return;
    }
    if (h > 300 || w > 26 || h * w > AiRework.maxSheetCells) {
      _snack('Zu groß für die KI (höchstens 300 Zeilen, 26 Spalten, ${AiRework.maxSheetCells} Zellen). Markiere einen Teil.');
      return;
    }
    final rows = [
      for (var row = r1; row <= r2; row++)
        [for (var c = c1; c <= c2; c++) wb.rawAt(_si, c, row).replaceAll('\t', ' ').replaceAll('\n', ' ')],
    ];
    final choice = await showAiReworkSheetDialog(
      context,
      workbookJson: wb.toJsonString(),
      sheetIndex: _si,
      col: c1,
      row: r1,
      rows: rows,
      wholeSheet: whole,
      canReplace: !wb.sheets[_si].protected,
    );
    if (choice == null || !mounted) return;
    _applyAiRework(choice, c1, r1, h, w);
  }

  void _applyAiRework(AiReworkSheetChoice choice, int col, int row, int oldH, int oldW) {
    final wb = _wb!;
    final rows = choice.rows;
    final newW = rows.isEmpty ? 0 : rows.first.length;
    var replace = choice.replace;
    if (replace) {
      var ok = !wb.sheets[_si].protected && col + newW <= maxSheetCols && row + rows.length <= maxSheetRows;
      for (var r = 0; r < rows.length && ok; r++) {
        for (var c = 0; c < newW && ok; c++) {
          final outside = r >= oldH || c >= oldW;
          if (outside && (wb.rawAt(_si, col + c, row + r).isNotEmpty || wb.isSpill(_si, col + c, row + r))) ok = false;
        }
      }
      if (!ok) {
        replace = false;
        _snack('Die neue Tabelle braucht Platz, der nicht frei ist (oder das Blatt ist geschützt). Sie steht in einem neuen Blatt.');
      }
    }
    _pushUndo();
    if (replace) {
      final n = AiRework.apply(wb, _si, col, row, oldH, oldW, rows).length;
      _touch();
      setState(() {
        _fitSize();
        _syncField();
      });
      _snack('$n Zelle${n == 1 ? '' : 'n'} geändert. Rückgängig über den Pfeil oben.');
      return;
    }
    final si = wb.addSheet(wb.uniqueSheetName('KI-Überarbeitung'));
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < newW; c++) {
        if (rows[r][c].isNotEmpty) wb.setInput(si, col + c, row + r, rows[r][c]);
      }
    }
    _touch();
    _selectSheet(si);
  }

  void _applyAiTable(AiTableChoice choice, int col, int row) {
    final wb = _wb!;
    final rows = choice.rows;
    final width = rows.isEmpty ? 0 : rows.first.length;
    var newSheet = choice.newSheet;
    if (!newSheet) {
      final sh = wb.sheets[_si];
      var free = !sh.protected && col + width <= maxSheetCols && row + rows.length <= maxSheetRows;
      if (free) {
        for (var r = 0; r < rows.length && free; r++) {
          for (var c = 0; c < width; c++) {
            if (wb.rawAt(_si, col + c, row + r).isNotEmpty || wb.isSpill(_si, col + c, row + r)) {
              free = false;
              break;
            }
          }
        }
      }
      if (!free) {
        newSheet = true;
        _snack('Ab ${cellName(col, row)} ist nicht genug Platz oder das Blatt ist geschützt. '
            'Die Tabelle steht stattdessen in einem neuen Blatt.');
      }
    }
    _pushUndo();
    final si = newSheet ? wb.addSheet(wb.uniqueSheetName('KI-Tabelle')) : _si;
    final dc = newSheet ? 0 : col;
    final dr = newSheet ? 0 : row;
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < width; c++) {
        final v = rows[r][c];
        if (v.isEmpty) continue;
        wb.setInput(si, dc + c, dr + r, Workbook.shiftRaw(v, dc, dr));
      }
    }
    for (var c = 0; c < width; c++) {
      wb.setStyle(si, dc + c, dr, wb.styleAt(si, dc + c, dr).copyWith(bold: true));
    }
    _touch();
    if (newSheet) {
      _selectSheet(si);
    } else {
      setState(_fitSize);
    }
  }

  /// Zeilen/Spalten der Auswahl einfügen (davor, Anzahl wird erfragt) oder löschen.
  Future<void> _structure(String v) async {
    _commit();
    final r = _rng;
    final isRow = v.endsWith('r');
    final insert = v.startsWith('ins');
    final whole = isRow ? (r.r1 == 0 && r.r2 >= _rows - 1) : (r.c1 == 0 && r.c2 >= _cols - 1);
    if (whole) {
      _snack(
        isRow
            ? 'Markiere Zeilen (Zeilennummer antippen), nicht eine ganze Spalte.'
            : 'Markiere Spalten (Spaltenbuchstaben antippen), nicht eine ganze Zeile.',
      );
      return;
    }
    final n = isRow ? r.r2 - r.r1 + 1 : r.c2 - r.c1 + 1;
    var count = n;
    if (insert) {
      final asked = await _askCount(isRow ? 'Wie viele Zeilen einfügen?' : 'Wie viele Spalten einfügen?', n);
      if (asked == null) return;
      count = asked;
    }
    _applyStructure(isRow, insert, isRow ? r.r1 : r.c1, count);
  }

  void _applyStructure(bool isRow, bool insert, int at, int count) {
    final wb = _wb!;
    if (wb.sheets[_si].protected) {
      _snack('Das Blatt ist geschützt: Zeilen und Spalten lassen sich nicht einfügen oder löschen.');
      return;
    }
    _pushUndo();
    final ok = isRow
        ? (insert ? wb.insertRows(_si, at, count) : wb.deleteRows(_si, at, count))
        : (insert ? wb.insertCols(_si, at, count) : wb.deleteCols(_si, at, count));
    if (!ok) {
      _undo.removeLast();
      _snack('Das geht nicht: Es würde Inhalt über den Blattrand geschoben.');
      return;
    }
    setState(() {
      if (isRow) {
        _ar = at;
        _er = insert ? at + count - 1 : at;
      } else {
        _ac = at;
        _ec = insert ? at + count - 1 : at;
      }
      _ensureSize(_ec, _er);
      _syncField();
    });
    _touch();
  }

  Future<int?> _askCount(String title, int initial) {
    final ctl = TextEditingController(text: '$initial');
    return showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, 
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => Navigator.of(c).pop((int.tryParse(ctl.text) ?? initial).clamp(1, 1000)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(
            onPressed: () => Navigator.of(c).pop((int.tryParse(ctl.text) ?? initial).clamp(1, 1000)),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Langer Druck auf Spalten- oder Zeilenkopf: Menü für die betroffenen Spalten/Zeilen.
  Future<void> _headerMenu(bool col, int idx, Offset global) async {
    _commit();
    final r0 = _rng;
    final inside = col
        ? (r0.r1 == 0 && r0.r2 >= _rows - 1 && idx >= r0.c1 && idx <= r0.c2)
        : (r0.c1 == 0 && r0.c2 >= _cols - 1 && idx >= r0.r1 && idx <= r0.r2);
    if (!inside) {
      setState(() {
        if (col) {
          _ac = idx;
          _ar = 0;
          _ec = idx;
          _er = _rows - 1;
        } else {
          _ac = 0;
          _ar = idx;
          _ec = _cols - 1;
          _er = idx;
        }
        _syncField();
      });
    }
    HapticFeedback.selectionClick();
    final r = _rng;
    final n = col ? r.c2 - r.c1 + 1 : r.r2 - r.r1 + 1;
    final label = col ? 'Spalten' : 'Zeilen';
    final sh = _wb!.sheets[_si];
    final brk = col ? sh.colBreaks.contains(r.c1) : sh.rowBreaks.contains(r.r1);
    final v = await _popup(global, [
      ..._clipItems(_canPaste),
      const PopupMenuDivider(),
      _mi('ins', Icons.add_box_outlined, '$label einfügen ($n)'),
      _mi('del', Icons.indeterminate_check_box_outlined, '$label löschen'),
      const PopupMenuDivider(),
      _mi('size', col ? Icons.width_normal_outlined : Icons.height, col ? 'Spaltenbreite …' : 'Zeilenhöhe …'),
      _mi('fit', null, col ? 'Optimale Breite' : 'Optimale Höhe'),
      if (!col) _mi('unhide', null, 'Einblenden'),
      if (!col) _mi('hide', null, 'Ausblenden'),
      const PopupMenuDivider(),
      _mi('cellfmt', Icons.crop_square, 'Zelle …'),
      _mi('charfmt', Icons.text_fields, 'Zeichen …'),
      _mi('brk', Icons.insert_page_break_outlined, brk ? 'Seitenumbruch entfernen' : 'Seitenumbruch davor'),
    ]);
    if (v == null || !mounted) return;
    if (await _commonAction(v, global) || !mounted) return;
    switch (v) {
      case 'ins':
        _applyStructure(!col, true, col ? r.c1 : r.r1, n);
      case 'del':
        _applyStructure(!col, false, col ? r.c1 : r.r1, n);
      case 'brk':
        _pushUndo();
        _wb!.toggleBreak(_si, !col, col ? r.c1 : r.r1);
        _touch();
        setState(() {});
      case 'size':
        if (col) {
          await _colWidth();
        } else {
          await _rowHeight();
        }
      case 'fit':
        col ? _autoFit() : _autoFitRows();
      case 'hide':
        _pushUndo();
        final sh = _wb!.sheets[_si];
        for (var rr = r.r1; rr <= r.r2; rr++) {
          sh.hiddenRows.add(rr);
        }
        _wb!.chartChanged();
        _touch();
        setState(() {});
      case 'unhide':
        final sh = _wb!.sheets[_si];
        if (sh.hiddenRows.isEmpty) {
          _snack('Es sind keine Zeilen ausgeblendet.');
          return;
        }
        _pushUndo();
        // Eingeblendet wird in und neben der Markierung; liegt dort nichts, alles.
        final before = sh.hiddenRows.length;
        {
          // Ausgeblendete Zeilen haben keine Höhe und lassen sich nicht antippen.
          var lo = r.r1;
          var hi = r.r2;
          while (sh.hiddenRows.contains(lo - 1)) {
            lo--;
          }
          while (sh.hiddenRows.contains(hi + 1)) {
            hi++;
          }
          for (var rr = lo; rr <= hi; rr++) {
            sh.hiddenRows.remove(rr);
          }
        }
        if (sh.hiddenRows.length == before) sh.hiddenRows.clear();
        _wb!.chartChanged();
        _touch();
        setState(() {});
    }
  }

  // ------------------------------------------------ Namen, Schutz

  /// Fester Hinweis, solange das Blatt geschützt ist (unabhängig von kurzen Einblendungen).
  Widget _protectBanner(ColorScheme cs) => Material(
    color: cs.tertiaryContainer,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 18, color: cs.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Blatt gesperrt – gesperrte Zellen sind nicht änderbar.',
              style: TextStyle(color: cs.onTertiaryContainer, fontSize: 13),
            ),
          ),
          TextButton(
            key: const Key('unprotect-banner'),
            onPressed: _toggleProtect,
            child: const Text('Aufheben'),
          ),
        ],
      ),
    ),
  );

  /// Fragt ein Kennwort ab (obscured). `null` = abgebrochen.
  Future<String?> _askPassword(String title, {String? hint, String? error}) {
    final ctl = TextEditingController();
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, 
          key: const Key('pw-field'),
          controller: ctl,
          autofocus: true,
          obscureText: true,
          decoration: InputDecoration(helperText: hint, errorText: error, helperMaxLines: 4),
          onSubmitted: (_) => Navigator.of(c).pop(ctl.text),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(key: const Key('pw-ok'), onPressed: () => Navigator.of(c).pop(ctl.text), child: const Text('OK')),
        ],
      ),
    );
  }

  /// Schützt alle Blätter der Mappe mit einem Kennwort bzw. hebt den Schutz aller auf.
  Future<void> _toggleProtectAll() async {
    _commit();
    final shs = _wb!.sheets;
    final allOn = shs.every((x) => x.protected);
    if (allOn) {
      String? pw;
      if (shs.any((x) => x.protectHash != null)) {
        pw = await _askPassword('Kennwort zum Aufheben (alle Blätter)');
        if (pw == null || !mounted) return;
      }
      _pushUndo();
      var kept = 0;
      for (final x in shs) {
        if (x.protectHash != null && !x.checkPassword(pw ?? '')) {
          kept++;
          continue;
        }
        x.protected = false;
        x.protectHash = null;
      }
      _wb!.chartChanged();
      _touch();
      setState(() {});
      _snack(
        kept == 0
            ? 'Schutz aller Blätter aufgehoben.'
            : 'Schutz aufgehoben, außer bei $kept Blatt/Blättern mit anderem Kennwort.',
      );
      return;
    }
    final pw = await _askPassword(
      'Alle Blätter schützen',
      hint:
          'Ein Kennwort für alle Blätter (optional, leer lassen = ohne). Wie in Excel nur ein schwacher Schutz vor '
          'Versehen, es verschlüsselt nichts. Vergisst Du es, gibt es keine Wiederherstellung.',
    );
    if (pw == null || !mounted) return;
    final hash = pw.isEmpty ? null : Workbook.passwordHash(pw);
    _pushUndo();
    for (final x in shs) {
      if (x.protected) continue;
      x.protected = true;
      x.protectHash = hash;
    }
    _wb!.chartChanged();
    _touch();
    setState(() {});
    _snack('Alle Blätter geschützt${hash != null ? ' (mit Kennwort)' : ''}. Bereits geschützte Blätter behalten ihr Kennwort.');
  }

  Future<void> _toggleProtect() async {
    _commit();
    final sh = _wb!.sheets[_si];
    String? hash;
    if (sh.protected) {
      if (sh.protectHash != null) {
        final pw = await _askPassword('Kennwort zum Aufheben');
        if (pw == null || !mounted) return;
        if (!sh.checkPassword(pw)) {
          _snack('Falsches Kennwort. Der Blattschutz bleibt aktiv.');
          return;
        }
      }
    } else {
      final pw = await _askPassword(
        'Blatt schützen',
        hint: 'Kennwort (optional, leer lassen = ohne). Es ist wie in Excel nur ein schwacher Schutz vor Versehen und '
            'verschlüsselt nichts. Vergisst Du es, gibt es keine Wiederherstellung.',
      );
      if (pw == null || !mounted) return;
      if (pw.isNotEmpty) hash = Workbook.passwordHash(pw);
    }
    _pushUndo();
    sh.protected = !sh.protected;
    sh.protectHash = sh.protected ? hash : null;
    _wb!.chartChanged();
    _touch();
    setState(() {});
    _snack(
      sh.protected
          ? 'Blatt geschützt${hash != null ? ' (mit Kennwort)' : ''}: gesperrte Zellen lassen sich nicht ändern. Entsperrte Zellen bleiben bearbeitbar.'
          : 'Blattschutz aufgehoben.',
    );
  }

  /// Markierte Zellen sperren bzw. entsperren (wirkt erst bei geschütztem Blatt).
  void _toggleLock() {
    _commit();
    final wb = _wb!;
    final sh = wb.sheets[_si];
    if (sh.protected) {
      _snack('Zum Ändern der Sperre erst den Blattschutz aufheben.');
      return;
    }
    final r = _rng;
    var allUnlocked = true;
    for (var rr = r.r1; rr <= r.r2 && allUnlocked; rr++) {
      for (var c = r.c1; c <= r.c2; c++) {
        if (!(sh.at(c, rr)?.style.unlocked ?? false)) {
          allUnlocked = false;
          break;
        }
      }
    }
    _pushUndo();
    wb.restyle(_si, r.c1, r.r1, r.c2, r.r2, (s) => s.copyWith(unlocked: !allUnlocked));
    _touch();
    setState(() {});
    _snack(
      allUnlocked
          ? 'Zellen sind wieder gesperrt (wirkt nach „Blatt schützen“).'
          : 'Zellen entsperrt: bleiben auch bei geschütztem Blatt bearbeitbar.',
    );
  }

  Future<void> _namesDialog() async {
    _commit();
    final wb = _wb!;
    final r = _rng;
    final go = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) {
          final keys = wb.names.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
          return AlertDialog(
            title: const Text('Benannte Bereiche'),
            content: SizedBox(
              width: 340,
              child: keys.isEmpty
                  ? const Text('Noch keine Namen. Markiere Zellen und lege einen Namen an, um ihn in Formeln zu verwenden (z. B. =SUMME(Umsatz)).')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final k in keys)
                          ListTile(
                            dense: true,
                            title: Text(k),
                            subtitle: Text(wb.names[k]!.replaceAll(r'$', '')),
                            onTap: () => Navigator.of(c).pop(k),
                            trailing: IconButton(
                              tooltip: 'Name löschen',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () {
                                _pushUndo();
                                wb.removeName(k);
                                _touch();
                                setSt(() {});
                              },
                            ),
                          ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                key: const Key('name-new'),
                onPressed: () => Navigator.of(c).pop('\u0000new'),
                child: Text('Neu für ${_rangeName}'),
              ),
              TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Schließen')),
            ],
          );
        },
      ),
    );
    if (go == null || !mounted) return;
    if (go == '\u0000new') {
      final ctl = TextEditingController();
      final name = await showDialog<String>(useRootNavigator: false, 
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, setSt) {
            final t = ctl.text.trim();
            final problem = t.isEmpty ? null : Workbook.nameProblem(t);
            return AlertDialog(
              title: Text('Name für ${_rangeName}'),
              content: TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('name-field'),
                controller: ctl,
                autofocus: true,
                onChanged: (_) => setSt(() {}),
                decoration: InputDecoration(
                  helperText: 'Buchstaben, Ziffern, _ und . ; kein Zellbezug (A1)',
                  errorText: problem,
                  errorMaxLines: 3,
                ),
                onSubmitted: (_) {
                  if (Workbook.nameProblem(ctl.text.trim()) == null) Navigator.of(c).pop(ctl.text.trim());
                },
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
                TextButton(
                  key: const Key('name-ok'),
                  onPressed: t.isEmpty || problem != null ? null : () => Navigator.of(c).pop(t),
                  child: const Text('OK'),
                ),
              ],
            );
          },
        ),
      );
      if (name == null || name.isEmpty || !mounted) return;
      _pushUndo();
      if (!wb.setName(name, wb.refText(_si, r.c1, r.r1, r.c2, r.r2))) {
        _undo.removeLast();
        _snack('„$name“ ist kein gültiger Name: ${Workbook.nameProblem(name) ?? 'Bezug nicht lesbar.'}');
        return;
      }
      _touch();
      setState(() {});
      return;
    }
    // Zum Bereich springen
    final n = wb.namedNode(go);
    final a = n is RangeNode ? n.a : (n is RefNode ? n : null);
    final b = n is RangeNode ? n.b : a;
    if (a == null || b == null) return;
    final si = a.sheet == null ? _si : wb.sheetIndexByName(a.sheet!);
    if (si == null) return;
    if (si != _si) _selectSheet(si);
    setState(() {
      _ac = math.min(a.col, b.col);
      _ar = math.min(a.row, b.row);
      _ec = math.max(a.col, b.col);
      _er = math.max(a.row, b.row);
      _syncField();
    });
    _ensureSize(_ec, _er);
    _ensureVisible();
  }

  // ------------------------------------------------ Fixieren, Sortieren, Filtern

  /// Autovervollständigung: Einträge derselben Spalte, die mit dem getippten Text beginnen.
  Widget _suggestBar(ColorScheme cs) {
    return ListenableBuilder(
      listenable: _fx,
      builder: (context, _) {
        final t = _fx.text;
        final wb = _wb;
        if (!_editing || wb == null || t.isEmpty || t.startsWith('=') || _si >= wb.sheets.length) return const SizedBox.shrink();
        final sh = wb.sheets[_si];
        final low = t.toLowerCase();
        final found = <String>{};
        for (final e in sh.cells.entries) {
          if (Sheet.colOf(e.key) != _ac || Sheet.rowOf(e.key) == _ar) continue;
          final raw = e.value.raw;
          if (raw.isEmpty || raw.startsWith('=') || raw.length <= t.length || double.tryParse(raw.replaceAll(',', '.')) != null) continue;
          if (raw.toLowerCase().startsWith(low)) found.add(raw);
          if (found.length >= 8) break;
        }
        if (found.isEmpty) return const SizedBox.shrink();
        return Material(
          color: cs.surfaceContainerHigh,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                for (final f in found)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(f),
                      onPressed: () {
                        _fx.text = f;
                        _fx.selection = TextSelection.collapsed(offset: f.length);
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  CellStyle? _painter;

  /// Format übertragen: 1. Tipp nimmt das Format der aktiven Zelle auf, 2. Tipp wendet es auf die Auswahl an.
  void _formatPainter() {
    _commit();
    final wb = _wb!;
    if (_painter == null) {
      setState(() => _painter = wb.styleAt(_si, _ac, _ar));
      _snack('Format aufgenommen. Zielbereich markieren und den Pinsel nochmal tippen.');
      return;
    }
    final st = _painter!;
    if (_deny()) return;
    final r = _rng;
    _pushUndo();
    for (var row = r.r1; row <= r.r2; row++) {
      for (var c = r.c1; c <= r.c2; c++) {
        wb.setStyle(_si, c, row, st);
      }
    }
    _touch();
    setState(() => _painter = null);
  }

  // ------------------------------------------------------------ Suchen & Ersetzen

  bool _fCase = false, _fWhole = false, _fAll = false, _fValues = false;

  bool _hit(String text, String q) {
    if (q.isEmpty) return false;
    return _fWhole ? TextFind.same(text, q, matchCase: _fCase) : TextFind.find(text, q, matchCase: _fCase).isNotEmpty;
  }

  /// Text, in dem gesucht wird: Eingabe (bei Formeln der Formeltext) oder angezeigtes Ergebnis.
  String _hay(int si, int key) {
    final wb = _wb!;
    final col = Sheet.colOf(key), row = Sheet.rowOf(key);
    return _fValues ? wb.displayAt(si, col, row) : wb.sheets[si].cells[key]!.raw;
  }

  /// Alle Treffer als (Blatt, Zellschlüssel), nach Blatt und Zeile sortiert.
  List<(int, int)> _hits(String q) {
    final wb = _wb!;
    final out = <(int, int)>[];
    final sheets = _fAll ? [for (var i = 0; i < wb.sheets.length; i++) i] : [_si];
    for (final si in sheets) {
      final keys = wb.sheets[si].cells.keys.where((k) => wb.sheets[si].cells[k]!.raw.isNotEmpty && _hit(_hay(si, k), q)).toList()..sort();
      for (final k in keys) {
        out.add((si, k));
      }
    }
    return out;
  }

  /// Nächster Treffer hinter der aktiven Zelle (mit Umbruch). `false`, wenn keiner da ist.
  bool _findNext(String q) {
    final hits = _hits(q);
    if (hits.isEmpty) return false;
    final cur = Sheet.key(_ac, _ar);
    final next = hits.firstWhere((h) => h.$1 > _si || (h.$1 == _si && h.$2 > cur), orElse: () => hits.first);
    if (next.$1 != _si) {
      setState(() {
        _si = next.$1;
        _fitSize();
      });
    }
    _select(Sheet.colOf(next.$2), Sheet.rowOf(next.$2));
    return true;
  }

  /// Neuer Zellinhalt nach dem Ersetzen oder `null`, wenn die Zelle nicht ersetzt werden kann (Formel bei „Ergebnisse“).
  String? _replaced(int si, int key, String q, String to) {
    final raw = _wb!.sheets[si].cells[key]!.raw;
    if (_fValues && raw.startsWith('=')) return null;
    if (_fWhole) return to;
    return TextFind.replaceAll(raw, q, to, matchCase: _fCase);
  }

  Future<void> _findReplace() async {
    _commit();
    final wb = _wb!;
    final fq = TextEditingController();
    final fr = TextEditingController();
    var info = '';
    await showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Suchen und Ersetzen'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  contextMenuBuilder: federContextMenu,
                  key: const Key('sheet-find-field'),
                  controller: fq,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Suchen'),
                  onChanged: (v) {
                    final n = v.isEmpty ? 0 : _hits(v).length;
                    set(() => info = v.isEmpty ? '' : (n == 0 ? 'Nichts gefunden.' : '$n Zelle(n) mit Treffer${_fAll ? ' (alle Blätter)' : ' (dieses Blatt)'}'));
                  },
                ),
                TextField(contextMenuBuilder: federContextMenu, controller: fr, decoration: const InputDecoration(labelText: 'Ersetzen durch')),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Groß-/Kleinschreibung beachten'),
                  value: _fCase,
                  onChanged: (v) => set(() => _fCase = v ?? false),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ganze Zelle'),
                  value: _fWhole,
                  onChanged: (v) => set(() => _fWhole = v ?? false),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('In allen Blättern'),
                  value: _fAll,
                  onChanged: (v) => set(() => _fAll = v ?? false),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('In Ergebnissen statt Formeln suchen'),
                  subtitle: const Text('Ersetzt wird dann nur in Zellen ohne Formel'),
                  value: _fValues,
                  onChanged: (v) => set(() => _fValues = v ?? false),
                ),
                if (info.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(info)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Schließen')),
            TextButton(
              onPressed: () {
                final ok = _findNext(fq.text);
                set(() => info = ok ? 'Gefunden: ${wb.sheets[_si].name}!${cellName(_ac, _ar)}' : 'Nichts gefunden.');
              },
              child: const Text('Weitersuchen'),
            ),
            TextButton(
              onPressed: () {
                if (fq.text.isEmpty) return;
                final key = Sheet.key(_ac, _ar);
                final cell = wb.sheets[_si].cells[key];
                final here = cell != null && cell.raw.isNotEmpty && _hit(_hay(_si, key), fq.text);
                if (!here) {
                  final ok = _findNext(fq.text);
                  set(() => info = ok ? 'Gefunden: ${wb.sheets[_si].name}!${cellName(_ac, _ar)} – nochmal „Ersetzen“.' : 'Nichts gefunden.');
                  return;
                }
                final nv = _replaced(_si, key, fq.text, fr.text);
                if (nv == null) {
                  set(() => info = 'Diese Zelle enthält eine Formel – Ersetzen nur im Formeltext möglich.');
                  return;
                }
                if (_deny((c1: _ac, r1: _ar, c2: _ac, r2: _ar))) return;
                _pushUndo();
                wb.setInput(_si, _ac, _ar, nv);
                _touch();
                final ok = _findNext(fq.text);
                set(() => info = ok ? 'Ersetzt. Nächster Treffer: ${wb.sheets[_si].name}!${cellName(_ac, _ar)}' : 'Ersetzt. Keine weiteren Treffer.');
              },
              child: const Text('Ersetzen'),
            ),
            FilledButton(
              onPressed: () {
                if (fq.text.isEmpty) return;
                final hits = _hits(fq.text);
                if (hits.isEmpty) {
                  set(() => info = 'Nichts gefunden.');
                  return;
                }
                if (hits.any((h) => wb.isLocked(h.$1, Sheet.colOf(h.$2), Sheet.rowOf(h.$2)))) {
                  set(() => info = 'Gesperrte Zellen im Treffer – Schutz aufheben.');
                  return;
                }
                _pushUndo();
                var n = 0;
                for (final h in hits) {
                  final nv = _replaced(h.$1, h.$2, fq.text, fr.text);
                  if (nv == null) continue;
                  wb.setInput(h.$1, Sheet.colOf(h.$2), Sheet.rowOf(h.$2), nv);
                  n++;
                }
                _touch();
                set(() => info = '$n Zelle(n) ersetzt${n < hits.length ? ', ${hits.length - n} mit Formel übersprungen' : ''}.');
              },
              child: const Text('Alle ersetzen'),
            ),
          ],
        ),
      ),
    );
    fq.dispose();
    fr.dispose();
    if (mounted) setState(_syncField);
  }

  /// Hyperlink der gewählten Zelle setzen, ändern oder entfernen.
  Future<void> _linkDialog() async {
    _commit();
    final wb = _wb!;
    final cur = wb.linkAt(_si, _ac, _ar);
    final ctl = TextEditingController(text: cur ?? '');
    final res = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Hyperlink für ${cellName(_ac, _ar)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              contextMenuBuilder: federContextMenu,
              key: const Key('link-field'),
              controller: ctl,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'https://…, E-Mail-Adresse oder #Tabelle2!A1'),
            ),
            const SizedBox(height: 8),
            const Text('Leer lassen entfernt den Link. „#Tabelle2!A1“ springt in ein Blatt dieser Tabelle.', style: TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          if (cur != null) TextButton(key: const Key('link-remove'), onPressed: () => Navigator.of(c).pop(''), child: const Text('Entfernen')),
          FilledButton(key: const Key('link-ok'), onPressed: () => Navigator.of(c).pop(ctl.text), child: const Text('OK')),
        ],
      ),
    );
    ctl.dispose();
    if (res == null || !mounted) return;
    if (res.trim().isEmpty) {
      _pushUndo();
      wb.setLink(_si, _ac, _ar, null);
      _touch();
      setState(() {});
      _snack('Link entfernt.');
      return;
    }
    final t = SheetLink.normalize(res);
    if (t == null) {
      _snack('Das ist kein gültiger Link (erlaubt: Web, E-Mail, Telefon oder #Blatt!Zelle).');
      return;
    }
    _pushUndo();
    wb.setLink(_si, _ac, _ar, t);
    _touch();
    setState(() {});
    _snack('Link gesetzt.');
  }

  Future<void> _openLink(String t) async {
    final i = SheetLink.internal(t);
    if (i != null) {
      final wb = _wb!;
      var si = _si;
      if (i.sheet.isNotEmpty) {
        si = wb.sheets.indexWhere((s) => s.name == i.sheet);
        if (si < 0) {
          _snack('Das Blatt „${i.sheet}“ gibt es nicht.');
          return;
        }
      }
      _selectSheet(si);
      _select(i.col, i.row);
      return;
    }
    final u = Uri.tryParse(t);
    if (u == null || !await launchUrl(u, mode: LaunchMode.externalApplication)) _snack('Der Link lässt sich nicht öffnen.');
  }

  /// Zeile unter der Formelzeile: Ziel des Links der gewählten Zelle mit „Öffnen“.
  Widget _linkBar(ColorScheme cs) {
    final wb = _wb;
    if (wb == null || _editing || _si >= wb.sheets.length) return const SizedBox.shrink();
    final t = wb.linkAt(_si, _ac, _ar);
    if (t == null) return const SizedBox.shrink();
    return Material(
      color: cs.surfaceContainerHigh,
      child: Padding(
        key: const Key('link-bar'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(
          children: [
            Icon(Icons.link, size: 18, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis)),
            TextButton(key: const Key('link-open'), onPressed: () => unawaited(_openLink(t)), child: const Text('Öffnen')),
            IconButton(key: const Key('link-edit'), tooltip: 'Link ändern', visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => unawaited(_linkDialog())),
          ],
        ),
      ),
    );
  }

  /// Kommentar der gewählten Zelle.
  Widget _noteBar(ColorScheme cs) {
    final wb = _wb;
    if (wb == null || _editing || _si >= wb.sheets.length) return const SizedBox.shrink();
    final n = wb.noteAt(_si, _ac, _ar);
    if (n == null) return const SizedBox.shrink();
    return Material(
      color: cs.tertiaryContainer,
      child: InkWell(
        key: const Key('note-bar'),
        onTap: () => unawaited(_noteDialog()),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.comment_outlined, size: 18, color: cs.onTertiaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(n.author.isEmpty ? n.text : '${n.author}: ${n.text}', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onTertiaryContainer)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Kommentar der gewählten Zelle schreiben, ändern oder erledigen (entfernen).
  Future<void> _noteDialog() async {
    _commit();
    final wb = _wb!;
    final si = _si, col = _ac, row = _ar;
    final cur = wb.noteAt(si, col, row);
    final ctl = TextEditingController(text: cur?.text ?? '');
    final res = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Kommentar zu ${cellName(col, row)}'),
        content: TextField(
          contextMenuBuilder: federContextMenu,
          key: const Key('note-field'),
          controller: ctl,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          if (cur != null) TextButton(key: const Key('note-done'), onPressed: () => Navigator.of(c).pop(''), child: const Text('Erledigt (entfernen)')),
          FilledButton(key: const Key('note-ok'), onPressed: () => Navigator.of(c).pop(ctl.text), child: const Text('Speichern')),
        ],
      ),
    );
    ctl.dispose();
    if (res == null || !mounted || res.trimRight() == (cur?.text ?? '')) return;
    _pushUndo();
    wb.setNote(si, col, row, res, cur?.author ?? '');
    _touch();
    setState(() {});
  }

  /// Alle Kommentare der Datei; Antippen springt zur Zelle.
  Future<void> _noteList() async {
    _commit();
    final wb = _wb!;
    final all = [
      for (var i = 0; i < wb.sheets.length; i++)
        for (final k in wb.sheets[i].notes.keys.toList()..sort()) (si: i, col: Sheet.colOf(k), row: Sheet.rowOf(k), note: wb.sheets[i].notes[k]!),
    ];
    if (all.isEmpty) {
      _snack('Keine Kommentare.');
      return;
    }
    final hit = await showDialog<int>(
      useRootNavigator: false,
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Kommentare'),
        children: [
          for (var i = 0; i < all.length; i++)
            SimpleDialogOption(
              key: Key('note-item-$i'),
              onPressed: () => Navigator.of(c).pop(i),
              child: Text('${wb.sheets[all[i].si].name} ${cellName(all[i].col, all[i].row)}: ${all[i].note.text}', maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    );
    if (hit == null || !mounted) return;
    final h = all[hit];
    _selectSheet(h.si);
    _select(h.col, h.row);
  }

  Future<void> _validDialog() async {
    _commit();
    final wb = _wb!;
    final r = _rng;
    final res = await showValidationDialog(
      context,
      current: wb.validationAt(_si, _ac, _ar),
      c1: r.c1,
      r1: r.r1,
      c2: r.c2,
      r2: r.r2,
    );
    if (res == null || !mounted) return;
    _pushUndo();
    wb.setValidation(_si, r.c1, r.r1, r.c2, r.r2, res.rule);
    _touch();
    setState(() {});
    _snack(res.rule == null ? 'Überprüfung entfernt.' : 'Regel gesetzt: ${res.rule!.describe()}');
  }

  /// Auswahlliste der aktiven Zelle öffnen und gewählten Eintrag übernehmen.
  Future<void> _pickList() async {
    final wb = _wb!;
    final v = wb.validationAt(_si, _ac, _ar);
    if (v == null || !v.isList) return;
    final opts = wb.validationOptions(_si, v);
    if (opts.isEmpty) {
      _snack('Die Liste ist leer.');
      return;
    }
    final pick = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Auswahl für ${cellName(_ac, _ar)}'),
        children: [
          SizedBox(
            width: 320,
            height: math.min(opts.length * 48.0, 360),
            child: ListView(
              children: [for (final o in opts) ListTile(dense: true, title: Text(o), onTap: () => Navigator.pop(c, o))],
            ),
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    _commit();
    if (_deny((c1: _ac, r1: _ar, c2: _ac, r2: _ar))) return;
    _pushUndo();
    wb.setInput(_si, _ac, _ar, pick);
    _touch();
    setState(_syncField);
  }

  Future<void> _freezeDialog() async {
    _commit();
    final sh = _wb!.sheets[_si];
    final r = _rng;
    final v = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Fenster fixieren'),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'here'), child: Text('Bis vor ${cellName(_ac, _ar)} fixieren (Zeilen oben, Spalten links)')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'row'), child: const Text('Oberste Zeile fixieren')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'col'), child: const Text('Erste Spalte fixieren')),
          if (sh.freezeCols > 0 || sh.freezeRows > 0)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, 'off'), child: const Text('Fixierung aufheben')),
        ],
      ),
    );
    if (v == null || !mounted) return;
    _pushUndo();
    switch (v) {
      case 'here':
        sh.freezeCols = r.c1;
        sh.freezeRows = r.r1;
      case 'row':
        sh.freezeRows = 1;
        sh.freezeCols = 0;
      case 'col':
        sh.freezeCols = 1;
        sh.freezeRows = 0;
      case 'off':
        sh.freezeCols = 0;
        sh.freezeRows = 0;
    }
    if (_hc.hasClients) _hc.jumpTo(0);
    if (_vc.hasClients) _vc.jumpTo(0);
    _wb!.chartChanged();
    _touch();
    setState(() {});
  }

  /// Bereich für Sortieren/Filtern: Auswahl, sonst zusammenhängender Datenbereich.
  CellRange _dataRange() {
    final sh = _wb!.sheets[_si];
    final f = sh.filter;
    if (_single) {
      if (f != null) return (c1: f.c1, r1: f.r1, c2: f.c2, r2: f.r2);
      return sh.currentRegion(_ac, _ar);
    }
    return _rng;
  }

  Future<void> _toggleTracking() async {
    _commit();
    final wb = _wb!;
    if (!wb.tracking) {
      _pushUndo();
      wb.startTracking();
    } else if (wb.trackedChanges().isNotEmpty || wb.sheets.any((s) => s.trackLog.isNotEmpty)) {
      final action = await showDialog<String>(
        useRootNavigator: false,
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Aufzeichnung beenden?'),
          content: const Text('Es gibt noch offene Änderungen.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Abbrechen')),
            TextButton(onPressed: () => Navigator.of(d).pop('reject'), child: const Text('Verwerfen')),
            FilledButton(onPressed: () => Navigator.of(d).pop('accept'), child: const Text('Übernehmen')),
          ],
        ),
      );
      if (action == null || !mounted) return;
      _pushUndo();
      if (action == 'reject') {
        for (final change in wb.trackedChanges()) {
          wb.rejectChange(change);
        }
      }
      wb.stopTracking();
    } else {
      _pushUndo();
      wb.stopTracking();
    }
    _touch();
    setState(_syncField);
  }

  /// Aufgezeichnete Änderungen einzeln oder alle annehmen bzw. ablehnen.
  Future<void> _reviewChanges() async {
    _commit();
    await showDialog<void>(
      useRootNavigator: false,
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) {
          final wb = _wb!;
          final items = wb.trackedChanges();
          final log = [for (final s in wb.sheets) ...s.trackLog];
          void apply(void Function() change) {
            _pushUndo();
            change();
            _touch();
            setState(_syncField);
            set(() {});
          }

          String show(String raw) => raw.isEmpty ? '(leer)' : raw;
          return AlertDialog(
            title: Text('Änderungen (${items.length})'),
            content: SizedBox(
              width: 420,
              child: !wb.tracking
                  ? const Text('Zum Aufzeichnen im Menü „Änderungen aufzeichnen“ einschalten.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        if (items.isEmpty && log.isEmpty) const Text('Keine Änderungen.'),
                        for (var i = 0; i < items.length; i++)
                          ListTile(
                            key: Key('sheet-change-$i'),
                            dense: true,
                            title: Text('${wb.sheets[items[i].sheet].name} · ${wb.refText(items[i].sheet, items[i].col, items[i].row, items[i].col, items[i].row).split('!').last.replaceAll(r'$', '')}'),
                            subtitle: Text('${show(items[i].before)} → ${show(items[i].after)}', maxLines: 3, overflow: TextOverflow.ellipsis),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(key: Key('sheet-change-ok-$i'), tooltip: 'Annehmen', icon: const Icon(Icons.check), onPressed: () => apply(() => wb.acceptChange(items[i]))),
                                IconButton(key: Key('sheet-change-no-$i'), tooltip: 'Ablehnen', icon: const Icon(Icons.close), onPressed: () => apply(() => wb.rejectChange(items[i]))),
                              ],
                            ),
                          ),
                        for (final line in log) Padding(padding: const EdgeInsets.only(top: 8), child: Text(line)),
                        if (log.isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text('Gelöschte Zeilen, Spalten und Blätter lassen sich nur über „Rückgängig“ zurückholen.'),
                          ),
                      ],
                    ),
            ),
            actions: [
              if (items.isNotEmpty)
                TextButton(onPressed: () => apply(() => items.forEach(wb.rejectChange)), child: const Text('Alle ablehnen')),
              if (items.isNotEmpty || log.isNotEmpty)
                TextButton(
                  onPressed: () => apply(() {
                    items.forEach(wb.acceptChange);
                    for (final s in wb.sheets) {
                      s.trackLog.clear();
                    }
                  }),
                  child: const Text('Alle annehmen'),
                ),
              TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Schließen')),
            ],
          );
        },
      ),
    );
  }

  void _toggleFilter() {
    _commit();
    final wb = _wb!;
    final sh = wb.sheets[_si];
    _pushUndo();
    if (sh.filter != null) {
      sh.filter = null;
    } else {
      final r = _dataRange();
      if (r.r2 <= r.r1) {
        _snack('Für den Filter braucht es eine Überschriftenzeile und mindestens eine Datenzeile.');
        return;
      }
      sh.filter = SheetFilter(r.c1, r.r1, r.c2, r.r2);
      _snack(
        'Filter auf ${cellName(r.c1, r.r1)}:${cellName(r.c2, r.r2)} gesetzt (oberste Zeile = Überschrift). '
        'Stimmt der Bereich nicht: Filter ausschalten, eine einzelne Zelle in der Liste antippen, wieder einschalten.',
      );
    }
    wb.chartChanged();
    _touch();
    setState(() {});
  }

  Future<void> _filterDialog(int c) async {
    final wb = _wb!;
    final f = wb.sheets[_si].filter;
    if (f == null) return;
    final seen = <String>{};
    for (var r = f.r1 + 1; r <= f.r2; r++) {
      seen.add(wb.displayAt(_si, c, r));
    }
    final values = seen.toList()..sort((a, b) {
      final x = parseNumber(a), y = parseNumber(b);
      if (x != null && y != null) return x.compareTo(y);
      if (x != null) return -1;
      if (y != null) return 1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    final head = wb.displayAt(_si, c, f.r1);
    final res = await showFilterDialog(
      context,
      title: head.isEmpty ? 'Filter ${colNameOf(c)}' : 'Filter: $head',
      values: values,
      hidden: f.hide[c] ?? const {},
    );
    if (res == null || !mounted) return;
    _pushUndo();
    if (res.hide.isEmpty) {
      f.hide.remove(c);
    } else {
      f.hide[c] = res.hide;
    }
    if (res.sort != null) {
      final ok = wb.sortRange(_si, f.c1, f.r1, f.c2, f.r2, c, asc: res.sort == 'asc');
      if (!ok) _snack('Sortieren geht nicht, weil verbundene Zellen im Bereich liegen.');
    }
    wb.chartChanged();
    _touch();
    setState(() {});
  }

  Future<void> _sortDialog() async {
    _commit();
    final wb = _wb!;
    final r = _dataRange();
    if (_deny(r)) return;
    if (r.r2 <= r.r1 && r.c2 <= r.c1) {
      _snack('Zum Sortieren eine Tabelle oder mehrere Zellen markieren.');
      return;
    }
    bool isText(int c, int row) => wb.valueAt(_si, c, row) is String;
    final hasHead = [for (var c = r.c1; c <= r.c2; c++) c].every((c) => isText(c, r.r1)) &&
        [for (var c = r.c1; c <= r.c2; c++) c].any((c) => !isText(c, r.r1 + 1));
    final cols = <(int, String)>[
      for (var c = r.c1; c <= r.c2; c++)
        (c, () {
          final h = wb.displayAt(_si, c, r.r1);
          return h.isEmpty ? 'Spalte ${colNameOf(c)}' : '${colNameOf(c)}: $h';
        }()),
    ];
    final res = await showSortDialog(context, columns: cols, header: hasHead || wb.sheets[_si].filter != null);
    if (res == null || !mounted) return;
    _pushUndo();
    final ok = wb.sortRange(_si, r.c1, r.r1, r.c2, r.r2, res.key, asc: res.asc, header: res.header);
    if (!ok) {
      _snack('Sortieren geht nicht, weil verbundene Zellen im Bereich liegen.');
      return;
    }
    _touch();
    setState(() {});
  }

  SheetPrintOptions _printOpts = SheetPrintOptions();
  var _printed = false;

  Future<void> _print() async {
    _commit();
    final wb = _wb!;
    final hasSel = !_single;
    // Bringt das Blatt ein Seitenlayout aus der Datei mit, ist es die Vorgabe.
    final page = wb.sheets[_si].page;
    final initial = page == null ? _printOpts : SheetPrintOptions.fromPage(page, scope: _printOpts.scope);
    // Ohne eigene Vorgabe (kein Layout aus der Datei, noch nie gedruckt) wird passend vorgeschlagen.
    if (page == null ? !_printed : (!page.fit && page.scale == 100)) {
      final s = SheetPdf.suggest(wb, _si, paper: initial.paper);
      initial.fit = s.fit;
      if (page == null) initial.landscape = s.landscape;
    }
    final choice = await showPrintDialog(context, initial: initial, hasSelection: hasSel);
    if (choice == null) return;
    _printed = true;
    if (page == null) _printOpts = choice.options;
    try {
      final bytes = await SheetPdf.build(wb, choice.options, si: _si, selection: hasSel ? _rng : null);
      final safe = _title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      if (!mounted) return;
      if (choice.share) {
        await PdfPrint.sharePdf(context, bytes, safe);
      } else {
        await PdfPrint.printPdf(context, bytes, _title);
      }
    } catch (e) {
      _snack('PDF-Erstellung fehlgeschlagen: $e');
    }
  }

  Future<void> _exportXlsx({bool ods = false}) async {
    _commit();
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.lock_open),
        title: const Text('Datei wird unverschlüsselt'),
        content: Text(
          'Die ${ods ? 'ODS' : 'Excel'}-Datei verlässt den geschützten Bereich von Feder und ist '
          'nicht verschlüsselt. Sie enthält alle Blätter mit allen Werten und Formeln.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Weiter')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final bytes = ods ? OdsExport.build(_wb!) : XlsxExport.build(_wb!);
      final tmp = await getTemporaryDirectory();
      final safe = _title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${tmp.path}/$safe.${ods ? 'ods' : 'xlsx'}');
      await file.writeAsBytes(bytes, flush: true);
      await shareOrMail(context, ShareParams(files: [XFile(file.path)]));
    } catch (e) {
      _snack('Export fehlgeschlagen: $e');
    }
  }

  Widget _formulaBar(ColorScheme cs) {
    return Container(
      color: cs.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: cs.outline),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(_rangeName, textAlign: TextAlign.center),
          ),
          IconButton(
            tooltip: 'Funktion einfügen',
            icon: const Icon(Icons.functions),
            onPressed: _insertFunction,
          ),
          IconButton(
            tooltip: 'Summe',
            icon: const Icon(Icons.summarize_outlined),
            onPressed: _autoSum,
          ),
          if (_wb!.validationAt(_si, _ac, _ar)?.isList ?? false)
            IconButton(
              tooltip: 'Auswahlliste',
              icon: const Icon(Icons.arrow_drop_down_circle_outlined),
              onPressed: _pickList,
            ),
          Expanded(
            child: TextField(contextMenuBuilder: federContextMenu, 
              controller: _fx,
              focusNode: _fxFocus,
              onChanged: _onFieldChanged,
              onSubmitted: (_) => _commit(moveDown: true),
              onTapOutside: (_) {},
              textInputAction: TextInputAction.done,
              keyboardType: TextInputType.text,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                hintText: 'Wert oder Formel (=SUMME(A1:A5))',
              ),
            ),
          ),
          if (_editing) ...[
            IconButton(
              tooltip: 'Zeilenumbruch einfügen',
              icon: const Icon(Icons.keyboard_return),
              onPressed: _insertNewline,
            ),
            IconButton(
              tooltip: 'Abbrechen',
              icon: const Icon(Icons.close),
              onPressed: _cancelEdit,
            ),
            IconButton(
              tooltip: 'Übernehmen',
              icon: const Icon(Icons.check),
              onPressed: () => _commit(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _grid(Workbook wb, ColorScheme cs) {
    return LayoutBuilder(
      builder: (context, cons) {
        _vp = cons.biggest;
        final g = _geom;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _ptrDown,
          onPointerMove: _ptrMove,
          onPointerUp: _ptrUp,
          onPointerCancel: _ptrUp,
          child: Focus(
          focusNode: _keys,
          onKeyEvent: _onKey,
          child: GestureDetector(
            key: const Key('sheet-grid'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _onTap(d.localPosition),
            onLongPressStart: (d) {
              final p = d.localPosition;
              _checkClipboard();
              final g = _geom;
              if ((p.dx < g.headW) != (p.dy < g.headH)) {
                final col = p.dy < g.headH;
                final idx = col ? g.colAt(_cx(p.dx)) : g.rowAt(_cy(p.dy));
                final r = _rng;
                final inside = col
                    ? (r.r1 == 0 && r.r2 >= _rows - 1 && idx >= r.c1 && idx <= r.c2)
                    : (r.c1 == 0 && r.c2 >= _cols - 1 && idx >= r.r1 && idx <= r.r2);
                _menuPt = d.globalPosition;
                // Auf einer schon markierten Spalte/Zeile bleibt die Markierung stehen.
                if (inside) {
                  _headerMenu(col, idx, d.globalPosition);
                } else {
                  _headStart(col, p);
                }
                return;
              }
              if (!_editing) {
                final ii = _imageAt(p);
                if (ii != null) {
                  _imageLongStart(ii, p);
                  return;
                }
                final ci = _chartAt(p);
                if (ci != null) {
                  _chartLongStart(ci, p);
                  return;
                }
              }
              _menuPt = d.globalPosition;
              // Langer Druck in eine schon markierte Fläche behält sie und öffnet das Menü.
              final hit = _editing || _single ? null : _cellAt(p);
              if (hit != null) {
                final r = _rng;
                if (hit.c >= r.c1 && hit.c <= r.c2 && hit.r >= r.r1 && hit.r <= r.r2) {
                  HapticFeedback.selectionClick();
                  unawaited(_cellMenu(d.globalPosition));
                  return;
                }
              }
              _cellPress = !_editing && _cellAt(p) != null;
              _onLongStart(p);
            },
            onLongPressMoveUpdate: (d) {
              _menuPt = d.globalPosition;
              _imageDrag != null ? _imageMove(d.localPosition) : (_chartDrag != null ? _chartMove(d.localPosition) : _onLongMove(d.localPosition));
            },
            onLongPressEnd: (_) {
              if (_imageDrag != null) return _imageEnd();
              if (_chartDrag != null) return _chartEnd();
              final head = _headDrag;
              if (head != null) {
                _headEnd();
                unawaited(_headerMenu(head, head ? _ac : _ar, _menuPt));
                return;
              }
              _onLongEnd();
              // Nur ohne Ziehen: Wer einen Bereich aufzieht, will danach meist die Werkzeugleiste.
              if (_cellPress && _single) unawaited(_cellMenu(_menuPt));
              _cellPress = false;
            },
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: _refMode ? (d) => _onLongStart(d.localPosition) : null,
            onPanUpdate: _refMode ? (d) => _onLongMove(d.localPosition) : null,
            onPanEnd: _refMode ? (_) => _onLongEnd() : null,
            onPanCancel: _refMode ? _onDragCancel : null,
            child: ClipRect(
              key: _gridKey,
              child: Stack(
                children: [
                  SingleChildScrollView(
                    controller: _hc,
                    scrollDirection: Axis.horizontal,
                    physics: _refMode || _pinching ? const NeverScrollableScrollPhysics() : null,
                    child: SingleChildScrollView(
                      controller: _vc,
                      physics: _refMode || _pinching ? const NeverScrollableScrollPhysics() : null,
                      child: SizedBox(width: g.totalW + g.headW, height: g.totalH + g.headH),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: GridPainter(
                          wb: wb,
                          si: _si,
                          g: g,
                          hc: _hc,
                          vc: _vc,
                          sel: _rng,
                          activeCol: _ac,
                          activeRow: _ar,
                          scheme: cs,
                          dragRange: _drag,
                          selectedChart: _chartSel,
                          spell: _spellLive && _spellSi == _si ? _spell : const {},
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_hc, _vc]),
                        builder: (_, _) => _imageLayer(g, cs),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_hc, _vc]),
                      builder: (_, _) => _resizeHandles(g),
                    ),
                  ),
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_hc, _vc]),
                      builder: (_, _) => _imageHandles(g, cs),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        );
      },
    );
  }

  // ------------------------------------------------------------ Pinch-Zoom

  final _pointers = <int, Offset>{};
  var _pinching = false;
  var _pinchDist = 1.0;
  var _pinchZoom = 1.0;
  var _anchorU = 0.0;
  var _anchorV = 0.0;

  void _ptrDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2 && _wb != null) {
      final p = _pointers.values.toList();
      final f = (p[0] + p[1]) / 2;
      final g = _geom;
      _pinchDist = math.max(1, (p[0] - p[1]).distance);
      _pinchZoom = _zoom;
      _anchorU = ((_hc.hasClients ? _hc.offset : 0) + f.dx - g.headW) / _zoom;
      _anchorV = ((_vc.hasClients ? _vc.offset : 0) + f.dy - g.headH) / _zoom;
      _onDragCancel();
      setState(() => _pinching = true);
    }
  }

  void _ptrMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (!_pinching || _pointers.length < 2) return;
    final p = _pointers.values.take(2).toList();
    final nz = (_pinchZoom * (p[0] - p[1]).distance / _pinchDist).clamp(0.5, 3.0);
    if ((nz - _zoom).abs() < 0.004) return;
    final f = (p[0] + p[1]) / 2;
    setState(() => _zoom = nz);
    // Der Punkt unter den Fingern bleibt unter den Fingern.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hc.hasClients || !_vc.hasClients) return;
      final g = _geom;
      _hc.jumpTo((_anchorU * nz + g.headW - f.dx).clamp(0.0, _hc.position.maxScrollExtent));
      _vc.jumpTo((_anchorV * nz + g.headH - f.dy).clamp(0.0, _vc.position.maxScrollExtent));
    });
  }

  void _ptrUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pinching && _pointers.length < 2) setState(() => _pinching = false);
    if (_pointers.isEmpty && _dragAnchor != null && _drag == null) {
      _dragAnchor = null;
      _autoTimer?.cancel();
    }
  }

  // Spalten- und Zeilengriffe: mit dem Finger an der Kopfkante ziehen.
  Widget _resizeHandles(GridGeom g) {
    final wb = _wb!;
    final sh = wb.sheets[_si];
    final ox = _hc.hasClients ? _hc.offset : 0.0;
    final oy = _vc.hasClients ? _vc.offset : 0.0;
    final kids = <Widget>[];
    Offset local(Offset global) => (_gridKey.currentContext!.findRenderObject()! as RenderBox).globalToLocal(global);
    if (!_editing) {
      // Unter den Griffen: Wischen über die Köpfe markiert.
      kids.add(
        Positioned(
          left: g.headW,
          top: 0,
          right: 0,
          height: g.headH,
          child: GestureDetector(
            key: const Key('col-head-strip'),
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (d) => _headStart(true, local(d.globalPosition)),
            onHorizontalDragUpdate: (d) => _onLongMove(local(d.globalPosition)),
            onHorizontalDragEnd: (_) => _headEnd(),
            onHorizontalDragCancel: _headEnd,
          ),
        ),
      );
      kids.add(
        Positioned(
          left: 0,
          top: g.headH,
          bottom: 0,
          width: g.headW,
          child: GestureDetector(
            key: const Key('row-head-strip'),
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragStart: (d) => _headStart(false, local(d.globalPosition)),
            onVerticalDragUpdate: (d) => _onLongMove(local(d.globalPosition)),
            onVerticalDragEnd: (_) => _headEnd(),
            onVerticalDragCancel: _headEnd,
          ),
        ),
      );
    }
    final c0 = g.colAt(ox + g.fw);
    final c1 = g.colAt(ox + math.max(0, _vp.width - g.headW));
    final colIdx = <int>[for (var c = 0; c < g.fc; c++) c, for (var c = math.max(c0, g.fc); c <= c1 && c < g.cols; c++) c];
    for (final c in colIdx) {
      final x = _sxR(c);
      if (x < g.headW + 6 || x > _vp.width + 14) continue;
      if (c >= g.fc && x < g.headW + g.fw + 6) continue;
      kids.add(
        Positioned(
          left: x - 16,
          top: 0,
          width: 32,
          height: g.headH,
          child: GestureDetector(
            key: Key('col-handle-$c'),
            behavior: HitTestBehavior.translucent,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (_) {
              _commit();
              _pushUndo();
            },
            onHorizontalDragUpdate: (d) {
              final cur = sh.colWidths[c] ?? GridGeom.defColW;
              wb.setColWidth(_si, c, (cur + d.delta.dx / _zoom).clamp(24.0, 400.0));
              setState(() {});
            },
            onHorizontalDragEnd: (_) => _touch(),
            onDoubleTap: () {
              _ac = _ec = c;
              _autoFit();
            },
          ),
        ),
      );
    }
    final r0 = g.rowAt(oy + g.fh);
    final r1 = g.rowAt(oy + math.max(0, _vp.height - g.headH));
    final rowIdx = <int>[for (var r = 0; r < g.fr; r++) r, for (var r = math.max(r0, g.fr); r <= r1 && r < g.rows; r++) r];
    for (final r in rowIdx) {
      final y = _syB(r);
      if (y < g.headH + 6 || y > _vp.height + 14) continue;
      if (r >= g.fr && y < g.headH + g.fh + 6) continue;
      if (g.rowH(r) <= 0) continue;
      kids.add(
        Positioned(
          left: 0,
          top: y - 16,
          width: g.headW,
          height: 32,
          child: GestureDetector(
            key: Key('row-handle-$r'),
            behavior: HitTestBehavior.translucent,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragStart: (_) {
              _commit();
              _pushUndo();
            },
            onVerticalDragUpdate: (d) {
              final cur = sh.rowHeights[r] ?? g.rowH(r) / _zoom;
              wb.setRowHeight(_si, r, (cur + d.delta.dy / _zoom).clamp(16.0, 400.0));
              setState(() {});
            },
            onVerticalDragEnd: (_) => _touch(),
            onDoubleTap: () {
              _ar = _er = r;
              _ac = _ec = 0;
              _autoFitRows();
            },
          ),
        ),
      );
    }
    if (!_editing && _wb != null) {
      final rg = _rng;
      final kx = _sxR(rg.c2);
      final ky = _syB(rg.r2);
      // Beim Ziehen bleibt der Griff im Baum, auch wenn er kurz aus dem Bild scrollt,
      // sonst bekäme er das Ende der Geste nicht mit.
      if (_dragAnchor != null ||
          ((rg.c2 < g.fc || kx > g.headW + g.fw) && (rg.r2 < g.fr || ky > g.headH + g.fh) && kx > g.headW && ky > g.headH && kx < _vp.width + 20 && ky < _vp.height + 20)) {
        kids.add(
          Positioned(
            left: kx - 22,
            top: ky - 22,
            width: 44,
            height: 44,
            child: GestureDetector(
              key: const Key('sel-knob'),
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onPanStart: (_) {
                _knobPt = Offset(kx - 6, ky - 6);
                _dragAnchor = (c: rg.c1, r: rg.r1);
                _ac = rg.c1;
                _ar = rg.r1;
                _ec = rg.c2;
                _er = rg.r2;
                _lastPtr = _knobPt;
                _startAuto();
              },
              onPanUpdate: (d) {
                _knobPt += d.delta;
                _onLongMove(_knobPt);
              },
              onPanEnd: (_) {
                _dragAnchor = null;
                _autoTimer?.cancel();
              },
              onPanCancel: () {
                _dragAnchor = null;
                _autoTimer?.cancel();
              },
              child: Align(
                alignment: Alignment.center,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return Stack(children: kids);
  }

  Offset _knobPt = Offset.zero;
  Offset _menuPt = Offset.zero;
  var _cellPress = false;

  Widget _tool(IconData icon, String tip, VoidCallback? onTap, {bool on = false}) {
    return IconButton(
      tooltip: tip,
      isSelected: on,
      icon: Icon(icon),
      selectedIcon: Icon(icon),
      style: on
          ? IconButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            )
          : null,
      onPressed: onTap,
    );
  }

  /// Menüband für breite Bildschirme; alle Einträge führen dieselben Funktionen wie Leiste und Menü aus.
  Widget _ribbon(Workbook wb) {
    final st = _activeStyle;
    final sh = wb.sheets[_si];
    Widget m(IconData icon, String label, String value) => ribbonAction(icon, label, () => _onMenu(value), key: Key('rb-$value'));
    final file = RibbonTab('Datei', [
      if (widget.persist)
        RibbonGroup('Datei', const [], big: [
          ribbonBig(Icons.note_add_outlined, 'Neu …', () => unawaited(newEditorFile(context, sheet: true, path: widget.path)), key: const Key('rb-new')),
          ribbonBig(Icons.folder_open_outlined, 'Öffnen', () => unawaited(openEditorFile(context, sheet: true)), key: const Key('rb-open')),
          ribbonBig(Icons.close, 'Schließen', _closeSelf, key: const Key('rb-close')),
        ]),
      RibbonGroup('Ausgabe', [
        [m(Icons.save_as_outlined, 'Speichern unter (Kopie) …', 'saveas')],
        [m(Icons.print_outlined, 'Drucken / Exportieren …', 'm-out')],
      ]),
    ]);
    final start = RibbonTab('Start', [
      RibbonGroup('Bearbeiten', [
        [_tool(Icons.paste, 'Einfügen', _paste), _tool(Icons.copy, 'Kopieren', _copy)],
        [
          _tool(Icons.content_cut, 'Ausschneiden', () => _copy(cut: true)),
          _tool(
            Icons.format_paint_outlined,
            _painter == null ? 'Format übertragen: erst Quellzelle wählen, dann tippen' : 'Format auf Auswahl anwenden',
            _formatPainter,
            on: _painter != null,
          ),
        ],
      ]),
      RibbonGroup('Zeichen', [
        [_fontMenu(box: true), _sizeMenu(box: true), _tool(Icons.format_color_text, 'Schriftfarbe', _pickTextColor)],
        [
          _tool(Icons.format_bold, 'Fett', _toggleBold, on: st.bold),
          _tool(Icons.format_italic, 'Kursiv', _toggleItalic, on: st.italic),
          _tool(Icons.format_underlined, st.underline == 2 ? 'Doppelt unterstrichen (nochmal: aus)' : 'Unterstrichen (nochmal: doppelt)', _toggleUnderline, on: st.underline > 0),
          _tool(Icons.format_strikethrough, 'Durchgestrichen', _toggleStrike, on: st.strike),
        ],
      ]),
      RibbonGroup('Ausrichtung', [
        [
          _tool(Icons.format_align_left, 'Linksbündig', () => _setAlign(1), on: st.align == 1),
          _tool(Icons.format_align_center, 'Zentriert', () => _setAlign(2), on: st.align == 2),
          _tool(Icons.format_align_right, 'Rechtsbündig', () => _setAlign(3), on: st.align == 3),
        ],
        [
          _tool(Icons.wrap_text, 'Zeilenumbruch in der Zelle', _toggleWrap, on: st.wrap),
          _tool(Icons.table_rows_outlined, 'Zellen verbinden / Verbindung aufheben', _toggleMerge, on: sh.mergeAt(_ac, _ar) != null),
        ],
      ]),
      RibbonGroup('Zahl', [
        [_numMenu(box: true)],
        [
          _tool(Icons.percent, 'Prozent', () => _setFmt(const NumFmt(FmtKind.percent, decimals: 0))),
          _tool(Icons.euro, 'Währung Euro', () => _setFmt(const NumFmt(FmtKind.currency))),
          _tool(Icons.exposure_neg_1, 'Eine Nachkommastelle weniger', () => _decimals(-1)),
          _tool(Icons.exposure_plus_1, 'Eine Nachkommastelle mehr', () => _decimals(1)),
        ],
      ]),
      RibbonGroup('Format', [
        [_tool(Icons.format_color_fill, 'Hintergrundfarbe', _pickFill), _borderMenu()],
        [_tool(Icons.rule, 'Bedingte Formatierung', _condMenu, on: sh.condRules.isNotEmpty)],
      ]),
      RibbonGroup('Objekte', [
        [_tool(Icons.bar_chart, 'Diagramm einfügen', _insertChart)],
        [_tool(Icons.add_photo_alternate_outlined, 'Bild einfügen', () => unawaited(_insertImage()))],
      ]),
    ]);
    final insert = RibbonTab('Einfügen', [
      RibbonGroup('Objekte', [
        [ribbonAction(Icons.bar_chart, 'Diagramm', _insertChart), ribbonAction(Icons.image_outlined, 'Bild', () => unawaited(_insertImage()))],
        [m(Icons.pivot_table_chart, 'Pivot-Tabelle …', 'pivot'), m(Icons.link, 'Hyperlink …', 'link'), m(Icons.add_comment_outlined, 'Kommentar …', 'note')],
      ]),
    ]);
    final layout = RibbonTab('Layout', [
      RibbonGroup('Größe', [
        [m(Icons.straighten, 'Spaltenbreite / Zeilenhöhe …', 'm-size')],
        [ribbonAction(Icons.width_normal, 'Optimale Breite', _autoFit), ribbonAction(Icons.height, 'Optimale Höhe', _autoFitRows)],
      ]),
      RibbonGroup('Seite', [
        [m(Icons.print_outlined, 'Drucken …', 'm-out')],
      ]),
    ]);
    final formulas = RibbonTab('Formeln', [
      RibbonGroup('Formeln', [
        [m(Icons.fact_check_outlined, 'KI: Auswahl prüfen, Formel …', 'ai'), m(Icons.label_outline, 'Benannte Bereiche …', 'names')],
        [m(Icons.format_list_numbered, 'Ausfüllen …', 'm-fill')],
      ]),
    ]);
    final data = RibbonTab('Daten', [
      RibbonGroup('Ordnen', [
        [m(Icons.sort, 'Sortieren …', 'sort'), m(Icons.filter_alt_outlined, 'Filter ein/aus', 'filter')],
        [m(Icons.rule_folder_outlined, 'Datenüberprüfung / Dropdown …', 'valid')],
      ]),
      RibbonGroup('Bearbeiten', [
        [m(Icons.content_paste_go, 'Einfügen speziell …', 'pastesp')],
        [m(Icons.backspace_outlined, 'Löschen …', 'm-clear')],
      ]),
    ]);
    final review = RibbonTab('Überprüfen', [
      RibbonGroup('Prüfen', [
        [m(Icons.spellcheck, 'Rechtschreibung prüfen …', 'spell'), m(Icons.auto_awesome, 'KI: Tabelle erstellen …', 'ai-new')],
        [m(Icons.auto_fix_high, 'KI: Tabelle umarbeiten …', 'ai-rework')],
      ]),
      RibbonGroup('Kommentare', [
        [m(Icons.add_comment_outlined, 'Neu …', 'note'), m(Icons.comment_outlined, 'Alle …', 'notes')],
        [m(Icons.track_changes, 'Änderungen aufzeichnen', 'track'), m(Icons.rate_review_outlined, 'Änderungen prüfen …', 'changes')],
      ]),
      RibbonGroup('Schutz', [
        [m(Icons.lock_outline, 'Schutz …', 'm-prot')],
      ]),
    ]);
    final view = RibbonTab('Ansicht', [
      RibbonGroup('Ansicht', [
        [m(Icons.search, 'Suchen und Ersetzen …', 'find'), m(Icons.zoom_in, 'Zoom …', 'm-zoom')],
        [m(Icons.view_compact_alt_outlined, 'Fenster fixieren …', 'freeze')],
      ]),
    ]);
    return Ribbon(
      id: 'sheet',
      tabs: [start, file, insert, layout, formulas, data, review, view],
      quick: [
        _mirror.button(),
        _tool(Icons.undo, 'Rückgängig', _undo.isEmpty ? null : () => _undoRedo(true)),
        _tool(Icons.redo, 'Wiederholen', _redo.isEmpty ? null : () => _undoRedo(false)),
        IconButton(key: const Key('sheet-find-btn'), tooltip: 'Suchen und Ersetzen', icon: const Icon(Icons.search), onPressed: _findReplace),
        IconButton(
          key: const Key('sheet-ai-btn'),
          tooltip: 'KI',
          icon: const Icon(Icons.auto_awesome),
          onPressed: () => _subMenu('KI', [
            ('ai', Icons.fact_check_outlined, 'Auswahl prüfen, erklären, Formel …'),
            ('ai-new', Icons.table_chart_outlined, 'Tabelle erstellen …'),
          ]),
        ),
      ],
    );
  }

  void _closeSelf() {
    final f = OpenDocs.files.where((f) => f.path == widget.path && f.sheet).firstOrNull;
    if (f != null) closeTab(context, f, current: true);
  }

  /// Auswahlfeld mit sichtbarem Wert (Menüband).
  Widget _box(String text, double width) => Container(
    width: width,
    height: 26,
    padding: const EdgeInsets.only(left: 6),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Row(
      children: [
        Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
        const Icon(Icons.arrow_drop_down, size: 18),
      ],
    ),
  );

  Widget _fontMenu({bool box = false}) {
    final st = _activeStyle;
    return PopupMenuButton<String?>(
              tooltip: 'Schriftart',
              icon: box ? null : const Icon(Icons.font_download_outlined),
              child: box ? _box(_fontChoices[st.font] ?? 'Standard', 120) : null,
              onSelected: (v) => _setFont(v == '' ? null : v),
              itemBuilder: (_) => [
                for (final e in _fontChoices.entries)
                  CheckedPopupMenuItem<String?>(
                    value: e.key ?? '',
                    checked: st.font == e.key,
                    child: Text(e.value, style: TextStyle(fontFamily: e.key)),
                  ),
              ],
            );
  }

  Widget _sizeMenu({bool box = false}) {
    final st = _activeStyle;
    final size = st.size ?? CellStyle.defaultSize;
    return PopupMenuButton<int>(
              tooltip: 'Schriftgröße',
              icon: box ? null : const Icon(Icons.format_size),
              child: box ? _box('${size.round()}', 52) : null,
              onSelected: (v) => _setSize(v == 11 ? null : v.toDouble()),
              itemBuilder: (_) => [
                for (final z in _sizeChoices)
                  CheckedPopupMenuItem<int>(
                    value: z,
                    checked: (st.size ?? CellStyle.defaultSize) == z,
                    child: Text('$z'),
                  ),
              ],
            );
  }

  Widget _borderMenu() {
    return PopupMenuButton<String>(
              tooltip: 'Rahmen',
              icon: const Icon(Icons.border_all),
              onSelected: (v) => v == 'color' ? _pickBorderColor() : _setBorder(v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'all', child: Text('Alle Rahmenlinien')),
                PopupMenuItem(value: 'outer', child: Text('Außenrahmen')),
                PopupMenuItem(value: 'thick', child: Text('Dicker Außenrahmen')),
                PopupMenuItem(value: 'top', child: Text('Oben')),
                PopupMenuItem(value: 'bottom', child: Text('Unten')),
                PopupMenuItem(value: 'left', child: Text('Links')),
                PopupMenuItem(value: 'right', child: Text('Rechts')),
                PopupMenuItem(value: 'color', child: Text('Rahmenfarbe …')),
                PopupMenuItem(value: 'none', child: Text('Kein Rahmen')),
              ],
            );
  }

  Widget _numMenu({bool box = false}) {
    final f = _activeStyle.fmt;
    final label = switch (f?.kind) {
      null || FmtKind.general => 'Standard',
      FmtKind.number => f!.decimals == 0 && !f.thousands ? 'Ganzzahl' : 'Zahl',
      FmtKind.currency => 'Währung',
      FmtKind.percent => 'Prozent',
      FmtKind.date => 'Datum',
    };
    return PopupMenuButton<String>(
              tooltip: 'Zahlenformat',
              icon: box ? null : const Icon(Icons.pin_outlined),
              child: box ? _box(label, 130) : null,
              onSelected: (v) {
                switch (v) {
                  case 'g':
                    _setFmt(null);
                  case 'i':
                    _setFmt(const NumFmt(FmtKind.number, decimals: 0, thousands: false));
                  case 'n':
                    _setFmt(const NumFmt(FmtKind.number));
                  case 'c':
                    _setFmt(const NumFmt(FmtKind.currency));
                  case 'cx':
                    _currencyMenu();
                  case 'p':
                    _setFmt(const NumFmt(FmtKind.percent, decimals: 0));
                  case 'd':
                    _setFmt(const NumFmt(FmtKind.date));
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'g', child: Text('Standard')),
                PopupMenuItem(value: 'i', child: Text('Ganzzahl (1234)')),
                PopupMenuItem(value: 'n', child: Text('Zahl (1.234,00)')),
                PopupMenuItem(value: 'c', child: Text('Währung Euro (1.234,00 €)')),
                PopupMenuItem(value: 'cx', child: Text('Andere Währung …')),
                PopupMenuItem(value: 'p', child: Text('Prozent (12%)')),
                PopupMenuItem(value: 'd', child: Text('Datum (31.12.2026)')),
              ],
            );
  }

  Widget _formatBar(ColorScheme cs) {
    final st = _activeStyle;
    return Material(
      color: cs.surfaceContainer,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _tool(Icons.copy, 'Kopieren', _copy),
            _tool(Icons.content_cut, 'Ausschneiden', () => _copy(cut: true)),
            _tool(Icons.paste, 'Einfügen', _paste),
            _tool(Icons.add_photo_alternate_outlined, 'Bild einfügen', () => unawaited(_insertImage())),
            _tool(
              Icons.format_paint_outlined,
              _painter == null ? 'Format übertragen: erst Quellzelle wählen, dann tippen' : 'Format auf Auswahl anwenden',
              _formatPainter,
              on: _painter != null,
            ),
            const SizedBox(height: 28, child: VerticalDivider()),
            _tool(Icons.format_align_left, 'Linksbündig', () => _setAlign(1), on: st.align == 1),
            _tool(Icons.format_align_center, 'Zentriert', () => _setAlign(2), on: st.align == 2),
            _tool(Icons.format_align_right, 'Rechtsbündig', () => _setAlign(3), on: st.align == 3),
            _tool(Icons.format_bold, 'Fett', _toggleBold, on: st.bold),
            _tool(Icons.format_italic, 'Kursiv', _toggleItalic, on: st.italic),
            _tool(
              Icons.format_underlined,
              st.underline == 2 ? 'Doppelt unterstrichen (nochmal: aus)' : 'Unterstrichen (nochmal: doppelt)',
              _toggleUnderline,
              on: st.underline > 0,
            ),
            _tool(Icons.format_strikethrough, 'Durchgestrichen', _toggleStrike, on: st.strike),
            _tool(Icons.wrap_text, 'Zeilenumbruch in der Zelle', _toggleWrap, on: st.wrap),
            _fontMenu(),
            _sizeMenu(),
            _borderMenu(),
            _tool(
              Icons.table_rows_outlined,
              'Zellen verbinden / Verbindung aufheben',
              _toggleMerge,
              on: _wb?.sheets[_si].mergeAt(_ac, _ar) != null,
            ),
            _tool(Icons.bar_chart, 'Diagramm einfügen', _insertChart),
            _tool(Icons.rule, 'Bedingte Formatierung', _condMenu, on: _wb?.sheets[_si].condRules.isNotEmpty ?? false),
            _tool(Icons.format_color_fill, 'Hintergrundfarbe', _pickFill),
            _tool(Icons.format_color_text, 'Schriftfarbe', _pickTextColor),
            const SizedBox(height: 28, child: VerticalDivider()),
            _numMenu(),
            _tool(Icons.exposure_neg_1, 'Eine Nachkommastelle weniger', () => _decimals(-1)),
            _tool(Icons.exposure_plus_1, 'Eine Nachkommastelle mehr', () => _decimals(1)),
          ],
        ),
      ),
    );
  }

  Widget _statusBar(Workbook wb, ColorScheme cs) {
    final r = _rng;
    var count = 0, numbers = 0;
    var sum = 0.0;
    for (final k in wb.sheets[_si].cells.keys) {
      final c = Sheet.colOf(k), row = Sheet.rowOf(k);
      if (c < r.c1 || c > r.c2 || row < r.r1 || row > r.r2) continue;
      if (wb.sheets[_si].cells[k]!.raw.isEmpty) continue;
      count++;
      final v = wb.valueAt(_si, c, row);
      if (v is num) {
        numbers++;
        sum += v;
      }
    }
    String de(double v) => formatValue(v, const NumFmt(FmtKind.number));
    final text = [
      'Blatt ${_si + 1} von ${wb.sheets.length}',
      if (!_single && count > 0) 'Anzahl $count',
      if (!_single && numbers > 0) ...['Summe ${de(sum)}', 'Mittelwert ${de(sum / numbers)}'],
    ].join('   ·   ');
    return Material(
      key: const Key('sheet-status'),
      color: cs.surfaceContainerHighest,
      child: SizedBox(
        height: 28,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
            InkWell(onTap: () => _onMenu('zout'), child: const SizedBox(width: 36, child: Icon(Icons.zoom_out, size: 18))),
            InkWell(
              onTap: () => _onMenu('z100'),
              child: SizedBox(width: 52, child: Text('${(_zoom * 100).round()} %', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
            ),
            InkWell(onTap: () => _onMenu('zin'), child: const SizedBox(width: 36, child: Icon(Icons.zoom_in, size: 18))),
          ],
        ),
      ),
    );
  }

  Widget _tabs(Workbook wb, ColorScheme cs) {
    return Material(
      color: cs.surfaceContainerHigh,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            IconButton(tooltip: 'Neues Blatt', icon: const Icon(Icons.add), onPressed: _addSheet),
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < wb.sheets.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                      child: GestureDetector(
                        onLongPress: () => _sheetMenu(i),
                        child: ChoiceChip(
                          label: Text(wb.sheets[i].name),
                          selected: i == _si,
                          onSelected: (_) => _selectSheet(i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_dirty || _saving)
              const Padding(
                padding: EdgeInsets.only(right: 12),
                child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bilder nie über die Zeilen- und Spaltenköpfe zeichnen.
class _BodyClip extends CustomClipper<Rect> {
  const _BodyClip(this.left, this.top);
  final double left, top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(left, top, size.width, size.height);

  @override
  bool shouldReclip(_BodyClip old) => old.left != left || old.top != top;
}

/// Zieht sofort, ohne dass Blättern oder langes Drücken des Gitters dazwischenkommen.
class _EagerDrag extends StatelessWidget {
  const _EagerDrag({required this.child, this.onStart, this.onUpdate, this.onEnd, this.onTap});
  final Widget child;
  final void Function(Offset global)? onStart, onUpdate;
  final VoidCallback? onEnd, onTap;

  @override
  Widget build(BuildContext context) {
    if (onTap != null) return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child);
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _EagerPan: GestureRecognizerFactoryWithHandlers<_EagerPan>(
          _EagerPan.new,
          (r) => r
            ..dragStartBehavior = DragStartBehavior.down
            ..onStart = ((d) => onStart?.call(d.globalPosition))
            ..onUpdate = ((d) => onUpdate?.call(d.globalPosition))
            ..onEnd = ((_) => onEnd?.call())
            ..onCancel = onEnd,
        ),
      },
      child: child,
    );
  }
}

class _EagerPan extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
