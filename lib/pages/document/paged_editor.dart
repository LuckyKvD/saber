import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dart_quill_delta/dart_quill_delta.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/image_props.dart';

/// Seitenbasierter Editor: zeigt das Dokument als A4-Seiten (WYSIWYG) und
/// bearbeitet das Dokument eines [QuillController] (Format, Undo, Speichern
/// laufen darüber). Eingabe über das Android-Eingabesystem, Auswahl über
/// Tippen/Lang-drücken, Zoom über Zwei-Finger-Pinch.
class PagedEditor extends StatefulWidget {
  const PagedEditor({
    super.key,
    required this.controller,
    required this.doc,
    this.revision = 0,
    this.onDocChanged,
    this.onLayout,
  });

  final QuillController controller;

  /// Ränder, Kopf-/Fußzeilen und Bilder (der Text kommt vom [controller]).
  final FederDoc doc;

  /// Wird vom Besitzer erhöht, wenn Ränder/Kopfzeilen/Bilder geändert wurden.
  final int revision;

  /// Bilder oder Einstellungen wurden im Editor geändert (Speichern nötig).
  final VoidCallback? onDocChanged;
  final void Function(DocLayout layout)? onLayout;

  @override
  State<PagedEditor> createState() => _PagedEditorState();
}

class _PagedEditorState extends State<PagedEditor> implements TextInputClient {
  static const _sentinel = '​';
  static const _gap = 12.0;

  final _cache = <String, LaidPara>{};
  final _focus = FocusNode(debugLabel: 'PagedEditor');
  final _scroll = ScrollController();
  final _hScroll = ScrollController();
  final _repaint = ValueNotifier<int>(0);

  DocLayout? _layout;
  Delta? _lastDelta;
  String _plain = '';
  var _applying = false, _dragging = false;

  TextInputConnection? _conn;
  String _imeText = '';
  int _imeParaStart = 0; // Dokument-Offset des Absatzanfangs des IME-Fensters
  TextEditingValue _lastSent = TextEditingValue.empty;

  Timer? _blink;
  var _caretOn = true;

  var _zoom = 1.0;
  final _pointers = <int, Offset>{};
  double? _pinchStart, _zoomStart;
  var _pinching = false;
  double? _keepX;
  var _viewW = 600.0, _viewH = 800.0;

