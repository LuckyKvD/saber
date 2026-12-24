import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:saber/data/search/global_query.dart';
import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';
import 'package:archive/archive.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:xml/xml.dart';

/// Holt den Text aus dem Inhalt einer Datei für die Volltextsuche. Gibt `null` zurück, wenn für diese Dateiart kein Text
/// gelesen werden kann (Bilder, Videos …); dann bleibt nur die Suche im Namen.
abstract class AblageTextExtractor {
  const AblageTextExtractor._();

  /// Obergrenze je Datei (Zeichen); danach wird abgeschnitten.
  static const maxChars = 600000;

  /// Obergrenze je Datei (Bytes) für das Lesen.
  static const maxBytes = 80 * 1024 * 1024;

  static const _plain = {'txt', 'md', 'csv', 'tsv', 'log', 'ini', 'cfg', 'conf', 'yaml', 'yml', 'json', 'tex', 'srt', 'vcf', 'ics'};
  static const _markup = {'html', 'htm', 'xml', 'svg', 'xhtml'};

  static String ext(String name) => name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';

  /// Dateiarten, aus denen Text gelesen werden kann.
  static bool supports(String name) {
    final e = ext(name);
    return _plain.contains(e) || _markup.contains(e) || const {'fdoc', 'ftab', 'fpres', 'docx', 'xlsx', 'pptx', 'odt', 'ods', 'odp', 'pdf'}.contains(e);
  }

  /// [pdf] liest Text aus einer PDF (in der App über pdfrx); ohne Angabe bleibt PDF ohne Text.
  static Future<String?> extract(String name, Uint8List bytes, {Future<String> Function(Uint8List bytes)? pdf}) async {
    final e = ext(name);
    String? t;
    if (_plain.contains(e)) {
      t = utf8.decode(bytes, allowMalformed: true);
    } else if (_markup.contains(e)) {
      t = _stripTags(utf8.decode(bytes, allowMalformed: true));
    } else if (e == 'fdoc') {
      t = fdocText(FederPack.outline(bytes));
    } else if (e == 'fpres') {
      try {
        final deck = PresCodec.decodeBytes(bytes);
        t = [
          for (final s in deck.slides) ...[
            for (final o in s.shapes) ...[
              for (final p in o.paras) p.text,
              for (final r in o.table?.rows ?? const <PptxRow>[])
                for (final c in r.cells)
                  for (final p in c.paras) p.text,
            ],
            s.notes,
          ],
        ].where((x) => x.isNotEmpty).join('\n');
      } on Object {
        t = '';
      }
    } else if (e == 'ftab') {
      t = ftabText(utf8.decode(bytes, allowMalformed: true));
    } else if (e == 'docx') {
      t = _zipXml(bytes, (n) => n == 'word/document.xml' || n.startsWith('word/header') || n.startsWith('word/footer') || n == 'word/footnotes.xml', block: 'p');
    } else if (e == 'pptx') {
      t = _zipXml(bytes, (n) => RegExp(r'^ppt/(slides|notesSlides)/[^/]+\.xml$').hasMatch(n), block: 'p');
    } else if (e == 'xlsx') {
      t = _zipXml(bytes, (n) => n == 'xl/sharedStrings.xml' || n == 'xl/workbook.xml' || n.startsWith('xl/worksheets/'), block: 'si', attrs: const {'sheet': 'name'});
    } else if (e == 'odt' || e == 'ods' || e == 'odp') {
      t = _zipXml(bytes, (n) => n == 'content.xml', block: 'p');
    } else if (e == 'pdf') {
      if (pdf == null) return null;
      t = await pdf(bytes);
    } else {
      return null;
    }
    return clean(t);
  }

  static String clean(String t) {
    final s = t.replaceAll(RegExp(r'[ \t\u00a0]+'), ' ').replaceAll(RegExp(r'\s*\n\s*'), '\n').trim();
    return s.length > maxChars ? s.substring(0, maxChars) : s;
  }

  static String _stripTags(String s) => s
      .replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true, caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"');

