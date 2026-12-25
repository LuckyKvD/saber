import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:saber/data/agenda_changes.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_store.dart';
import 'package:saber/data/calendar/cal_transport.dart';
import 'package:saber/data/calendar/ics.dart';
import 'package:saber/data/calendar/overlays.dart';
import 'package:saber/data/calendar/recurrence.dart';
import 'package:saber/data/calendar/task_layer.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

class SyncReport {
  const SyncReport({this.pushed = 0, this.pulled = 0, this.removed = 0, this.error});

  final int pushed, pulled, removed;
  final String? error;
}

/// Ein Konflikt: deine Änderung gegen die inzwischen geänderte Fassung auf dem Server.
class CalConflict {
  const CalConflict(this.op, this.mine, this.server);

  final CalOp op;

  /// Deine Fassung (bei „löschen“ die zuletzt bekannte).
  final CalEvent? mine;

  /// Fassung auf dem Server, `null` = dort gelöscht.
  final CalEvent? server;
}

/// Lokaler Kalenderbestand: Zwischenspeicher, Warteschlange und Abgleich mit Nextcloud.
class CalRepo extends ChangeNotifier {
  CalRepo({required this.store, required this.transport, String? Function()? notReady, DateTime Function()? clock, this.autoSync = true, OverlayHttp? overlayHttp})
    : _notReady = notReady ?? NextcloudDav.notReadyReason,
      _clock = clock ?? DateTime.now,
      _overlayHttp = overlayHttp ?? LiveOverlayHttp();

  static CalRepo? _instance;
  static CalRepo get instance => _instance ??= CalRepo(store: FileCalStore(), transport: DavCalTransport());

  /// Nach jeder Änderung sofort versuchen zu übertragen (in Tests aus).
  final bool autoSync;

  /// Wird nach einem Abgleich mit Änderungen aufgerufen (z. B. um Erinnerungen neu zu planen).
  Future<void> Function()? afterSync;
  final CalStore store;
  final CalTransport transport;
  final String? Function() _notReady;
  final DateTime Function() _clock;
  final OverlayHttp _overlayHttp;

  CalState state = CalState();
  bool loaded = false;
  bool syncing = false;
  String? lastError;

  // ----------------------------------------------------------- Laden

  Future<void> load() async {
    if (loaded) return;
    state = await store.load();
    loaded = true;
    _dirty = true;
    notifyListeners();
  }

  Future<void> _save() async {
    _dirty = true;
    try {
      await store.save(state);
    } on Object catch (e) {
      lastError = 'Zwischenspeicher nicht schreibbar: $e';
    }
    notifyListeners();
  }

  /// Alles Zwischengespeicherte verwerfen (z. B. nach Abmeldung).
  Future<void> reset() async {
    state = CalState();
    _dirty = true;
    await store.clear();
    notifyListeners();
  }

  // ----------------------------------------------------------- Lesen

  List<CalCalendar> get calendars => state.calendars;
  CalCalendar? calendar(String url) {
    for (final c in state.calendars) {
      if (c.url == url) return c;
    }
    for (final c in overlayCalendars) {
      if (c.url == url) return c;
    }
    return null;
  }

  /// Zusätzliche Ebenen (Feiertage, Spielplan, Gamescom, eigene Abos), immer nur lesbar.
  List<CalCalendar> get overlayCalendars => [
    for (final d in Overlays.defs) CalCalendar(url: d.id, name: d.name, color: d.color, readOnly: true),
    for (final x in state.subs) CalCalendar(url: x.id, name: x.name, color: x.color, readOnly: true),
  ];

  /// Alle Kalender für die Auswahl: Nextcloud zuerst, dann die Ebenen.
  List<CalCalendar> get allCalendars => [...state.calendars, ...overlayCalendars];

  bool isVisible(String url) => !state.hidden.contains(url);

  Future<void> setVisible(String url, bool visible) async {
    visible ? state.hidden.remove(url) : state.hidden.add(url);
    await _save();
  }

