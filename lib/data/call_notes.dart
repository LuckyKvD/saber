import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:saber/components/pip_scope.dart';
import 'package:saber/data/call_list.dart' show numberTail;
import 'package:saber/data/call_log.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/quick_note.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';

/// Nummer, Name und Beginn eines Gesprächs.
class CallInfo {
  const CallInfo({required this.number, required this.name, required this.start});

  final String number;
  final String name;
  final DateTime start;

  /// Anzeigename: Name, sonst Nummer, sonst „unbekannt“.
  String get label {
    final n = name.trim();
    if (n.isNotEmpty) return n;
    return number.trim().isEmpty ? 'unbekannt' : number.trim();
  }
}

/// Verbindung zwischen einem Anruf (Nummer-Ende und Beginn) und einer Seite im Notizbuch „Anrufnotizen“.
class CallNoteLink {
  const CallNoteLink({required this.tail, required this.start, required this.page, required this.bookmark});

  /// Letzte Ziffern der Nummer (wie in der Anrufliste), leer bei unbekannter Nummer.
  final String tail;

  /// Beginn des Gesprächs in ms seit 1970.
  final int start;

  /// Seite (ab 0) beim Anlegen. Verschiebt man Seiten, kann der Sprung daneben landen.
  final int page;

  /// Lesezeichen-Text der Seite; daran erkennt Feder die richtige Seite wieder.
  final String bookmark;

  Map<String, Object?> toJson() => {'n': tail, 't': start, 'p': page, 'b': bookmark};

  static CallNoteLink? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = j['t'];
    final p = j['p'];
    if (t is! int || p is! int || p < 0) return null;
    return CallNoteLink(tail: (j['n'] as String?) ?? '', start: t, page: p, bookmark: (j['b'] as String?) ?? '');
  }
}

/// Feder: Notizen zu Telefongesprächen (Version 1.55.0). Alle Notizen stehen im Notizbuch [notebook], pro Gespräch eine Seite
/// mit Kopfzeile („Anruf von …“) und einem Lesezeichen. Die Verbindung Anruf → Seite liegt in einer eigenen
/// Datei je Gerät (`/_Anrufe/anrufe.<Gerät>.json`, lokal verschlüsselt, läuft durch den normalen Abgleich).
/// Das Notizformat selbst bleibt unverändert.
abstract class CallNotes {
  static final _log = Logger('CallNotes');

  static const notebook = '/Anrufnotizen';
  static const dirName = '_Anrufe';
  static const version = 1;
  static const maxLinks = 2000;

  /// Zählt hoch, wenn sich Verbindungen ändern (Anzeigen können darauf hören).
  static final changes = ValueNotifier<int>(0);

  static List<CallNoteLink> _links = [];
  static CallInfo? _pending;
  static Object? _liveOwner;
  static String? _livePath;
  static void Function(CallInfo)? _live;
  static void Function(int page)? _liveJump;