  /// Text eines Feder-Dokuments: die Texte der Einfügungen im Quill-Delta, dazu Texte in eingebetteten Tabellen.
  static String fdocText(String json) {
    final j = jsonDecode(json);
    final b = StringBuffer();
    void walk(Object? o, {bool top = false}) {
      if (o is String) {
        b.write(o);
      } else if (o is List) {
        for (final x in o) {
          walk(x);
        }
      } else if (o is Map) {
        if (o.containsKey('insert')) {
          final i = o['insert'];
          if (i is String) {
            b.write(i);
          } else if (i is Map) {
            walk(i);
          }
        } else {
          for (final e in o.entries) {
            final k = '${e.key}';
            // Bilder, Zeichnungen und Formatierungen enthalten keinen lesbaren Text
            if (const {'attributes', 'src', 'img', 'image', 'images', 'video', 'strokes', 'draw', 'sketch'}.contains(k)) continue;
            walk(e.value);
          }
        }
      }
    }

    if (j is Map) {
      for (final k in const ['d', 'h', 'hf', 'f', 'ff']) {
        if (j.containsKey(k)) {
          walk(j[k]);
          b.write('\n');
        }
      }
    }
    return b.toString();
  }

  /// Text einer Feder-Tabelle: Blattnamen und alle Zellwerte, die keine Formel sind.
  static String ftabText(String json) {
    final j = jsonDecode(json);
    final b = StringBuffer();
    if (j is Map) {
      for (final s in (j['s'] as List<dynamic>? ?? const [])) {
        if (s is! Map) continue;
        final n = s['n'];
        if (n is String && n.isNotEmpty) b.writeln(n);
        var row = -1;
        final cells = [
          for (final c in (s['c'] as List<dynamic>? ?? const []))
            if (c is List && c.length >= 3) c,
        ]..sort((a, b) {
            final r = ((a[1] as num).toInt()).compareTo((b[1] as num).toInt());
            return r != 0 ? r : ((a[0] as num).toInt()).compareTo((b[0] as num).toInt());
          });
        for (final c in cells) {
          final r = (c[1] as num).toInt();
          if (row != -1 && r != row) b.write('\n');
          row = r;
          final v = '${c[2]}';
          if (v.isNotEmpty && !v.startsWith('=')) b.write('$v ');
        }
        b.write('\n');
      }
    }
    return b.toString();
  }

  static String _zipXml(Uint8List bytes, bool Function(String name) want, {required String block, Map<String, String> attrs = const {}}) {
    final arc = ZipDecoder().decodeBytes(bytes);
    if (arc.files.isEmpty) throw const FormatException('Kein gültiges Archiv');
    final names = [for (final f in arc.files) if (f.isFile && want(f.name)) f]..sort((a, b) => a.name.compareTo(b.name));
    final b = StringBuffer();
    for (final f in names) {
      final content = f.content;
      if (content is! List<int>) continue;
      try {
        final doc = XmlDocument.parse(utf8.decode(content, allowMalformed: true));
        _xmlText(doc.rootElement, b, block, attrs);
      } on Object {
        // beschädigter Teil: überspringen
      }
      if (b.length > maxChars * 2) break;
    }
    return b.toString();
  }

  static void _xmlText(XmlNode n, StringBuffer b, String block, Map<String, String> attrs) {
    if (n is XmlText) {
      b.write(n.value);
      return;
    }
    if (n is XmlElement) {
      final local = n.name.local;
      final a = attrs[local];
      if (a != null) {
        final v = n.getAttribute(a);
        if (v != null) b.writeln(v);
      }
      // Tabellen-Zellen und Tabulatoren trennen Wörter
      if (local == 'tab' || local == 'tc' || local == 'table-cell') b.write(' ');
      for (final c in n.children) {
        _xmlText(c, b, block, attrs);
      }
      if (local == block || local == 'br' || local == 'table-row' || local == 'tr') b.write('\n');
    }
  }
}

/// Ein Treffer der Volltextsuche.
class AblageSearchHit {
  const AblageSearchHit({required this.docId, required this.score, required this.snippet, required this.inName, this.fuzzy = false, this.name = ''});
  final String docId;

  /// Pfad des Dokuments in der Ablage (Ordner/Name).
  final String name;
  final int score;

  /// Ausschnitt um die erste Fundstelle im Inhalt (leer bei reinem Namenstreffer).
  final String snippet;
  final bool inName;

  /// Gefunden trotz Tippfehler (unscharf).
  final bool fuzzy;
}

/// Ergebnis eines Aktualisierens des Suchindex.
class AblageIndexReport {
  int indexed = 0;
  int unchanged = 0;
  int noText = 0;
  int scanned = 0;
  int cloudOnly = 0;
  int failed = 0;
  bool cancelled = false;

  String summary() => '$indexed neu gelesen, $unchanged unverändert'
      '${noText > 0 ? ', $noText ohne lesbaren Text' : ''}${scanned > 0 ? ' (davon $scanned PDF ohne Textebene)' : ''}'
      '${cloudOnly > 0 ? ', $cloudOnly nur auf dem Server' : ''}${failed > 0 ? ', $failed nicht lesbar' : ''}';
}

