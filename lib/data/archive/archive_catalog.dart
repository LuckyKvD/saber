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

  static const _columns = 'blob, folder, name, size, sha, mtime, added, pages, withText, cls, version';

  void _migrate() {
    db.execute('''
      CREATE TABLE IF NOT EXISTS trash(
        id TEXT PRIMARY KEY, at INTEGER NOT NULL, blob TEXT NOT NULL, folder TEXT NOT NULL, name TEXT NOT NULL,
        size INTEGER NOT NULL, sha TEXT NOT NULL, mtime INTEGER NOT NULL, added INTEGER NOT NULL,
        pages INTEGER NOT NULL, withText INTEGER NOT NULL, cls INTEGER NOT NULL, version INTEGER NOT NULL);
    ''');
    db.execute('CREATE TABLE IF NOT EXISTS folders(path TEXT PRIMARY KEY)');
    db.execute('CREATE TABLE IF NOT EXISTS mirror(one INTEGER PRIMARY KEY CHECK(one = 1), source TEXT NOT NULL, label TEXT NOT NULL, target TEXT NOT NULL, keep INTEGER NOT NULL)');
    db.execute('CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v INTEGER NOT NULL)');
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

  /// Dokumente in [folder] mit genau diesem Inhalt (auch eine ältere Fassung zählt).
  List<ArchiveDoc> withSha(String sha, String folder) => [
    ..._docs('SELECT * FROM docs WHERE sha = ? AND folder = ?', [sha, folder]),
    ..._docs('SELECT docs.* FROM versions JOIN docs ON docs.id = versions.doc WHERE versions.sha = ? AND docs.folder = ?', [sha, folder]),
  ];

  void _transaction(void Function() body) {
    db.execute('BEGIN IMMEDIATE');
    try {
      body();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// In den Papierkorb: aus Liste und Suche verschwunden, Dateien bleiben.
  void trash(Iterable<String> ids, int at) => _transaction(() {
    for (final id in ids) {
      // Der Ordner bleibt, auch wenn sein letztes Dokument geht.
      _keep(byId(id)?.folder ?? '');
      db.execute('INSERT OR REPLACE INTO trash(id, at, $_columns) SELECT id, ?, $_columns FROM docs WHERE id = ?', [at, id]);
      db.execute('DELETE FROM fts WHERE rowid IN (SELECT rid FROM fmap WHERE doc = ?)', [id]);
      db.execute('DELETE FROM fmap WHERE doc = ?', [id]);
      db.execute('DELETE FROM docs WHERE id = ?', [id]);
    }
  });

  /// Zurück an den alten Platz; die Suche nimmt das Dokument wieder auf.
  void restore(Iterable<String> ids) => _transaction(() {
    for (final id in ids) {
      final d = _docs('SELECT * FROM trash WHERE id = ?', [id]).firstOrNull;
      if (d == null) continue;
      db.execute('INSERT OR REPLACE INTO docs(id, $_columns) SELECT id, $_columns FROM trash WHERE id = ?', [id]);
      db.execute('UPDATE docs SET name = ? WHERE id = ?', [freeName(d.folder, d.name, except: id), id]);
      db.execute('DELETE FROM trash WHERE id = ?', [id]);
    }
  });

  List<ArchiveDoc> get trashed => _docs('SELECT * FROM trash ORDER BY at DESC, folder, name');

  /// Kennungen aller Dateien eines Dokuments (alle Fassungen).
  List<String> blobsOf(ArchiveDoc d) => {
    d.blob,
    for (final r in db.select('SELECT blob FROM versions WHERE doc = ?', [d.id])) r['blob'] as String,
  }.toList();

  /// Endgültig vergessen (die Dateien löscht der Aufrufer vorher).
  void forget(String id) => _transaction(() {
    for (final t in ['trash', 'docs']) {
      db.execute('DELETE FROM $t WHERE id = ?', [id]);
    }
    for (final t in ['versions', 'pages', 'sources']) {
      db.execute('DELETE FROM $t WHERE doc = ?', [id]);
    }
  });

  /// Zeitpunkt des letzten vollständigen verschlüsselten Exports (ms).
  int? get lastExport => db.select("SELECT v FROM kv WHERE k = 'export'").firstOrNull?['v'] as int?;
  set lastExport(int? at) => db.execute("INSERT OR REPLACE INTO kv VALUES ('export', ?)", [at]);
  int addedSince(int at) => db.select('SELECT count(*) FROM docs WHERE added > ?', [at]).first.columnAt(0) as int;

  /// Alles aus dem Katalog; Schlüssel und Einstellungen liegen woanders und bleiben.
  void wipe() {
    _transaction(() {
      for (final t in ['fts', 'fmap', 'words', 'docs', 'trash', 'versions', 'pages', 'sources', 'reports', 'job', 'kv', 'folders', 'mirror']) {
        db.execute('DELETE FROM $t');
      }
    });
    db.execute('VACUUM');
  }

  ({int size, int mtime, String doc})? source(String source, String rel) {
    final r = db.select('SELECT size, mtime, doc FROM sources WHERE source = ? AND rel = ?', [source, rel]).firstOrNull;
    return r == null ? null : (size: r['size'] as int, mtime: r['mtime'] as int, doc: r['doc'] as String);
  }

  void rememberSource(String source, String rel, int size, int mtime, String doc) =>
      db.execute('INSERT OR REPLACE INTO sources VALUES (?, ?, ?, ?, ?)', [source, rel, size, mtime, doc]);

  bool nameTaken(String folder, String name, {String except = ''}) =>
      db.select('SELECT 1 FROM docs WHERE folder = ? AND name = ? AND id <> ? LIMIT 1', [folder, name, except]).isNotEmpty;

  /// „Name (2).pdf“, wenn es „Name.pdf“ im Ordner schon gibt.
  String freeName(String folder, String name, {String except = ''}) {
    if (!nameTaken(folder, name, except: except)) return name;
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var i = 2;
    while (nameTaken(folder, '$stem ($i)$ext', except: except)) {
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
    for (final path in _explicit) {
      if (path.startsWith(prefix)) sub.putIfAbsent(path.substring(prefix.length).split('/').first, () => 0);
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

  List<String> get folders => {
    for (final r in db.select("SELECT DISTINCT folder FROM docs WHERE folder <> ''")) r['folder'] as String,
    ..._explicit,
  }.toList()..sort();

  List<String> get _explicit => [for (final r in db.select('SELECT path FROM folders')) r['path'] as String];

  void _keep(String path) {
    if (path.isNotEmpty) db.execute('INSERT OR IGNORE INTO folders VALUES (?)', [path]);
  }

  static bool _inside(String path, String folder) => path == folder || path.startsWith('$folder/');

  /// Gibt es den Ordner (angelegt oder mit Dokumenten)?
  bool hasFolder(String path) => folders.any((f) => _inside(f, path));

  void createFolder(String path) => _keep(path);

  void renameDoc(String id, String name) {
    final d = byId(id);
    if (d != null) db.execute('UPDATE docs SET name = ? WHERE id = ?', [freeName(d.folder, name, except: id), id]);
  }

  void moveDocs(Iterable<String> ids, String target) => _transaction(() {
    for (final id in ids) {
      final d = byId(id);
      if (d == null || d.folder == target) continue;
      _keep(d.folder);
      db.execute('UPDATE docs SET folder = ?, name = ? WHERE id = ?', [target, freeName(target, d.name, except: id), id]);
    }
  });

  /// Ordner samt Inhalt an [to] (voller neuer Pfad). Nie in sich selbst.
  void moveFolder(String from, String to) {
    if (from.isEmpty || to.isEmpty || _inside(to, from)) return;
    _transaction(() {
      String moved(String path) => '$to${path.substring(from.length)}';
      for (final d in under(from)) {
        final folder = moved(d.folder);
        db.execute('UPDATE docs SET folder = ?, name = ? WHERE id = ?', [folder, freeName(folder, d.name, except: d.id), d.id]);
      }
      // Auch der Papierkorb zieht mit, damit Zurückholen richtig landet.
      for (final d in trashed) {
        if (_inside(d.folder, from)) db.execute('UPDATE trash SET folder = ? WHERE id = ?', [moved(d.folder), d.id]);
      }
      final there = _explicit.where((p) => _inside(p, from)).toList();
      for (final p in there) {
        db.execute('DELETE FROM folders WHERE path = ?', [p]);
        _keep(moved(p));
      }
      _keep(to);
    });
  }

  /// Entfernt die Ordner selbst; die Dokumente legt der Aufrufer vorher in den Papierkorb.
  void removeFolder(String path) {
    for (final p in _explicit.where((p) => _inside(p, path)).toList()) {
      db.execute('DELETE FROM folders WHERE path = ?', [p]);
    }
  }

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

  /// Der gemerkte Ordner für „Ordner abgleichen“.
  ({String source, String label, String target, bool keep})? get mirror {
    final r = db.select('SELECT source, label, target, keep FROM mirror').firstOrNull;
    return r == null ? null : (source: r['source'] as String, label: r['label'] as String, target: r['target'] as String, keep: r['keep'] == 1);
  }

  void setMirror(String source, String label, String target, bool keep) =>
      db.execute('INSERT OR REPLACE INTO mirror VALUES (1, ?, ?, ?, ?)', [source, label, target, keep ? 1 : 0]);

  List<({String rel, String doc})> sourcesOf(String source) => [
    for (final r in db.select('SELECT rel, doc FROM sources WHERE source = ? ORDER BY rel', [source])) (rel: r['rel'] as String, doc: r['doc'] as String),
  ];

  void forgetSource(String source, String rel) => db.execute('DELETE FROM sources WHERE source = ? AND rel = ?', [source, rel]);

  /// Umbenennen und Verschieben in einem Schritt.
  void place(String id, String folder, String name) {
    final d = byId(id);
    if (d == null) return;
    _keep(d.folder);
    db.execute('UPDATE docs SET folder = ?, name = ? WHERE id = ?', [folder, freeName(folder, name, except: id), id]);
  }
}
