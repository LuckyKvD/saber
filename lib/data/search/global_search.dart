import 'dart:math';

import 'package:saber/data/search/global_query.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/tasks/contact_search.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Woher ein Treffer der Gesamtsuche kommt (Quelle, nach der die Ergebnisse gruppiert werden).
enum GlobalKind {
  ablage('Ablage'),
  termin('Termine'),
  aufgabe('Aufgaben'),
  kontakt('Kontakte'),
  mail('Mail'),
  film('Filme'),
  pdf('Lesestube');

  const GlobalKind(this.label);
  final String label;
}

/// Ein Treffer der Gesamtsuche.
class GlobalHit {
  const GlobalHit({required this.kind, required this.title, required this.subtitle, required this.score, this.fuzzy = false, this.ref, this.snippet = ''});
  final GlobalKind kind;
  final String title;
  final String subtitle;

  /// Ausschnitt aus dem Inhalt (nur Ablage), sonst leer.
  final String snippet;
  final int score;

  /// Gefunden trotz Tippfehler.
  final bool fuzzy;

  /// Das Ding selbst (Termin, Aufgabe, Kontakt, Kopfzeile, Dokument-ID) zum Öffnen.
  final Object? ref;
}

/// Vergleicht Suchwörter mit Feldern: Groß-/Kleinschreibung, Akzente und Umlaut-Schreibweisen sind egal (wie in der Ablage),
/// die Eingabe folgt [GlobalQuery] (UND, ODER, NICHT). In der zweiten Runde ([fuzzy]) sind Tippfehler erlaubt.
class GlobalMatcher {
  GlobalMatcher(String query) : alternatives = GlobalQuery.parse(query, AblageSearchIndex.fold);

  final List<GlobalQuery> alternatives;

  /// Alle gesuchten Wörter (ohne die ausgeschlossenen).
  List<String> get terms => [for (final q in alternatives) ...q.terms];

  bool get isEmpty => alternatives.isEmpty;

  /// Hat die zweite Runde überhaupt etwas zu tun (ein Wort mit mindestens 5 Buchstaben)?
  bool get canFuzzy => terms.any((t) => AblageSearchIndex.allowedTypos(t.length) > 0);

  /// Punkte oder `null`, wenn keine Alternative passt. [primary] sind die wichtigen Felder (Titel, Name, Betreff).
  ({int score, bool fuzzy})? match(List<String> primary, List<String> secondary, {bool fuzzy = false}) {
    if (alternatives.isEmpty) return null;
    final p = [for (final f in primary) AblageSearchIndex.fold(f)];
    final s = [for (final f in secondary) AblageSearchIndex.fold(f)];
    ({int score, bool fuzzy})? best;
    for (final q in alternatives) {
      if (q.without.any((t) => p.any((f) => f.contains(t)) || s.any((f) => f.contains(t)))) continue;
      final r = _all(q.terms, p, s, fuzzy);
      if (r != null && (best == null || r.score > best.score)) best = r;
    }
    return best;
  }

  ({int score, bool fuzzy})? _all(List<String> terms, List<String> p, List<String> s, bool fuzzy) {
    var score = 0;
    var typo = false;
    List<String>? tokens;
    for (final t in terms) {
      if (p.any((f) => f.contains(t))) {
        score += 50;
      } else if (s.any((f) => f.contains(t))) {
        score += 10;
      } else if (fuzzy && AblageSearchIndex.allowedTypos(t.length) > 0) {
        tokens ??= [
          for (final f in [...p, ...s]) ...f.split(AblageSearchIndex.splitter).where((w) => w.length >= 3),
        ];
        final max = AblageSearchIndex.allowedTypos(t.length);
        var ok = false;
        for (final w in tokens) {
          if (AblageSearchIndex.distance(t, w, max) <= max) {
            ok = true;
            break;
          }
        }
        if (!ok) return null;
        score += 5;
        typo = true;
      } else {
        return null;
      }
    }
    return (score: score, fuzzy: typo);
  }
}

