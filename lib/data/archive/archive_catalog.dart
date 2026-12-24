import 'package:saber/data/archive/archive_search.dart';
import 'package:saber/data/archive/archive_text.dart';
import 'package:sqlite3/sqlite3.dart';

/// Ein Dokument im Archiv (jüngste Fassung).
class ArchiveDoc {
  const ArchiveDoc({
    required this.id,
    required this.blob,
    required this.folder,
    required this.name,
    required this.size,
    required this.sha256,
    required this.modified,
    required this.added,
    required this.pages,
    required this.withText,
    required this.cls,
    required this.version,
  });
  final String id;

  /// Kennung der Dateien der jüngsten Fassung.
  final String blob;
  final String folder;
  final String name;
  final int size;
  final String sha256;
  final int modified;
  final int added;
  final int pages;
  final int withText;
  final TextClass cls;
  final int version;

  String get path => folder.isEmpty ? name : '$folder/$name';
}

/// Verschlüsselte Liste aller Dokumente samt Seitentexten (SQLite3MultipleCiphers)
/// im internen Speicher.
class ArchiveCatalog {
  ArchiveCatalog._(this.db);
  final Database db;

  static String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  /// Öffnet oder erzeugt den Katalog. Wirft ohne Verschlüsselung.
  factory ArchiveCatalog.open(String path, List<int> key) {
    final db = sqlite3.open(path);
    try {
      db.execute("PRAGMA hexkey = '${_hex(key)}'");
      db.select('SELECT sqlite3mc_version()');
      db.select('SELECT count(*) FROM sqlite_master');
      // Auch Zwischenergebnisse nie auf den Speicher schreiben.
      db.execute('PRAGMA temp_store = MEMORY');
      // Import und Suche schreiben über zwei Verbindungen: kurz warten statt abbrechen.
      db.execute('PRAGMA busy_timeout = 5000');
      db.execute('PRAGMA journal_mode = WAL');
      return ArchiveCatalog._(db).._migrate();
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void close() => db.close();

  void _migrate() {
    final v = db.select('PRAGMA user_version').first.columnAt(0) as int;
    if (v >= 2) return;
    ArchiveSearchEngine.createTables(db);
    if (v >= 1) {
      db.execute('PRAGMA user_version = 2');
      return;
    }
    db.execute('''
      CREATE TABLE IF NOT EXISTS docs(
        id TEXT PRIMARY KEY, blob TEXT NOT NULL, folder TEXT NOT NULL, name TEXT NOT NULL,
        size INTEGER NOT NULL, sha TEXT NOT NULL, mtime INTEGER NOT NULL, added INTEGER NOT NULL,
        pages INTEGER NOT NULL, withText INTEGER NOT NULL, cls INTEGER NOT NULL, version INTEGER NOT NULL);
      CREATE INDEX IF NOT EXISTS docs_sha ON docs(sha);
      CREATE INDEX IF NOT EXISTS docs_place ON docs(folder, name);
      CREATE TABLE IF NOT EXISTS versions(doc TEXT NOT NULL, version INTEGER NOT NULL, blob TEXT NOT NULL, sha TEXT NOT NULL, size INTEGER NOT NULL, added INTEGER NOT NULL, PRIMARY KEY(doc, version));
      CREATE INDEX IF NOT EXISTS versions_sha ON versions(sha);
      CREATE TABLE IF NOT EXISTS pages(doc TEXT NOT NULL, page INTEGER NOT NULL, text TEXT NOT NULL, PRIMARY KEY(doc, page));
      CREATE TABLE IF NOT EXISTS sources(source TEXT NOT NULL, rel TEXT NOT NULL, size INTEGER NOT NULL, mtime INTEGER NOT NULL, doc TEXT NOT NULL, PRIMARY KEY(source, rel));
      CREATE TABLE IF NOT EXISTS reports(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS job(one INTEGER PRIMARY KEY CHECK(one = 1), source TEXT NOT NULL, label TEXT NOT NULL, target TEXT NOT NULL, keep INTEGER NOT NULL);
      PRAGMA user_version = 2;
    ''');
  }

  static ArchiveDoc _doc(Row r) => ArchiveDoc(
    id: r['id'] as String,
    blob: r['blob'] as String,
    folder: r['folder'] as String,
    name: r['name'] as String,
    size: r['size'] as int,
    sha256: r['sha'] as String,
    modified: r['mtime'] as int,
    added: r['added'] as int,
    pages: r['pages'] as int,
    withText: r['withText'] as int,
    cls: TextClass.values[r['cls'] as int],
    version: r['version'] as int,
  );

  List<ArchiveDoc> _docs(String sql, [List<Object?> args = const []]) => [for (final r in db.select(sql, args)) _doc(r)];

  int get count => db.select('SELECT count(*) FROM docs').first.columnAt(0) as int;

  ArchiveDoc? byId(String id) => _docs('SELECT * FROM docs WHERE id = ?', [id]).firstOrNull;

  /// Dokument mit genau diesem Inhalt (auch eine ältere Fassung zählt).
  ArchiveDoc? bySha(String sha) =>
      _docs('SELECT * FROM docs WHERE sha = ? LIMIT 1', [sha]).firstOrNull ??
      _docs('SELECT docs.* FROM versions JOIN docs ON docs.id = versions.doc WHERE versions.sha = ? LIMIT 1', [sha]).firstOrNull;

  ({int size, int mtime, String doc})? source(String source, String rel) {
    final r = db.select('SELECT size, mtime, doc FROM sources WHERE source = ? AND rel = ?', [source, rel]).firstOrNull;
    return r == null ? null : (size: r['size'] as int, mtime: r['mtime'] as int, doc: r['doc'] as String);
  }

  void rememberSource(String source, String rel, int size, int mtime, String doc) =>
      db.execute('INSERT OR REPLACE INTO sources VALUES (?, ?, ?, ?, ?)', [source, rel, size, mtime, doc]);

  bool nameTaken(String folder, String name) => db.select('SELECT 1 FROM docs WHERE folder = ? AND name = ? LIMIT 1', [folder, name]).isNotEmpty;

  /// „Name (2).pdf“, wenn es „Name.pdf“ im Ordner schon gibt.
  String freeName(String folder, String name) {
    if (!nameTaken(folder, name)) return name;
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var i = 2;
    while (nameTaken(folder, '$stem ($i)$ext')) {
      i++;
    }
    return '$stem ($i)$ext';
  }

  /// Neues Dokument oder neue Fassung eines vorhandenen (gleiche [ArchiveDoc.id]).
  /// Die alte Fassung bleibt in `versions` erhalten.
  void put(ArchiveDoc d, List<PageText> pages) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final old = byId(d.id);
      if (old != null) {
        db.execute('INSERT OR IGNORE INTO versions VALUES (?, ?, ?, ?, ?, ?)', [old.id, old.version, old.blob, old.sha256, old.size, old.added]);
        db.execute('DELETE FROM pages WHERE doc = ?', [d.id]);
        // Aus dem Suchindex nehmen; die Suche nimmt die neue Fassung wieder auf.
        db.execute('DELETE FROM fts WHERE rowid IN (SELECT rid FROM fmap WHERE doc = ?)', [d.id]);
        db.execute('DELETE FROM fmap WHERE doc = ?', [d.id]);
      }
      db.execute('INSERT OR REPLACE INTO docs VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', [
        d.id, d.blob, d.folder, d.name, d.size, d.sha256, d.modified, d.added, d.pages, d.withText, d.cls.index, d.version,
      ]);
      final insert = db.prepare('INSERT INTO pages VALUES (?, ?, ?)');
      try {
        for (var i = 0; i < pages.length; i++) {
          if (pages[i].text.isNotEmpty) insert.execute([d.id, i + 1, pages[i].text]);
        }
      } finally {
        insert.close();
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<String> pageTexts(String doc) => [for (final r in db.select('SELECT text FROM pages WHERE doc = ? ORDER BY page', [doc])) r['text'] as String];

  /// Ordner und Dokumente direkt in [folder].
  ({List<({String name, int count})> folders, List<ArchiveDoc> docs}) list(String folder) {
    final prefix = folder.isEmpty ? '' : '$folder/';
    final sub = <String, int>{};
    for (final r in db.select('SELECT folder, count(*) AS n FROM docs WHERE folder <> ? GROUP BY folder', [folder])) {
      final f = r['folder'] as String;
      if (!f.startsWith(prefix)) continue;
      final head = f.substring(prefix.length).split('/').first;
      sub[head] = (sub[head] ?? 0) + (r['n'] as int);
    }
    final names = sub.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return (
      folders: [for (final n in names) (name: n, count: sub[n]!)],
      docs: _docs('SELECT * FROM docs WHERE folder = ? ORDER BY name COLLATE NOCASE', [folder]),
    );
  }

  /// Name, Ordner und Kennung aller Dokumente (für die Namensliste).
  List<({String id, String name, String folder})> get names => [
    for (final r in db.select('SELECT id, name, folder FROM docs')) (id: r['id'] as String, name: r['name'] as String, folder: r['folder'] as String),
  ];

  /// Alle Dokumente in diesem Ordner samt Unterordnern (leer = alle).
  List<ArchiveDoc> under(String folder) {
    final prefix = folder.isEmpty ? '' : '$folder/';
    return [
      for (final r in db.select('SELECT id, folder FROM docs ORDER BY folder, name'))
        if (folder.isEmpty || r['folder'] == folder || (r['folder'] as String).startsWith(prefix)) byId(r['id'] as String)!,
    ];
  }

  List<String> get folders => [for (final r in db.select("SELECT DISTINCT folder FROM docs WHERE folder <> '' ORDER BY folder")) r['folder'] as String];

  /// Anzahl Dokumente und Seiten je Textgruppe.
  Map<TextClass, ({int docs, int pages})> textSummary() {
    final out = {for (final c in TextClass.values) c: (docs: 0, pages: 0)};
    for (final r in db.select('SELECT cls, count(*) AS n, sum(pages) AS p FROM docs GROUP BY cls')) {
      out[TextClass.values[r['cls'] as int]] = (docs: r['n'] as int, pages: (r['p'] as int?) ?? 0);
    }
    return out;
  }

  List<ArchiveDoc> byClass(TextClass c) => _docs('SELECT * FROM docs WHERE cls = ? ORDER BY folder, name', [c.index]);

  void addReport(int at, String title, String body) => db.execute('INSERT INTO reports(at, title, body) VALUES (?, ?, ?)', [at, title, body]);

  List<({int at, String title, String body})> get reports => [
    for (final r in db.select('SELECT at, title, body FROM reports ORDER BY id DESC')) (at: r['at'] as int, title: r['title'] as String, body: r['body'] as String),
  ];

  ({String source, String label, String target, bool keep})? get job {
    final r = db.select('SELECT source, label, target, keep FROM job').firstOrNull;
    return r == null ? null : (source: r['source'] as String, label: r['label'] as String, target: r['target'] as String, keep: r['keep'] == 1);
  }

  void setJob(String source, String label, String target, bool keep) =>
      db.execute('INSERT OR REPLACE INTO job VALUES (1, ?, ?, ?, ?)', [source, label, target, keep ? 1 : 0]);

  void clearJob() => db.execute('DELETE FROM job');
}
