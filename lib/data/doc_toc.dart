import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';

/// Ein Eintrag des Inhaltsverzeichnisses.
class TocEntry {
  const TocEntry(this.level, this.title, this.page);
  final int level; // 1–3
  final String title;
  final int page; // ab 1
}

/// Inhaltsverzeichnis aus den Überschriften.
///
/// Das Verzeichnis besteht aus einer Überschriftszeile mit der Marke [docTocEmbed]
/// (Wert = Zahl der Eintragszeilen) und den Eintragszeilen darunter. Eine Zeile sieht
/// so aus: `Titel ........ 12`, mit Punkten bis zum rechten Rand. Beim Aktualisieren
/// werden die Zeilen neu aus den Überschriften und den echten Seitenzahlen gebaut.
abstract class DocToc {
  static const title = 'Inhaltsverzeichnis';

  // ---------------------------------------------------------------- Zeilen

  /// Zerlegt ein Delta in Zeilen. Jede Zeile endet mit ihrem `\n`-Op (mit den Blockattributen).
  static List<List<Map<String, dynamic>>> lines(List<dynamic> delta) {
    final out = <List<Map<String, dynamic>>>[];
    var cur = <Map<String, dynamic>>[];
    for (final op in delta) {
      if (op is! Map) continue;
      final ins = op['insert'];
      final attrs = (op['attributes'] as Map?)?.cast<String, dynamic>();
      if (ins is String) {
        final parts = ins.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (parts[i].isNotEmpty) cur.add({'insert': parts[i], if (attrs != null && attrs.isNotEmpty) 'attributes': attrs});
          if (i < parts.length - 1) {
            cur.add({'insert': '\n', if (attrs != null && attrs.isNotEmpty) 'attributes': attrs});
            out.add(cur);
            cur = <Map<String, dynamic>>[];
          }
        }
      } else if (ins is Map) {
        cur.add({'insert': Map<String, dynamic>.from(ins), if (attrs != null && attrs.isNotEmpty) 'attributes': attrs});
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  static List<dynamic> flatten(List<List<Map<String, dynamic>>> ls) => [for (final l in ls) ...l];

  static String _text(List<Map<String, dynamic>> line) => [
    for (final o in line)
      if (o['insert'] is String && o['insert'] != '\n') o['insert'] as String,
  ].join();

  static int? _tocCount(List<Map<String, dynamic>> line) {
    if (line.isEmpty) return null;
    final i = line.first['insert'];
    if (i is Map && i[docTocEmbed] != null) return int.tryParse('${i[docTocEmbed]}') ?? 0;
    return null;
  }

  /// Zeilennummer des Absatzes, in dem die Schreibmarke bei [offset] steht.
  static int lineAt(List<dynamic> delta, int offset) {
    var pos = 0;
    final ls = lines(delta);
    for (var i = 0; i < ls.length; i++) {
      var len = 0;
      for (final o in ls[i]) {
        final ins = o['insert'];
        len += ins is String ? ins.length : 1;
      }
      if (offset < pos + len) return i;
      pos += len;
    }
    return math.max(0, ls.length - 1);
  }

  /// Gibt es schon ein Inhaltsverzeichnis?
  static bool exists(List<dynamic> delta) => lines(delta).any((l) => _tocCount(l) != null);

  // ---------------------------------------------------------- Überschriften

  /// (Zeilennummer, Ebene, Text) aller Überschriften außerhalb des Verzeichnisses.
  static List<(int, int, String)> headings(List<List<Map<String, dynamic>>> ls) {
    final out = <(int, int, String)>[];
    var skip = 0;
    for (var i = 0; i < ls.length; i++) {
      final n = _tocCount(ls[i]);
      if (n != null) {
        skip = n;
        continue;
      }
      if (skip > 0) {
        skip--;
        continue;
      }
      final h = ls[i].isEmpty ? null : ls[i].last['attributes']?['header'];
      if (h is int && h >= 1 && h <= 3) {
        final t = _text(ls[i]).trim();
        if (t.isNotEmpty) out.add((i, h, t));
      }
    }
    return out;
  }

  // ------------------------------------------------------------ Eintragstext

  static const _style = TextStyle(fontFamily: DocDefaults.defaultFont, fontSize: DocDefaults.fontSize);

  static double _width(String s) {
    final tp = TextPainter(text: TextSpan(text: s, style: _style), textDirection: TextDirection.ltr)..layout();
    return tp.width;
  }

  /// Eine Verzeichniszeile: Titel, Punkte, Seitenzahl, bündig am rechten Rand.
  /// Ist der Titel länger als eine Zeile, wird er auf mehrere Zeilen umbrochen
  /// (wie im Layout); Punkte und Seitenzahl stehen dann am Ende der letzten Zeile.
  static String entryText(String title, int page, int level, double contentWidth) =>
      entryTextS(title, '$page', level, contentWidth);

  /// Wie [entryText], aber mit beliebigem Text rechts (z. B. „3, 7, 12“ im Stichwortverzeichnis).
  static String entryTextS(String title, String num, int level, double contentWidth) {
    final avail = contentWidth - (level - 1) * DocDefaults.indentCm * DocLayout.ptPerCm - 2;
    final numW = _width(num);
    final dotW = _width('.');
    final spaceW = _width(' ');
    final t = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Letzte Zeile des Titels aus dem echten Textumbruch (auch an Bindestrichen, wie im Layout).
    final tp = TextPainter(text: TextSpan(text: t, style: _style), textDirection: TextDirection.ltr)..layout(maxWidth: avail);
    final metrics = tp.computeLineMetrics();
    final lineW = metrics.isEmpty ? _width(t) : metrics.last.width;
    final room = avail - lineW - numW - 2 * spaceW;
    var dots = (room / dotW).floor();
    if (dots < 3) {
      // Passt nicht mehr in die letzte Zeile: Punkte und Zahl bekommen eine eigene Zeile.
      dots = math.max(3, ((avail - numW - 2 * spaceW) / dotW).floor());
    }
    final titleLines = metrics.isEmpty ? 1 : metrics.length;
    // Gemessen am echten Umbruch: Zeilenzahl und Breite der letzten Zeile des fertigen Eintrags.
    ({int lines, double last}) measure(String text) {
      final p = TextPainter(text: TextSpan(text: text, style: _style), textDirection: TextDirection.ltr)..layout(maxWidth: avail);
      final m = p.computeLineMetrics();
      return (lines: m.length, last: m.isEmpty ? 0.0 : m.last.width);
    }

    String build(int d, int hairs) => '$t ${'.' * d}${'\u200A' * hairs} $num';
    var text = build(dots, 0);
    var mm = measure(text);
    // Zu breit (Umbruch oder über den Rand): Punkte zurücknehmen, solange sich das Layout ändert.
    while ((mm.lines > titleLines + (room / dotW < 3 ? 1 : 0) || mm.last > avail) && dots > 3) {
      dots--;
      text = build(dots, 0);
      mm = measure(text);
    }
    // Rest unter einer Punktbreite mit Haarleerzeichen auffüllen: Seitenzahlen enden bündig.
    final hairW = _width('\u200A');
    if (hairW > 0.3 && hairW < 3) {
      var hairs = ((avail - mm.last) / hairW).floor().clamp(0, 14);
      while (hairs > 0) {
        final cand = build(dots, hairs);
        final c = measure(cand);
        if (c.lines <= mm.lines && c.last <= avail) {
          text = cand;
          break;
        }
        hairs--;
      }
    }
    return text;
  }

  static final _entryRe = RegExp(r'^(.*?)\s*\.{3,}[\s\u200A]*(\d+)$');

  /// Zerlegt eine Verzeichniszeile (für den Word-Export). `null`, wenn sie nicht passt.
  static (String, int)? parseEntry(String text) {
    final m = _entryRe.firstMatch(text);
    if (m == null) return null;
    return (m.group(1)!, int.parse(m.group(2)!));
  }

  // -------------------------------------------------------------- Aufbau

  static List<List<Map<String, dynamic>>> _block(List<TocEntry> entries, double contentWidth, String heading) {
    final out = <List<Map<String, dynamic>>>[
      [
        {'insert': {docTocEmbed: '${entries.length}'}},
        {'insert': heading, 'attributes': {'bold': true, 'size': '16'}},
        {'insert': '\n'},
      ],
    ];
    for (final e in entries) {
      out.add([
        {'insert': entryText(e.title, e.page, e.level, contentWidth)},
        {'insert': '\n', if (e.level > 1) 'attributes': {'indent': e.level - 1}},
      ]);
    }
    return out;
  }

  /// Seite (ab 1) je Zeile des Dokuments.
  static Map<int, int> pagesOfLines(FederDoc doc) {
    final l = DocLayout.build(doc);
    final out = <int, int>{};
    for (var pg = 0; pg < l.pages.length; pg++) {
      for (final part in l.pages[pg].parts) {
        out.putIfAbsent(part.para, () => pg + 1);
      }
    }
    return out;
  }

  /// Baut das Verzeichnis neu (oder fügt es in Zeile [insertAtLine] ein, wenn es noch keines gibt)
  /// und gibt das neue Delta zurück. Die Seitenzahlen kommen aus dem echten Seitenlayout; weil das
  /// Verzeichnis selbst Platz braucht, wird bis zu viermal nachgerechnet.
  static List<dynamic> rebuild(FederDoc doc, {int insertAtLine = 0}) {
    final ls = lines(doc.delta);
    var at = ls.indexWhere((l) => _tocCount(l) != null);
    var heading = title;
    var removeCount = 0;
    if (at >= 0) {
      final old = ls[at];
      final t = _text(old).trim();
      if (t.isNotEmpty) heading = t;
      removeCount = 1 + (_tocCount(old) ?? 0);
      removeCount = math.min(removeCount, ls.length - at);
    } else {
      at = insertAtLine.clamp(0, ls.length);
    }
    final rest = [...ls]..removeRange(at, at + removeCount);
    final contentW = DocLayout.pageW - (doc.margins.left + doc.margins.right) * DocLayout.ptPerCm;
    final heads = headings(ls);
    // Zeilennummern der Überschriften im Dokument OHNE altes Verzeichnis
    final restHeads = headings(rest);
    var pages = {for (final h in restHeads) h.$1: 1};
    List<List<Map<String, dynamic>>> result = rest;
    for (var round = 0; round < 4; round++) {
      final entries = [
        for (final h in restHeads) TocEntry(h.$2, h.$3, pages[h.$1] ?? 1),
      ];
      final block = _block(entries, contentW, heading);
      result = [...rest]..insertAll(at, block);
      final probe = doc.withDelta(flatten(result));
      final pl = pagesOfLines(probe);
      final next = <int, int>{
        for (final h in restHeads) h.$1: pl[h.$1 >= at ? h.$1 + block.length : h.$1] ?? 1,
      };
      if (_same(next, pages)) break;
      pages = next;
    }
    if (heads.isEmpty && restHeads.isEmpty) {
      // keine Überschriften: leeres Verzeichnis mit Hinweis
      final block = _block(const [], contentW, heading);
      result = [...rest]..insertAll(at, block);
    }
    return flatten(result);
  }

  static bool _same(Map<int, int> a, Map<int, int> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }
}


/// Stichwortverzeichnis: alphabetische Liste der markierten Stichwörter mit Seitenzahlen.
///
/// Stichwörter sind unsichtbare Marken ([docIndexEmbed], Wert = Stichwort) im Text. Das Verzeichnis
/// besteht aus einer Überschriftszeile mit [docIndexListEmbed] (Wert = Zahl der Eintragszeilen)
/// und den Zeilen `Stichwort ..... 3, 7`. Aktualisieren baut sie aus den Marken und den echten
/// Seitenzahlen neu.
abstract class DocIndex {
  static const title = 'Stichwortverzeichnis';

  static int? _count(List<Map<String, dynamic>> line) {
    if (line.isEmpty) return null;
    final i = line.first['insert'];
    if (i is Map && i[docIndexListEmbed] != null) return int.tryParse('${i[docIndexListEmbed]}') ?? 0;
    return null;
  }

  static bool exists(List<dynamic> delta) => DocToc.lines(delta).any((l) => _count(l) != null);

  /// Zeilennummer und Stichwort jeder Marke (außerhalb des Verzeichnisses).
  static List<(int, String)> marks(List<List<Map<String, dynamic>>> ls) {
    final out = <(int, String)>[];
    var skip = 0;
    for (var i = 0; i < ls.length; i++) {
      final n = _count(ls[i]);
      if (n != null) {
        skip = n;
        continue;
      }
      if (skip > 0) {
        skip--;
        continue;
      }
      for (final o in ls[i]) {
        final ins = o['insert'];
        if (ins is Map && ins[docIndexEmbed] != null) {
          final k = '${ins[docIndexEmbed]}'.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (k.isNotEmpty) out.add((i, k));
        }
      }
    }
    return out;
  }

  /// Sortierschlüssel: ohne Groß-/Kleinschreibung, Umlaute wie ihr Grundbuchstabe.
  static String sortKey(String k) => k
      .toLowerCase()
      .replaceAll('ä', 'a')
      .replaceAll('ö', 'o')
      .replaceAll('ü', 'u')
      .replaceAll('ß', 'ss');

  /// Seiten als Text: „3, 7, 12“.
  static String pagesText(Iterable<int> pages) => (pages.toSet().toList()..sort()).join(', ');

  /// Stichwörter (ersten Schreibweise) mit sortierter Seitenliste, alphabetisch.
  static List<(String, List<int>)> entries(List<(int, String)> marks, Map<int, int> pageOfLine) {
    final byKey = <String, (String, Set<int>)>{};
    for (final m in marks) {
      final k = sortKey(m.$2);
      final e = byKey.putIfAbsent(k, () => (m.$2, <int>{}));
      e.$2.add(pageOfLine[m.$1] ?? 1);
    }
    final keys = byKey.keys.toList()..sort();
    return [for (final k in keys) (byKey[k]!.$1, byKey[k]!.$2.toList()..sort())];
  }

  static List<List<Map<String, dynamic>>> _block(List<(String, List<int>)> es, double contentW, String heading) {
    final out = <List<Map<String, dynamic>>>[
      [
        {'insert': {docIndexListEmbed: '${es.length}'}},
        {'insert': heading, 'attributes': {'bold': true, 'size': '16'}},
        {'insert': '\n'},
      ],
    ];
    for (final e in es) {
      out.add([
        {'insert': DocToc.entryTextS(e.$1, pagesText(e.$2), 1, contentW)},
        {'insert': '\n'},
      ]);
    }
    return out;
  }

  /// Baut das Verzeichnis neu (oder fügt es in Zeile [insertAtLine] ein) und gibt das neue Delta zurück.
  static List<dynamic> rebuild(FederDoc doc, {int insertAtLine = 0}) {
    final ls = DocToc.lines(doc.delta);
    var at = ls.indexWhere((l) => _count(l) != null);
    var heading = title;
    var removeCount = 0;
    if (at >= 0) {
      final t = DocToc._text(ls[at]).trim();
      if (t.isNotEmpty) heading = t;
      removeCount = math.min(1 + (_count(ls[at]) ?? 0), ls.length - at);
    } else {
      at = insertAtLine.clamp(0, ls.length);
    }
    final rest = [...ls]..removeRange(at, at + removeCount);
    final contentW = DocLayout.pageW - (doc.margins.left + doc.margins.right) * DocLayout.ptPerCm;
    final ms = marks(rest);
    var pages = <int, int>{for (final m in ms) m.$1: 1};
    var result = rest;
    for (var round = 0; round < 4; round++) {
      final block = _block(entries(ms, pages), contentW, heading);
      result = [...rest]..insertAll(at, block);
      final pl = DocToc.pagesOfLines(doc.withDelta(DocToc.flatten(result)));
      final next = <int, int>{for (final m in ms) m.$1: pl[m.$1 >= at ? m.$1 + block.length : m.$1] ?? 1};
      if (DocToc._same(next, pages)) break;
      pages = next;
    }
    return DocToc.flatten(result);
  }
}