  int get pendingCount => state.ops.length;
  /// Termin zu einem Server-Pfad (aus der Startseite): Hauptttermin des Objekts mit passendem Pfad.
  CalEvent? eventByHref(String href) {
    for (final o in state.objects.values) {
      if (o.href == href || o.href.endsWith(href) || href.endsWith(o.href)) {
        final all = Ics.parseEvents(o);
        if (all.isEmpty) continue;
        return all.firstWhere((e) => e.rid == null, orElse: () => all.first);
      }
    }
    return null;
  }

  /// Aufgaben mit Datum als zusätzliche Ebene (leer = ausgeblendet).
  /// `false` = nur Aufgaben zeigen (Termine und Zusatzebenen ausgeblendet).
  bool showEvents = true;
  List<CalEvent> _taskEvents = const [];
  List<CalEvent> get taskEvents => _taskEvents;

  void setTaskEvents(List<CalEvent> events) {
    _taskEvents = events;
    notifyListeners();
  }

  bool hasOp(String href) => state.ops.any((o) => o.href == href);

  final Map<String, ({CalObject obj, List<CalEvent> events})> _parsed = {};
  Map<String, List<CalEvent>> _groups = {};
  bool _dirty = true;

  void _index() {
    if (!_dirty) return;
    final groups = <String, List<CalEvent>>{};
    final keep = <String>{};
    for (final o in [...state.objects.values, for (final l in state.overlays.values) ...l]) {
      keep.add(o.href);
      var c = _parsed[o.href];
      if (c == null || !identical(c.obj, o)) {
        List<CalEvent> ev;
        try {
          ev = Ics.parseEvents(o);
        } on Object {
          ev = const [];
        }
        c = (obj: o, events: ev);
        _parsed[o.href] = c;
      }
      for (final e in c.events) {
        (groups['${e.calendarUrl}|${e.uid}'] ??= []).add(e);
      }
    }
    _parsed.removeWhere((k, _) => !keep.contains(k));
    _groups = groups;
    _dirty = false;
  }

  /// Alle Vorkommen im Zeitraum [from, to), sortiert (ganztägig zuerst, dann nach Beginn).
  List<CalOccurrence> occurrences(DateTime from, DateTime to, {bool onlyVisible = true}) {
    _index();
    final out = <CalOccurrence>[];
    for (final g in showEvents ? _groups.values : const <List<CalEvent>>[]) {
      if (onlyVisible && state.hidden.contains(g.first.calendarUrl)) continue;
      out.addAll(Recurrence.expand(g, from, to));
    }
    for (final t in _taskEvents) {
      if (t.start.isBefore(to) && t.end.isAfter(from)) out.add(CalOccurrence(t, t.start, t.end));
    }
    out.sort((a, b) {
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : a.event.title.compareTo(b.event.title);
    });
    return out;
  }

