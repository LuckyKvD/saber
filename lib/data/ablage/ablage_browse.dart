import 'package:saber/data/ablage/ablage_store.dart';

/// Nach welchem Merkmal die Dateien eines Ordners sortiert werden.
enum AblageSort {
  name('Name'),
  type('Typ'),
  modified('Geändert'),
  added('Abgelegt am'),
  size('Größe');

  const AblageSort(this.label);
  final String label;
}

/// Ein Unterordner in der Ansicht.
class AblageFolderEntry {
  const AblageFolderEntry({required this.name, required this.path, required this.count, required this.latest});

  /// Anzeigename (letzter Teil des Pfades).
  final String name;

  /// Voller Pfad mit `/`.
  final String path;

  /// Zahl aller Dokumente in diesem Ordner und darunter.
  final int count;

  /// Jüngste Änderung darin (für die Sortierung nach Datum).
  final int latest;
}

/// Inhalt eines Ordners (oder Suchtreffer).
class AblageListing {
  const AblageListing({required this.folders, required this.files});
  final List<AblageFolderEntry> folders;
  final List<AblageDoc> files;
}

/// Reine Logik der Dateimanager-Ansicht der Ablage (ohne Oberfläche, gut testbar).
abstract class AblageBrowse {
  /// Fester Ordner für alles, was von außen kommt („Teilen mit Feder“).
  static const inbox = 'Eingang';

  /// Leere Datei, die einen sonst leeren Ordner am Leben hält (Ordner existieren in der Ablage nur über ihre Dateien).
  /// Sie wird nie angezeigt und nicht mitgezählt.
  static const folderMarker = '.feder-ordner';
  static bool isMarker(AblageDoc d) => d.name == folderMarker;

  /// Dateiendung in Kleinbuchstaben ohne Punkt; leer, wenn keine.
  static String extOf(String name) {
    final i = name.lastIndexOf('.');
    if (i <= 0 || i == name.length - 1) return '';
    return name.substring(i + 1).toLowerCase();
  }

  /// Gruppe für Anzeige und Sortierung nach Typ.
  static String typeLabel(String name) {
    switch (extOf(name)) {
      case 'pdf':
        return 'PDF';
      case 'fdoc':
        return 'Feder-Dokument';
      case 'fpres':
        return 'Feder-Präsentation';
      case 'ftab':
        return 'Feder-Tabelle';
      case 'sbn2' || 'sbn' || 'sba' || 'fba':
        return 'Notiz';
      case 'doc' || 'docx' || 'odt' || 'rtf':
        return 'Textdokument';
      case 'xls' || 'xlsx' || 'ods' || 'csv':
        return 'Tabelle';
      case 'ppt' || 'pptx' || 'odp':
        return 'Präsentation';
      case 'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' || 'bmp' || 'heic' || 'svg':
        return 'Bild';
      case 'mp3' || 'm4a' || 'ogg' || 'opus' || 'wav' || 'flac' || 'aac':
        return 'Audio';
      case 'mp4' || 'mkv' || 'avi' || 'mov' || 'webm' || '3gp':
        return 'Video';
      case 'zip' || '7z' || 'rar' || 'tar' || 'gz':
        return 'Archiv';
      case 'txt' || 'md' || 'log' || 'json' || 'xml' || 'html':
        return 'Text';
      case 'epub' || 'mobi':
        return 'E-Book';
      default:
        return 'Datei';
    }
  }

  static String parentOf(String folder) {
    final i = folder.lastIndexOf('/');
    return i < 0 ? '' : folder.substring(0, i);
  }

  static String join(String folder, String name) => folder.isEmpty ? name : '$folder/$name';

  /// Prüft einen Ordnernamen; gibt den bereinigten Namen zurück oder `null`, wenn er nicht geht.
  static String? cleanFolderName(String raw) {
    final n = raw.trim();
    if (n.isEmpty || n == '.' || n == '..' || n.length > 100) return null;
    if (n.contains('/') || n.contains('\\') || n.contains(RegExp(r'[\u0000-\u001f]'))) return null;
    return n;
  }

  /// Prüft einen Dateinamen; gibt den bereinigten Namen zurück oder `null`.
  static String? cleanFileName(String raw) => cleanFolderName(raw);

