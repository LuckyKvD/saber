/// Änderungsverfolgung in Dokumenten.
///
/// Eingefügter Text trägt das Merkmal [docInsAttr], gelöschter Text bleibt stehen und trägt
/// [docDelAttr]. Der Wert ist jeweils `Autor\u001FZeit` (siehe [docChange]).
library;

import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:saber/data/documents.dart';

const docInsAttr = 'fins';
const docDelAttr = 'fdel';

/// Name für Änderungen, die in Feder selbst aufgezeichnet werden.
const docOwnAuthor = 'Feder';

({String author, String date}) docChange(String value) {
  final i = value.indexOf('\u001F');
  return i < 0 ? (author: value, date: '') : (author: value.substring(0, i), date: value.substring(i + 1));
}

String docChangeValue(String author, DateTime at) =>
    '$author\u001F${at.toUtc().toIso8601String().substring(0, 19)}Z';

bool _isOwn(Object? value) => value is String && docChange(value).author == docOwnAuthor;

/// Ein zusammenhängendes Stück mit denselben Merkmalen; Zeilenumbrüche stehen immer einzeln,
/// weil Quill Zeilen- und Zeichenmerkmale nicht in einem Schritt annimmt.
class _Seg {
  _Seg(this.at, this.data, this.attrs);
  final int at;
  final Object data;
  final Map<String, dynamic>? attrs;
  int get len => data is String ? (data as String).length : 1;
}

List<_Seg> _segments(Delta delta) {
  final out = <_Seg>[];
  var at = 0;
  for (final op in delta.toList()) {
    final data = op.data;
    if (data is String) {
      var from = 0;
      while (from < data.length) {
        final nl = data.indexOf('\n', from);
        final to = nl < 0 ? data.length : (nl == from ? from + 1 : nl);
        out.add(_Seg(at, data.substring(from, to), op.attributes));
        at += to - from;
        from = to;
      }
    } else {
      out.add(_Seg(at, data!, op.attributes));
      at += 1;
    }
  }
  return out;
}

/// Teil [from, to) eines Dokuments als Stücke, Positionen wie im Dokument.
List<_Seg> _range(Delta doc, int from, int to) => [
  for (final s in _segments(doc))
    if (s.at + s.len > from && s.at < to)
      _Seg(
        s.at < from ? from : s.at,
        s.data is String
            ? (s.data as String).substring(
                s.at < from ? from - s.at : 0,
                s.at + s.len > to ? to - s.at : s.len,
              )
            : s.data,
        s.attrs,
      ),
];

/// Was nach einer Eingabe noch zu tun ist: [len] Zeichen ab [index] wurden durch [insLen] neue
/// ersetzt. Liefert die Nacharbeit am Dokument (kann leer sein).
///
/// [mark] ist der Wert für neue Änderungen, `null` = nicht aufzeichnen; dann wird nur
/// verhindert, dass neuer Text die Markierung seines Nachbarn erbt.
Delta trackedFixup({
  required Delta before,
  required Delta after,
  required int index,
  required int len,
  required int insLen,
  required String? mark,
}) {
  final fix = Delta();
  var pos = 0;
  void retainTo(int at) {
    if (at > pos) fix.retain(at - pos);
    pos = at;
  }

  if (insLen > 0) {
    for (final s in _range(after, index, index + insLen)) {
      final a = s.attrs;
      final wantIns = mark;
      final changes = <String, dynamic>{
        if (a?[docInsAttr] != wantIns) docInsAttr: wantIns,
        if (a?[docDelAttr] != null) docDelAttr: null,
      };
      if (changes.isEmpty) continue;
      retainTo(s.at);
      fix.retain(s.len, changes);
      pos += s.len;
    }
  }
  if (mark != null && len > 0) {
    retainTo(index + insLen);
    for (final s in _range(before, index, index + len)) {
      final a = s.attrs;
      // Selbst Eingefügtes verschwindet beim Löschen wirklich.
      if (_isOwn(a?[docInsAttr])) continue;
      // Kommentare und Stichwortmarken sind kein Inhalt; sie verschwinden wie gewohnt.
      final d = s.data;
      if (d is Map && (d.containsKey(docCommentEmbed) || d.containsKey(docIndexEmbed))) continue;
      fix.insert(s.data, {...?a, docDelAttr: a?[docDelAttr] ?? mark});
    }
  }
  // Reines Weiterrücken ist keine Nacharbeit (Quill nimmt eine leere Änderung nicht an).
  fix.trim();
  return fix;
}