  /// Alle Termine im Zeitraum, unabhängig von den Anzeige-Einstellungen (ausgeblendete Kalender, „nur Aufgaben“)
  /// und ohne die Aufgaben-Ebene. Für die Rechnung „Wann ist Zeit frei?“; ändert nichts an der Anzeige.
  List<CalOccurrence> allEventOccurrences(DateTime from, DateTime to) {
    _index();
    return [for (final g in _groups.values) ...Recurrence.expand(g, from, to)]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Farbe des Kalenders eines Termins (ARGB), sonst `null`.
  int? colorOf(CalEvent e) => e.color ?? calendar(e.calendarUrl)?.color;

  bool isTaskEvent(CalEvent e) => TaskLayer.isTask(e);

  CalEvent? master(String calendarUrl, String uid) {
    _index();
    for (final e in _groups['$calendarUrl|$uid'] ?? const <CalEvent>[]) {
      if (e.rid == null) return e;
    }
    return null;
  }

  List<CalConflict> get conflicts {
    _index();
    final out = <CalConflict>[];
    for (final op in state.ops.where((o) => o.state == CalOpState.conflict || o.state == CalOpState.rejected)) {
      CalEvent? parse(String? ics) {
        if (ics == null) return null;
        final ev = Ics.parseEvents(CalObject(href: op.href, calendarUrl: op.calendarUrl, ics: ics));
        for (final e in ev) {
          if (e.rid == null) return e;
        }
        return ev.isEmpty ? null : ev.first;
      }

      final mine = op.ics != null ? parse(op.ics) : master(op.calendarUrl, op.uid);
      out.add(CalConflict(op, mine, parse(op.serverIcs)));
    }
    return out;
  }

  // ----------------------------------------------------------- Ändern (sofort lokal, später zum Server)

  CalOp _newOp(CalOpKind kind, String calUrl, String href, String uid, {String? ics, String? base}) {
    final op = CalOp(id: state.nextOpId++, kind: kind, calendarUrl: calUrl, href: href, uid: uid, ics: ics, baseEtag: base);
    state.ops.add(op);
    return op;
  }

  Future<CalEvent> create(CalCalendar cal, EventEdit e) async {
    final uid = Ics.newUid();
    final href = '${cal.url}$uid.ics';
    final ics = Ics.build(uid, e, now: _clock());
    final obj = CalObject(href: href, calendarUrl: cal.url, ics: ics);
    state.objects[href] = obj;
    _newOp(CalOpKind.put, cal.url, href, uid, ics: ics);
    await _save();
    _scheduleSync();
    return Ics.parseEvents(obj).first;
  }

  /// Übernimmt einen fertigen Eintrag aus einer Datei. `false`, wenn es ihn in
  /// diesem Kalender schon gibt.
  Future<bool> importRaw(CalCalendar cal, String uid, String ics) async {
    final there = state.objects.values.any((o) => o.calendarUrl == cal.url && Ics.parseEvents(o).any((e) => e.uid == uid));
    if (there) return false;
    final name = Ics.newUid();
    final href = '${cal.url}$name.ics';
    state.objects[href] = CalObject(href: href, calendarUrl: cal.url, ics: ics);
    _newOp(CalOpKind.put, cal.url, href, uid, ics: ics);
    await _save();
    _scheduleSync();
    return true;
  }

  Future<void> update(CalEvent ev, EventEdit e) async {
    final obj = state.objects[ev.href];
    if (obj == null) return;
    await _putIcs(ev, obj, Ics.applyEdit(obj.ics, e, tzid: ev.tzid, rid: ev.rid, now: _clock()));
  }

  /// Zusage, Vorläufig oder Absage zu einer Einladung (`ACCEPTED`, `TENTATIVE`, `DECLINED`).
  Future<void> respond(CalEvent ev, String myEmail, String partstat) async {
    final obj = state.objects[ev.href];
    if (obj == null) return;
    await _putIcs(ev, obj, Ics.setPartstat(obj.ics, myEmail, partstat));
  }

  Future<void> attach(CalEvent ev, List<String> links) async {
    final obj = state.objects[ev.href];
    if (obj == null) throw StateError('Termin nicht gefunden.');
    await _putIcs(ev, obj, Ics.addAttach(obj.ics, links));
  }

  /// Antwortet Nextcloud gerade wirklich? Vor Schritten, die nur online gehen.
  Future<bool> reachable() async {
    if (_notReady() != null) return false;
    try {
      await transport.listCalendars().timeout(const Duration(seconds: 6));
      return true;
    } on Object {
      return false;
    }
  }

  /// Holt den Stand vom Server, wenn der letzte älter als [age] ist: damit die
  /// Termine auch ohne Netz da sind.
  Future<void> refreshIfOlder(Duration age) async {
    await load();
    if (_clock().millisecondsSinceEpoch - (state.lastSync ?? 0) < age.inMilliseconds) return;
    await sync();
  }

  /// Termin (bei Serien die ganze Serie) in einen anderen Kalender. Geht nur
  /// online, dafür in einem Schritt: es kann nichts verloren gehen. Gibt eine
  /// Meldung zurück, wenn es nicht geklappt hat.
  Future<String?> move(CalEvent ev, CalCalendar to) async {
    const later = 'Verschieben geht nur mit Verbindung zu Nextcloud. Bitte später noch einmal versuchen.';
    for (var i = 0; i < 150 && syncing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    // Erst offene Änderungen übertragen, sonst zöge die alte Fassung um.
    if (hasOp(ev.href)) await sync().timeout(const Duration(seconds: 15), onTimeout: () => const SyncReport(error: 'Zeitüberschreitung'));
    if (syncing || hasOp(ev.href)) return later;
    final obj = state.objects[ev.href];
    if (obj == null || obj.calendarUrl == to.url) return null;
    final href = '${to.url}${ev.href.substring(ev.href.lastIndexOf('/') + 1)}';
    syncing = true;
    try {
      final r = await transport.move(ev.href, href).timeout(const Duration(seconds: 15));
      if (!r.ok) return 'Nextcloud hat das Verschieben abgelehnt (Status ${r.status}).';
      state.objects.remove(ev.href);
      state.objects[href] = CalObject(href: href, calendarUrl: to.url, ics: obj.ics, etag: 'stale');
      await _save();
    } on Object {
      return later;
    } finally {
      syncing = false;
    }
    // Der Abgleich läuft nebenher weiter; darauf wartet die Maske nicht.
    unawaited(sync(force: true));
    return null;
  }

  Future<void> _putIcs(CalEvent ev, CalObject obj, String ics) async {
    state.objects[ev.href] = obj.copyWith(ics: ics);
    final existing = state.ops.where((o) => o.href == ev.href).toList();
    if (existing.isEmpty) {
      _newOp(CalOpKind.put, obj.calendarUrl, ev.href, ev.uid, ics: ics, base: obj.etag);
    } else {
      existing.first
        ..ics = ics
        ..state = existing.first.state == CalOpState.rejected ? CalOpState.pending : existing.first.state;
    }
    await _save();
    _scheduleSync();
  }

  /// Zeitzone des Haupttermins (für EXDATE/RECURRENCE-ID).
  String? _masterTz(CalEvent ev) => master(ev.calendarUrl, ev.uid)?.tzid ?? ev.tzid;

  /// Nur eine Wiederholung einer Serie ändern.
  Future<void> updateInstance(CalEvent ev, DateTime occStart, EventEdit e) async {
    final obj = state.objects[ev.href];
    if (obj == null) return;
    await _putIcs(ev, obj, Ics.overrideOccurrence(obj.ics, occStart, e, tzid: _masterTz(ev), now: _clock()));
  }

  /// Nur eine Wiederholung einer Serie löschen.
  Future<void> deleteInstance(CalEvent ev, DateTime occStart) async {
    final obj = state.objects[ev.href];
    if (obj == null) return;
    final m = master(ev.calendarUrl, ev.uid) ?? ev;
    await _putIcs(
      ev,
      obj,
      Ics.deleteOccurrence(obj.ics, ev.rid ?? occStart, allDay: m.allDay, tzid: _masterTz(ev), now: _clock()),
    );
  }

  // ----------------------------------------------------------- Suche

  /// Termine, deren Titel, Ort oder Notizen den Suchtext enthalten (alle Kalender, auch ausgeblendete nicht).
  /// Alle Termine (bei Serien das nächste Vorkommen), bei denen [hit] für irgendein Vorkommen wahr ist. Bevorstehende zuerst.
  List<CalOccurrence> searchMatching(bool Function(CalEvent e) hit, {int limit = 200}) {
    _index();
    final now = _clock();
    final out = <CalOccurrence>[];
    for (final g in _groups.values) {
      if (state.hidden.contains(g.first.calendarUrl)) continue;
      final m = g.firstWhere((e) => e.rid == null, orElse: () => g.first);
      if (!g.any(hit)) continue;
      if (m.isSeries) {
        final next = Recurrence.expand(g, now, DateTime(now.year + 2, now.month, now.day));
        out.add(next.isNotEmpty ? next.first : CalOccurrence(m, m.start, m.end));
      } else {
        out.add(CalOccurrence(m, m.start, m.end));
      }
    }
    out.sort((a, b) {
      final fa = !a.start.isBefore(now), fb = !b.start.isBefore(now);
      if (fa != fb) return fa ? -1 : 1;
      return fa ? a.start.compareTo(b.start) : b.start.compareTo(a.start);
    });
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  List<CalOccurrence> search(String query, {int limit = 200, DateTime? from, DateTime? to}) {
    final q = query.trim().toLowerCase();
    if (from != null && to != null) return _searchRange(q, from, to, limit);
    if (q.isEmpty) return const [];
    _index();
    final now = _clock();
    final out = <CalOccurrence>[];
    for (final g in _groups.values) {
      if (state.hidden.contains(g.first.calendarUrl)) continue;
      final m = g.firstWhere((e) => e.rid == null, orElse: () => g.first);
      bool hit(CalEvent e) =>
          e.title.toLowerCase().contains(q) ||
          (e.location?.toLowerCase().contains(q) ?? false) ||
          (e.description?.toLowerCase().contains(q) ?? false);
      if (!g.any(hit)) continue;
      if (m.isSeries) {
        final next = Recurrence.expand(g, now, DateTime(now.year + 2, now.month, now.day));
        out.add(next.isNotEmpty ? next.first : CalOccurrence(m, m.start, m.end));
      } else {
        out.add(CalOccurrence(m, m.start, m.end));
      }
    }
    // Bevorstehende zuerst, dann die jüngsten vergangenen.
    out.sort((a, b) {
      final fa = !a.start.isBefore(now), fb = !b.start.isBefore(now);
      if (fa != fb) return fa ? -1 : 1;
      return fa ? a.start.compareTo(b.start) : b.start.compareTo(a.start);
    });
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  /// Suche im Zeitraum [from, to] (beide Tage eingeschlossen): alle Vorkommen, deren Titel, Ort oder
  /// Notizen den Suchtext enthalten (leer = alle), zeitlich sortiert. Mit Aufgaben-Ebene, wenn eingeblendet.
  List<CalOccurrence> _searchRange(String q, DateTime from, DateTime to, int limit) {
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day + 1);
    bool hit(CalEvent e) =>
        q.isEmpty ||
        e.title.toLowerCase().contains(q) ||
        (e.location?.toLowerCase().contains(q) ?? false) ||
        (e.description?.toLowerCase().contains(q) ?? false);
    final out = [for (final o in occurrences(start, end)) if (hit(o.event)) o]
      ..sort((a, b) => a.start.compareTo(b.start));
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  // ----------------------------------------------------------- Ebenen

  Future<void> addSub(String name, String url) async {
    final id = '${Overlays.subPrefix}${_clock().millisecondsSinceEpoch}';
    state.subs.add(OverlaySub(id, name.trim().isEmpty ? 'Abo' : name.trim(), url.trim()));
    await _save();
    await refreshOverlays(force: true);
  }

  Future<void> removeSub(String id) async {
    state.subs.removeWhere((x) => x.id == id);
    state.overlays.remove(id);
    state.overlayTimes.remove(id);
    state.hidden.remove(id);
    await _save();
  }

  /// Feiertage/Gamescom (offline berechnet), Spielplan und Abos (Netz, nur wenn veraltet oder [force]).
  Future<void> refreshOverlays({bool force = false}) async {
    final now = _clock();
    state.overlays[Overlays.holidaysId] = Overlays.buildHolidays(now);
    state.overlays[Overlays.gamescomId] = Overlays.buildGamescom();
    try {
      final cached = state.overlays[Overlays.stPauliId] ?? const <CalObject>[];
      if (force || Overlays.stPauliStale(cached, state.overlayTimes[Overlays.stPauliId], now)) {
        final fresh = await Overlays.fetchStPauli(_overlayHttp, now);
        if (fresh != null) {
          state.overlays[Overlays.stPauliId] = fresh;
          state.overlayTimes[Overlays.stPauliId] = now.millisecondsSinceEpoch;
        }
      }
      for (final x in List.of(state.subs)) {
        final last = state.overlayTimes[x.id];
        if (!force && last != null && now.millisecondsSinceEpoch - last < const Duration(hours: 6).inMilliseconds) continue;
        final uri = Overlays.subUri(x.url);
        if (uri == null) continue;
        final fresh = await Overlays.fetchSub(_overlayHttp, x.id, uri);
        if (fresh != null) {
          state.overlays[x.id] = fresh;
          state.overlayTimes[x.id] = now.millisecondsSinceEpoch;
        }
      }
    } on Object catch (e) {
      lastError ??= 'Ebenen nicht aktualisiert: $e';
    }
    await _save();
  }

  Future<void> delete(CalEvent ev) async {
    final obj = state.objects[ev.href];
    if (obj == null) return;
    state.objects.remove(ev.href);
    final existing = state.ops.where((o) => o.href == ev.href).toList();
    if (existing.isNotEmpty) {
      final op = existing.first;
      if (op.kind == CalOpKind.put && op.baseEtag == null) {
        // Nie zum Server gelangt: einfach verwerfen.
        state.ops.remove(op);
        await _save();
        return;
      }
      state.ops.remove(op);
      _newOp(CalOpKind.delete, obj.calendarUrl, ev.href, ev.uid, ics: obj.ics, base: op.baseEtag ?? obj.etag);
    } else {
      _newOp(CalOpKind.delete, obj.calendarUrl, ev.href, ev.uid, ics: obj.ics, base: obj.etag);
    }
    await _save();
    _scheduleSync();
  }

  void _scheduleSync() {
    if (!autoSync) return;
    Future<void>(() async {
      if (!syncing) await sync();
    });
  }

  // ----------------------------------------------------------- Konflikte entscheiden

  /// [keepMine]: meine Fassung gewinnt (wird gegen die Server-Fassung gesendet). Sonst gilt der Server.
  Future<void> resolve(int opId, {required bool keepMine}) async {
    final i = state.ops.indexWhere((o) => o.id == opId);
    if (i < 0) return;
    final op = state.ops[i];
    final wasConflict = op.state == CalOpState.conflict;
    if (keepMine && wasConflict) {
      if (op.kind == CalOpKind.delete && op.serverIcs == null) {
        state.ops.removeAt(i); // auf dem Server schon gelöscht
      } else {
        op
          ..baseEtag = op.serverIcs == null ? null : op.serverEtag
          ..state = CalOpState.pending
          ..error = null;
      }
    } else {
      state.ops.removeAt(i);
      if (op.serverIcs != null) {
        state.objects[op.href] = CalObject(href: op.href, calendarUrl: op.calendarUrl, ics: op.serverIcs!, etag: op.serverEtag);
      } else if (wasConflict) {
        state.objects.remove(op.href); // auf dem Server gelöscht
      } else {
        // abgelehnt: Fassung vom Server neu holen lassen
        final o = state.objects[op.href];
        if (o != null) {
          if (op.baseEtag == null) {
            state.objects.remove(op.href);
          } else {
            state.objects[op.href] = o.copyWith(etag: 'stale');
          }
        }
      }
    }
    _dirty = true;
    await _save();
    if (keepMine && wasConflict) _scheduleSync();
  }

  // ----------------------------------------------------------- Abgleich

  Future<SyncReport> sync({bool force = false}) async {
    if (syncing) return const SyncReport();
    // Kein Netz (vom System gemeldet): nicht erst auf eine Zeitüberschreitung warten. Änderungen bleiben vorgemerkt.
    if (NetErrors.recentlyOffline) {
      lastError = 'Offline';
      notifyListeners();
      return const SyncReport(error: 'Offline');
    }
    if (_notReady == NextcloudDav.notReadyReason) await NextcloudDav.waitReady();
    final reason = _notReady();
    if (reason != null) {
      lastError = reason;
      notifyListeners();
      return SyncReport(error: reason);
    }
    syncing = true;
    lastError = null;
    notifyListeners();
    var pushed = 0, pulled = 0, removed = 0;
    try {
      final fresh = await transport.listCalendars();
      final old = {for (final c in state.calendars) c.url: c};
      final gone = old.keys.where((u) => !fresh.any((c) => c.url == u)).toSet();
      for (final u in gone) {
        state.objects.removeWhere((_, o) => o.calendarUrl == u && !hasOp(o.href));
        state.hidden.remove(u);
      }

      pushed = await _push();

      final next = <CalCalendar>[];
      for (final c in fresh) {
        final prev = old[c.url];
        final touched = state.objects.values.any((o) => o.calendarUrl == c.url && o.etag == null) || pushed > 0;
        if (force || touched || prev == null || prev.ctag == null || prev.ctag != c.ctag) {
          final r = await _pull(c);
          pulled += r.$1;
          removed += r.$2;
        }
        next.add(c);
      }
      state.calendars
        ..clear()
        ..addAll(next);
      state.lastSync = _clock().millisecondsSinceEpoch;
      await _save();
      await refreshOverlays(force: force);
      if (force || pushed > 0 || pulled > 0 || removed > 0) {
        try {
          await afterSync?.call();
        } on Object catch (_) {
          // Erinnerungen sind nachrangig; der Abgleich selbst war erfolgreich.
        }
      }
      return SyncReport(pushed: pushed, pulled: pulled, removed: removed);
    } on NetworkError catch (e) {
      lastError = e.message;
      await _save();
      return SyncReport(pushed: pushed, pulled: pulled, removed: removed, error: e.message);
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<(int, int)> _pull(CalCalendar c) async {
    final server = await transport.listEtags(c.url);
    final local = {for (final o in state.objects.values.where((o) => o.calendarUrl == c.url)) o.href: o};
    final need = <String>[
      for (final e in server.entries)
        if (!hasOp(e.key) && (local[e.key] == null || local[e.key]!.etag != e.value)) e.key,
    ];
    var removed = 0;
    for (final h in local.keys) {
      if (!server.containsKey(h) && !hasOp(h) && local[h]!.etag != null) {
        state.objects.remove(h);
        removed++;
      }
    }
    final got = need.isEmpty ? <CalObject>[] : await transport.multiget(c.url, need);
    for (final o in got) {
      state.objects[o.href] = o;
    }
    return (got.length, removed);
  }

  Future<int> _push() async {
    var done = 0;
    final ops = state.ops.where((o) => o.state == CalOpState.pending).toList()..sort((a, b) => a.created.compareTo(b.created));
    for (final op in ops) {
      if (op.kind == CalOpKind.put) {
        final r = op.baseEtag == null
            ? await transport.put(op.href, op.ics!, ifNoneMatch: true)
            : await transport.put(op.href, op.ics!, ifMatch: op.baseEtag);
        if (r.ok) {
          var etag = r.etag;
          etag ??= (await transport.fetch(op.calendarUrl, op.href))?.etag;
          final o = state.objects[op.href];
          if (o != null) state.objects[op.href] = o.copyWith(ics: op.ics, etag: etag, clearEtag: etag == null);
          state.ops.remove(op);
          done++;
        } else if (r.precondition) {
          await _markConflict(op);
        } else if (r.status >= 500 || r.status == 423 || r.status == 429 || r.status == 408) {
          throw NetworkError('Server meldet Status ${r.status}.');
        } else {
          op
            ..state = CalOpState.rejected
            ..error = 'Der Server hat die Änderung abgelehnt (Status ${r.status}).';
        }
      } else {
        final r = await transport.delete(op.href, ifMatch: op.baseEtag);
        if (r.ok || r.status == 404) {
          state.ops.remove(op);
          done++;
        } else if (r.precondition) {
          await _markConflict(op);
        } else if (r.status >= 500 || r.status == 423 || r.status == 429 || r.status == 408) {
          throw NetworkError('Server meldet Status ${r.status}.');
        } else {
          op
            ..state = CalOpState.rejected
            ..error = 'Der Server hat das Löschen abgelehnt (Status ${r.status}).';
        }
      }
    }
    if (done > 0) AgendaChanges.agendaChanged();
    return done;
  }

  Future<void> _markConflict(CalOp op) async {
    final server = await transport.fetch(op.calendarUrl, op.href);
    if (server == null && op.kind == CalOpKind.delete) {
      state.ops.remove(op); // auf dem Server schon gelöscht – nichts zu tun
      return;
    }
    op
      ..state = CalOpState.conflict
      ..serverIcs = server?.ics
      ..serverEtag = server?.etag;
  }
}