  // ------------------------------------------------------------------ Text

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String dateLabel(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

  /// Kopfzeile auf der Seite.
  static String headerFor(CallInfo c) {
    final n = c.name.trim();
    final num = c.number.trim();
    final who = n.isNotEmpty ? (num.isNotEmpty ? '$n ($num)' : n) : (num.isNotEmpty ? num : 'unbekannt');
    return 'Anruf von $who · ${dateLabel(c.start)}';
  }

  /// Lesezeichen (Inhaltsverzeichnis des Notizbuchs): kurz, mit Datum.
  static String bookmarkFor(CallInfo c) {
    final d = c.start;
    return 'Anruf ${_two(d.day)}.${_two(d.month)}. ${_two(d.hour)}:${_two(d.minute)} ${c.label}';
  }

  // --------------------------------------------------------------- Zuordnung

  /// Zwei Beginn-Zeiten gelten als dasselbe Gespräch, wenn sie so nah beieinander liegen
  /// (Anrufliste und Anrufdienst messen den Beginn geringfügig verschieden).
  static const matchWindow = Duration(minutes: 5);

  static bool sameCall(CallNoteLink l, String number, DateTime start) {
    final tail = numberTail(number);
    if (l.tail != tail) return false;
    return (l.start - start.millisecondsSinceEpoch).abs() <= matchWindow.inMilliseconds;
  }

  /// Verbindung für einen Eintrag der Anrufliste (sofort, aus dem Speicher).
  static CallNoteLink? linkFor(CallEntry e) {
    for (final l in _links) {
      if (!_gone.contains(l.start) && sameCall(l, e.number, e.date)) return l;
    }
    return null;
  }

  static CallNoteLink? existing(CallInfo c) {
    for (final l in _links) {
      if (sameCall(l, c.number, c.start)) return l;
    }
    return null;
  }

  // ------------------------------------------------------- Gibt es die Seite noch?

  /// Verbindungen (Beginn des Gesprächs), deren Seite gelöscht wurde.
  static final _gone = <int>{};
  static StreamSubscription<FileOperation>? _watch;
  static Timer? _watchTimer;

  /// Behält nur Verbindungen, zu denen es noch eine Seite gibt, und setzt deren heutige Seitenzahl ein.
  /// Eine Seite gilt als vorhanden, wenn ihr Lesezeichen passt oder ihre Kopfzeile Datum und Uhrzeit des Gesprächs trägt.
  static List<CallNoteLink> resolve(List<CallNoteLink> links, List<({String? bookmark, String text})> pages) {
    final out = <CallNoteLink>[];
    for (final l in links) {
      var i = l.bookmark.isEmpty ? -1 : pages.indexWhere((p) => p.bookmark == l.bookmark);
      if (i < 0) {
        final date = dateLabel(DateTime.fromMillisecondsSinceEpoch(l.start));
        i = pages.indexWhere((p) => p.text.contains(date));
      }
      if (i >= 0) out.add(CallNoteLink(tail: l.tail, start: l.start, page: i, bookmark: pages[i].bookmark ?? ''));
    }
    return out;
  }

  /// Seiten des Notizbuchs; leer, wenn es gelöscht wurde; `null`, wenn es sich nicht lesen lässt.
  static Future<List<({String? bookmark, String text})>?> _readPages() async {
    try {
      if (!FileManager.doesFileExist('$notebook${Editor.extension}')) return const [];
      final info = await EditorCoreInfo.loadFromFilePath(notebook);
      if (info.readOnly && info.pages.isEmpty) return null;
      return [
        for (final p in info.pages)
          (bookmark: p.bookmark, text: [for (final b in p.textBoxes) b.quill.controller.document.toPlainText()].join(' ')),
      ];
    } on Object catch (e) {
      _log.warning('Anrufnotizen nicht prüfbar: $e');
      return null;
    }
  }

  @visibleForTesting
  static Future<List<({String? bookmark, String text})>?> Function()? pagesReader;

  /// Nur die Verbindungen, deren Notiz es noch gibt. Gelöscht wird dabei nichts (die Seite kann noch
  /// per Abgleich unterwegs sein); sie werden nur nicht angezeigt.
  static Future<List<CallNoteLink>> existingOnly(List<CallNoteLink> links) async {
    if (links.isEmpty) return links;
    final pages = await (pagesReader ?? _readPages)();
    if (pages == null) return links;
    final out = resolve(links, pages);
    final alive = {for (final l in out) l.start};
    var changed = false;
    for (final l in links) {
      changed = (alive.contains(l.start) ? _gone.remove(l.start) : _gone.add(l.start)) || changed;
    }
    if (changed) changes.value++;
    return out;
  }

  // ----------------------------------------------------------------- Datei

  static String encode(List<CallNoteLink> links) => jsonEncode({'v': version, 'links': [for (final l in links) l.toJson()]});

  static List<CallNoteLink>? tryParse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['v'] is! int || (j['v'] as int) > version) return null;
      final out = <CallNoteLink>[];
      for (final e in (j['links'] as List? ?? const [])) {
        final l = CallNoteLink.fromJson(e);
        if (l != null) out.add(l);
      }
      return out;
    } on Object {
      return null;
    }
  }

  static String get _ownFile => '/$dirName/anrufe.${PdfStateSync.deviceId}.json';

  /// Beim Start: eigene Verbindungen laden.
  static Future<void> load() async {
    try {
      final bytes = await FileManager.readFile(_ownFile);
      if (bytes == null || bytes.isEmpty) return;
      final l = tryParse(utf8.decode(bytes));
      if (l == null) return;
      _links = l;
      changes.value++;
      _watch ??= FileManager.fileWriteStream.stream.listen((op) {
        if (!op.filePath.startsWith('$notebook${Editor.extension}')) return;
        _watchTimer?.cancel();
        _watchTimer = Timer(const Duration(seconds: 3), () => unawaited(existingOnly(_links)));
      });
      await existingOnly(_links);
    } on Object catch (e) {
      _log.warning('Anruf-Notizen nicht lesbar: $e');
    }
  }

  /// Verbindungen aller Geräte: die eigenen und die per Abgleich gekommenen Dateien der anderen.
  static Future<List<CallNoteLink>> allLinks() async {
    final out = [..._links];
    try {
      final dir = Directory('${FileManager.documentsDirectory}/$dirName');
      if (!dir.existsSync()) return out;
      await for (final f in dir.list()) {
        final name = f.path.split(RegExp(r'[/\\]')).last;
        if (f is! File || !name.startsWith('anrufe.') || !name.endsWith('.json')) continue;
        if ('/$dirName/$name' == _ownFile) continue;
        final bytes = await FileManager.readFile('/$dirName/$name');
        if (bytes == null || bytes.isEmpty) continue;
        for (final l in tryParse(utf8.decode(bytes)) ?? const <CallNoteLink>[]) {
          if (!out.any((x) => x.tail == l.tail && x.start == l.start)) out.add(l);
        }
      }
    } on Object catch (e) {
      _log.warning('Anruf-Notizen anderer Geräte nicht lesbar: $e');
    }
    return out;
  }

  /// Verknüpfungen dieses Geräts entfernen, die [deleted] meldet (Löschen je Kontakt). Die Seiten bleiben.
  static Future<void> removeDeleted(bool Function(String tail, int start) deleted) async {
    final bytes = await FileManager.readFile(_ownFile);
    if (bytes == null || bytes.isEmpty) return;
    final old = tryParse(utf8.decode(bytes, allowMalformed: true));
    if (old == null) return;
    final kept = [
      for (final l in old)
        if (!deleted(l.tail, l.start)) l,
    ];
    if (kept.length == old.length) return;
    _links = kept;
    changes.value++;
    await FileManager.writeFile(_ownFile, utf8.encode(encode(kept)), awaitWrite: true);
  }

  static Future<void> record(CallInfo c, int page, String bookmark) async {
    final tail = numberTail(c.number);
    final start = c.start.millisecondsSinceEpoch;
    final l = [
      for (final x in _links)
        // Alte Verbindungen auf dieselbe Seite ersetzt die neue.
        if (x.tail != tail || (x.start != start && (bookmark.isEmpty || x.bookmark != bookmark))) x,
      CallNoteLink(tail: tail, start: start, page: page, bookmark: bookmark),
    ];
    if (l.length > maxLinks) l.removeRange(0, l.length - maxLinks);
    _links = l;
    changes.value++;
    try {
      await FileManager.writeFile(_ownFile, utf8.encode(encode(_links)), awaitWrite: true);
    } on Object catch (e) {
      _log.warning('Anruf-Notizen nicht gespeichert: $e');
    }
  }

  // ------------------------------------------------------------- Ablauf

  /// „Notiz“-Taste im Anrufbildschirm oder in der Mini-Leiste: Notizbuch öffnen, neue Seite zum laufenden Gespräch.
  static Future<void> start(void Function(String path) openNotebook) async {
    final info = await activeInfo();
    final live = _live;
    if (live != null && _livePath == notebook) {
      // Das Notizbuch ist schon offen: Seite dort anlegen, nichts zweimal öffnen.
      live(info);
      return;
    }
    _pending = info;
    openNotebook(notebook);
  }

  /// Nachträglich eine Notiz zu einem früheren Gespräch anlegen (Kopfzeile und Verbindung wie während des Anrufs).
  /// Kehrt zurück, wenn das Notizbuch wieder zu ist.
  static Future<void> addFor(BuildContext context, CallInfo info) async {
    final live = _live;
    if (live != null && _livePath == notebook) {
      // Das Notizbuch ist darunter schon offen: nicht zweimal öffnen.
      final messenger = ScaffoldMessenger.maybeOf(context);
      live(info);
      messenger?.showSnackBar(const SnackBar(content: Text('Die Seite wurde im geöffneten Notizbuch angelegt.')));
      // Aus einem Fenster: verkleinern, damit man das Notizbuch dahinter sieht.
      PipScope.maybeOf(context)?.minimize();
      return;
    }
    _pending = info;
    await _show(context);
  }

  /// Das laufende Gespräch; ohne Angaben (z. B. Gespräch gerade beendet) die aktuelle Zeit ohne Nummer.
  static Future<CallInfo> activeInfo() async {
    final m = await QuickNote.activeCall();
    if (m == null) return CallInfo(number: '', name: '', start: DateTime.now());
    final s = (m['start'] as num?)?.toInt() ?? 0;
    return CallInfo(
      number: (m['number'] as String?) ?? '',
      name: (m['name'] as String?) ?? '',
      start: s > 0 ? DateTime.fromMillisecondsSinceEpoch(s) : DateTime.now(),
    );
  }

  /// Der Editor holt beim Öffnen des Notizbuchs das wartende Gespräch ab.
  static CallInfo? takePending(String path) {
    if (path != notebook) return null;
    final p = _pending;
    _pending = null;
    return p;
  }

  /// Offener Editor des Notizbuchs: legt Seiten für neue Gespräche an.
  static void attach(String path, Object owner, void Function(CallInfo) fn, {void Function(int page)? jump}) {
    if (path != notebook) return;
    _liveOwner = owner;
    _livePath = path;
    _live = fn;
    _liveJump = jump;
  }

  static void detach(Object owner) {
    if (!identical(_liveOwner, owner)) return;
    _liveOwner = null;
    _livePath = null;
    _live = null;
    _liveJump = null;
  }

  /// Öffnet das Notizbuch: in einem schwebenden Fenster darin (sonst läge es unsichtbar darunter), sonst als Seite der App.
  static Future<void> _show(BuildContext context, {int? page}) async {
    final pip = PipScope.maybeOf(context);
    if (pip == null) {
      await GoRouter.of(context).push(page == null ? RoutePaths.editFilePath(notebook) : RoutePaths.editFilePathPage(notebook, page));
      return;
    }
    pip.setLarge(true);
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Editor(path: notebook, initialPage: page, inSplit: true)));
    } finally {
      pip.setLarge(false);
    }
  }

  /// Notizbuch bei der Seite des Gesprächs öffnen.
  static void open(BuildContext context, CallEntry e) {
    final l = linkFor(e);
    if (l == null) return;
    unawaited(openNote(context, l));
  }

  static String? _jump;

  /// Wie [open]. Gibt es die Seite nicht mehr, bleibt Feder stehen und sagt das. Kehrt zurück, wenn das Notizbuch wieder zu ist.
  static Future<void> openNote(BuildContext context, CallNoteLink link) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final found = await existingOnly([link]);
    if (found.isEmpty) {
      messenger?.showSnackBar(const SnackBar(content: Text('Diese Notiz wurde gelöscht.')));
      return;
    }
    if (!context.mounted) return;
    final pip = PipScope.maybeOf(context);
    if (pip != null && _livePath == notebook && _liveJump != null) {
      // Schon dahinter geöffnet: kein zweites Mal öffnen (sonst überschreiben sich die beiden).
      _liveJump!(found.first.page);
      pip.minimize();
      return;
    }
    _jump = found.first.bookmark.isEmpty ? null : found.first.bookmark;
    await _show(context, page: found.first.page);
  }

  /// Seite, zu der der gerade geöffnete Editor springen soll: die mit dem Lesezeichen der
  /// angetippten Notiz, sonst `null` (dann gilt die gespeicherte Seitenzahl).
  static int? takeJump(String path, List<String?> bookmarks) {
    if (path != notebook) return null;
    final mark = _jump;
    _jump = null;
    if (mark == null) return null;
    final i = bookmarks.indexOf(mark);
    return i < 0 ? null : i;
  }

  @visibleForTesting
  static void setLinksForTest(List<CallNoteLink> l) => _links = l;

  @visibleForTesting
  static void resetForTest() {
    _links = [];
    _pending = null;
    _jump = null;
    _gone.clear();
    pagesReader = null;
    _liveOwner = null;
    _livePath = null;
    _live = null;
    _liveJump = null;
  }
}