/// Film oder Serie aus der Filmbibliothek (nur die Angaben, die die Suche braucht).
class GlobalFilm {
  const GlobalFilm({required this.key, required this.title, this.alt = const [], this.year, this.isSeries = false, this.overview = '', this.genres = const [], this.files = const []});
  final String key, title, overview;
  final List<String> alt, genres, files;
  final int? year;
  final bool isSeries;
}

/// PDF oder EPUB aus der Lesestube.
class GlobalBook {
  const GlobalBook({required this.key, required this.title, this.folder = '', this.root = '', this.epub = false});
  final String key, title, folder, root;
  final bool epub;
}

String _two(int v) => v.toString().padLeft(2, '0');
String _date(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}';
String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Reine Suchfunktionen je Quelle (ohne Netz, ohne Oberfläche, gut testbar).
abstract class GlobalSources {
  const GlobalSources._();

  static List<GlobalHit> tasks(GlobalMatcher m, Iterable<DavTask> tasks, {bool fuzzy = false}) {
    final out = <GlobalHit>[];
    for (final t in tasks) {
      final r = m.match([t.title], [t.description ?? '', t.list ?? '', ...t.tags], fuzzy: fuzzy);
      if (r == null) continue;
      final due = t.due;
      out.add(GlobalHit(
        kind: GlobalKind.aufgabe,
        title: t.title,
        subtitle: [if (t.list != null && t.list!.isNotEmpty) t.list!, if (due != null) 'fällig ${_date(due)}'].join(' · '),
        score: r.score,
        fuzzy: r.fuzzy,
        ref: t,
      ));
    }
    return out;
  }

  static List<GlobalHit> contacts(GlobalMatcher m, Iterable<DavContact> contacts, {bool fuzzy = false}) {
    final out = <GlobalHit>[];
    for (final c in contacts) {
      final r = m.match([c.name], ContactSearch.others(c), fuzzy: fuzzy);
      if (r == null) continue;
      out.add(GlobalHit(
        kind: GlobalKind.kontakt,
        title: c.name,
        subtitle: [if (c.phones.isNotEmpty) c.phones.first.number, if (c.emails.isNotEmpty) c.emails.first].join(' · '),
        score: r.score,
        fuzzy: r.fuzzy,
        ref: c,
      ));
    }
    return out;
  }

  static List<GlobalHit> films(GlobalMatcher m, Iterable<GlobalFilm> films, {bool fuzzy = false}) {
    final out = <GlobalHit>[];
    for (final f in films) {
      final r = m.match([f.title, ...f.alt], [f.overview, ...f.genres, ...f.files, if (f.year != null) '${f.year}'], fuzzy: fuzzy);
      if (r == null) continue;
      out.add(GlobalHit(
        kind: GlobalKind.film,
        title: f.title,
        subtitle: [if (f.isSeries) 'Serie' else 'Film', if (f.year != null) '${f.year}', if (f.genres.isNotEmpty) f.genres.take(2).join(', ')].join(' · '),
        score: r.score,
        fuzzy: r.fuzzy,
        ref: f,
      ));
    }
    return out;
  }

  static List<GlobalHit> books(GlobalMatcher m, Iterable<GlobalBook> books, {bool fuzzy = false}) {
    final out = <GlobalHit>[];
    for (final b in books) {
      final r = m.match([b.title], [b.folder, b.root], fuzzy: fuzzy);
      if (r == null) continue;
      out.add(GlobalHit(
        kind: GlobalKind.pdf,
        title: b.title,
        subtitle: [b.epub ? 'EPUB' : 'PDF', if (b.folder.isNotEmpty) b.folder else b.root].join(' · '),
        score: r.score,
        fuzzy: r.fuzzy,
        ref: b,
      ));
    }
    return out;
  }

