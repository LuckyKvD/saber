/// Formatvorlagen für Absätze.
///
/// Eine Vorlage wird beim Zuweisen als sichtbare Formatierung in den Absatz geschrieben; der
/// Absatz merkt sich zusätzlich ihre Kennung ([docStyleAttr]). Beim Ändern der Vorlage folgen
/// alle Absätze, von Hand abweichend Formatiertes bleibt stehen.
library;

import 'package:flutter_quill/quill_delta.dart';

const docStyleAttr = 'fsty';

/// Zeichenmerkmale, die eine Vorlage bestimmt.
const docStyleTextKeys = ['bold', 'italic', 'underline', 'strike', 'size', 'font', 'color', 'background'];

/// Absatzmerkmale, die eine Vorlage bestimmt.
const docStyleBlockKeys = ['align', 'line-height', 'header'];

class DocStyle {
  DocStyle(this.name, {Map<String, dynamic>? text, Map<String, dynamic>? block})
    : text = text ?? <String, dynamic>{},
      block = block ?? <String, dynamic>{};

  String name;

  /// Quill-Merkmale wie im Delta (`bold`, `size`, …).
  Map<String, dynamic> text;
  Map<String, dynamic> block;

  Map<String, dynamic> toJson() => {'n': name, if (text.isNotEmpty) 't': text, if (block.isNotEmpty) 'b': block};

  static DocStyle fromJson(Object? json) {
    final m = json is Map ? json : const {};
    Map<String, dynamic> map(Object? o) => o is Map ? o.cast<String, dynamic>() : <String, dynamic>{};
    return DocStyle('${m['n'] ?? ''}', text: {...map(m['t'])}, block: {...map(m['b'])});
  }

  /// Vorlage aus den Merkmalen eines Absatzes ([text] erstes Zeichen, [block] Zeilenende).
  static DocStyle from(String name, Map<String, dynamic> text, Map<String, dynamic> block) => DocStyle(
    name,
    text: {
      for (final k in docStyleTextKeys)
        if (text[k] != null) k: text[k],
    },
    block: {
      for (final k in docStyleBlockKeys)
        if (block[k] != null) k: block[k],
    },
  );
}

/// Neue, noch freie Kennung zu [name].
String newStyleId(Iterable<String> used, String name) {
  var base = name.replaceAll(RegExp('[^A-Za-z0-9]'), '');
  if (base.isEmpty) base = 'Vorlage';
  var id = base;
  for (var i = 2; used.contains(id); i++) {
    id = '$base$i';
  }
  return id;
}

/// Die Zeilenende-Positionen aller Absätze, die [start]…[end] berühren.
Set<int> paragraphEnds(Delta doc, int start, int end) {
  final out = <int>{};
  var at = 0, lineStart = 0;
  for (final op in doc.toList()) {
    final data = op.data;
    if (data is! String) {
      at += 1;
      continue;
    }
    for (var i = 0; i < data.length; i++, at++) {
      if (data[i] != '\n') continue;
      if (at >= start && lineStart <= (end > start ? end - 1 : start)) out.add(at);
      lineStart = at + 1;
    }
  }
  return out;
}

/// Änderung, die den Absätzen [ends] (Positionen ihrer Zeilenenden) die Vorlage [id] gibt.
///
/// Beim Zuweisen kommt dazu, was die Vorlage nennt; Eigenes (etwa ein kursives Wort) bleibt,
/// nur das aus der bisherigen Vorlage ([known]) Stammende weicht. Mit [old] (Vorlage geändert)
/// werden nur Merkmale ersetzt, die noch der alten Fassung entsprechen. Ohne [style] wird nur
/// die Zuordnung entfernt.
Delta styleChange(Delta doc, Set<int> ends, String id, DocStyle? style, {DocStyle? old, Map<String, DocStyle> known = const {}}) {
  final fix = Delta();
  var at = 0, done = 0;
  var line = <(int, int, Map<String, dynamic>)>[];

  void retain(int pos, int len, Map<String, dynamic> attrs) {
    if (attrs.isEmpty) return;
    if (pos > done) fix.retain(pos - done);
    fix.retain(len, attrs);
    done = pos + len;
  }

  Map<String, dynamic> changes(
    Map<String, dynamic> now,
    List<String> keys,
    Map<String, dynamic> next,
    Map<String, dynamic>? before,
    Map<String, dynamic>? previous,
  ) => {
    for (final k in keys)
      if (now[k] != next[k] &&
          (before != null ? now[k] == before[k] : next[k] != null || k == 'header' || (previous != null && now[k] == previous[k])))
        k: next[k],
  };

  for (final op in doc.toList()) {
    final data = op.data;
    final attrs = op.attributes ?? const <String, dynamic>{};
    if (data is! String) {
      at += 1;
      continue;
    }
    var from = 0;
    while (from < data.length) {
      final nl = data.indexOf('\n', from);
      if (nl != from) {
        final to = nl < 0 ? data.length : nl;
        line.add((at, to - from, attrs));
        at += to - from;
        from = to;
        continue;
      }
      if (ends.contains(at)) {
        if (style == null) {
          if (attrs[docStyleAttr] != null) retain(at, 1, {docStyleAttr: null});
        } else {
          final previous = known[attrs[docStyleAttr]];
          for (final (pos, len, a) in line) {
            retain(pos, len, changes(a, docStyleTextKeys, style.text, old?.text, previous?.text));
          }
          retain(at, 1, {docStyleAttr: id, ...changes(attrs, docStyleBlockKeys, style.block, old?.block, previous?.block)});
        }
      }
      line = [];
      at += 1;
      from += 1;
    }
  }
  return fix;
}

/// Absätze, denen die Vorlage [id] zugeordnet ist.
Set<int> styledEnds(Delta doc, String id) {
  final out = <int>{};
  var at = 0;
  for (final op in doc.toList()) {
    final data = op.data;
    if (data is! String) {
      at += 1;
      continue;
    }
    for (var i = 0; i < data.length; i++, at++) {
      if (data[i] == '\n' && op.attributes?[docStyleAttr] == id) out.add(at);
    }
  }
  return out;
}