  QuillController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
    _focus.addListener(_onFocus);
    ImageStore.changes.addListener(_onImageLoaded);
    ImageStore.preload(widget.doc.images);
    _blink = Timer.periodic(const Duration(milliseconds: 530), (_) {
      if (_focus.hasFocus) {
        _caretOn = !_caretOn;
        _repaint.value++;
      }
    });
    _relayout();
  }

  @override
  void didUpdateWidget(PagedEditor old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onController);
      c.addListener(_onController);
      _lastDelta = null;
    }
    if (old.doc != widget.doc || old.revision != widget.revision) {
      ImageStore.preload(widget.doc.images);
      _lastDelta = null;
      _relayout();
    }
  }

  @override
  void dispose() {
    _blink?.cancel();
    ImageStore.changes.removeListener(_onImageLoaded);
    c.removeListener(_onController);
    _closeConnection();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _scroll.dispose();
    _hScroll.dispose();
    _repaint.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ Layout

  void _relayout() {
    final delta = c.document.toDelta();
    _lastDelta = delta;
    _plain = c.document.toPlainText();
    _layout = DocLayout.build(widget.doc.withDelta(delta.toJson()), cache: _cache);
    widget.onLayout?.call(_layout!);
  }

  void _onImageLoaded() {
    if (mounted) _repaint.value++;
  }

  void _onController() {
    if (!mounted) return;
    if (_lastDelta == null || c.document.toDelta() != _lastDelta) {
      _relayout();
      _toolbarVisible = false;
      setState(() {});
    }
    _caretOn = true;
    if (!_applying && !_dragging) _syncIme();
    _repaint.value++;
    _ensureCaretVisible();
  }

  void _ensureCaretVisible() {
    final l = _layout;
    if (l == null || !_scroll.hasClients) return;
    final caret = l.caretRect(c.selection.extentOffset);
    if (caret == null) return;
    final k = _sheetW / DocLayout.pageW;
    final extent = _pageExtent;
    final y = caret.page * extent + caret.rect.top * k + 8;
    final h = caret.rect.height * k;
    final pos = _scroll.offset;
    if (y < pos + 8) {
      _scroll.jumpTo(math.max(0, y - 40));
    } else if (y + h > pos + _viewH - 8) {
      final max = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(math.min(max, y + h - _viewH + 60));
    }
  }

  double get _sheetW => math.min(_viewW - 16, 900.0) * _zoom;
  double get _pageH => _sheetW * DocLayout.pageH / DocLayout.pageW;
  double get _pageExtent => _pageH + _gap;

  // ------------------------------------------------------- Eingabesystem

  void _onFocus() {
    if (_focus.hasFocus) {
      _openConnection();
    } else {
      _closeConnection();
    }
    _repaint.value++;
  }

  void _openConnection() {
    if (_conn?.attached ?? false) return;
    _conn = TextInput.attach(
      this,
      const TextInputConfiguration(
        inputType: TextInputType.multiline,
        inputAction: TextInputAction.newline,
        enableSuggestions: true,
        autocorrect: true,
        textCapitalization: TextCapitalization.sentences,
      ),
    );
    _conn!.show();
    _lastSent = TextEditingValue.empty;
    _pushIme(force: true);
  }

  void _closeConnection() {
    _conn?.close();
    _conn = null;
  }

  /// IME-Fenster = Zeichen davor + Absatz + Zeichen danach (Absatzenden).
  TextEditingValue _buildValue() {
    final l = _layout!;
    final sel = c.selection;
    final i = l.paraIndexAt(sel.extentOffset.clamp(0, l.docLength - 1));
    final lp = l.paras[i];
    final ps = l.starts[i];
    final text = _textOf(i);
    _imeParaStart = ps;
    _imeText = '$_sentinel$text$_sentinel';
    int map(int doc) => (doc - ps + 1).clamp(0, _imeText.length);
    var base = map(sel.baseOffset);
    var ext = map(sel.extentOffset);
    // Auswahl über mehrere Absätze: im Fenster nur der Cursor
    if (sel.baseOffset < ps || sel.baseOffset > ps + lp.length) base = ext;
    return TextEditingValue(
      text: _imeText,
      selection: TextSelection(baseOffset: base, extentOffset: ext),
    );
  }

  String _textOf(int para) {
    final l = _layout!;
    final start = l.starts[para];
    final len = l.paras[para].length;
    return _plain.substring(start, start + len);
  }

  void _pushIme({bool force = false}) {
    if (!(_conn?.attached ?? false) || _layout == null) return;
    final v = _buildValue();
    if (force || v != _lastSent) {
      _lastSent = v;
      _conn!.setEditingState(v);
    }
  }

  void _syncIme() {
    if (!(_conn?.attached ?? false) || _layout == null) return;
    final v = _buildValue();
    // Nur neu senden, wenn der Absatz (Text/Fenster) gewechselt hat oder die
    // Auswahl von außen verändert wurde.
    if (v.text != _lastSent.text || v.selection != _lastSent.selection) {
      _lastSent = v;
      _conn!.setEditingState(v);
    }
  }

  @override
  TextEditingValue? get currentTextEditingValue => _lastSent;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    final l = _layout;
    if (l == null) return;
    if (value.text == _imeText && _recentGesture) {
      // Echo des Eingabesystems auf unsere eigene Auswahl: ignorieren
      return;
    }
    _applying = true;
    try {
      _applyIme(l, value);
    } finally {
      _applying = false;
    }
    final v = _buildValue();
    if (v.text != value.text) {
      _lastSent = v;
      _conn?.setEditingState(v);
    } else {
      _lastSent = value;
    }
    _repaint.value++;
  }

  void _applyIme(DocLayout l, TextEditingValue value) {
    final old = _imeText;
    final nw = value.text;
    final total = l.docLength - 1; // letztes Absatzende bleibt
    if (nw != old) {
      var p = 0;
      final maxP = math.min(old.length, nw.length);
      while (p < maxP && old.codeUnitAt(p) == nw.codeUnitAt(p)) {
        p++;
      }
      var s = 0;
      while (s < old.length - p &&
          s < nw.length - p &&
          old.codeUnitAt(old.length - 1 - s) == nw.codeUnitAt(nw.length - 1 - s)) {
        s++;
      }
      var delLen = old.length - p - s;
      final insert = nw.substring(p, nw.length - s).replaceAll(_sentinel, '');
      var docStart = _imeParaStart + p - 1;
      if (docStart < 0) {
        delLen += docStart;
        docStart = 0;
        if (delLen < 0) delLen = 0;
      }
      if (docStart + delLen > total) delLen = math.max(0, total - docStart);
      final sel = c.selection;
      final paraEnd = _imeParaStart + l.paras[l.paraIndexAt(_imeParaStart)].length;
      if (!sel.isCollapsed && (sel.start < _imeParaStart || sel.end > paraEnd)) {
        // Auswahl über mehrere Absätze wird durch die Eingabe ersetzt
        c.replaceText(sel.start, sel.end - sel.start, insert, TextSelection.collapsed(offset: sel.start + insert.length));
        _keepX = null;
        return;
      }
      if (delLen == 0 && insert.isEmpty) return;
      final caret = (_imeParaStart - 1 + value.selection.extentOffset).clamp(0, math.max(0, total - delLen + insert.length)).toInt();
      c.replaceText(docStart, delLen, insert, TextSelection.collapsed(offset: caret));
      _keepX = null;
      return;
    }
    // nur Auswahl geändert
    final newBase = (_imeParaStart - 1 + value.selection.baseOffset).clamp(0, total);
    final newExt = (_imeParaStart - 1 + value.selection.extentOffset).clamp(0, total);
    c.updateSelection(TextSelection(baseOffset: newBase, extentOffset: newExt), ChangeSource.local);
  }

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _conn = null;
  }

  @override
  void didChangeInputControl(TextInputControl? oldControl, TextInputControl? newControl) {}

  @override
  void insertContent(KeyboardInsertedContent content) {}

  @override
  void performSelector(String selectorName) {}

  @override
  void showToolbar() {}

  @override
  void hideToolbar() {}

  @override
  void insertTextPlaceholder(Size size) {}

  @override
  void removeTextPlaceholder() {}

  @override
  bool onFocusReceived() => false;

  // ------------------------------------------------------- Hardware-Tasten

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final l = _layout;
    if (l == null) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final sel = c.selection;

    if (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete) {
      if (!sel.isCollapsed) {
        _deleteSelection();
        return KeyEventResult.handled;
      }
      final back = k == LogicalKeyboardKey.backspace;
      final pos = sel.extentOffset;
      var a = pos, b = pos;
      if (back) {
        if (pos <= 0) return KeyEventResult.handled;
        a = ctrl ? _wordStart(pos) : pos - 1;
      } else {
        if (pos >= l.docLength - 1) return KeyEventResult.handled;
        b = ctrl ? _wordEnd(pos) : pos + 1;
      }
      c.replaceText(a, b - a, '', TextSelection.collapsed(offset: a));
      _keepX = null;
      return KeyEventResult.handled;
    }

    if (ctrl) {
      if (k == LogicalKeyboardKey.keyA) {
        c.updateSelection(TextSelection(baseOffset: 0, extentOffset: l.docLength - 1), ChangeSource.local);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyC) {
        _copy();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyX) {
        _copy();
        _deleteSelection();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyV) {
        _paste();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyZ) {
        shift ? c.redo() : c.undo();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyY) {
        c.redo();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyB) {
        _toggle(Attribute.bold);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyI) {
        _toggle(Attribute.italic);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyU) {
        _toggle(Attribute.underline);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    void moveTo(int target) {
      target = target.clamp(0, l.docLength - 1);
      c.updateSelection(
        shift
            ? TextSelection(baseOffset: sel.baseOffset, extentOffset: target)
            : TextSelection.collapsed(offset: target),
        ChangeSource.local,
      );
    }

    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      final x = _keepX ?? l.caretRect(sel.extentOffset)?.rect.left;
      final t = l.verticalMove(sel.extentOffset, k == LogicalKeyboardKey.arrowUp ? -1 : 1, x);
      if (t != null) {
        moveTo(t);
        _keepX = x;
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.pageUp || k == LogicalKeyboardKey.pageDown) {
      final dir = k == LogicalKeyboardKey.pageUp ? -1 : 1;
      var t = sel.extentOffset;
      for (var i = 0; i < 40; i++) {
        t = l.verticalMove(t, dir, null) ?? t;
      }
      moveTo(t);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.home || k == LogicalKeyboardKey.end) {
      final i = l.paraIndexAt(sel.extentOffset);
      final ps = l.starts[i];
      final lp = l.paras[i];
      final caret = l.caretRect(sel.extentOffset);
      if (caret != null) {
        final line = lp.lineAtY(lp.tp.getOffsetForCaret(TextPosition(offset: (sel.extentOffset - ps).clamp(0, lp.length)), Rect.zero).dy + 1);
        final top = lp.lineTops[line];
        final y = top + lp.lineHeights[line] / 2;
        final x = k == LogicalKeyboardKey.home ? -1.0 : 100000.0;
        final pos = lp.tp.getPositionForOffset(Offset(x, y));
        moveTo(ps + pos.offset.clamp(0, lp.length));
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  static final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

  bool _isWord(int i) => i >= 0 && i < _plain.length && _wordChar.hasMatch(_plain[i]);

  int _wordStart(int pos) {
    var a = pos;
    while (a > 0 && !_isWord(a - 1) && _plain[a - 1] != '\n') {
      a--;
    }
    while (a > 0 && _isWord(a - 1)) {
      a--;
    }
    return a;
  }

  int _wordEnd(int pos) {
    var b = pos;
    while (b < _plain.length - 1 && _isWord(b)) {
      b++;
    }
    while (b < _plain.length - 1 && !_isWord(b) && _plain[b] != '\n') {
      b++;
    }
    return b == pos ? pos + 1 : b;
  }

  void _toggle(Attribute a) {
    final active = c.getSelectionStyle().attributes.containsKey(a.key);
    c.formatSelection(active ? Attribute.clone(a, null) : a);
  }

  // ------------------------------------------------------- Zwischenablage

  String _selectedText() {
    final s = c.selection;
    if (s.isCollapsed) return '';
    return _plain.substring(s.start, s.end);
  }

  void _copy() {
    final t = _selectedText();
    if (t.isNotEmpty) Clipboard.setData(ClipboardData(text: t));
  }

  void _deleteSelection() {
    final s = c.selection;
    if (s.isCollapsed) return;
    c.replaceText(s.start, s.end - s.start, '', TextSelection.collapsed(offset: s.start));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text;
    if (t == null || t.isEmpty) return;
    final s = c.selection;
    c.replaceText(s.start, s.end - s.start, t, TextSelection.collapsed(offset: s.start + t.length));
  }

  // --------------------------------------------------------------- Gesten

  void _focusAndKeyboard() {
    if (!_focus.hasFocus) {
      _focus.requestFocus();
    } else {
      _openConnection();
      _conn?.show();
    }
  }

  Offset _toPt(Offset local) => local / (_sheetW / DocLayout.pageW);

  // Auswahl-Zustand
  var _toolbarVisible = false;
  DateTime _gestureAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastTapPage = -1, _tapCount = 0;
  Offset _lastTapPos = Offset.zero;
  int? _dragAnchor;
  final _stackKey = GlobalKey();

  void _markGesture() => _gestureAt = DateTime.now();

  bool get _recentGesture => _dragging || DateTime.now().difference(_gestureAt).inMilliseconds < 350;

  (int, int) _wordRangeAt(int o) {
    final text = _plain;
    var a = o.clamp(0, text.length), b = a;
    while (_isWord(a - 1)) {
      a--;
    }
    while (_isWord(b)) {
      b++;
    }
    return (a, b);
  }

  void _setSel(int base, int ext) {
    _markGesture();
    c.updateSelection(TextSelection(baseOffset: base, extentOffset: ext), ChangeSource.local);
  }

  void _showToolbar(bool v) {
    if (_toolbarVisible == v) return;
    setState(() => _toolbarVisible = v);
  }

  void _tap(int page, Offset local) {
    final l = _layout;
    if (l == null) return;
    final hit = l.imageAt(page, _toPt(local));
    if (hit != null) {
      _selectImage(hit.docOffset);
      return;
    }
    final o = l.offsetAtPoint(page, _toPt(local));
    final now = DateTime.now();
    final again = page == _lastTapPage &&
        now.difference(_lastTapAt).inMilliseconds < 380 &&
        (local - _lastTapPos).distance < 40;
    _tapCount = again ? _tapCount + 1 : 1;
    _lastTapAt = now;
    _lastTapPage = page;
    _lastTapPos = local;
    _keepX = null;
    final last = l.docLength - 1;
    if (_tapCount == 2) {
      final (a, b) = _wordRangeAt(o);
      if (b > a) {
        _setSel(a, b);
        _showToolbar(true);
        _focusAndKeyboard();
        return;
      }
    } else if (_tapCount >= 3) {
      final i = l.paraIndexAt(o.clamp(0, last));
      final ps = l.starts[i];
      _setSel(ps, math.min(ps + l.paras[i].length + 1, last));
      _tapCount = 3;
      _showToolbar(true);
      _focusAndKeyboard();
      return;
    }
    _showToolbar(false);
    _setSel(o, o);
    _focusAndKeyboard();
  }

  void _longStart(int page, Offset local) {
    final l = _layout;
    if (l == null) return;
    final hit = l.imageAt(page, _toPt(local));
    if (hit != null) {
      _selectImage(hit.docOffset);
      final meta = widget.doc.images[hit.id];
      if (meta != null && meta.isFree) {
        _imgDrag = meta;
        _imgDragLocal = local;
        _imgDragStart = Offset(meta.x, meta.y);
        _dragging = true;
      }
      return;
    }
    final o = l.offsetAtPoint(page, _toPt(local));
    final (a, b) = _wordRangeAt(o);
    _dragAnchor = a;
    _dragging = true;
    _showToolbar(false);
    if (b > a) {
      _setSel(a, b);
    } else {
      _dragAnchor = o;
      _setSel(o, o);
    }
    _focusAndKeyboard();
  }

  void _longMove(int page, Offset local) {
    final meta = _imgDrag;
    if (meta != null) {
      final d = (local - _imgDragLocal) / (_sheetW / DocLayout.pageW);
      meta.x = _imgDragStart.dx + d.dx;
      meta.y = _imgDragStart.dy + d.dy;
      _imagesChanged(notify: false);
      return;
    }
    final l = _layout;
    if (l == null || _dragAnchor == null) return;
    final o = l.offsetAtPoint(page, _toPt(local));
    _setSel(_dragAnchor!, o);
  }

  void _longEnd() {
    if (_imgDrag != null) {
      _imgDrag = null;
      _dragging = false;
      widget.onDocChanged?.call();
      return;
    }
    _dragging = false;
    _dragAnchor = null;
    _markGesture();
    _syncIme();
    _showToolbar(true);
  }

  // ------------------------------------------------------------- Bilder

  DocImage? _imgDrag;
  Offset _imgDragLocal = Offset.zero;
  Offset _imgDragStart = Offset.zero;

  /// Dokument-Offset des gewählten Bildes (Auswahl genau ein Bildzeichen).
  int? get _selImage {
    final s = c.selection;
    if (s.isCollapsed || s.end - s.start != 1) return null;
    final o = s.start;
    if (o >= 0 && o < _plain.length && _plain[o] == '\uFFFC') return o;
    return null;
  }

  DocImage? get _selImageMeta {
    final o = _selImage;
    final l = _layout;
    if (o == null || l == null) return null;
    final at = l.imageAtOffset(o);
    return at == null ? null : widget.doc.images[at.image.id];
  }

  void _selectImage(int docOffset) {
    _keepX = null;
    _showToolbar(false);
    _setSel(docOffset, docOffset + 1);
    if (!_focus.hasFocus) _focus.requestFocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  }

  void _imagesChanged({bool notify = true}) {
    _relayout();
    setState(() {});
    _repaint.value++;
    if (notify) widget.onDocChanged?.call();
  }

  void _imgResize(double factor) {
    final m = _selImageMeta;
    if (m == null) return;
    final w = (m.wPt * factor).clamp(10.0, 2000.0).toDouble();
    m.hPt = m.hPt * (w / m.wPt);
    m.wPt = w;
    _imagesChanged();
  }

  void _imgRotate(double deg) {
    final m = _selImageMeta;
    if (m == null) return;
    m.rot = (m.rot + deg) % 360;
    _imagesChanged();
  }

  Future<void> _imgProps() async {
    final m = _selImageMeta;
    if (m == null) return;
    if (await showImageProps(context, m)) _imagesChanged();
  }

  void _imgDelete() {
    final o = _selImage;
    if (o == null) return;
    c.replaceText(o, 1, '', TextSelection.collapsed(offset: o));
  }

  Widget _imageBar() {
    final o = _selImage;
    final l = _layout;
    if (o == null || l == null) return const SizedBox.shrink();
    final at = l.imageAtOffset(o);
    if (at == null) return const SizedBox.shrink();
    final k = _sheetW / DocLayout.pageW;
    final sy = _scroll.hasClients ? _scroll.offset : 0.0;
    final r = at.image.rect;
    final cx = _pageLeft + r.center.dx * k;
    final top = 8 + at.page * _pageExtent + r.top * k - sy;
    final bottom = 8 + at.page * _pageExtent + r.bottom * k - sy;
    const w = 300.0, h = 44.0;
    var y = top - h - 8;
    if (y < 4) y = bottom + 8;
    y = y.clamp(4.0, math.max(4.0, _viewH - h - 4)).toDouble();
    final x = (cx - w / 2).clamp(8.0, math.max(8.0, _viewW - w - 8)).toDouble();
    Widget b(IconData i, String tip, VoidCallback f) => IconButton(
      icon: Icon(i, size: 22),
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      onPressed: f,
    );
    return Positioned(
      left: x,
      top: y,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: SizedBox(
          width: w,
          height: h,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              b(Icons.zoom_out, 'Kleiner', () => _imgResize(0.9)),
              b(Icons.zoom_in, 'Größer', () => _imgResize(1.1)),
              b(Icons.rotate_left, 'Links drehen', () => _imgRotate(-15)),
              b(Icons.rotate_right, 'Rechts drehen', () => _imgRotate(15)),
              b(Icons.tune, 'Eigenschaften', _imgProps),
              b(Icons.delete_outline, 'Löschen', _imgDelete),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------- Auswahl-Griffe

  double get _pageLeft =>
      (math.max(_viewW, _sheetW + 16) - _sheetW) / 2 - (_hScroll.hasClients ? _hScroll.offset : 0.0);

  /// Position (im Stack) der Unterkante des Cursors an [docOffset].
  Offset? _viewPos(int docOffset) {
    final cr = _layout?.caretRect(docOffset);
    if (cr == null) return null;
    final k = _sheetW / DocLayout.pageW;
    final sy = _scroll.hasClients ? _scroll.offset : 0.0;
    return Offset(_pageLeft + cr.rect.left * k, 8 + cr.page * _pageExtent + cr.rect.bottom * k - sy);
  }

  double _lineH(int docOffset) {
    final cr = _layout?.caretRect(docOffset);
    return cr == null ? 20 : cr.rect.height * (_sheetW / DocLayout.pageW);
  }

  bool _handleBase = false;

  void _handleStart(bool isBase) {
    _handleBase = isBase;
    _dragging = true;
    _showToolbar(false);
    _markGesture();
  }

  void _handleMove(Offset global) {
    final l = _layout;
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (l == null || box == null) return;
    final lp = box.globalToLocal(global);
    // Autoscroll am Rand
    if (_scroll.hasClients) {
      if (lp.dy < 70) {
        _scroll.jumpTo(math.max(0, _scroll.offset - 14));
      } else if (lp.dy > _viewH - 70) {
        _scroll.jumpTo(math.min(_scroll.position.maxScrollExtent, _scroll.offset + 14));
      }
    }
    final k = _sheetW / DocLayout.pageW;
    final sy = _scroll.hasClients ? _scroll.offset : 0.0;
    final vy = lp.dy - 26 + sy - 8; // Finger liegt unter der Textzeile
    final page = (vy / _pageExtent).floor().clamp(0, l.pages.length - 1);
    final yIn = vy - page * _pageExtent;
    final o = l.offsetAtPoint(page, Offset((lp.dx - _pageLeft) / k, yIn / k));
    final s = c.selection;
    _markGesture();
    if (_handleBase) {
      _setSel(o, s.extentOffset);
    } else {
      _setSel(s.baseOffset, o);
    }
  }

  void _handleEnd() {
    _dragging = false;
    _markGesture();
    _syncIme();
    _showToolbar(true);
  }

  Widget _handle(int docOffset, bool isBase) {
    final p = _viewPos(docOffset);
    if (p == null) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.primary;
    return Positioned(
      left: p.dx - 22,
      top: p.dy - 2,
      width: 44,
      height: 44,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => _handleStart(isBase),
        onPanUpdate: (d) => _handleMove(d.globalPosition),
        onPanEnd: (_) => _handleEnd(),
        onPanCancel: _handleEnd,
        child: Align(
          alignment: const Alignment(0, -0.2),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }

  Widget _toolbar() {
    final s = c.selection;
    final a = _viewPos(s.start);
    final b = _viewPos(s.end);
    if (a == null || b == null) return const SizedBox.shrink();
    final lh = _lineH(s.start);
    const w = 330.0, h = 44.0;
    var top = a.dy - lh - h - 10;
    var x = (a.dx + b.dx) / 2 - w / 2;
    if (top < 4) top = b.dy + 52;
    top = top.clamp(4.0, math.max(4.0, _viewH - h - 4)).toDouble();
    x = x.clamp(8.0, math.max(8.0, _viewW - w - 8)).toDouble();
    Widget btn(String t, VoidCallback f) => TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(44, 40), padding: const EdgeInsets.symmetric(horizontal: 8)),
          onPressed: () {
            _showToolbar(false);
            f();
          },
          child: Text(t),
        );
    final has = !s.isCollapsed;
    return Positioned(
      left: x,
      top: top,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: SizedBox(
          height: h,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (has) btn('Kopieren', _copy),
              if (has)
                btn('Ausschneiden', () {
                  _copy();
                  _deleteSelection();
                }),
              btn('Einfügen', _paste),
              btn('Alles', () {
                final l = _layout;
                if (l != null) _setSel(0, l.docLength - 1);
              }),
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- Zoom

  void _pointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      final pts = _pointers.values.toList();
      _pinchStart = (pts[0] - pts[1]).distance;
      _zoomStart = _zoom;
      setState(() => _pinching = true);
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2 && _pinchStart != null && _pinchStart! > 10) {
      final pts = _pointers.values.toList();
      final d = (pts[0] - pts[1]).distance;
      final newZoom = (_zoomStart! * d / _pinchStart!).clamp(0.6, 4.0);
      if ((newZoom - _zoom).abs() > 0.005) {
        final ratio = newZoom / _zoom;
        final off = _scroll.hasClients ? _scroll.offset : 0.0;
        setState(() => _zoom = newZoom);
        if (_scroll.hasClients) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scroll.hasClients) {
              _scroll.jumpTo((off * ratio).clamp(0.0, _scroll.position.maxScrollExtent));
            }
          });
        }
      }
    }
  }

  void _pointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2 && _pinching) {
      _pinchStart = null;
      setState(() => _pinching = false);
    }
  }

  // ---------------------------------------------------------------- Bauen

  @override
  Widget build(BuildContext context) {
    final l = _layout;
    if (l == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, box) {
          _viewW = box.maxWidth;
          _viewH = box.maxHeight;
          final sheetW = _sheetW;
          final contentW = math.max(box.maxWidth, sheetW + 16);
          final body = Listener(
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerUp,
            child: Container(
              color: cs.surfaceContainerHighest,
              child: SingleChildScrollView(
                controller: _hScroll,
                scrollDirection: Axis.horizontal,
                physics: _pinching ? const NeverScrollableScrollPhysics() : null,
                child: SizedBox(
                  width: contentW,
                  height: box.maxHeight,
                  child: ListView.builder(
                    controller: _scroll,
                    physics: _pinching ? const NeverScrollableScrollPhysics() : null,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemExtent: _pageExtent,
                    itemCount: l.pages.length,
                    itemBuilder: (context, i) => Align(
                      alignment: Alignment.topCenter,
                      child: _page(l, i, sheetW),
                    ),
                  ),
                ),
              ),
            ),
          );
          return Stack(
            key: _stackKey,
            children: [
              Positioned.fill(child: body),
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_repaint, _scroll, _hScroll]),
                  builder: (context, _) {
                    final s = c.selection;
                    return Stack(
                      children: [
                        if (!s.isCollapsed && _focus.hasFocus && !_pinching && _selImage == null) ...[
                          _handle(s.baseOffset, true),
                          _handle(s.extentOffset, false),
                        ],
                        if (_toolbarVisible && _focus.hasFocus && !_dragging && !_pinching && _selImage == null) _toolbar(),
                        if (_selImage != null && _focus.hasFocus && !_dragging && !_pinching) _imageBar(),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _page(DocLayout l, int i, double w) {
    final h = w * DocLayout.pageH / DocLayout.pageW;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _tap(i, d.localPosition),
      onLongPressStart: (d) => _longStart(i, d.localPosition),
      onLongPressMoveUpdate: (d) => _longMove(i, d.localPosition),
      onLongPressEnd: (d) => _longEnd(),
      child: Material(
        elevation: 2,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(w, h),
            painter: _EditPagePainter(this, l, i, _repaint),
          ),
        ),
      ),
    );
  }
}

class _EditPagePainter extends CustomPainter {
  _EditPagePainter(this.state, this.layout, this.index, Listenable repaint) : super(repaint: repaint);
  final _PagedEditorState state;
  final DocLayout layout;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / DocLayout.pageW);
    final s = state.c.selection;
    layout.paintPage(
      canvas,
      index,
      selStart: s.isCollapsed ? null : s.start,
      selEnd: s.isCollapsed ? null : s.end,
      caretOffset: s.extentOffset,
      showCaret: s.isCollapsed && state._focus.hasFocus && state._caretOn,
      selImage: state._selImage,
    );
  }

  @override
  bool shouldRepaint(_EditPagePainter old) => old.layout != layout || old.index != index;
}