  static List<GlobalHit> mails(GlobalMatcher m, Iterable<MailHeader> headers, {bool fuzzy = false, int limit = 5000}) {
    final out = <GlobalHit>[];
    for (final h in headers) {
      final r = m.match([h.subject, h.fromName, h.fromAddr], [h.to], fuzzy: fuzzy);
      if (r == null) continue;
      out.add(GlobalHit(
        kind: GlobalKind.mail,
        title: h.subject.isEmpty ? '(kein Betreff)' : h.subject,
        subtitle: '${h.fromLabel} · ${_date(h.date)}',
        score: r.score,
        fuzzy: r.fuzzy,
        ref: h,
      ));
      if (out.length >= limit) break; // Kopfzeilen kommen neueste zuerst
    }
    return out;
  }

  /// Termine: [find] ruft die Suche des Kalenders mit einer Prüffunktion auf (z. B. `repo.searchMatching`).
  static List<GlobalHit> events(GlobalMatcher m, List<CalOccurrence> Function(bool Function(CalEvent e) hit) find, {bool fuzzy = false}) {
    final out = <GlobalHit>[];
    var rank = 0;
    for (final o in find((e) => m.match([e.title], [e.location ?? '', e.description ?? ''], fuzzy: fuzzy) != null)) {
      final e = o.event;
      final r = m.match([e.title], [e.location ?? '', e.description ?? ''], fuzzy: fuzzy);
      out.add(GlobalHit(
        kind: GlobalKind.termin,
        title: e.title.isEmpty ? '(ohne Titel)' : e.title,
        subtitle: o.allDay ? _date(o.start) : '${_date(o.start)} ${_time(o.start)}',
        // Die Reihenfolge des Kalenders (bevorstehende zuerst) bleibt bei gleichen Punkten erhalten.
        score: (r?.score ?? 0) * 1000 - min(rank++, 999),
        fuzzy: r?.fuzzy ?? false,
        ref: o,
      ));
    }
    return out;
  }
}

/// Wo die Gesamtsuche ihre Daten herholt. Alles kommt aus lokalen Zwischenspeichern; das Netz wird nie angefasst.
class GlobalData {
  const GlobalData({this.tasks, this.contacts, this.mails, this.events, this.ablage, this.mailText, this.films, this.books});

  final Future<List<DavTask>> Function()? tasks;
  final Future<List<DavContact>> Function()? contacts;
  final Future<List<MailHeader>> Function()? mails;
  final List<CalOccurrence> Function(bool Function(CalEvent e) hit)? events;

  /// Suche im Mailtext (verschlüsselter Index über zwischengespeicherte Mails): Treffer als fertige [GlobalHit].
  final Future<List<GlobalHit>> Function(String query, {bool fuzzy})? mailText;
  final Future<List<GlobalFilm>> Function()? films;
  final Future<List<GlobalBook>> Function()? books;

  /// Suche in der Ablage (verschlüsselter Index): Treffer als fertige [GlobalHit].
  final Future<List<GlobalHit>> Function(String query, {bool fuzzy})? ablage;
}

/// Führt die Suche über alle Quellen aus. Erst genau; findet das zu wenig, kommt eine zweite Runde mit Tippfehlern.
class GlobalSearch {
  GlobalSearch(this.data);
  final GlobalData data;

  List<DavTask>? _tasks;
  List<DavContact>? _contacts;
  List<MailHeader>? _mails;
  List<GlobalFilm>? _films;
  List<GlobalBook>? _books;

  /// Gelesene Daten verwerfen (z. B. nach einem Abgleich).
  void reset() {
    _tasks = null;
    _contacts = null;
    _mails = null;
    _films = null;
    _books = null;
  }

  static const _enough = 8;

  /// Gleichheit von Treffern: Mails nach Konto/Ordner/UID, alles andere nach Art, Titel und Zusatzzeile.
  static String _key(GlobalHit h) {
    final r = h.ref;
    if (h.kind == GlobalKind.mail && r is MailHeader) return 'mail|${r.acc}|${r.path}|${r.uid}';
    return '${h.kind.name}|${h.title}|${h.subtitle}';
  }