/// Das Ergebnis einer zusammengesetzten Änderung [change] an [before] (z. B. eine
/// Überarbeitung durch die KI) mit Kennzeichnung [mark].
Delta trackedResult(Delta before, Delta change, String mark) {
  final out = Delta();
  var pos = 0;
  for (final op in change.toList()) {
    final n = op.length!;
    if (op.isInsert) {
      out.insert(op.data, {...?op.attributes, docInsAttr: mark}..remove(docDelAttr));
      continue;
    }
    final part = before.slice(pos, pos + n);
    pos += n;
    if (op.isRetain) {
      final changed = op.attributes == null ? part : part.compose(Delta()..retain(n, op.attributes));
      for (final o in changed.toList()) {
        out.push(o);
      }
      continue;
    }
    for (final o in part.toList()) {
      final a = o.attributes;
      if (_isOwn(a?[docInsAttr])) continue;
      out.insert(o.data, {...?a, docDelAttr: a?[docDelAttr] ?? mark});
    }
  }
  for (final o in before.slice(pos).toList()) {
    out.push(o);
  }
  return out;
}

/// Eine einzelne Änderung: ein zusammenhängender Bereich gleicher Art vom selben Autor.
class DocRevision {
  DocRevision(this.start, this.length, this.deleted, this.value, this.text, {this.inCells = false});

  /// Änderungen innerhalb einer Tabellenzeile; sie werden je Zeile angenommen oder abgelehnt.
  final bool inCells;
  final int start;
  int length;
  final bool deleted;
  final String value;
  String text;
  String get author => docChange(value).author;
}

List<DocRevision> docRevisions(Delta doc) {
  final out = <DocRevision>[];
  for (final s in _segments(doc)) {
    final row = _rowOf(s.data);
    if (row != null) {
      final inner = [for (final c in row.cells) ...docRevisions(Delta.fromJson(c))];
      if (inner.isNotEmpty) {
        out.add(
          DocRevision(s.at, 1, false, inner.first.value, inner.map((r) => '${r.deleted ? '−' : '+'}${r.text}').join(' '), inCells: true),
        );
      }
    }
    for (final deleted in [false, true]) {
      final v = s.attrs?[deleted ? docDelAttr : docInsAttr];
      if (v is! String) continue;
      final text = s.data is String ? s.data as String : '▢';
      final last = out.isEmpty ? null : out.last;
      if (last != null &&
          !last.inCells &&
          last.deleted == deleted &&
          last.start + last.length == s.at &&
          last.author == docChange(v).author) {
        last.length += s.len;
        last.text += text;
      } else {
        out.add(DocRevision(s.at, s.len, deleted, v, text));
      }
    }
  }
  return out;
}

/// Änderungen annehmen oder ablehnen: alle, oder nur jene im Bereich von [only].
/// Liefert die Nacharbeit am Dokument (kann leer sein).
Delta resolveChanges(Delta doc, {required bool accept, DocRevision? only}) {
  final cellsOnly = only != null && only.inCells;
  final fix = Delta();
  var pos = 0;
  final segs = only == null ? _segments(doc) : _range(doc, only.start, only.start + only.length);
  // Zeichen zählen: `Delta.length` wäre die Zahl der Blöcke.
  final total = doc.toList().fold(0, (n, op) => n + op.length!);
  for (final s in segs) {
    final a = s.attrs;
    final ins = !cellsOnly && a?[docInsAttr] != null && (only == null || !only.deleted);
    final del = !cellsOnly && a?[docDelAttr] != null && (only == null || only.deleted);
    final row = only == null || only.inCells ? _resolvedRow(s.data, accept) : null;
    if (!ins && !del && row == null) continue;
    if (s.at > pos) fix.retain(s.at - pos);
    pos = s.at + s.len;
    final remove = accept ? del : ins;
    // Der letzte Zeilenumbruch eines Dokuments lässt sich nicht löschen.
    if (remove && (ins || del) && pos < total) {
      fix.delete(s.len);
    } else if (row != null) {
      fix
        ..insert({docRowEmbed: row}, {...?a}..removeWhere((k, _) => (ins && k == docInsAttr) || (del && k == docDelAttr)))
        ..delete(1);
    } else {
      fix.retain(s.len, {if (ins) docInsAttr: null, if (del) docDelAttr: null});
    }
  }
  fix.trim();
  return fix;
}

