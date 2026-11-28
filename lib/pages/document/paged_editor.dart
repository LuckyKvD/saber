import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';

/// Seitenbasierter Editor: zeigt das Dokument als A4-Seiten (WYSIWYG) und
/// bearbeitet das Dokument eines [QuillController] (Format, Undo, Speichern
/// laufen darüber). Eingabe über das Android-Eingabesystem, Auswahl über
/// Tippen/Lang-drücken, Zoom über Zwei-Finger-Pinch.
class PagedEditor extends StatefulWidget {
  const PagedEditor({
    super.key,
    required this.controller,
    required this.margins,
    required this.header,
    required this.footer,
    this.onLayout,
  });

  final QuillController controller;
  final DocMargins margins;
  final String header, footer;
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
  var _docVersion = 0, _layoutVersion = -1;
  StreamSubscription<dynamic>? _changes;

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
    _changes = c.document.changes.listen((_) => _docVersion++);
    _focus.addListener(_onFocus);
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
      _changes?.cancel();
      _changes = c.document.changes.listen((_) => _docVersion++);
    }
    if (old.margins != widget.margins || old.header != widget.header || old.footer != widget.footer) {
      _cache.clear();
      _docVersion++;
      _relayout();
    }
  }

  @override
  void dispose() {
    _blink?.cancel();
    _changes?.cancel();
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
    final d = FederDoc(
      delta: c.document.toDelta().toJson(),
      margins: widget.margins,
      header: widget.header,
      footer: widget.footer,
    );
    _layout = DocLayout.build(d, cache: _cache);
    _layoutVersion = _docVersion;
    widget.onLayout?.call(_layout!);
  }

  void _onController() {
    if (!mounted) return;
    if (_layoutVersion != _docVersion) {
      _relayout();
      setState(() {});
    }
    _caretOn = true;
    _syncIme();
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
    return c.document.toPlainText().substring(start, start + len);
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
    final old = _imeText;
    final nw = value.text;
    if (nw != old) {
      var p = 0;
      final maxP = math.min(old.length, nw.length);
      while (p < maxP && old.codeUnitAt(p) == nw.codeUnitAt(p)) {
        p++;
      }
      var s = 0;
      while (s < old.length - p && s < nw.length - p && old.codeUnitAt(old.length - 1 - s) == nw.codeUnitAt(nw.length - 1 - s)) {
        s++;
      }
      final removed = old.length - p - s;
      final added = nw.substring(p, nw.length - s);
      var docStart = _imeParaStart + p - 1;
      var delLen = removed;
      if (docStart < 0) {
        delLen += docStart;
        docStart = 0;
      }
      final total = l.docLength - 1; // letztes Absatzende bleibt
      if (docStart + delLen > total) delLen = math.max(0, total - docStart);
      var insert = added.replaceAll(_sentinel, '');
      // Auswahl über mehrere Absätze wird durch die Eingabe ersetzt
      final sel = c.selection;
      if (!sel.isCollapsed && (sel.start < _imeParaStart || sel.end > _imeParaStart + l.paras[l.paraIndexAt(_imeParaStart)].length)) {
        final newCaret = sel.start + insert.length;
        c.replaceText(sel.start, sel.end - sel.start, insert, TextSelection.collapsed(offset: newCaret));
        _keepX = null;
        return;
      }
      var caret = _imeParaStart - 1 + value.selection.extentOffset;
      caret = caret.clamp(0, math.max(0, total));
      // Zeichen vor dem Fenster wurde gelöscht → Cursor liegt entsprechend vorne
      if (delLen == 0 && insert.isEmpty) {
        _syncIme();
        return;
      }
      final newOffset = (docStart + insert.length).clamp(0, total);
      c.replaceText(
        docStart,
        delLen,
        insert,
        TextSelection.collapsed(offset: value.selection.isValid ? caret.clamp(0, total + insert.length) : newOffset),
      );
      _keepX = null;
      // Fenster neu aufbauen, falls Absatzgrenzen verändert wurden
      final v = _buildValue();
      if (v.text == value.text) {
        _lastSent = value.copyWith(text: v.text);
        _imeText = v.text;
      } else {
        _lastSent = v;
        _conn?.setEditingState(v);
      }
      return;
    }
    // nur Auswahl geändert
    final newBase = (_imeParaStart - 1 + value.selection.baseOffset).clamp(0, l.docLength - 1);
    final newExt = (_imeParaStart - 1 + value.selection.extentOffset).clamp(0, l.docLength - 1);
    c.updateSelection(TextSelection(baseOffset: newBase, extentOffset: newExt), ChangeSource.local);
    _lastSent = value;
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

  void _toggle(Attribute a) {
    final active = c.getSelectionStyle().attributes.containsKey(a.key);
    c.formatSelection(active ? Attribute.clone(a, null) : a);
  }

  // ------------------------------------------------------- Zwischenablage

  String _selectedText() {
    final s = c.selection;
    if (s.isCollapsed) return '';
    return c.document.toPlainText().substring(s.start, s.end);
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

  void _tap(int page, Offset local) {
    final l = _layout;
    if (l == null) return;
    final o = l.offsetAtPoint(page, _toPt(local));
    _keepX = null;
    c.updateSelection(TextSelection.collapsed(offset: o), ChangeSource.local);
    _focusAndKeyboard();
  }

  int? _dragAnchor;

  void _longStart(int page, Offset local) {
    final l = _layout;
    if (l == null) return;
    final o = l.offsetAtPoint(page, _toPt(local));
    // Wort unter dem Finger
    final text = c.document.toPlainText();
    var a = o.clamp(0, text.length), b = a;
    bool isWord(int i) => i >= 0 && i < text.length && RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text[i]);
    while (isWord(a - 1)) {
      a--;
    }
    while (isWord(b)) {
      b++;
    }
    _dragAnchor = a;
    c.updateSelection(TextSelection(baseOffset: a, extentOffset: b == a ? math.min(b + 1, text.length - 1) : b), ChangeSource.local);
    _focusAndKeyboard();
  }

  void _longMove(int page, Offset local) {
    final l = _layout;
    if (l == null || _dragAnchor == null) return;
    final o = l.offsetAtPoint(page, _toPt(local));
    c.updateSelection(TextSelection(baseOffset: _dragAnchor!, extentOffset: o), ChangeSource.local);
  }

  Future<void> _longEnd(Offset global) async {
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(global.dx, global.dy, global.dx + 1, global.dy + 1),
      items: [
        if (!c.selection.isCollapsed) ...const [
          PopupMenuItem(value: 'copy', child: Text('Kopieren')),
          PopupMenuItem(value: 'cut', child: Text('Ausschneiden')),
        ],
        const PopupMenuItem(value: 'paste', child: Text('Einfügen')),
        const PopupMenuItem(value: 'all', child: Text('Alles auswählen')),
      ],
    );
    switch (choice) {
      case 'copy':
        _copy();
      case 'cut':
        _copy();
        _deleteSelection();
      case 'paste':
        await _paste();
      case 'all':
        final l = _layout;
        if (l != null) {
          c.updateSelection(TextSelection(baseOffset: 0, extentOffset: l.docLength - 1), ChangeSource.local);
        }
    }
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
          return Listener(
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
      onLongPressEnd: (d) => _longEnd(d.globalPosition),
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
    );
  }

  @override
  bool shouldRepaint(_EditPagePainter old) => old.layout != layout || old.index != index;
}