  Future<List<GlobalHit>> run(String query, {int perKind = 500}) async {
    final m = GlobalMatcher(query);
    if (m.isEmpty) return const [];
    var hits = await _pass(m, query, fuzzy: false);
    if (hits.length < _enough && m.canFuzzy) {
      final exact = hits;
      final more = await _pass(m, query, fuzzy: true);
      final seen = {for (final h in exact) _key(h)};
      hits = [...exact, for (final h in more) if (!seen.contains(_key(h))) h];
    }
    // Dieselbe Mail aus Kopfzeile und Text nur einmal zeigen (der Treffer mit Textausschnitt gewinnt).
    final byKey = <String, GlobalHit>{};
    for (final h in hits) {
      final k = _key(h);
      final old = byKey[k];
      if (old == null || (old.snippet.isEmpty && h.snippet.isNotEmpty)) byKey[k] = h;
    }
    hits = byKey.values.toList();
    final out = <GlobalHit>[];
    for (final k in GlobalKind.values) {
      final l = hits.where((h) => h.kind == k).toList()..sort((a, b) => a.fuzzy != b.fuzzy ? (a.fuzzy ? 1 : -1) : b.score.compareTo(a.score));
      out.addAll(l.take(perKind));
    }
    return out;
  }

  Future<List<GlobalHit>> _pass(GlobalMatcher m, String query, {required bool fuzzy}) async {
    final out = <GlobalHit>[];
    Future<void> guarded(Future<void> Function() f) async {
      try {
        await f();
      } on Object {
        // Eine Quelle, die gerade nicht lesbar ist, darf die anderen nicht stoppen.
      }
    }

    await guarded(() async {
      final a = data.ablage;
      if (a != null) out.addAll(await a(query, fuzzy: fuzzy));
    });
    await guarded(() async {
      final f = data.tasks;
      if (f != null) out.addAll(GlobalSources.tasks(m, _tasks ??= await f(), fuzzy: fuzzy));
    });
    await guarded(() async {
      final f = data.contacts;
      if (f != null) out.addAll(GlobalSources.contacts(m, _contacts ??= await f(), fuzzy: fuzzy));
    });
    await guarded(() async {
      final f = data.mails;
      if (f != null) out.addAll(GlobalSources.mails(m, _mails ??= await f(), fuzzy: fuzzy));
    });
    await guarded(() async {
      final f = data.films;
      if (f != null) out.addAll(GlobalSources.films(m, _films ??= await f(), fuzzy: fuzzy));
    });
    await guarded(() async {
      final f = data.books;
      if (f != null) out.addAll(GlobalSources.books(m, _books ??= await f(), fuzzy: fuzzy));
    });
    await guarded(() async {
      final a = data.mailText;
      if (a != null) out.addAll(await a(query, fuzzy: fuzzy));
    });
    await guarded(() async {
      final f = data.events;
      if (f != null) out.addAll(GlobalSources.events(m, f, fuzzy: fuzzy));
    });
    return out;
  }
}

/// Liest offene Aufgaben aus dem lokalen Zwischenspeicher (alle Listen, die schon einmal geladen wurden).
Future<List<DavTask>> cachedTasks() async {
  final q = OfflineQueue.instance;
  final out = <DavTask>[];
  for (final k in await q.cacheKeys('tasks.open.')) {
    final l = await q.cacheGet<List<dynamic>>(k);
    if (l == null) continue;
    for (final m in l) {
      if (m is! Map) continue;
      try {
        out.add(DavTask.fromJson(Map<String, dynamic>.from(m)));
      } on Object {
        // beschädigter Eintrag
      }
    }
  }
  return out;
}

/// Liest Kontakte aus dem lokalen Zwischenspeicher (alle Adressbücher, die schon einmal geladen wurden).
Future<List<DavContact>> cachedContacts() async {
  final q = NextcloudDav.contactCache;
  final out = <DavContact>[];
  for (final k in await q.cacheKeys('cards.')) {
    final m = await q.cacheGet<Map<String, dynamic>>(k);
    if (m == null) continue;
    out.addAll(DavContacts.fromCards({for (final e in m.entries) e.key: '${e.value}'}));
  }
  return out;
}