DocTableRow? _rowOf(Object data) {
  final v = data is Map ? data[docRowEmbed] : null;
  return v is String ? DocTableRow.parse(v) : null;
}

/// Die Zeile mit angenommenen bzw. abgelehnten Zelländerungen; `null`, wenn es keine gibt.
String? _resolvedRow(Object data, bool accept) {
  final row = _rowOf(data);
  if (row == null) return null;
  var changed = false;
  final cells = <List<dynamic>>[];
  for (final c in row.cells) {
    final delta = Delta.fromJson(c);
    final fix = c.isEmpty ? Delta() : resolveChanges(delta, accept: accept);
    if (fix.isEmpty) {
      cells.add(c);
    } else {
      changed = true;
      cells.add(delta.compose(fix).toJson());
    }
  }
  return changed ? row.copyWith(cells: cells).encode() : null;
}

/// Editor-Steuerung, die Eingaben aufzeichnet, solange [recording] wahr ist.
class TrackingController extends QuillController {
  TrackingController({required super.document, required super.selection, required this.recording});

  final bool Function() recording;

  String? get _mark => recording() ? docChangeValue(docOwnAuthor, DateTime.now()) : null;

  @override
  void replaceText(
    int index,
    int len,
    Object? data,
    TextSelection? textSelection, {
    bool ignoreFocus = false,
    bool shouldNotifyListeners = true,
  }) {
    final before = document.toDelta();
    final length = document.length;
    final old = len == 1 && data is Embeddable ? _range(before, index, index + 1).firstOrNull : null;
    final forward = data == '' && len > 0 && selection.isCollapsed && selection.start == index;
    super.replaceText(
      index,
      len,
      data,
      textSelection,
      ignoreFocus: ignoreFocus,
      shouldNotifyListeners: false,
    );
    final oldData = old?.data;
    final Delta fix;
    if (data is Embeddable && oldData is Map && oldData.containsKey(data.type)) {
      // Dieselbe Einbettung wird nur neu geschrieben (Tabellenzeile, Bild): keine Änderung.
      final keep = <String, dynamic>{
        for (final k in [docInsAttr, docDelAttr])
          if (old!.attrs?[k] != null) k: old.attrs![k],
      };
      fix = keep.isEmpty ? Delta() : (Delta()..retain(index)..retain(1, keep));
    } else {
      final mark = _mark;
      fix = trackedFixup(
        before: before,
        after: document.toDelta(),
        index: index,
        len: len,
        insLen: document.length - length + len,
        mark: mark,
      );
    }
    if (fix.isNotEmpty) document.compose(fix, ChangeSource.local);
    // Vorwärtslöschen: hinter das stehen gebliebene Gelöschte rücken.
    if (forward && fix.toList().any((op) => op.isInsert)) {
      updateSelection(TextSelection.collapsed(offset: index + len), ChangeSource.local);
    }
    if (shouldNotifyListeners) notifyListeners();
  }

  /// [change] anwenden und, falls aufgezeichnet wird, als Änderung kennzeichnen.
  void composeTracked(Delta change, TextSelection textSelection) {
    final mark = _mark;
    final before = document.toDelta();
    compose(change, textSelection, ChangeSource.local);
    if (mark == null) return;
    final fix = document.toDelta().diff(trackedResult(before, change, mark));
    if (fix.isNotEmpty) document.compose(fix, ChangeSource.local);
    notifyListeners();
  }
}