class _Entry {
  _Entry({required this.blob, required this.name, required this.text, required this.kind});
  String blob;
  String name;
  String text;

  /// 'ok' = Text gelesen, 'none' = Dateiart ohne Text, 'scan' = PDF ohne Textebene, 'fail' = nicht lesbar.
  String kind;
  String? _foldName, _foldText;
  Set<String>? _tokens;
  String get foldName => _foldName ??= AblageSearchIndex.fold(name);
  String get foldText => _foldText ??= AblageSearchIndex.fold(text);

  /// Alle Wörter (vereinfacht, ab 3 Zeichen) für die unscharfe Suche; höchstens 20.000 je Datei.
  Set<String> get tokens => _tokens ??= {
    for (final w in foldName.split(AblageSearchIndex.splitter).followedBy(foldText.split(AblageSearchIndex.splitter).take(60000)))
      if (w.length >= 3) w,
  }.take(20000).toSet();
}

/// Lokaler, verschlüsselter Volltextindex der Ablage (je Gerät, nur mit dem Ablage-Schlüssel lesbar, nie hochgeladen).
/// Der Index ist reine Beschleunigung: ist er beschädigt oder gehört zu einem anderen Schlüssel, wird er neu aufgebaut.
class AblageSearchIndex {
  AblageSearchIndex(this.file, this.key, {Random? random}) : _rnd = random ?? Random.secure();

  final File file;
  final Uint8List key;
  final Random _rnd;
  Map<String, _Entry>? _e;

  static final _id = Uint8List(16)..[0] = 0x53;

  static final splitter = RegExp(r'[^a-z0-9]+');

  /// Vereinfacht Text für den Vergleich: klein geschrieben, Akzente weg, und Umlaute gleichgesetzt mit ihrer Umschreibung
  /// (ä = ae = a, ö = oe = o, ü = ue = u, ß = ss = s). So finden „Müller“, „Mueller“ und „Muller“ einander.
  /// Die Länge ändert sich dabei; Fundstellen im Original werden darum über [snippetPattern] gesucht.
  static String fold(String s) {
    const from = 'äöüßàáâãåæçèéêëìíîïñòóôõøùúûýÿ';
    const to = 'aousaaaaaaceeeeiiiinooooouuuyy';
    final lower = s.toLowerCase();
    final b = StringBuffer();
    String? prev;
    for (final r in lower.runes) {
      var c = String.fromCharCode(r);
      final i = from.indexOf(c);
      if (i >= 0) c = to[i];
      // „ae“, „oe“, „ue“ und „ss“ wie ä, ö, ü und ß behandeln
      if ((c == 'e' && (prev == 'a' || prev == 'o' || prev == 'u')) || (c == 's' && prev == 's')) {
        prev = null;
        continue;
      }
      b.write(c);
      prev = c;
    }
    return b.toString();
  }

  /// Muster, das im Original die Schreibweisen eines vereinfachten Worts findet (zum Ausschneiden des Ausschnitts).
  static RegExp snippetPattern(List<String> terms) {
    const alt = {
      'a': 'ae|ä|à|á|â|ã|å|æ|a',
      'o': 'oe|ö|ò|ó|ô|õ|ø|o',
      'u': 'ue|ü|ù|ú|û|u',
      's': 'ß|ss|s',
      'e': 'é|è|ê|ë|e',
      'i': 'ì|í|î|ï|i',
      'c': 'ç|c',
      'n': 'ñ|n',
      'y': 'ý|ÿ|y',
    };
    final parts = [
      for (final t in terms)
        t.split('').map((c) => alt.containsKey(c) ? '(?:${alt[c]})' : RegExp.escape(c)).join(),
    ];
    return RegExp(parts.join('|'), caseSensitive: false);
  }

  /// Wie viele Tippfehler bei einem Wort dieser Länge erlaubt sind.
  static int allowedTypos(int length) => length <= 4 ? 0 : (length <= 8 ? 1 : 2);

