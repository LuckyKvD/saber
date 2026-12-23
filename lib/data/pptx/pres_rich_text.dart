import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_ops.dart';

/// Absatzeigenschaften einer Zeile im Bearbeitungsfeld.
typedef PresLine = ({int align, String? bullet, int level});

/// Textfeld mit Formatierung je Zeichen: hält zu jedem Zeichen sein Aussehen
/// und zu jeder Zeile Ausrichtung, Aufzählung und Ebene.
class PresRichController extends TextEditingController {
  PresRichController(List<PptxPara> paras) {
    final source = paras.isEmpty ? const [PptxPara([PptxRun('')])] : _lineParas(paras);
    final buffer = StringBuffer();
    var last = source.first.runs.isEmpty ? const PptxRun('') : source.first.runs.first;
    for (var i = 0; i < source.length; i++) {
      final p = source[i];
      if (i > 0) {
        // Das Zeilenende trägt das Aussehen der folgenden Zeile, auch wenn sie leer ist.
        last = p.runs.isEmpty ? last : p.runs.first;
        buffer.write('\n');
        _styles.add(last);
      }
      for (final r in p.runs) {
        buffer.write(r.text);
        for (var c = 0; c < r.text.length; c++) {
          _styles.add(r);
        }
        last = r;
      }
      _lines.add((align: p.align, bullet: p.bullet, level: p.level));
    }
    _base = source.first.runs.isEmpty ? const PptxRun('') : source.first.runs.first;
    super.value = TextEditingValue(text: buffer.toString(), selection: TextSelection.collapsed(offset: buffer.length));
  }

  /// Eingelesene Dateien haben Zeilenumbrüche innerhalb eines Absatzes. Das Feld
  /// führt je Zeile einen Absatz; Folgezeilen bekommen kein Aufzählungszeichen.
  static List<PptxPara> _lineParas(List<PptxPara> paras) {
    final out = <PptxPara>[];
    for (final p in paras) {
      var runs = <PptxRun>[];
      var first = true;
      void flush(PptxRun last) {
        out.add(PptxPara(runs.isEmpty ? [_copy(last, '')] : runs, align: p.align, bullet: first ? p.bullet : null, level: p.level));
        runs = [];
        first = false;
      }

      var last = p.runs.isEmpty ? const PptxRun('') : p.runs.first;
      for (final r in p.runs) {
        final parts = r.text.split(RegExp(r'\r\n|[\r\n\u000b\u2028]'));
        for (var i = 0; i < parts.length; i++) {
          if (i > 0) flush(last);
          if (parts[i].isNotEmpty) runs.add(_copy(r, parts[i]));
          last = r;
        }
      }
      flush(last);
    }
    return out;
  }

  final _styles = <PptxRun>[];
  final _lines = <PresLine>[];
  late PptxRun _base;

  /// Aussehen für das nächste Getippte, wenn nichts markiert ist.
  PptxRun? _pending;

  /// Zählt Änderungen an Text oder Aussehen (nicht an der Markierung).
  var revision = 0;

  /// Vergrößerung der Darstellung gegenüber den Folienmaßen.
  var scale = 1.0;

  @override
  set value(TextEditingValue next) {
    final old = text;
    if (next.text != old) {
      _splice(old, next);
      revision++;
    } else if (next.selection != selection) {
      _pending = null;
    }
    super.value = next;
  }

  static int _count(String s) => '\n'.allMatches(s).length;

  void _splice(String old, TextEditingValue next) {
    final neu = next.text;
    final cursor = next.selection.isValid ? next.selection.end : neu.length;
    var suffix = 0;
    final maxSuffix = neu.length - cursor;
    while (suffix < maxSuffix && suffix < old.length && old[old.length - 1 - suffix] == neu[neu.length - 1 - suffix]) {
      suffix++;
    }
    var prefix = 0;
    while (prefix < old.length - suffix && prefix < neu.length - suffix && old[prefix] == neu[prefix]) {
      prefix++;
    }
    final removed = old.substring(prefix, old.length - suffix);
    final inserted = neu.substring(prefix, neu.length - suffix);
    final line = _count(old.substring(0, prefix));
    final style = _pending ?? _styleAt(prefix);
    _styles.replaceRange(prefix, old.length - suffix, List.filled(inserted.length, style));
    final gone = _count(removed);
    if (gone > 0) _lines.removeRange(line + 1, line + 1 + gone);
    final added = _count(inserted);
    if (added > 0) _lines.insertAll(line + 1, List.filled(added, _lines[line]));
  }

