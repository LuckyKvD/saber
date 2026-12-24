import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/archive/archive_query.dart';
import 'package:saber/data/archive/archive_text.dart';
import 'package:sqlite3/sqlite3.dart';

enum ArchiveSort {
  best('Beste Treffer'),
  newest('Datum: neu → alt'),
  oldest('Datum: alt → neu'),
  name('Name: A → Z'),
  nameDesc('Name: Z → A'),
  folder('Ordner'),
  largest('Größe: groß → klein'),
  smallest('Größe: klein → groß');

  const ArchiveSort(this.label);
  final String label;
}

/// Eingabe und Filter einer Suche.
class ArchiveRequest {
  const ArchiveRequest(this.query, {this.folder = '', this.from, this.to, this.noText = false, this.sort = ArchiveSort.best, this.limit = 50, this.fuzzy = true});
  final String query;

  /// Nur in diesem Ordner samt Unterordnern.
  final String folder;

  /// Dateidatum in Millisekunden, [from] einschließlich, [to] ausschließlich.
  final int? from, to;

  /// Nur Dokumente ohne durchsuchbaren Text.
  final bool noText;
  final ArchiveSort sort;
  final int limit;
  final bool fuzzy;

  ArchiveRequest copyWith({bool? fuzzy}) =>
      ArchiveRequest(query, folder: folder, from: from, to: to, noText: noText, sort: sort, limit: limit, fuzzy: fuzzy ?? this.fuzzy);
}

class ArchiveHit {
  const ArchiveHit({
    required this.id,
    required this.name,
    required this.folder,
    required this.modified,
    required this.inName,
    required this.fuzzy,
    required this.noText,
    this.size = 0,
    this.nameDate,
    this.page = 0,
    this.snippet = '',
    this.marks = const [],
    this.terms = const [],
  });
  final String id, name, folder;
  final int modified;
  final int size;

  /// Datum aus dem Dateinamen, falls einer drinsteht.
  final DateTime? nameDate;
  final bool inName;
  final bool fuzzy;
  final bool noText;

  /// Erste Seite mit Fundstelle (ab 1); 0 = nur im Namen.
  final int page;
  final String snippet;

  /// Zu markierende Bereiche in [snippet].
  final List<({int start, int end})> marks;

  /// Vereinfachte Wörter, die im Dokument markiert werden.
  final List<String> terms;
}

class ArchiveResult {
  const ArchiveResult(this.hits, {this.total = 0, this.nameOnly = 0, this.complete = true, this.failed = false, this.millis = 0});

  /// Dauer der Suche.
  final int millis;

  /// Die Suche selbst ist gescheitert (nicht: nichts gefunden).
  final bool failed;
  final List<ArchiveHit> hits;

  /// Alle Treffer (auch die nicht gezeigten).
  final int total;

  /// Dokumente, die nur über den Namen auffindbar sind.
  final int nameOnly;

  /// `false`, solange die Tippfehler-Runde noch folgt.
  final bool complete;
}

class _Name {
  _Name(this.id, this.name, this.folder, this.modified, this.noText, this.size)
    : nameDate = dateInName(name),
      foldName = AblageSearchIndex.fold(name),
      foldFolder = AblageSearchIndex.fold(folder);
  final String id, name, folder, foldName, foldFolder;
  final int modified;
  final bool noText;
  final int size;
  final DateTime? nameDate;

  /// Zum Sortieren und Filtern: das Datum im Namen zählt vor dem Dateidatum.
  int get date => nameDate?.millisecondsSinceEpoch ?? modified;
}

/// Volltextsuche in der verschlüsselten Katalog-Datenbank: ein Eintrag je
/// Dokument im Wort-Index (FTS5, ohne zweite Kopie des Textes), dazu die Liste
/// aller Wörter für Wortteile und Tippfehler.
class ArchiveSearchEngine {
  ArchiveSearchEngine(this.db);
  final Database db;

  static const _maxWordLength = 40;

  /// Mehr Wortvarianten je Suchwort werden nicht in eine Abfrage gepackt.
  static const _maxVariants = 5000;

  /// Ab so vielen Varianten wird nicht mehr gewichtet: Die Gewichtung über
  /// tausende Wörter kostet ein Vielfaches der Suche selbst.
  static const _maxRanked = 200;