  /// Abstand (Einfügen, Löschen, Ersetzen, Vertauschen zweier Nachbarn), bricht ab, sobald er über [max] liegt.
  static int distance(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    var p2 = List<int>.filled(b.length + 1, 0);
    var p1 = List<int>.generate(b.length + 1, (j) => j);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      var best = cur[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var v = min(min(p1[j] + 1, cur[j - 1] + 1), p1[j - 1] + cost);
        if (i > 1 && j > 1 && a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) && a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          v = min(v, p2[j - 2] + 1);
        }
        cur[j] = v;
        if (v < best) best = v;
      }
      if (best > max) return max + 1;
      p2 = p1;
      p1 = cur;
    }
    return p1[b.length];
  }

  Future<Map<String, _Entry>> _load() async {
    final cached = _e;
    if (cached != null) return cached;
    final out = <String, _Entry>{};
    if (file.existsSync()) {
      try {
        final plain = await AblageCrypto.openAll(key, await file.readAsBytes(), expectKind: AblageCrypto.kindMeta, expectId: _id);
        final j = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
        for (final e in j.entries) {
          final v = e.value as Map<String, dynamic>;
          out[e.key] = _Entry(blob: v['b'] as String, name: v['n'] as String, text: (v['t'] as String?) ?? '', kind: (v['k'] as String?) ?? 'ok');
        }
      } on Object {
        out.clear();
      }
    }
    return _e = out;
  }

  Future<void> _save() async {
    final e = _e;
    if (e == null) return;
    final plain = Uint8List.fromList(utf8.encode(jsonEncode({for (final x in e.entries) x.key: {'b': x.value.blob, 'n': x.value.name, 'k': x.value.kind, if (x.value.text.isNotEmpty) 't': x.value.text}})));
    final blob = await AblageCrypto.sealAll(key, kind: AblageCrypto.kindMeta, blobId: _id, noncePrefix: Uint8List.fromList([for (var i = 0; i < 16; i++) _rnd.nextInt(256)]), plain: plain);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(blob, flush: true);
    await tmp.rename(file.path);
  }

  Future<int> get size async => (await _load()).length;

  /// Löscht den Index (Datei und Speicher). Die Dokumente bleiben unberührt.
  Future<void> clear() async {
    _e = {};
    if (file.existsSync()) await file.delete();
  }

  /// Bringt den Index auf den Stand der Ablage: neue und geänderte Dokumente lesen, Entfernte und Papierkorb löschen.
  /// Es werden nur Dokumente gelesen, deren Inhalt auf diesem Gerät liegt.
  Future<AblageIndexReport> update(
    AblageStore store,
    AblageScan scan, {
    Future<String> Function(Uint8List bytes)? pdf,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final r = AblageIndexReport();
    final e = await _load();
    final ids = {for (final d in scan.docs) if (!d.conflictCopy) d.id};
    final dirty = e.keys.where((k) => !ids.contains(k)).toList();
    for (final k in dirty) {
      e.remove(k);
    }
    var changed = dirty.isNotEmpty;
    final todo = <AblageDoc>[];
    for (final d in scan.docs) {
      if (d.conflictCopy) continue;
      final old = e[d.id];
      if (old != null && old.blob == d.blob) {
        old.name = d.path;
        old._foldName = null;
        r.unchanged++;
        if (old.kind == 'none') r.noText++;
        if (old.kind == 'scan') {
          r.noText++;
          r.scanned++;
        }
        continue;
      }
      if (!scan.isLocal(d)) {
        r.cloudOnly++;
        e[d.id] = _Entry(blob: '', name: d.path, text: '', kind: 'none'); // Name ist durchsuchbar; Inhalt kommt beim Laden
        changed = true;
        continue;
      }
      todo.add(d);
    }
    var done = 0;
    for (final d in todo) {
      if (cancelled?.call() ?? false) {
        r.cancelled = true;
        break;
      }
      onProgress?.call(done++, todo.length);
      var kind = 'ok';
      var text = '';
      if (!AblageTextExtractor.supports(d.name)) {
        kind = 'none';
        r.noText++;
      } else if (d.size > AblageTextExtractor.maxBytes) {
        kind = 'none';
        r.noText++;
      } else {
        try {
          final bytes = await store.readAll(d);
          final t = await AblageTextExtractor.extract(d.name, bytes, pdf: pdf);
          if (t == null) {
            kind = 'none';
            r.noText++;
          } else {
            text = t;
            if (t.isEmpty && AblageTextExtractor.ext(d.name) == 'pdf') {
              kind = 'scan';
              r.noText++;
              r.scanned++;
            }
            r.indexed++;
          }
        } on Object {
          kind = 'fail';
          r.failed++;
        }
      }
      e[d.id] = _Entry(blob: d.blob, name: d.path, text: text, kind: kind);
      changed = true;
      if (done % 25 == 0) await _save();
    }
    if (changed || dirty.isNotEmpty) await _save();
    return r;
  }

  /// Zahl der PDF ohne Textebene (Scans), für den Hinweis in der Anzeige.
  Future<int> scannedCount() async => (await _load()).values.where((x) => x.kind == 'scan').length;

  /// Sucht alle Wörter (UND) im Namen und Inhalt. Groß-/Kleinschreibung, Akzente und Umlaut-Schreibweisen sind egal.
  /// Findet die genaue Suche zu wenig, werden Treffer mit Tippfehlern ergänzt (nur ab 5 Buchstaben je Wort).
  Future<List<AblageSearchHit>> search(String query, {int limit = 100, bool fuzzy = true}) async {
    final alternatives = GlobalQuery.parse(query, fold);
    if (alternatives.length > 1) {
      // ODER: jede Alternative für sich, je Dokument der beste Treffer.
      final best = <String, AblageSearchHit>{};
      String quoted(String t) => t.contains(' ') ? '"$t"' : t;
      for (final q in alternatives) {
        final part = [...q.terms.map(quoted), for (final t in q.without) '-${quoted(t)}'].join(' ');
        for (final h in await search(part, limit: limit, fuzzy: fuzzy)) {
          final old = best[h.docId];
          if (old == null || h.score > old.score) best[h.docId] = h;
        }
      }
      final all = best.values.toList()..sort((a, b) => b.score.compareTo(a.score));
      return all.length > limit ? all.sublist(0, limit) : all;
    }
    if (alternatives.isEmpty) return const [];
    final terms = alternatives.single.terms;
    final without = alternatives.single.without;
    final e = await _load();
    final out = <AblageSearchHit>[];
    final found = <String>{};
    bool excluded(String name, String text) => without.any((t) => name.contains(t) || text.contains(t));
    for (final x in e.entries) {
      final en = x.value;
      if (excluded(en.foldName, en.foldText)) continue;
      final name = en.foldName;
      final text = en.foldText;
      var score = 0;
      var ok = true;
      var nameHit = false;
      for (final t in terms) {
        final inName = name.contains(t);
        final inText = text.contains(t);
        if (!inName && !inText) {
          ok = false;
          break;
        }
        if (inName) {
          score += 50;
          nameHit = true;
        }
        if (inText) score += min(20, _count(text, t));
      }
      if (!ok) continue;
      found.add(x.key);
      out.add(AblageSearchHit(docId: x.key, score: score, snippet: _snippet(en, terms), inName: nameHit, name: en.name));
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    if (fuzzy && out.length < 8 && terms.any((t) => allowedTypos(t.length) > 0)) {
      final more = <AblageSearchHit>[];
      for (final x in e.entries) {
        if (found.contains(x.key)) continue;
        final en = x.value;
        if (excluded(en.foldName, en.foldText)) continue;
        var score = 0;
        var ok = true;
        var nameHit = false;
        final words = <String>[];
        for (final t in terms) {
          if (en.foldName.contains(t) || en.foldText.contains(t)) {
            score += 20;
            words.add(t);
            continue;
          }
          final max = allowedTypos(t.length);
          String? best;
          var bestD = max + 1;
          if (max > 0) {
            for (final w in en.tokens) {
              final d = distance(t, w, max);
              if (d < bestD) {
                bestD = d;
                best = w;
                if (d == 1) break;
              }
            }
          }
          if (best == null) {
            ok = false;
            break;
          }
          score += 10 - bestD;
          words.add(best);
          if (en.foldName.contains(best)) nameHit = true;
        }
        if (ok) more.add(AblageSearchHit(docId: x.key, score: score, snippet: _snippet(en, words), inName: nameHit, fuzzy: true, name: en.name));
      }
      more.sort((a, b) => b.score.compareTo(a.score));
      out.addAll(more);
    }
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  static int _count(String text, String t) {
    var n = 0;
    var i = text.indexOf(t);
    while (i >= 0 && n < 20) {
      n++;
      i = text.indexOf(t, i + t.length);
    }
    return n;
  }

  static String _snippet(_Entry en, List<String> terms) {
    final text = en.text;
    if (text.isEmpty) return '';
    final m = snippetPattern(terms).firstMatch(text);
    if (m == null) return '';
    final a = max(0, m.start - 50);
    final z = min(text.length, m.end + 100);
    final s = text.substring(a, z).replaceAll(RegExp(r'\s+'), ' ').trim();
    return '${a > 0 ? '…' : ''}$s${z < text.length ? '…' : ''}';
  }
}