  PptxRun _styleAt(int offset) {
    if (offset > 0 && offset <= _styles.length) return _styles[offset - 1];
    return offset < _styles.length ? _styles[offset] : _base;
  }

  /// Aussehen an der Markierung, für den Zustand der Knöpfe.
  PptxRun get current {
    final s = selection;
    if (_pending != null) return _pending!;
    if (!s.isValid) return _base;
    if (!s.isCollapsed && s.start < _styles.length) return _styles[s.start];
    return _styleAt(s.start);
  }

  /// Ändert die markierten Zeichen, ohne Markierung das nächste Getippte,
  /// mit [allIfCollapsed] stattdessen das ganze Feld.
  void applyStyle(PptxRun Function(PptxRun) change, {bool allIfCollapsed = false}) {
    final s = selection;
    if (allIfCollapsed && (!s.isValid || s.isCollapsed)) {
      _pending = change(current);
      _base = change(_base);
      for (var i = 0; i < _styles.length; i++) {
        _styles[i] = change(_styles[i]);
      }
      revision++;
    } else if (s.isValid && !s.isCollapsed) {
      for (var i = s.start; i < s.end && i < _styles.length; i++) {
        _styles[i] = change(_styles[i]);
      }
      revision++;
    } else {
      _pending = change(current);
      // Ein leeres Feld merkt sich das Aussehen sofort.
      if (text.isEmpty) {
        _base = _pending!;
        revision++;
      }
    }
    notifyListeners();
  }

  int get _firstLine => selection.isValid ? _count(text.substring(0, selection.start)) : 0;
  int get _lastLine => selection.isValid ? _count(text.substring(0, selection.end)) : 0;

  PresLine get currentLine => _lines[_firstLine];

  /// Ändert die von der Markierung berührten Absätze.
  void changeLines(List<PptxPara> Function(List<PptxPara>) change) {
    final a = _firstLine, b = _lastLine;
    final all = toParas();
    final changed = change(all.sublist(a, b + 1));
    final result = PresOps.renumber([...all.sublist(0, a), ...changed, ...all.sublist(b + 1)]);
    for (var i = 0; i < _lines.length; i++) {
      _lines[i] = (align: result[i].align, bullet: result[i].bullet, level: result[i].level);
    }
    revision++;
    notifyListeners();
  }

  /// Ein- oder ausrücken; eine Nummer zählt auf der neuen Ebene neu.
  void indent(int delta) => changeLines(
    (paras) => [
      for (final p in paras)
        PptxPara(
          p.runs,
          align: p.align,
          bullet: PresOps.isNumbered(p) ? '1.' : p.bullet,
          level: (p.level + delta).clamp(0, 8),
        ),
    ],
  );

  static bool _same(PptxRun a, PptxRun b) =>
      a.bold == b.bold && a.italic == b.italic && a.underline == b.underline && a.size == b.size && a.color == b.color && a.font == b.font;

  static PptxRun _copy(PptxRun style, String text) =>
      PptxRun(text, bold: style.bold, italic: style.italic, underline: style.underline, size: style.size, color: style.color, font: style.font);

  List<PptxPara> toParas() {
    final out = <PptxPara>[];
    var start = 0;
    final lines = text.split('\n');
    for (var n = 0; n < lines.length; n++) {
      final line = lines[n];
      final runs = <PptxRun>[];
      var from = 0;
      for (var i = 1; i <= line.length; i++) {
        if (i == line.length || !_same(_styles[start + i], _styles[start + from])) {
          runs.add(_copy(_styles[start + from], line.substring(from, i)));
          from = i;
        }
      }
      if (runs.isEmpty) runs.add(_copy(start > 0 ? _styles[start - 1] : _base, ''));
      final p = _lines[n];
      out.add(PptxPara(runs, align: p.align, bullet: p.bullet, level: p.level));
      start += line.length + 1;
    }
    return PresOps.renumber(out);
  }

  TextStyle styleOf(PptxRun r) => TextStyle(
    color: Color(r.color),
    fontFamily: r.font,
    fontSize: r.size * scale,
    fontWeight: r.bold ? FontWeight.bold : FontWeight.normal,
    fontStyle: r.italic ? FontStyle.italic : FontStyle.normal,
    decoration: r.underline ? TextDecoration.underline : TextDecoration.none,
    height: 1.2,
  );

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final t = text;
    final children = <TextSpan>[];
    var from = 0;
    for (var i = 1; i <= t.length; i++) {
      if (i == t.length || !_same(_styles[i], _styles[from])) {
        children.add(TextSpan(text: t.substring(from, i), style: styleOf(_styles[from])));
        from = i;
      }
    }
    return TextSpan(style: style, children: children);
  }
}