  /// Freier Name im Ordner: „name.ext“, sonst „name (2).ext“, „name (3).ext“ …
  static String uniqueName(Iterable<String> existing, String name) {
    final taken = {for (final e in existing) e.toLowerCase()};
    if (!taken.contains(name.toLowerCase())) return name;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 2;; i++) {
      final c = '$base ($i)$ext';
      if (!taken.contains(c.toLowerCase())) return c;
    }
  }

  /// Alle vorhandenen Ordnerpfade (mit allen Zwischenstufen), dazu den Eingang.
  static List<String> allFolders(Iterable<AblageDoc> docs) {
    final out = <String>{inbox};
    for (final d in docs) {
      var f = d.folder;
      while (f.isNotEmpty) {
        out.add(f);
        f = parentOf(f);
      }
    }
    return out.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  static int _stamp(AblageDoc d) => d.modified != 0 ? d.modified : d.addedAt;

  static int Function(AblageDoc, AblageDoc) _comparator(AblageSort sort) {
    int byName(AblageDoc a, AblageDoc b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
    int then(int c, AblageDoc a, AblageDoc b) => c != 0 ? c : byName(a, b);
    return switch (sort) {
      AblageSort.name => byName,
      AblageSort.type => (a, b) => then(typeLabel(a.name).compareTo(typeLabel(b.name)), a, b),
      AblageSort.modified => (a, b) => then(_stamp(a).compareTo(_stamp(b)), a, b),
      AblageSort.added => (a, b) => then(a.addedAt.compareTo(b.addedAt), a, b),
      AblageSort.size => (a, b) => then(a.size.compareTo(b.size), a, b),
    };
  }

  /// Sortiert Dateien; [ascending] false = umgekehrt.
  static List<AblageDoc> sortFiles(Iterable<AblageDoc> files, AblageSort sort, {bool ascending = true}) {
    final l = files.toList()..sort(_comparator(sort));
    return ascending ? l : l.reversed.toList();
  }

  /// Inhalt von [folder]: Unterordner und Dateien. Ordner stehen immer vor den Dateien.
  /// Mit [query] wird in der ganzen Ablage nach Name und Ordnerpfad gesucht (nur Dateien).
  /// Der Eingang steht auf oberster Ebene immer da, auch wenn er leer ist.
  static AblageListing list(
    List<AblageDoc> docs,
    String folder, {
    AblageSort sort = AblageSort.name,
    bool ascending = true,
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      final hits = docs.where((d) => !isMarker(d) && d.path.toLowerCase().contains(q));
      return AblageListing(folders: const [], files: sortFiles(hits, sort, ascending: ascending));
    }
    final counts = <String, int>{};
    final latest = <String, int>{};
    final files = <AblageDoc>[];
    final prefix = folder.isEmpty ? '' : '$folder/';
    for (final d in docs) {
      if (d.folder == folder) {
        if (!isMarker(d)) files.add(d);
      } else if (prefix.isEmpty ? d.folder.isNotEmpty : d.folder.startsWith(prefix)) {
        final rest = d.folder.substring(prefix.length);
        final first = rest.contains('/') ? rest.substring(0, rest.indexOf('/')) : rest;
        counts[first] = (counts[first] ?? 0) + (isMarker(d) ? 0 : 1);
        final t = _stamp(d);
        if (!isMarker(d) && t > (latest[first] ?? 0)) latest[first] = t;
      }
    }
    if (folder.isEmpty) counts.putIfAbsent(inbox, () => 0);
    final folders = [
      for (final e in counts.entries) AblageFolderEntry(name: e.key, path: join(folder, e.key), count: e.value, latest: latest[e.key] ?? 0),
    ];
    folders.sort((a, b) {
      if (folder.isEmpty && a.name == inbox) return -1;
      if (folder.isEmpty && b.name == inbox) return 1;
      final c = sort == AblageSort.name && !ascending
          ? b.name.toLowerCase().compareTo(a.name.toLowerCase())
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return c;
    });
    return AblageListing(folders: folders, files: sortFiles(files, sort, ascending: ascending));
  }

  /// Alle Dokumente in [folder] und darunter.
  static List<AblageDoc> docsUnder(List<AblageDoc> docs, String folder) => [
    for (final d in docs)
      if (d.folder == folder || d.folder.startsWith('$folder/')) d,
  ];

  /// Neuer Ordnerpfad eines Dokuments, wenn der Ordner [from] nach [to] verschoben oder umbenannt wird.
  static String rebase(String docFolder, String from, String to) =>
      docFolder == from ? to : join(to, docFolder.substring(from.length + 1));

  /// Darf [folder] nach [target] verschoben werden? Nicht in sich selbst und nicht in einen eigenen Unterordner.
  static bool canMoveFolder(String folder, String target) => target != folder && !target.startsWith('$folder/') && parentOf(folder) != target;
}