  List<_Name>? _names;
  int _namesVersion = -1;
  int _changes = 0;

  /// Legt die Such-Tabellen an. Wirft, wenn die Datenbank keinen Volltextindex kann.
  static void createTables(Database db) {
    final options = [for (final r in db.select('PRAGMA compile_options')) '${r.columnAt(0)}'];
    if (!options.contains('ENABLE_FTS5')) throw StateError('Die Datenbank hat keinen Volltextindex (FTS5).');
    db.execute('''
      CREATE TABLE IF NOT EXISTS fmap(rid INTEGER PRIMARY KEY AUTOINCREMENT, doc TEXT NOT NULL UNIQUE);
      CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(body, content='', contentless_delete=1, tokenize="unicode61 remove_diacritics 0", prefix='2 3');
      CREATE TABLE IF NOT EXISTS words(word TEXT PRIMARY KEY) WITHOUT ROWID;
    ''');
  }

  int get pending => db.select('SELECT count(*) FROM docs WHERE id NOT IN (SELECT doc FROM fmap)').first.columnAt(0) as int;

  /// Nimmt bis zu [limit] noch fehlende Dokumente in den Index auf (eine kleine
  /// Transaktion: ein Abbruch kostet nur diese Portion). Gibt die Anzahl zurück.
  int indexPending([int limit = 25]) {
    final todo = [for (final r in db.select('SELECT id FROM docs WHERE id NOT IN (SELECT doc FROM fmap) LIMIT ?', [limit])) r.columnAt(0) as String];
    if (todo.isEmpty) return 0;
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final id in todo) {
        final body = StringBuffer();
        for (final r in db.select('SELECT text FROM pages WHERE doc = ? ORDER BY page', [id])) {
          body
            ..write(AblageSearchIndex.fold(r.columnAt(0) as String))
            ..write('\n');
        }
        final text = body.toString();
        db.execute('INSERT OR IGNORE INTO fmap(doc) VALUES (?)', [id]);
        final rid = db.select('SELECT rid FROM fmap WHERE doc = ?', [id]).first.columnAt(0) as int;
        db.execute('INSERT INTO fts(rowid, body) VALUES (?, ?)', [rid, text]);
        final insert = db.prepare('INSERT OR IGNORE INTO words(word) VALUES (?)');
        try {
          for (final w in ArchiveQuery.tokens(text).toSet()) {
            if (w.length > 1 && w.length <= _maxWordLength) insert.execute([w]);
          }
        } finally {
          insert.close();
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _changes++;
    return todo.length;
  }

  List<_Name> _loadNames() {
    // data_version zählt Änderungen anderer Verbindungen, total_changes die eigenen.
    final v = (db.select('PRAGMA data_version').first.columnAt(0) as int) * 1000003 + _changes;
    if (_names != null && v == _namesVersion) return _names!;
    _namesVersion = v;
    return _names = [
      for (final r in db.select('SELECT id, name, folder, mtime, cls, size FROM docs'))
        _Name(r['id'] as String, r['name'] as String, r['folder'] as String, r['mtime'] as int, r['cls'] == TextClass.none.index, r['size'] as int),
    ];
  }

  List<String> _variants(String term) {
    if (term.length < 3) return const [];
    return [
      for (final r in db.select('SELECT word FROM words WHERE instr(word, ?) > 0 LIMIT ?', [term, _maxVariants + 1])) r.columnAt(0) as String,
    ];
  }

  /// Wörter, die [term] bis auf erlaubte Tippfehler gleichen.
  List<String> _similar(String term) {
    final max = AblageSearchIndex.allowedTypos(term.length);
    if (max == 0) return const [];
    final out = <String>[];
    for (final r in db.select('SELECT word FROM words WHERE length(word) BETWEEN ? AND ?', [term.length - max, term.length + max])) {
      final w = r.columnAt(0) as String;
      if (AblageSearchIndex.distance(term, w, max) <= max) {
        out.add(w);
        if (out.length >= 50) break;
      }
    }
    return out;
  }

  static String _quote(String s) => '"${s.replaceAll('"', '""')}"';

  /// Dokumente, deren Inhalt zu [match] passt, mit Rang (kleiner = besser).
  Map<String, double> _content(String match, {required bool ranked}) => {
    for (final r in db.select(
      'SELECT fmap.doc, ${ranked ? 'fts.rank' : '0.0'} FROM fts JOIN fmap ON fmap.rid = fts.rowid WHERE fts MATCH ?',
      [match],
    ))
      r.columnAt(0) as String: (r.columnAt(1) as num).toDouble(),
  };

  String _wordMatch(String term, List<String> variants) {
    // Kurze Wörter suchen nur als Wortanfang; sonst zusätzlich alle Wörter, die den Teil enthalten.
    final start = term.length < 2 ? _quote(term) : '${_quote(term)}*';
    return [start, ...variants.take(_maxVariants).map(_quote)].join(' OR ');
  }

  int get _nameOnly => db.select('SELECT count(*) FROM docs WHERE cls = ?', [TextClass.none.index]).first.columnAt(0) as int;

  ArchiveResult search(ArchiveRequest request) {
    final watch = Stopwatch()..start();
    ArchiveResult timed(ArchiveResult r) =>
        ArchiveResult(r.hits, total: r.total, nameOnly: r.nameOnly, millis: watch.elapsedMilliseconds);
    var q = ArchiveQuery.parseAll(request.query);
    if (q.isEmpty) {
      if (!request.noText) return const ArchiveResult([]);
      q = const [ArchiveQuery()];
    }
    final exact = _run(q, request, fuzzy: false);
    final canFuzzy = request.fuzzy && exact.total < 8 && q.any((g) => g.words.any((w) => AblageSearchIndex.allowedTypos(w.length) > 0));
    if (!canFuzzy) return timed(exact);
    final more = _run(q, request, fuzzy: true);
    final seen = {for (final h in exact.hits) h.id};
    final extra = [for (final h in more.hits) if (!seen.contains(h.id)) h];
    return timed(
      ArchiveResult(
        [...exact.hits, ...extra].take(request.limit).toList(),
        total: exact.total + extra.length,
        nameOnly: exact.nameOnly,
      ),
    );
  }

  ArchiveResult _run(List<ArchiveQuery> groups, ArchiveRequest request, {required bool fuzzy}) {
    final names = _loadNames();
    final prefix = request.folder.isEmpty ? '' : '${request.folder}/';
    bool allowed(_Name n) =>
        (request.folder.isEmpty || n.folder == request.folder || n.folder.startsWith(prefix)) &&
        (request.from == null || n.date >= request.from!) &&
        (request.to == null || n.date < request.to!) &&
        (!request.noText || n.noText);
    final pool = [for (final n in names) if (allowed(n)) n];
    // Treffer irgendeiner Alternative, mit dem besten Rang.
    final found = <String, double>{};
    var score = <String, double>{};
    final inName = <String>{};
    final inContent = <String>{};
    final marks = <String>{};

    /// Behält nur Dokumente, die diese Bedingung im Namen oder im Inhalt erfüllen.
    void require(Map<String, double> content, bool Function(_Name n) nameTest) {
      final keep = <String, double>{};
      for (final n in pool) {
        final old = score[n.id];
        if (old == null) continue;
        final byName = nameTest(n);
        final byText = content[n.id];
        if (!byName && byText == null) continue;
        if (byName) inName.add(n.id);
        if (byText != null) inContent.add(n.id);
        keep[n.id] = old + (byName ? 1000 : 0) + (byText == null ? 0 : 1 - byText);
      }
      score
        ..clear()
        ..addAll(keep);
    }

    final ranked = request.sort == ArchiveSort.best;
    for (final q in groups) {
      score = {for (final n in pool) n.id: 0.0};
    for (final term in q.words) {
      var variants = _variants(term);
      var needles = [term];
      if (fuzzy && AblageSearchIndex.allowedTypos(term.length) > 0) {
        final similar = _similar(term);
        variants = {...variants, ...similar}.toList();
        needles = [term, ...similar];
      }
      marks.addAll(needles);
      require(_content(_wordMatch(term, variants), ranked: ranked && variants.length <= _maxRanked), (n) => needles.any((w) => n.foldName.contains(w) || n.foldFolder.contains(w)));
    }
    for (final phrase in q.phrases) {
      final text = phrase.join(' ');
      marks.add(text);
      require(
        _content(_quote(text), ranked: ranked),
        (n) => ArchiveQuery.tokens(n.foldName).join(' ').contains(text) || ArchiveQuery.tokens(n.foldFolder).join(' ').contains(text),
      );
    }
    for (final not in q.without) {
      final text = not.join(' ');
      final hit = _content(not.length == 1 && text.length > 1 ? '${_quote(text)}*' : _quote(text), ranked: false);
      for (final n in pool) {
        if (hit.containsKey(n.id) || n.foldName.contains(text) || n.foldFolder.contains(text)) score.remove(n.id);
      }
    }
      for (final e in score.entries) {
        final old = found[e.key];
        if (old == null || e.value > old) found[e.key] = e.value;
      }
    }

    final hits = [for (final n in pool) if (found.containsKey(n.id)) n];
    int byName(_Name a, _Name b) => a.foldName.compareTo(b.foldName);
    hits.sort(switch (request.sort) {
      ArchiveSort.best => (a, b) {
        final c = found[b.id]!.compareTo(found[a.id]!);
        return c != 0 ? c : b.date.compareTo(a.date);
      },
      ArchiveSort.newest => (a, b) => b.date.compareTo(a.date),
      ArchiveSort.oldest => (a, b) => a.date.compareTo(b.date),
      ArchiveSort.name => byName,
      ArchiveSort.nameDesc => (a, b) => byName(b, a),
      ArchiveSort.folder => (a, b) {
        final c = a.foldFolder.compareTo(b.foldFolder);
        return c != 0 ? c : byName(a, b);
      },
      ArchiveSort.largest => (a, b) => b.size.compareTo(a.size),
      ArchiveSort.smallest => (a, b) => a.size.compareTo(b.size),
    });
    final terms = marks.toList();
    return ArchiveResult(
      [
        // Seitentexte nur durchgehen, wenn der Treffer (auch) im Inhalt liegt.
        for (final n in hits.take(request.limit))
          _hit(n, inContent.contains(n.id) ? terms : const [], marked: terms, inName: inName.contains(n.id), fuzzy: fuzzy),
      ],
      total: hits.length,
      nameOnly: _nameOnly,
    );
  }

  ArchiveHit _hit(_Name n, List<String> terms, {required List<String> marked, required bool inName, required bool fuzzy}) {
    var page = 0;
    var snippet = '';
    var marks = <({int start, int end})>[];
    if (terms.isNotEmpty) {
      final statement = db.prepare('SELECT page, text FROM pages WHERE doc = ? ORDER BY page');
      try {
        final cursor = statement.selectCursor([n.id]);
        while (cursor.moveNext()) {
          final text = (cursor.current['text'] as String).replaceAll('\n', ' ').replaceAll('\r', ' ');
          final folded = Folded.of(text);
          final ranges = folded.ranges(terms);
          if (ranges.isEmpty) continue;
          page = cursor.current['page'] as int;
          var from = ranges.first.start - 50;
          if (from < 0) from = 0;
          var to = ranges.first.start + 90;
          if (to > text.length) to = text.length;
          snippet = '${from > 0 ? '…' : ''}${text.substring(from, to)}${to < text.length ? '…' : ''}';
          final shift = (from > 0 ? 1 : 0) - from;
          marks = [
            for (final r in ranges)
              if (r.start >= from && r.end <= to) (start: r.start + shift, end: r.end + shift),
          ];
          break;
        }
      } finally {
        statement.close();
      }
    }
    return ArchiveHit(
      id: n.id,
      name: n.name,
      folder: n.folder,
      modified: n.modified,
      size: n.size,
      nameDate: n.nameDate,
      inName: inName,
      fuzzy: fuzzy,
      noText: n.noText,
      page: page,
      snippet: snippet,
      marks: marks,
      terms: marked,
    );
  }

  /// Seiten eines Dokuments, auf denen eines der Wörter vorkommt (ab 1).
  List<int> hitPages(String doc, List<String> terms) => [
    for (final r in db.select('SELECT page, text FROM pages WHERE doc = ? ORDER BY page', [doc]))
      if (Folded.of((r['text'] as String).replaceAll('\n', ' ')).ranges(terms).isNotEmpty) r['page'] as int,
  ];
}
