import 'package:saber/pages/document/shape_dialog.dart';
import 'package:saber/pages/document/doc_ruler.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:dart_quill_delta/dart_quill_delta.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:saber/data/doc_changes.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/bg_remove.dart';
import 'package:saber/pages/document/doc_ink.dart';
import 'package:saber/pages/document/image_props.dart';
import 'package:saber/pages/document/sheet_table_dialog.dart';
import 'package:saber/pages/document/table_edit.dart';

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
    this.cellController,
    this.onLayout,
    this.paraGap = DocLayout.spaceAfter,
    this.spell = false,
    this.onSpell,
    this.ink,
    this.onToc,
    this.onIndexMark,
    this.onComment,
    this.onCommentTap,
    this.zoom,
    this.rulers = false,
    this.onRulerTap,
  });

  /// Vergrößerung, gemeinsam mit dem Schieber unter dem Dokument.
  final ValueNotifier<double>? zoom;

  /// Lineale oben und links.
  final bool rulers;

  /// Antippen eines Lineals (Seite einrichten).
  final VoidCallback? onRulerTap;

  /// Langer Druck → Auswahlleiste: „Inhaltsverzeichnis“ (erstellen oder aktualisieren). Nur im Haupttext.
  final VoidCallback? onToc;

  /// Auswahl als Stichwort für das Stichwortverzeichnis markieren.
  final VoidCallback? onIndexMark;
  final VoidCallback? onComment;

  /// Antippen einer Sprechblase, mit ihrer Stelle im Dokument.
  final ValueChanged<int>? onCommentTap;

  /// Zeichenebene (Unterschrift, Markierung) über den Seiten; null = keine.
  final DocInk? ink;

  /// Rechtschreibfehler rot unterstreichen (Wörterbuch wird bei Bedarf geladen).
  final bool spell;

  /// Meldet die gefundenen Fehler (für Tests).
  final void Function(List<SpellIssue> issues)? onSpell;

  final QuillController controller;

  /// Ränder, Kopf-/Fußzeilen und Bilder (der Text kommt vom [controller]).
  final FederDoc doc;

  /// Wird vom Besitzer erhöht, wenn Ränder/Kopfzeilen/Bilder geändert wurden.
  final int revision;

  /// Bilder oder Einstellungen wurden im Editor geändert (Speichern nötig).
  final VoidCallback? onDocChanged;

  /// Meldet den Controller der Zelle, die gerade bearbeitet wird (für die Werkzeugleiste).
  final ValueNotifier<QuillController?>? cellController;
  final void Function(DocLayout layout)? onLayout;

  /// Abstand zwischen Absätzen (pt); Kopf-/Fußzeilen setzen 0.
  final double paraGap;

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

  bool get _fingerInk {
    final k = widget.ink;
    return k != null && k.active && (k.finger || k.drawing);
  }

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
    _zoom = widget.zoom?.value ?? 1.0;
    widget.zoom?.addListener(_onZoom);
    widget.ink?.addListener(_onInk);
    widget.ink?.offsetAt = (page, pt) => _layout?.offsetAtPoint(page, pt) ?? -1;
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
    _cellTimer?.cancel();
    _spellTimer?.cancel();
    _stopCell(rebuild: false);
    _blink?.cancel();
    ImageStore.changes.removeListener(_onImageLoaded);
    widget.zoom?.removeListener(_onZoom);
    c.removeListener(_onController);
    _closeConnection();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _scroll.dispose();
    _cellScroll.dispose();
    _hScroll.dispose();
    widget.ink?.removeListener(_onInk);
    _repaint.dispose();
    super.dispose();
  }

  void _onInk() {
    _repaint.value++;
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ Layout

  void _relayout({bool fast = false}) {
    final prev = _layout;
    if (fast && prev != null) {
      // nur Bilder bewegt: gesetzte Absätze übernehmen
      _layout = DocLayout.build(prev.doc, cache: _cache, reuse: prev, paraGap: widget.paraGap);
      widget.onLayout?.call(_layout!);
      return;
    }
    final delta = c.document.toDelta();
    _lastDelta = delta;
    _plain = c.document.toPlainText();
    _layout = DocLayout.build(widget.doc.withDelta(delta.toJson()), cache: _cache, paraGap: widget.paraGap);
    widget.onLayout?.call(_layout!);
    _scheduleSpell();
  }

  // ------------------------------------------------------- Rechtschreibung

  /// Bereiche zum Unterstreichen; das Wort, das gerade getippt wird, bleibt frei.
  List<(int, int)>? _spellRanges() {
    if (!widget.spell || _issueRanges.isEmpty) return null;
    final s = c.selection;
    if (!s.isCollapsed || !_focus.hasFocus) return _issueRanges;
    final caret = s.start;
    return [
      for (final r in _issueRanges)
        if (caret < r.$1 || caret > r.$2) r,
    ];
  }

  List<SpellIssue> _issues = const [];
  List<(int, int)> _issueRanges = const [];
  Timer? _spellTimer;
  int _spellGen = 0;
  final _ignored = <String>{};

  void _scheduleSpell() {
    if (!widget.spell) return;
    _spellTimer?.cancel();
    _spellGen++;
    _spellTimer = Timer(const Duration(milliseconds: 900), _runSpell);
  }

  Future<void> _runSpell() async {
    final gen = _spellGen;
    final text = _plain;
    List<SpellIssue>? found;
    try {
      found = await SpellCheck.checkChunked(text, ignore: _ignored, cancelled: () => gen != _spellGen || !mounted);
    } catch (_) {
      return; // Wörterbuch nicht ladbar: keine Unterstreichung
    }
    if (found == null || gen != _spellGen || !mounted) return;
    _issues = found;
    _issueRanges = [for (final i in found) (i.start, i.start + i.length)];
    widget.onSpell?.call(found);
    _repaint.value++;
    setState(() {});
  }

  /// Fehlerwort, das genau der Auswahl entspricht (oder in dem der Cursor steht).
  SpellIssue? _issueAtSelection() {
    final s = c.selection;
    for (final i in _issues) {
      if (s.isCollapsed) {
        if (s.start >= i.start && s.start <= i.start + i.length) return i;
      } else if (s.start == i.start && s.end == i.start + i.length) {
        return i;
      }
    }
    return null;
  }

  Future<void> _spellMenu(SpellIssue issue) async {
    final hs = await SpellCheck.engine;
    final sugg = hs.suggest(issue.word, max: 6);
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text('„${issue.word}“', style: Theme.of(ctx).textTheme.titleMedium)),
              if (sugg.isEmpty) const ListTile(title: Text('Keine Vorschläge')),
              for (final w in sugg)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(w),
                  onTap: () => Navigator.of(ctx).pop('s:$w'),
                ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.library_add_outlined),
                title: const Text('Zum Wörterbuch hinzufügen'),
                onTap: () => Navigator.of(ctx).pop('add'),
              ),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Ignorieren (nur jetzt, bis das Dokument geschlossen wird)'),
                onTap: () => Navigator.of(ctx).pop('ignore'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.startsWith('s:')) {
      final w = choice.substring(2);
      c.replaceText(issue.start, issue.length, w, TextSelection.collapsed(offset: issue.start + w.length));
    } else if (choice == 'add') {
      await UserDictionary.add(issue.word);
      _scheduleSpell();
    } else if (choice == 'ignore') {
      _ignored.add(issue.word);
      _scheduleSpell();
    }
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
    final k = _sheetW / widget.doc.pageW;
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
  double get _pageH => _sheetW * widget.doc.pageH / widget.doc.pageW;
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
    // In eine Tabellenzeile wird nicht getippt (Zellen werden im Blatt bearbeitet)
    if (nw != old && l.paras[l.paraIndexAt(_imeParaStart)].table != null) return;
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

    void moveTo(int target) {
      target = target.clamp(0, l.docLength - 1);
      c.updateSelection(
        shift
            ? TextSelection(baseOffset: sel.baseOffset, extentOffset: target)
            : TextSelection.collapsed(offset: target),
        ChangeSource.local,
      );
    }

    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final left = k == LogicalKeyboardKey.arrowLeft;
      final int target;
      if (!shift && !sel.isCollapsed) {
        target = left ? sel.start : sel.end;
      } else {
        final pos = sel.extentOffset;
        target = left ? (ctrl ? _wordStart(pos) : pos - 1) : (ctrl ? _wordEnd(pos) : pos + 1);
      }
      _keepX = null;
      moveTo(target);
      return KeyEventResult.handled;
    }
    if (ctrl && (k == LogicalKeyboardKey.home || k == LogicalKeyboardKey.end)) {
      _keepX = null;
      moveTo(k == LogicalKeyboardKey.home ? 0 : l.docLength - 1);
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
        final off = (sel.extentOffset - ps).clamp(0, lp.length);
        final line = lp.lineOfOffset(off);
        final top = lp.lineTops[line];
        final y = top + lp.textHeightOf(line) / 2;
        final x = k == LogicalKeyboardKey.home ? -1.0 : 100000.0;
        final pos = lp.offsetAtLocal(Offset(x, y));
        moveTo(ps + pos.clamp(0, lp.length));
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

  Offset _toPt(Offset local) => local / (_sheetW / widget.doc.pageW);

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
    final ob = l.objTableAt(page, _toPt(local));
    if (ob != null) {
      _showToolbar(false);
      _openCell(obj: ob.id, row: ob.row, col: ob.col);
      return;
    }
    final note = widget.onCommentTap == null
        ? null
        : l.commentAt(page, _toPt(local));
    if (note != null) {
      _stopCell();
      _showToolbar(false);
      widget.onCommentTap!(note);
      return;
    }
    final hit = l.imageAt(page, _toPt(local));
    if (hit != null) {
      _stopCell();
      _selectImage(hit.docOffset);
      return;
    }
    final tb = l.tableAt(page, _toPt(local));
    if (tb != null) {
      _showToolbar(false);
      _startCell(tb.offset, tb.col);
      return;
    }
    _stopCell();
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

  SpellIssue? _longIssue;
  Offset _longStartLocal = Offset.zero;

  void _longStart(int page, Offset local) {
    final l = _layout;
    if (l == null) return;
    _stopCell();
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
    _longStartLocal = local;
    _longIssue = null;
    if (widget.spell) {
      for (final i in _issues) {
        if (o >= i.start && o <= i.start + i.length && b > a) {
          _longIssue = i;
          break;
        }
      }
    }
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
      final d = (local - _imgDragLocal) / (_sheetW / widget.doc.pageW);
      meta.x = _imgDragStart.dx + d.dx;
      meta.y = _imgDragStart.dy + d.dy;
      _imagesChanged(notify: false, fast: true);
      return;
    }
    final l = _layout;
    if (l == null || _dragAnchor == null) return;
    if (_longIssue != null && (local - _longStartLocal).distance > 14) _longIssue = null;
    final o = l.offsetAtPoint(page, _toPt(local));
    _setSel(_dragAnchor!, o);
  }

  void _longEnd() {
    if (_imgDrag != null) {
      _imgDrag = null;
      _dragging = false;
      _flushFast();
      _reanchor();
      widget.onDocChanged?.call();
      return;
    }
    _dragging = false;
    _dragAnchor = null;
    _markGesture();
    _syncIme();
    final issue = _longIssue;
    _longIssue = null;
    if (issue != null) {
      // Langer Druck auf ein unterstrichenes Wort: Korrekturmenü statt Auswahlleiste
      _setSel(issue.start, issue.start + issue.length);
      _spellMenu(issue);
      return;
    }
    _showToolbar(true);
  }

  // ----------------------------------------------------------- Tabellen

  /// Zelle in Bearbeitung: entweder Zeile im Text ([offset]) oder Zelle eines
  /// Tabellen-Objekts ([obj] = Bild-ID, [row] = Zeilennummer).
  ({
    int offset,
    int col,
    String? obj,
    int row,
    QuillController ctl,
    FocusNode focus,
    StreamSubscription<dynamic> sub,
  })?
  _cell;
  Timer? _cellTimer;
  var _cellScroll = ScrollController();
  bool _cellSelecting = false;
  ({int idx, double dx})? _colDrag;
  double? _rowDrag;

  DocTableRow? _rowOf(int offset, String? obj, int row) {
    if (obj == null) return rowAtOffset(c.document.toDelta().toJson(), offset);
    final rows = widget.doc.images[obj]?.rows;
    return rows == null || row < 0 || row >= rows.length ? null : rows[row];
  }

  ({int page, Rect rect, bool header, int cols})? _geom(({int offset, int col, String? obj, int row}) k) {
    final l = _layout;
    if (l == null) return null;
    if (k.obj == null) {
      final t = l.tableCell(k.offset, k.col);
      return t == null ? null : (page: t.page, rect: t.rect, header: t.header, cols: t.cols);
    }
    final t = l.objCell(k.obj!, k.row, k.col);
    return t == null ? null : (page: t.page, rect: t.rect, header: t.header, cols: t.cols);
  }

  void _startCell(int offset, int col) => _openCell(offset: offset, col: col);

  /// Beginnt das Schreiben direkt in einer Zelle.
  void _openCell({int offset = -1, String? obj, int row = 0, required int col}) {
    final cur = _cell;
    if (cur != null && cur.offset == offset && cur.obj == obj && cur.row == row && cur.col == col) return;
    _stopCell(rebuild: false);
    _cellSelecting = false;
    final oldScroll = _cellScroll;
    _cellScroll = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => oldScroll.dispose());
    if (_selImage != null) _setSel(c.selection.start, c.selection.start);
    final r = _rowOf(offset, obj, row);
    if (r == null || col < 0 || col >= r.cells.length) {
      widget.cellController?.value = null;
      if (mounted) setState(() {});
      return;
    }
    _focus.unfocus();
    final d = r.cells[col];
    final doc = Document.fromJson(
      d.isEmpty
          ? [
              {'insert': '\n'},
            ]
          : d,
    );
    final ctl = TrackingController(
      document: doc,
      selection: TextSelection.collapsed(offset: math.max(0, doc.length - 1)),
      recording: () => widget.doc.trackChanges,
    );
    final sub = ctl.document.changes.listen((_) {
      _cellTimer?.cancel();
      _cellTimer = Timer(const Duration(milliseconds: 200), _commitCell);
    });
    ctl.addListener(_onCellSel);
    setState(
      () => _cell = (offset: offset, col: col, obj: obj, row: row, ctl: ctl, focus: FocusNode(), sub: sub),
    );
    widget.cellController?.value = ctl;
  }

  void _onCellSel() {
    _repaint.value++;
    final sel = _cell?.ctl.selection.isCollapsed == false;
    if (sel != _cellSelecting) {
      _cellSelecting = sel;
      if (mounted) setState(() {});
    }
  }

  /// Schreibt den Inhalt der Zelle ins Dokument.
  void _commitCell() {
    _cellTimer?.cancel();
    final cell = _cell;
    if (cell == null) return;
    final row = _rowOf(cell.offset, cell.obj, cell.row);
    if (row == null || cell.col >= row.cells.length) return;
    final ops = cell.ctl.document.toDelta().toJson();
    final plain = cell.ctl.document.toPlainText().trim().isEmpty;
    final bare = ops.length <= 1 && (ops.isEmpty || (ops.first as Map)['attributes'] == null);
    final nw = plain && bare ? <dynamic>[] : ops;
    if (jsonEncode(nw) == jsonEncode(row.cells[cell.col])) return;
    final cells = [...row.cells];
    cells[cell.col] = nw;
    _writeRow(cell.offset, cell.obj, cell.row, row.copyWith(cells: cells));
  }

  void _writeRow(int offset, String? obj, int row, DocTableRow nw) {
    if (obj == null) {
      c.replaceText(offset, 1, Embeddable(docRowEmbed, nw.encode()), null);
      return;
    }
    final m = widget.doc.images[obj];
    final rows = m?.rows;
    if (m == null || rows == null) return;
    m.rows = [...rows]..[row] = nw;
    _imagesChanged();
  }

  void _stopCell({bool rebuild = true}) {
    final cell = _cell;
    if (cell == null) return;
    _commitCell();
    cell.sub.cancel();
    cell.ctl.removeListener(_onCellSel);
    _cell = null;
    _colDrag = null;
    _rowDrag = null;
    if (rebuild) widget.cellController?.value = null;
    // erst nach dem Neuzeichnen freigeben: das Eingabefeld hängt noch im Baum
    WidgetsBinding.instance.addPostFrameCallback((_) {
      cell.ctl.dispose();
      cell.focus.dispose();
    });
    if (rebuild && mounted) setState(() {});
  }

  /// Zelle verlassen: der Cursor steht danach hinter der Tabelle im normalen Text.
  void _cellDone() {
    final cell = _cell;
    if (cell == null) return;
    final obj = cell.obj;
    int? target;
    if (obj == null) {
      final row = _rowOf(cell.offset, null, 0);
      if (row != null) {
        final rows = tableRowsOf(c.document.toDelta().toJson(), row.table);
        if (rows.isNotEmpty) target = rows.last.offset + 2;
      }
    } else {
      final at = _layout?.objCell(obj, cell.row, cell.col)?.anchor;
      if (at != null) target = at + 1;
    }
    _stopCell();
    if (target != null) {
      final t = math.min(target, math.max(0, c.document.length - 1));
      _setSel(t, t);
      _focusAndKeyboard();
    }
  }

  void _cellTab(bool back) {
    final cell = _cell;
    if (cell == null) return;
    _commitCell();
    final row = _rowOf(cell.offset, cell.obj, cell.row);
    if (row == null) return;
    var off = cell.offset, r = cell.row, col = cell.col + (back ? -1 : 1);
    var wrapBack = false;
    if (col >= row.cells.length) {
      off += 2;
      r += 1;
      col = 0;
    } else if (col < 0) {
      off -= 2;
      r -= 1;
      wrapBack = true;
    }
    final next = (cell.obj == null && off < 0) ? null : _rowOf(off, cell.obj, r);
    if (next == null) return;
    if (wrapBack) col = next.cells.length - 1;
    _openCell(offset: off, obj: cell.obj, row: r, col: col);
  }

  /// Zieht den Rand rechts von Spalte [idx] um [dxPt] Punkt (alle Zeilen der Tabelle).
  void _resizeColumn(int offset, String? obj, int rowNo, int idx, double dxPt) {
    _commitCell();
    final row = _rowOf(offset, obj, rowNo);
    final l = _layout;
    if (row == null || l == null || idx < 0 || idx + 1 >= row.widths.length) return;
    final both = row.widths[idx] + row.widths[idx + 1];
    final total = obj == null ? _flowTableWidth(offset, row.widths.length) : (widget.doc.images[obj]?.wPt ?? 0);
    if (total <= 0) return;
    final minFrac = 24 / total;
    final nl = (row.widths[idx] + dxPt / total).clamp(minFrac, math.max(minFrac, both - minFrac)).toDouble();
    DocTableRow adj(DocTableRow r) {
      final w = [...r.widths];
      if (idx + 1 >= w.length) return r;
      w[idx] = nl;
      w[idx + 1] = both - nl;
      return r.copyWith(widths: w);
    }

    if (obj == null) {
      final delta = c.document.toDelta().toJson();
      for (final r in tableRowsOf(delta, row.table)) {
        c.replaceText(r.offset, 1, Embeddable(docRowEmbed, adj(r.row).encode()), null);
      }
    } else {
      final m = widget.doc.images[obj];
      if (m?.rows == null) return;
      m!.rows = [for (final r in m.rows!) adj(r)];
      _imagesChanged();
    }
  }

  double _flowTableWidth(int offset, int cols) {
    final l = _layout;
    var total = 0.0;
    for (var k = 0; k < cols; k++) {
      total += l?.tableCell(offset, k)?.rect.width ?? 0;
    }
    return total;
  }

  /// Setzt die Mindesthöhe der Zeile um [dyPt] Punkt höher/niedriger.
  void _resizeRow(int offset, String? obj, int rowNo, double dyPt) {
    _commitCell();
    final row = _rowOf(offset, obj, rowNo);
    final g = _geom((offset: offset, col: 0, obj: obj, row: rowNo));
    if (row == null || g == null) return;
    final h = math.max(18.0, g.rect.height + dyPt);
    _writeRow(offset, obj, rowNo, row.copyWith(minH: h));
  }

  Future<void> _refreshLinks() async {
    final r = await refreshLinkedTables(widget.doc);
    if (!mounted) return;
    if (r.changed > 0) _imagesChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.failed > 0
              ? 'Quelle nicht lesbar oder gelöscht (${r.failed}). Tabelle unverändert.'
              : (r.changed > 0 ? 'Tabelle aktualisiert.' : 'Tabelle ist schon aktuell.'),
        ),
      ),
    );
  }

  void _tableAction(TableAction a) {
    final cell = _cell;
    if (cell == null) return;
    final off = cell.offset, col = cell.col, obj = cell.obj, row = cell.row;
    _stopCell();
    if (obj == null) {
      applyTableAction(c, off, col, a);
      return;
    }
    final m = widget.doc.images[obj];
    if (m == null) return;
    if (a == TableAction.refresh) {
      unawaited(_refreshLinks());
      return;
    }
    if (applyObjTableAction(m, row, col, a)) {
      // ganze Tabelle entfernt: Anker im Text löschen
      final at = _layout?.objCell(obj, 0, 0)?.anchor;
      if (at != null) c.replaceText(at, 1, '', null);
      return;
    }
    _imagesChanged();
  }

  /// Wählt das Tabellen-Objekt der aktiven Zelle als Ganzes (verschieben, Umfluss, Breite).
  void _selectTableObject() {
    final cell = _cell;
    final obj = cell?.obj;
    if (cell == null || obj == null) return;
    final at = _layout?.objCell(obj, cell.row, cell.col)?.anchor;
    _stopCell();
    if (at != null) _selectImage(at);
  }

  List<Widget> _cellOverlay() {
    final cell = _cell;
    final l = _layout;
    if (cell == null || l == null) return const [];
    final tc = _geom((offset: cell.offset, col: cell.col, obj: cell.obj, row: cell.row));
    if (tc == null) return const [];
    final k = _sheetW / widget.doc.pageW;
    final sy = _scroll.hasClients ? _scroll.offset : 0.0;
    final px = _pageLeft + tc.rect.left * k;
    final py = 8 + tc.page * _pageExtent + tc.rect.top * k - sy;
    final cs = Theme.of(context).colorScheme;
    const black = TextStyle(
      inherit: false,
      fontFamily: DocDefaults.defaultFont,
      fontSize: 11,
      height: 1.15,
      color: Color(0xFF000000),
    );
    DefaultTextBlockStyle block(TextStyle t) => DefaultTextBlockStyle(
      t,
      HorizontalSpacing.zero,
      VerticalSpacing.zero,
      VerticalSpacing.zero,
      null,
    );
    TextStyle head(int n) => black.copyWith(fontSize: DocDefaults.headerSizes[n], fontWeight: FontWeight.bold);
    final styles = DefaultStyles(
      paragraph: block(black),
      h1: block(head(1)),
      h2: block(head(2)),
      h3: block(head(3)),
      lineHeightNormal: block(black),
      lineHeightTight: block(black),
      lineHeightOneAndHalf: block(black),
      lineHeightDouble: block(black),
      lists: DefaultListBlockStyle(black, HorizontalSpacing.zero, VerticalSpacing.zero, VerticalSpacing.zero, null, null),
    );
    final editor = Focus(
      onKeyEvent: (node, e) {
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.tab) {
          _cellTab(HardwareKeyboard.instance.isShiftPressed);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: QuillEditor(
        key: ObjectKey(cell.ctl),
        controller: cell.ctl,
        focusNode: cell.focus,
        scrollController: _cellScroll,
        config: QuillEditorConfig(contextMenuBuilder: federQuillMenu, 
          customStyles: styles,
          autoFocus: true,
          scrollable: false,
          expands: false,
          padding: EdgeInsets.zero,
        ),
      ),
    );
    final box = Positioned(
      left: px,
      top: py,
      child: Transform.scale(
        scale: k,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: tc.rect.width,
          child: Container(
            constraints: BoxConstraints(minHeight: tc.rect.height),
            padding: const EdgeInsets.all(TableLayout.pad),
            decoration: BoxDecoration(
              color: tc.header ? const Color(0xFFEAEEF3) : const Color(0xFFFFFFFF),
              border: Border.all(color: cs.primary, width: 1.5 / k),
            ),
            child: editor,
          ),
        ),
      ),
    );
    final selecting = !cell.ctl.selection.isCollapsed;
    // Menü senkrecht im leeren Seitenrand: verdeckt keinen Text und liegt nicht
    // im Weg, wenn man Text oberhalb oder unterhalb markiert
    Widget barBtn(String tip, IconData icon, VoidCallback f) => IconButton(
      tooltip: tip,
      icon: Icon(icon, size: 22),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      onPressed: f,
    );
    final bar = selecting
        ? const SizedBox.shrink()
        : Positioned(
            left: _pageLeft + 3,
            top: math.max(2, py),
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(20),
              color: cs.surface,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<TableAction>(
                    tooltip: 'Tabelle',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                    icon: const Icon(Icons.table_chart_outlined, size: 22),
                    onSelected: _tableAction,
                    itemBuilder: (_) => [
                      for (final a in TableAction.values)
                        if (!a.linkOnly || (cell.obj != null && widget.doc.images[cell.obj]?.rows?.first.src != null))
                          PopupMenuItem(
                          value: a,
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(a.icon),
                            title: Text(a.label),
                          ),
                        ),
                    ],
                  ),
                  if (cell.obj != null)
                    barBtn('Tabelle verschieben, Textumfluss, Breite', Icons.open_with, _selectTableObject),
                  barBtn('Zellinhalt markieren (für Schrift, Fett usw.)', Icons.select_all, () {
                    final len = cell.ctl.document.length - 1;
                    cell.ctl.updateSelection(
                      TextSelection(baseOffset: 0, extentOffset: math.max(0, len)),
                      ChangeSource.local,
                    );
                  }),
                  barBtn('Fertig', Icons.check, _cellDone),
                ],
              ),
            ),
          );
    // Ziehgriffe an den Spaltenrändern
    final handles = <Widget>[];
    for (var i = 0; i + 1 < tc.cols; i++) {
      final cr = _geom((offset: cell.offset, col: i, obj: cell.obj, row: cell.row));
      if (cr == null) continue;
      final shift = _colDrag?.idx == i ? _colDrag!.dx : 0.0;
      final hx = _pageLeft + cr.rect.right * k + shift;
      handles.add(
        Positioned(
          left: hx - 9,
          top: py,
          width: 18,
          height: math.max(tc.rect.height * k, 44),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => setState(() => _colDrag = (idx: i, dx: 0)),
            onHorizontalDragUpdate: (d) => setState(() => _colDrag = (idx: i, dx: (_colDrag?.dx ?? 0) + d.delta.dx)),
            onHorizontalDragEnd: (_) {
              final dx = _colDrag?.dx ?? 0;
              setState(() => _colDrag = null);
              if (dx.abs() > 1) _resizeColumn(cell.offset, cell.obj, cell.row, i, dx / k);
            },
            child: Center(
              child: Container(
                width: 5,
                decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          ),
        ),
      );
    }
    final rowH = tc.rect.height * k + (_rowDrag ?? 0);
    final rowW = math.min(70.0, tc.rect.width * k * 0.6);
    final rowHandle = Positioned(
      left: px + (tc.rect.width * k - rowW) / 2,
      top: py + rowH - 16,
      width: rowW,
      height: 32,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => setState(() => _rowDrag = 0),
        onVerticalDragUpdate: (d) => setState(() => _rowDrag = (_rowDrag ?? 0) + d.delta.dy),
        onVerticalDragEnd: (_) {
          final dy = _rowDrag ?? 0;
          setState(() => _rowDrag = null);
          if (dy.abs() > 1) _resizeRow(cell.offset, cell.obj, cell.row, dy / k);
        },
        child: Center(
          child: Container(
            height: 5,
            width: math.min(44.0, rowW),
            decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(3)),
          ),
        ),
      ),
    );
    return [box, bar, rowHandle, ...handles];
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

  bool _fastPending = false;

  /// Beim Ziehen höchstens einmal je Bild neu setzen (Zeiger melden öfter).
  void _scheduleFast() {
    if (_fastPending) return;
    _fastPending = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      if (!_fastPending || !mounted) return;
      _fastPending = false;
      _relayout(fast: true);
      setState(() {});
      _repaint.value++;
    });
  }

  void _flushFast() {
    if (!_fastPending) return;
    _fastPending = false;
    _relayout(fast: true);
    setState(() {});
    _repaint.value++;
  }

  /// Verankert das gewählte freie Bild an dem Absatz, in dem seine Oberkante
  /// liegt (sonst läuft Text davor nicht um das Bild).
  void _reanchor() {
    final o = _selImage;
    final l = _layout;
    final m = _selImageMeta;
    if (o == null || l == null || m == null || !m.isFree) return;
    final id = l.imageAtOffset(o)?.image.id;
    final r = l.reanchorFor(o);
    if (id == null || r == null) return;
    final target = r.offset > o ? r.offset - 1 : r.offset;
    if (m.vrel == 'para') m.y = r.y;
    c.replaceText(o, 1, '', TextSelection.collapsed(offset: o));
    c.replaceText(
      target,
      0,
      Embeddable(docImageEmbed, id),
      TextSelection(baseOffset: target, extentOffset: target + 1),
    );
  }

  void _imagesChanged({bool notify = true, bool fast = false}) {
    if (fast && !notify) {
      _scheduleFast();
      return;
    }
    _fastPending = false;
    _relayout(fast: fast);
    setState(() {});
    _repaint.value++;
    if (notify) widget.onDocChanged?.call();
  }

  Future<void> _shapeProps() async {
    final m = _selImageMeta;
    final shape = m?.shape;
    if (m == null || shape == null) return;
    final changed = await showShapeDialog(context, shape);
    if (changed == null || !mounted) return;
    m.shape = changed;
    _imagesChanged();
  }

  Future<void> _imgProps() async {
    final m = _selImageMeta;
    if (m == null) return;
    if (await showImageProps(context, m)) {
      _imagesChanged();
      _reanchor();
    }
  }

  /// Schneller Wechsel der Platzierung (Menü unter dem Bild).
  void _imgMode(String mode) {
    final m = _selImageMeta;
    if (m == null || m.mode == mode) return;
    if (m.mode == 'inline' && mode != 'inline') {
      final dm = widget.doc.margins;
      final textW = widget.doc.pageW - (dm.left + dm.right) * DocLayout.ptPerCm;
      m.hrel = 'margin';
      m.vrel = 'para';
      m.x = math.max(0, textW - m.wPt); // zunächst rechts am Textrand
      m.y = 0;
    }
    m.mode = mode;
    _imagesChanged();
  }

  Future<void> _imgBackground() async {
    final o = _selImage;
    final m = _selImageMeta;
    if (o == null || m == null) return;
    final id = _layout?.imageAtOffset(o)?.image.id;
    if (await showBackgroundRemoval(context, m)) {
      if (id != null) ImageStore.evict(id);
      _imagesChanged();
    }
  }

  void _imgDelete() {
    final o = _selImage;
    if (o == null) return;
    c.replaceText(o, 1, '', TextSelection.collapsed(offset: o));
  }

  // Zustand eines laufenden Bild-Vorgangs (Skalieren / Drehen / Verschieben)
  DocImage? _opMeta;
  double _opW = 0, _opH = 0, _opX = 0, _opY = 0, _opD0 = 1;
  Offset _opCenter = Offset.zero;
  Offset _opLast = Offset.zero;

  Offset _stackLocal(Offset global) {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  void _opBegin(DocImage m, Offset center, Offset? pointerGlobal) {
    _opMeta = m;
    _opW = m.wPt;
    _opH = m.hPt;
    _opX = m.x;
    _opY = m.y;
    _opCenter = center;
    _opD0 = pointerGlobal == null ? 1 : math.max(8.0, (_stackLocal(pointerGlobal) - center).distance);
    _dragging = true;
    _markGesture();
    setState(() {});
  }

  void _opEnd() {
    final m = _opMeta;
    _opMeta = null;
    _dragging = false;
    _markGesture();
    _flushFast();
    if (m != null && m.isFree) _reanchor();
    widget.onDocChanged?.call();
    setState(() {});
  }

  void _opResize(Offset pointerGlobal) {
    final m = _opMeta;
    if (m == null) return;
    final d = (_stackLocal(pointerGlobal) - _opCenter).distance;
    final w = (_opW * d / _opD0).clamp(m.isTable ? 80.0 : 10.0, widget.doc.pageW * 2).toDouble();
    if (m.isTable) {
      // Höhe ergibt sich aus dem Inhalt; die linke obere Ecke bleibt stehen
      m.wPt = w;
      _imagesChanged(notify: false, fast: m.isFree);
      return;
    }
    m.wPt = w;
    m.hPt = _opH * (w / _opW);
    if (m.isFree) {
      m.x = _opX + (_opW - m.wPt) / 2;
      m.y = _opY + (_opH - m.hPt) / 2;
    }
    _imagesChanged(notify: false, fast: m.isFree);
  }

  /// Zieht an einer Seite: nur Breite ([side].dx) oder nur Höhe ([side].dy) ändert sich.
  void _opStretch(Offset side, Offset pointerGlobal) {
    final m = _opMeta;
    if (m == null || m.isTable) return;
    final k = _sheetW / widget.doc.pageW;
    final local = _rot(_stackLocal(pointerGlobal) - _opCenter, -m.rot);
    // Die gegenüberliegende Seite bleibt stehen.
    final half = (side.dx != 0 ? _opW : _opH) * k / 2;
    final along = side.dx != 0 ? local.dx * side.dx : local.dy * side.dy;
    final size = ((along + half) / k).clamp(10.0, widget.doc.pageW * 2).toDouble();
    if (side.dx != 0) {
      m.wPt = size;
    } else {
      m.hPt = size;
    }
    if (m.isFree) {
      final shift = _rot(Offset(side.dx * (m.wPt - _opW) / 2, side.dy * (m.hPt - _opH) / 2), m.rot);
      m.x = _opX + (_opW - m.wPt) / 2 + shift.dx;
      m.y = _opY + (_opH - m.hPt) / 2 + shift.dy;
    }
    _imagesChanged(notify: false, fast: m.isFree);
  }

  /// Aus „im Text“ wird „Text läuft herum“, ohne dass das Bild springt. [rect] = bisherige Lage auf der Seite.
  void _floatImage(int offset, Rect rect) {
    final m = _selImageMeta;
    final l = _layout;
    if (m == null || l == null || m.isFree) return;
    final part = l.partsByPara[l.paraIndexAt(offset)]?.first;
    m.hrel = 'margin';
    m.vrel = 'para';
    m.x = rect.left - l.left;
    m.y = part == null ? 0 : math.max(0.0, rect.top - part.y);
    m.mode = 'wrap';
    _imagesChanged(notify: false);
  }

  Widget _quickDrag({
    required Widget child,
    HitTestBehavior behavior = HitTestBehavior.opaque,
    GestureDragStartCallback? onStart,
    GestureDragUpdateCallback? onUpdate,
    GestureTapCallback? onDoubleTap,
  }) => RawGestureDetector(
    behavior: behavior,
    gestures: {
      _QuickPan: GestureRecognizerFactoryWithHandlers<_QuickPan>(
        _QuickPan.new,
        (r) => r
          ..dragStartBehavior = DragStartBehavior.down
          ..onStart = onStart
          ..onUpdate = onUpdate
          ..onEnd = ((_) => _opEnd())
          ..onCancel = () {
            if (_opMeta != null) _opEnd();
          },
      ),
      if (onDoubleTap != null)
        DoubleTapGestureRecognizer: GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
          DoubleTapGestureRecognizer.new,
          (r) => r.onDoubleTap = onDoubleTap,
        ),
    },
    child: child,
  );

  void _opRotate(Offset pointerGlobal) {
    final m = _opMeta;
    if (m == null || m.isTable) return;
    final v = _stackLocal(pointerGlobal) - _opCenter;
    var deg = math.atan2(v.dy, v.dx) * 180 / math.pi + 90;
    deg = (deg % 360 + 360) % 360;
    final snap = (deg / 15).round() * 15.0;
    if ((deg - snap).abs() < 4) deg = snap % 360;
    m.rot = deg;
    _imagesChanged(notify: false, fast: m.isFree);
  }

  void _opMove(Offset deltaView) {
    final m = _opMeta;
    if (m == null || !m.isFree) return;
    final k = _sheetW / widget.doc.pageW;
    m.x += deltaView.dx / k;
    m.y += deltaView.dy / k;
    _imagesChanged(notify: false, fast: true);
  }

  Offset _rot(Offset v, double deg) {
    final a = deg * math.pi / 180;
    return Offset(v.dx * math.cos(a) - v.dy * math.sin(a), v.dx * math.sin(a) + v.dy * math.cos(a));
  }

  /// Griffe am gewählten Bild: Ecken (Größe), Drehgriff, Verschieben, Knöpfe.
  List<Widget> _imageHandles() {
    final o = _selImage;
    final l = _layout;
    if (o == null || l == null) return const [];
    final at = l.imageAtOffset(o);
    final meta = at == null ? null : widget.doc.images[at.image.id];
    if (at == null || meta == null) return const [];
    final k = _sheetW / widget.doc.pageW;
    final sy = _scroll.hasClients ? _scroll.offset : 0.0;
    // über den Seitenrand hinaus verschobene Bilder: auf der Seite zeigen, auf der ihre Mitte liegt
    var r = at.image.rect;
    var shownPage = at.page;
    while (r.center.dy >= widget.doc.pageH && shownPage < l.pages.length - 1) {
      r = r.shift(Offset(0, -widget.doc.pageH));
      shownPage++;
    }
    final c = Offset(
      _pageLeft + r.center.dx * k,
      8 + shownPage * _pageExtent + r.center.dy * k - sy,
    );
    final hw = r.width * k / 2, hh = r.height * k / 2;
    final rot = meta.rot;
    final color = Theme.of(context).colorScheme.primary;
    final corners = [
      for (final s in const [Offset(-1, -1), Offset(1, -1), Offset(1, 1), Offset(-1, 1)])
        c + _rot(Offset(s.dx * hw, s.dy * hh), rot),
    ];
    final topMid = c + _rot(Offset(0, -hh), rot);
    final rotPos = c + _rot(Offset(0, -hh - 36), rot);
    var maxY = corners.first.dy;
    for (final p in corners) {
      maxY = math.max(maxY, p.dy);
    }

    Widget dot(Offset p, Widget child, {GestureDragStartCallback? onStart, GestureDragUpdateCallback? onUpdate}) =>
        Positioned(
          left: p.dx - 22,
          top: p.dy - 22,
          width: 44,
          height: 44,
          child: _quickDrag(
            onStart: onStart,
            onUpdate: onUpdate,
            child: Center(child: child),
          ),
        );

    Widget circle({IconData? icon}) => Container(
      width: icon == null ? 16 : 26,
      height: icon == null ? 16 : 26,
      decoration: BoxDecoration(
        color: icon == null ? color : Theme.of(context).colorScheme.surface,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: icon == null ? null : Icon(icon, size: 16, color: color),
    );

    final out = <Widget>[
      // Linie zum Drehgriff
      Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(painter: _LinePainter(topMid, rotPos, color)),
        ),
      ),
      // Körper: verschieben, Doppeltipp = Eigenschaften
      Positioned(
        left: c.dx - hw,
        top: c.dy - hh,
        width: hw * 2,
        height: hh * 2,
        child: Transform.rotate(
          angle: rot * math.pi / 180,
          // Bildschirmposition statt d.delta: im gedrehten Kasten ist delta mitgedreht
          child: _quickDrag(
            behavior: HitTestBehavior.translucent,
            onDoubleTap: meta.shape != null ? _shapeProps : _imgProps,
            onStart: (d) {
              _opBegin(meta, c, null);
              _opLast = d.globalPosition;
              // Ein Bild „im Text“ wird beim Ziehen frei, an seiner jetzigen Stelle.
              if (!meta.isFree) _floatImage(o, r);
            },
            onUpdate: (d) {
              final dl = d.globalPosition - _opLast;
              _opLast = d.globalPosition;
              _opMove(dl);
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
      // Seitenpunkte: nur Breite oder nur Höhe
      if (!meta.isTable)
        for (final s in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)])
          dot(
            c + _rot(Offset(s.dx * hw, s.dy * hh), rot),
            circle(),
            onStart: (d) => _opBegin(meta, c, d.globalPosition),
            onUpdate: (d) => _opStretch(s, d.globalPosition),
          ),
      for (final p in corners)
        dot(
          p,
          circle(),
          onStart: (d) => _opBegin(meta, c, d.globalPosition),
          onUpdate: (d) => _opResize(d.globalPosition),
        ),
      if (!meta.isTable)
        dot(
          rotPos,
          circle(icon: Icons.rotate_right),
          onStart: (d) => _opBegin(meta, c, d.globalPosition),
          onUpdate: (d) => _opRotate(d.globalPosition),
        ),
    ];
    // kleine Knöpfe unter dem Bild
    final bx = (c.dx - 44).clamp(4.0, math.max(4.0, _viewW - 92)).toDouble();
    // Leiste nicht über den Drehgriff legen (steht bei gedrehtem Bild auch unten)
    final handleBox = Rect.fromCenter(center: rotPos, width: 44, height: 44);
    var byRaw = maxY + 10;
    if (Rect.fromLTWH(bx, byRaw, 200, 44).overlaps(handleBox)) byRaw = handleBox.bottom + 6;
    final by = byRaw.clamp(4.0, math.max(4.0, _viewH - 44)).toDouble();
    out.add(
      Positioned(
        left: bx,
        top: by,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(20),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (meta.shape != null)
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: 'Text und Farben (auch: Doppeltipp)',
                  visualDensity: VisualDensity.compact,
                  onPressed: _shapeProps,
                ),
              IconButton(
                icon: const Icon(Icons.tune, size: 20),
                tooltip: meta.shape != null ? 'Größe und Lage' : 'Eigenschaften (auch: Doppeltipp)',
                visualDensity: VisualDensity.compact,
                onPressed: _imgProps,
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.wrap_text, size: 20),
                tooltip: 'Platzierung und Textumfluss',
                padding: EdgeInsets.zero,
                onSelected: _imgMode,
                itemBuilder: (_) => [
                  if (!meta.isTable) const PopupMenuItem(value: 'inline', child: Text('Im Text (wie ein Zeichen)')),
                  const PopupMenuItem(value: 'wrap', child: Text('Text läuft herum')),
                  const PopupMenuItem(value: 'tb', child: Text('Text oberhalb und unterhalb')),
                  const PopupMenuItem(value: 'free', child: Text('Vor dem Text')),
                ],
              ),
              if (!meta.isTable && meta.shape == null)
                IconButton(
                  icon: const Icon(Icons.auto_fix_high, size: 20),
                  tooltip: 'Hintergrund entfernen',
                  visualDensity: VisualDensity.compact,
                  onPressed: _imgBackground,
                ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                tooltip: meta.shape != null ? 'Form löschen' : 'Bild löschen',
                visualDensity: VisualDensity.compact,
                onPressed: _imgDelete,
              ),
            ],
          ),
        ),
      ),
    );
    return out;
  }

  // ------------------------------------------------- Auswahl-Griffe

  double get _pageLeft =>
      (math.max(_viewW, _sheetW + 16) - _sheetW) / 2 - (_hScroll.hasClients ? _hScroll.offset : 0.0);

  /// Position (im Stack) der Unterkante des Cursors an [docOffset].
  Offset? _viewPos(int docOffset) {
    final cr = _layout?.caretRect(docOffset);
    if (cr == null) return null;
    final k = _sheetW / widget.doc.pageW;
    final sy = _scroll.hasClients ? _scroll.offset : 0.0;
    return Offset(_pageLeft + cr.rect.left * k, 8 + cr.page * _pageExtent + cr.rect.bottom * k - sy);
  }

  double _lineH(int docOffset) {
    final cr = _layout?.caretRect(docOffset);
    return cr == null ? 20 : cr.rect.height * (_sheetW / widget.doc.pageW);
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
    final k = _sheetW / widget.doc.pageW;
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
    final w = (_issueAtSelection() != null ? 440.0 : 330.0) + (widget.onToc != null ? 150.0 : 0.0) + (widget.onIndexMark != null ? 90.0 : 0.0) + (widget.onComment != null ? 100.0 : 0.0);
    const h = 44.0;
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
              if (_issueAtSelection() case final issue?) btn('Korrigieren', () => _spellMenu(issue)),
              if (has) btn('Kopieren', _copy),
              if (has)
                btn('Ausschneiden', () {
                  _copy();
                  _deleteSelection();
                }),
              btn('Einfügen', _paste),
              if (widget.onToc != null) btn('Inhaltsverzeichnis', widget.onToc!),
              if (widget.onIndexMark != null) btn('Stichwort', widget.onIndexMark!),
              if (widget.onComment != null) btn('Kommentar', widget.onComment!),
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
        _applyZoom(newZoom);
        widget.zoom?.value = newZoom;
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
    final view = Focus(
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
                physics: _pinching || _fingerInk ? const NeverScrollableScrollPhysics() : null,
                child: SizedBox(
                  width: contentW,
                  height: box.maxHeight,
                  child: ListView.builder(
                    controller: _scroll,
                    physics: _pinching || _fingerInk ? const NeverScrollableScrollPhysics() : null,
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
                        // Griffe auch ohne Tastaturfokus zeigen: Menüs und Dialoge nehmen ihn weg
                        if (_selImage != null && !_pinching) ..._imageHandles(),
                        if (_cell != null && !_pinching) ..._cellOverlay(),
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
    if (!widget.rulers) return view;
    return Column(
      children: [
        SizedBox(
          height: DocRulerPainter.size,
          child: Row(
            children: [
              Container(width: DocRulerPainter.size, color: cs.surfaceContainerHigh),
              Expanded(child: _ruler(Axis.horizontal, cs)),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: DocRulerPainter.size, child: _ruler(Axis.vertical, cs)),
              Expanded(child: view),
            ],
          ),
        ),
      ],
    );
  }

  Widget _ruler(Axis axis, ColorScheme cs) => GestureDetector(
    key: Key(axis == Axis.horizontal ? 'doc-ruler-h' : 'doc-ruler-v'),
    behavior: HitTestBehavior.opaque,
    onTap: widget.onRulerTap,
    child: CustomPaint(
      size: Size.infinite,
      painter: DocRulerPainter(axis: axis, geometry: _rulerGeometry, colors: cs, repaint: Listenable.merge([_repaint, _scroll, _hScroll])),
    ),
  );

  RulerGeometry? _rulerGeometry() {
    final l = _layout;
    if (l == null) return null;
    final w = _sheetW;
    final contentW = math.max(_viewW, w + 16);
    final dx = _hScroll.hasClients ? _hScroll.offset : 0.0, dy = _scroll.hasClients ? _scroll.offset : 0.0;
    final h = _pageH, extent = _pageExtent;
    final doc = widget.doc;
    return (
      left: (contentW - w) / 2 - dx,
      width: w,
      height: h,
      tops: [
        for (var i = 0; i < l.pages.length; i++)
          if (8 + i * extent - dy < _viewH && 8 + i * extent - dy + h > 0) 8 + i * extent - dy,
      ],
      cm: DocLayout.ptPerCm * w / doc.pageW,
      marginLeft: doc.margins.left,
      marginRight: doc.margins.right,
      marginTop: doc.margins.top,
      marginBottom: doc.margins.bottom,
    );
  }

  /// Neue Vergrößerung; die Stelle oben im Bild bleibt stehen.
  void _applyZoom(double zoom) {
    final ratio = zoom / _zoom;
    final off = _scroll.hasClients ? _scroll.offset : 0.0;
    setState(() => _zoom = zoom);
    if (_scroll.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo((off * ratio).clamp(0.0, _scroll.position.maxScrollExtent));
      });
    }
  }

  void _onZoom() {
    final z = widget.zoom!.value;
    if ((z - _zoom).abs() > 0.001) _applyZoom(z);
  }

  Widget _page(DocLayout l, int i, double w) {
    final h = w * widget.doc.pageH / widget.doc.pageW;
    final ink = widget.ink;
    final inking = ink != null && ink.active;
    final sheet = Material(
      elevation: 2,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(w, h),
          painter: _EditPagePainter(this, l, i, Listenable.merge([_repaint, if (ink != null) ink])),
        ),
      ),
    );
    if (inking) {
      final k = widget.doc.pageW / w;
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (ink.accepts(e.kind)) ink.down(i, e.localPosition * k, inverted: e.kind == PointerDeviceKind.invertedStylus);
        },
        onPointerMove: (e) {
          if (ink.accepts(e.kind)) ink.move(i, e.localPosition * k);
        },
        onPointerUp: (e) {
          if (ink.accepts(e.kind)) ink.up();
        },
        onPointerCancel: (e) => ink.cancel(),
        child: sheet,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _tap(i, d.localPosition),
      onLongPressStart: (d) => _longStart(i, d.localPosition),
      onLongPressMoveUpdate: (d) => _longMove(i, d.localPosition),
      onLongPressEnd: (d) => _longEnd(),
      child: sheet,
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
    canvas.scale(size.width / layout.pageW);
    final s = state.c.selection;
    layout.paintPage(
      canvas,
      index,
      selStart: s.isCollapsed ? null : s.start,
      selEnd: s.isCollapsed ? null : s.end,
      caretOffset: s.extentOffset,
      showCaret: s.isCollapsed && state._focus.hasFocus && state._caretOn,
      selImage: state._selImage,
      guides: true,
      spell: state._spellRanges(),
    );
    state.widget.ink?.paintPage(canvas, index);
  }

  @override
  bool shouldRepaint(_EditPagePainter old) => old.layout != layout || old.index != index;
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.a, this.b, this.color);
  final Offset a, b;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(a, b, Paint()..color = color..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.a != a || old.b != b || old.color != color;
}

/// Greift schon nach wenigen Punkten Bewegung, bevor das Blatt zu blättern beginnt.
class _QuickPan extends PanGestureRecognizer {
  final _down = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down[event.pointer] = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    final from = _down[event.pointer];
    if (event is PointerMoveEvent && from != null && (event.position - from).distance > 3) {
      _down.remove(event.pointer);
      resolve(GestureDisposition.accepted);
    }
    super.handleEvent(event);
  }
}
