import '../../components/wheel_picker.dart';
import 'dart:async';
import 'package:saber/data/net_errors.dart';
import 'package:saber/components/launcher/favorites_sheet.dart';
import 'package:saber/components/launcher/media_bar.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/pages/launcher/all_apps_page.dart';
import 'dart:convert';
import 'dart:io';

import 'package:saber/pages/browser/bookmarks_page.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/components/tasks/voice_task_sheet.dart';
import 'package:saber/data/speech.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/media_popup.dart';
import 'package:saber/components/weather/weather_widgets.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/mail/mail_widget_feed.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_read_page.dart';
import 'package:saber/data/widget_sync.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/pages/news/news_page.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/data/android_calendar_mirror.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/components/tasks/new_contact_dialog.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/pages/home/duplicate_contacts_page.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/cal_repo.dart';
import 'package:saber/pages/calendar/event_editor.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/tasks/contact_favorites.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/dash/dash_ops.dart';
import 'package:saber/data/dash/dash_store.dart';
import 'package:saber/pages/home/dash/dash_gallery.dart';
import 'package:saber/pages/home/dash/dash_grid.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/data/launcher/widget_host_api.dart';
import 'package:saber/pages/home/dash/dash_android_widget.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_util.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart';
import 'package:saber/pages/home/dashboard_edit.dart';
import 'package:saber/pages/home/contact_sync_page.dart';
import 'package:saber/pages/home/contacts_page.dart';
import 'package:saber/pages/home/dial_pad.dart';
import 'package:saber/pages/home/dashboard_month.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/organizer/organizer_page.dart';
import 'package:url_launcher/url_launcher.dart';

/// Feder-Startseite: Termine und Aufgaben der nächsten Tage aus Nextcloud,
/// Favoriten-Kontakte und Sprünge in die Bereiche.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, this.store});

  /// Wie viele Kalendertage (ab heute) geladen werden; jedes Termine-Widget zeigt davon 1, 3 oder 7.
  static const days = 7;

  /// Ablage der Layouts (Tests übergeben eine im Speicher).
  final DashStore? store;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with WidgetsBindingObserver implements DashHost {
  static final _log = Logger('Dashboard');

  List<DavEvent> _events = const [];
  List<DavTask> _tasks = const [];
  List<DavEvent> _monthEvents = const [];
  DateTime _monthShown = DateTime(DateTime.now().year, DateTime.now().month);
  List<DavContact> _favs = const [];
  List<DavContact> _allContacts = const [];
  final _contactsLive = ValueNotifier<List<DavContact>>(const []);
  Future<void>? _favsFlight;
  String? _error;

  /// Kein Netz oder zu langsam: ruhiger Hinweis statt roter Fehlerkarte, automatischer neuer Versuch.
  bool _offline = false;
  Timer? _retry;
  var _loading = false;
  DateTime? _stand;
  List<CallEntry> _calls = const [];
  bool _callsOk = false;
  List<DavCollection>? _calCache, _listCache;
  final List<DavTask> _doneTasks = [];
  DateTime? _filterDay;

  // Widget-Layout
  late final DashStore _store = widget.store ?? PrefsDashStore();
  DashLayout? _layout;

  /// Zellen je alter Spalte (2 auf dem Handy hochkant, sonst 1); gesetzt beim Bauen des Rasters.
  int _scale = 1;
  String _layoutKey = '';
  var _editing = false;

  static const _wd = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  static const _mon = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

  @override
  void initState() {
    super.initState();
    MediaPopup.hide();
    registerDashWidgets();
    // Nicht mehr benutzte Widget-IDs anderer Apps freigeben (nach einigen Sekunden, nie mitten im Bearbeiten).
    Future<void>.delayed(const Duration(seconds: 15), () {
      if (mounted) unawaited(WidgetHostApi.cleanup(_store));
    });
    WidgetsBinding.instance.addObserver(this);
    Weather.instance.addListener(_weatherChanged);
    unawaited(Weather.instance.refreshHome());
    // Falls der erste Abruf nichts liefert (Einstellungen noch nicht gelesen o. ä.): bald noch einmal versuchen.
    for (final s in const [4, 20, 60]) {
      Future<void>.delayed(Duration(seconds: s), () {
        if (mounted && Weather.instance.home == null) unawaited(Weather.instance.refreshHome());
      });
    }
    stows.weatherOn.addListener(_weatherChanged);
    AgendaWidget.dashboardPoke = () => unawaited(_widgetAction());
    _readCache();
    _showCachedFavs(init: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_widgetAction()));
    unawaited(KinoLibrary.instance.load().then((_) {
      if (mounted) setState(() {});
    }));
    unawaited(_loadCalls());
    // Termine und Aufgaben zuerst; die große Kontaktliste erst danach, damit sie
    // die Verbindung zu Nextcloud nicht beim Start blockiert.
    unawaited(_widgetDone().whenComplete(_refresh).whenComplete(_loadFavs));
  }

  @override
  void dispose() {
    _retry?.cancel();
    Weather.instance.removeListener(_weatherChanged);
    stows.weatherOn.removeListener(_weatherChanged);
    WidgetsBinding.instance.removeObserver(this);
    AgendaWidget.dashboardPoke = null;
    _contactsLive.dispose();
    MediaPopup.unhide();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadFavs());
      unawaited(_loadCalls());
      unawaited(_widgetDone().whenComplete(_refresh));
      unawaited(Weather.instance.refreshHome());
      unawaited(_widgetAction());
    }
  }

  // ----------------------------------------------------------------- Daten

  /// Ort oder Wetter geändert: Ortszeile unter der Kopfzeile ein- oder ausblenden.
  void _weatherChanged() {
    if (mounted) setState(() {});
  }

  /// Haken im Widget, die Nextcloud noch nicht erreicht haben (Hintergrundauftrag lief nicht): jetzt erledigen.
  Future<void> _widgetDone() async {
    try {
      final todo = await AgendaWidget.pendingDone();
      if (todo.isEmpty) return;
      await NextcloudDav.waitReady();
      if (NextcloudDav.notReadyReason() != null) return;
      for (final href in todo) {
        if (await runWidgetDone(href, complete: (h) => NextcloudDav.updateTask(DavTask(title: '', href: h), complete: true))) {
          await AgendaWidget.confirmDone(href);
        }
      }
    } catch (e) {
      _log.warning('Widget-Haken nachholen fehlgeschlagen: $e');
    }
  }

  /// „+“ im Android-Widget: neuen Termin bzw. neue Aufgabe anlegen.
  Future<void> _widgetAction() async {
    final what = await AgendaWidget.consumeAction();
    if (!mounted) return;
    if (what == 'event') await _editEvent();
    if (what == 'task') await _editTask();
    final target = WidgetTarget.parse(what);
    if (target != null) await _openFromWidget(target);
    if (what == 'mail') {
      // Antippen des Mail-Widgets auf dem Startbildschirm: Organizer, Reiter E-Mail.
      OrganizerPage.open(OrganizerTab.mail);
      GoRouter.of(context).go(pathToFunction(RoutePaths.home)({'subpage': HomePage.calendarSubpage}));
    }
  }

  /// Zeile im Android-Widget angetippt: genau diesen Termin, diese Aufgabe oder diese Nachricht öffnen.
  Future<void> _openFromWidget(WidgetTarget t) async {
    if (t.kind == 'news') {
      await _openNewsFromWidget(t.ref);
      return;
    }
    if (t.kind == 'mail') {
      await _openMailFromWidget(t.ref);
      return;
    }
    Object? find() {
      if (t.kind == 'task') return _tasks.where((x) => x.href == t.ref).firstOrNull;
      final same = _events.where((e) => e.href == t.ref);
      return same.where((e) => e.start.millisecondsSinceEpoch == t.ms).firstOrNull ?? same.firstOrNull;
    }

    var found = find();
    for (var i = 0; found == null && i < 30 && _loading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      found = find();
    }
    if (found == null) {
      await _refresh(); // evtl. neu auf dem Server
      found = find();
    }
    if (!mounted) return;
    if (found is DavEvent) {
      await _editEvent(found);
    } else if (found is DavTask) {
      await _editTask(found);
    } else {
      _snack('Der Eintrag ist nicht mehr vorhanden.');
    }
  }

  /// Mail im Widget angetippt: genau diese Mail im Leser öffnen. Ist sie nicht mehr da, den Mail-Reiter zeigen.
  Future<void> _openMailFromWidget(String id) async {
    final ref = MailWidgetFeed.parseId(id);
    final rootNav = Navigator.of(context, rootNavigator: true);
    void showTab([String? why]) {
      if (why != null) {
        _log.warning('Widget-Mail nicht geöffnet: $why');
        // Nach dem Reiterwechsel ist das Dashboard weg; der Dialog hängt am Haupt-Navigator und bleibt sichtbar.
        Future<void>.delayed(const Duration(milliseconds: 500), () {
          if (!rootNav.mounted) return;
          unawaited(showDialog<void>(
            context: rootNav.context,
            builder: (c) => AlertDialog(
              title: const Text('Mail nicht direkt geöffnet'),
              content: SelectableText(why),
              actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('OK'))],
            ),
          ));
        });
      }
      if (!mounted) return;
      OrganizerPage.open(OrganizerTab.mail);
      GoRouter.of(context).go(pathToFunction(RoutePaths.home)({'subpage': HomePage.calendarSubpage}));
    }

    _log.info('Widget-Mail: Ziel $id');
    try {
      if (ref == null) return showTab('Kennung "$id" unlesbar (altes Widget?)');
      if (!FederSession.isUnlocked) return showTab('Feder noch gesperrt');
      final accounts = await MailAccounts.load();
      final acc = accounts.where((a) => a.id == ref.acc).firstOrNull;
      final db = await MailDb.instance();
      final header = db.headerAt(ref.acc, ref.path, ref.uid);
      if (!mounted) return;
      if (acc == null) return showTab('Postfach ${ref.acc} unbekannt');
      if (header == null) return showTab('Mail ${ref.uid} in ${ref.path} nicht in der Datenbank');
      final sync = MailSync(acc, db);
      // Erst den Mail-Reiter zeigen (das Dashboard kann verdeckt sein), dann die Mail über dem Haupt-Navigator öffnen.
      final nav = rootNav;
      showTab();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final plan = await nav.push<PlannedMailAction>(MaterialPageRoute(builder: (_) => MailReadPage(sync: sync, header: header)));
      if (plan != null) {
        try {
          await plan.run(sync);
        } on Object catch (e) {
          if (mounted) _snack('Aktion fehlgeschlagen: $e');
        }
      }
      MailSync.updateBadge(db, accounts);
    } on Object catch (e) {
      _log.warning('Mail aus dem Widget nicht öffnbar: $e');
      if (mounted) showTab('Fehler: $e');
    }
  }

  Future<void> _openNewsFromWidget(String id) async {
    final n = int.tryParse(id);
    final cache = NewsCache(dashNewsStore());
    await cache.load();
    NewsItem? item;
    for (final l in cache.lists.values) {
      for (final i in l.items) {
        if (i.id == n) item = i;
      }
    }
    if (!mounted) return;
    if (item == null) {
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const NewsPage()));
      return;
    }
    final feed = cache.feeds.where((f) => f.id == item!.feedId).firstOrNull?.title ?? '';
    final r = await dashNewsOpen(context, item, feed);
    if (r != null) {
      cache.updateItem(r);
      await cache.save();
    }
  }

  void _readCache() {
    try {
      final raw = stows.dashCache.value;
      if (raw.isEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _events = [for (final e in (j['e'] as List)) DavEvent.fromJson((e as Map).cast<String, dynamic>())];
      _tasks = [for (final e in (j['t'] as List)) DavTask.fromJson((e as Map).cast<String, dynamic>())];
      _stand = DateTime.fromMillisecondsSinceEpoch(j['s'] as int);
      unawaited(AgendaWidget.push(_events, _tasks));
    } catch (e) {
      _log.warning('Zwischenspeicher der Startseite unlesbar: $e');
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    await Future.wait([
      NextcloudDav.waitReady(),
      stows.dashCalendars.waitUntilRead(),
      stows.dashTaskLists.waitUntilRead(),
    ]);
    if (!mounted || _loading) return;
    final reason = NextcloudDav.notReadyReason();
    final cals = stows.dashCalendars.value;
    final lists = stows.dashTaskLists.value;
    if (reason != null || (cals.isEmpty && lists.isEmpty)) {
      if (mounted) setState(() => _error = reason);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _fetchAll(cals, lists, retryOnTimeout: true);
      _retry?.cancel();
      if (mounted && _offline) setState(() => _offline = false);
    } catch (e, st) {
      _log.warning('Startseite: Abruf fehlgeschlagen: $e', e, st);
      if (mounted) {
        if (NetErrors.isOffline(e)) {
          // Netz weg oder sehr langsam: nichts Rotes, der letzte Stand bleibt, später neuer Versuch.
          setState(() {
            _offline = true;
            _error = null;
          });
          _retry?.cancel();
          _retry = Timer(const Duration(seconds: 90), () {
            if (mounted && !_loading) unawaited(_refresh());
          });
        } else {
          setState(() {
            _offline = false;
            _error = 'Abruf nicht möglich (zeige letzten Stand). $e';
          });
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _fetchAll(List<String> cals, List<String> lists, {required bool retryOnTimeout}) async {
    try {
      final today = DateTime.now();
      final from = DateTime(today.year, today.month, today.day);
      final to = DateTime(from.year, from.month, from.day + DashboardPage.days);
      final fetched = await WidgetSync.fetch(cals, lists, from, to);
      final events = fetched.events;
      final tasks = fetched.tasks;
      final now = DateTime.now();
      stows.dashCache.value = jsonEncode({
        'e': [for (final e in events) e.toJson()],
        't': [for (final t in tasks) t.toJson()],
        's': now.millisecondsSinceEpoch,
      });
      if (!mounted) return;
      setState(() {
        _events = events;
        _tasks = tasks;
        _stand = now;
      });
      unawaited(_loadMonth());
      unawaited(AgendaWidget.push(events, tasks));
      unawaited(AndroidCalendarMirror.push(events));
      if (Platform.isAndroid && Notices.instance.wantsAny) {
        // Erinnerungen aus demselben Stand planen, ohne zweiten Abruf.
        unawaited(() async {
          try {
            await Notices.instance.init();
            await Notices.instance.planCalendar(events: events, tasks: tasks, until: to);
          } on Object catch (e) {
            _log.warning('Erinnerungen konnten nicht geplant werden: $e');
          }
        }());
      }
    } on TimeoutException {
      // Eine langsame Antwort einmal wiederholen, bevor ein Fehler gezeigt wird.
      if (!retryOnTimeout) rethrow;
      await _fetchAll(cals, lists, retryOnTimeout: false);
    }
  }

  /// Favoriten: Kontakte, die in Nextcloud als Favorit/„starred“ markiert sind,
  /// plus die hier von Hand gewählten.
  DateTime? _favsLoadedAt;

  /// Zuletzt gespeicherte Favoriten sofort zeigen (ohne Netz), bevor Nextcloud antwortet.
  void _showCachedFavs({bool init = false}) {
    if (_favs.isNotEmpty) return;
    try {
      final raw = stows.dashFavCache.value;
      if (raw.isEmpty) return;
      final l = [for (final e in jsonDecode(raw) as List) DavContact.fromJson(e)].whereType<DavContact>().toList();
      if (init) {
        _favs = l;
      } else if (mounted) {
        setState(() => _favs = l);
      }
    } catch (_) {}
  }

  /// Nur ein Ladevorgang gleichzeitig: ein zweiter Aufruf wartet auf den laufenden
  /// (mit [force] danach noch einmal), statt die ganze Kontaktliste parallel noch einmal zu holen.
  Future<void> _loadFavs({bool force = false}) {
    final running = _favsFlight;
    if (running != null) {
      if (!force) return running;
      return running.whenComplete(() => _loadFavs(force: true));
    }
    final f = _loadFavsNow(force: force);
    _favsFlight = f;
    return f.whenComplete(() {
      if (identical(_favsFlight, f)) _favsFlight = null;
    });
  }

  Future<void> _loadFavsNow({bool force = false}) async {
    // Alle Kontakte aller Adressbücher zu laden ist teuer (Netz und Auswertung):
    // nicht bei jedem Zurückkehren in die App, nur alle 15 Minuten oder auf Wunsch.
    final last = _favsLoadedAt;
    if (!force && last != null && _allContacts.isNotEmpty && DateTime.now().difference(last) < const Duration(minutes: 15)) {
      return;
    }
    _showCachedFavs();
    if (NextcloudDav.notReadyReason() != null) return;
    try {
      final books = await NextcloudDav.fetchCollections(NcKind.contact);
      final all = <DavContact>[];
      for (final b in books) {
        all.addAll(await NextcloudDav.fetchContacts(b));
      }
      all.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final picked = stows.dashFavContacts.value.toSet();
      final favs = [for (final c in all) if (c.markedFavorite || picked.contains(c.uid)) c];
      // Frühere Geräte-Favoriten wandern in Nextcloud (gilt dann auf allen Geräten); gezeigt werden sie sofort.
      if (picked.isNotEmpty) unawaited(ContactFavorites.migrate(all));
      if (mounted) {
        setState(() {
          _allContacts = all;
          _favs = favs;
        });
        _contactsLive.value = all;
      }
      stows.dashFavCache.value = jsonEncode([for (final c in favs) c.toJson()]);
      _favsLoadedAt = DateTime.now();
    } catch (e) {
      _log.warning('Favoriten nicht ladbar: $e');
    }
  }

  /// Kontakt erfassen (Nextcloud-Adressbuch); optional gleich als Favorit auf der Startseite.
  Future<ContactLists?> _newContact({String phone = ''}) async {
    final r = await showNewContactDialog(context, phone: phone);
    if (r == null || !mounted) return null;
    if (r.favorite) {
      stows.dashFavContacts.value = [...stows.dashFavContacts.value, r.contact.uid];
    }
    _snack('${r.contact.name} gespeichert.');
    await _loadFavs(force: true);
    return (all: _allContacts, favs: _favs);
  }

  /// Startseiten-Leiste nach Änderung der Favoriten neu zusammenstellen (ohne Netz).
  void _applyFavs() {
    final picked = stows.dashFavContacts.value.toSet();
    final favs = [for (final c in _allContacts) if (c.markedFavorite || picked.contains(c.uid)) c];
    stows.dashFavCache.value = jsonEncode([for (final c in favs) c.toJson()]);
    if (mounted) setState(() => _favs = favs);
  }

  Future<void> _openBookmarks() async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BookmarksPage()));
  }

  Future<void> _openBrowser() async {
    if (!mounted) return;
    await Navigator.of(context).push(federBrowserRoute());
  }

  Future<void> _openContacts() async {
    // Sofort öffnen mit dem, was schon geladen ist; die Seite lädt selbst nach (Fortschrittsbalken).
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ContactsPage(
          initial: _allContacts,
          reload: () async {
            await _loadFavs(force: true);
            return _allContacts;
          },
          onNew: () async {
            await _newContact();
          },
          onDuplicates: _openDuplicates,
          onFavoritesChanged: _applyFavs,
          onSync: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ContactSyncPage(nextcloud: _allContacts))),
        ),
      ),
    );
  }

  Future<void> _openDuplicates() async {
    await _loadFavs(force: true);
    if (!mounted) return;
    if (_allContacts.isEmpty) {
      _snack('Keine Kontakte geladen. Zuerst Kalender und Adressbuch wählen.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DuplicateContactsPage(
          initial: _allContacts,
          reload: () async {
            await _loadFavs(force: true);
            return _allContacts;
          },
        ),
      ),
    );
  }

  /// Ältere Zwischenspeicher kennen den Serverpfad (href) noch nicht: dann erst neu laden.
  Future<DavContact> _withHref(DavContact c) async {
    if (c.href != null) return c;
    await _loadFavs(force: true);
    return _allContacts.cast<DavContact?>().firstWhere((k) => k!.uid == c.uid, orElse: () => null) ?? c;
  }

  Future<ContactLists?> _editContact(DavContact c) async {
    final cur = await _withHref(c);
    if (!mounted) return null;
    final r = await editContact(context, cur);
    if (r == null || !mounted) return null;
    _snack('${r.contact.name} geändert.');
    await _loadFavs(force: true);
    return (all: _allContacts, favs: _favs);
  }

  Future<ContactLists?> _removeContact(DavContact c) async {
    final cur = await _withHref(c);
    if (!mounted) return null;
    if (!await deleteContact(context, cur)) return null;
    _snack('${c.name} gelöscht.');
    await _loadFavs(force: true);
    return (all: _allContacts, favs: _favs);
  }

  Future<void> _chooseFavs() async {
    if (NextcloudDav.notReadyReason() != null) {
      _snack('Du bist nicht bei Nextcloud angemeldet.');
      return;
    }
    if (_allContacts.isEmpty) await _loadFavs();
    if (!mounted) return;
    if (_allContacts.isEmpty) {
      await _newContact();
      return;
    }
    final picked = stows.dashFavContacts.value.toSet();
    var wantNew = false;
    (ContactAction, DavContact)? wantAct;
    final res = await showDialog<Set<String>>(
      context: context,
      builder: (c) {
        final sel = {...picked};
        var query = '';
        return StatefulBuilder(
          builder: (c, set) {
            final q = query.trim().toLowerCase();
            final shown = q.isEmpty
                ? _allContacts
                : [
                    for (final k in _allContacts)
                      if (k.name.toLowerCase().contains(q) || k.phones.any((p) => p.number.replaceAll(' ', '').contains(q.replaceAll(' ', '')))) k,
                  ];
            return AlertDialog(
              title: const Text('Kontakte wählen'),
              content: SizedBox(
                width: 360,
                height: 460,
                child: Column(
                  children: [
                    TextField(
                      key: const Key('contact-search'),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Name oder Nummer suchen',
                        isDense: true,
                      ),
                      onChanged: (v) => set(() => query = v),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '${sel.length} von Hand gewählt, ${shown.length} von ${_allContacts.length} angezeigt. '
                        'In Nextcloud als Favorit („starred“) markierte erscheinen automatisch.',
                        style: Theme.of(c).textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (c, i) {
                          final k = shown[i];
                          return CheckboxListTile(
                            dense: true,
                            value: k.markedFavorite || sel.contains(k.uid),
                            onChanged: k.markedFavorite ? null : (v) => set(() => v == true ? sel.add(k.uid) : sel.remove(k.uid)),
                            title: Text(k.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(k.markedFavorite ? 'In Nextcloud markiert' : (k.phones.isEmpty ? 'Keine Rufnummer' : '${k.phones.length} Rufnummer(n)')),
                            secondary: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ContactAvatar(k, radius: 16),
                                ContactMenuButton(
                                  onSelected: (a) {
                                    wantAct = (a, k);
                                    Navigator.pop(c);
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton.icon(
                  key: const Key('contact-new'),
                  onPressed: () {
                    wantNew = true;
                    Navigator.pop(c);
                  },
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Neu'),
                ),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
                FilledButton(onPressed: () => Navigator.pop(c, sel), child: const Text('Übernehmen')),
              ],
            );
          },
        );
      },
    );
    if (wantNew) {
      await _newContact();
      return;
    }
    final act = wantAct;
    if (act != null) {
      if (act.$1 == ContactAction.edit) {
        await _editContact(act.$2);
      } else {
        await _removeContact(act.$2);
      }
      if (mounted) await _chooseFavs();
      return;
    }
    if (res == null) return;
    stows.dashFavContacts.value = res.toList();
    final favs = [for (final c in _allContacts) if (c.markedFavorite || res.contains(c.uid)) c];
    stows.dashFavCache.value = jsonEncode([for (final c in favs) c.toJson()]);
    if (mounted) setState(() => _favs = favs);
  }

  /// Wähltastatur: Nummer eingeben oder Kontakt suchen; der Anruf läuft über das Telefon von Android.
  Future<void> _openDialPad() async {
    // Sofort öffnen: Die Kontaktliste wird im Hintergrund geholt und erscheint, sobald sie da ist.
    if (_allContacts.isEmpty) unawaited(_loadFavs());
    if (!mounted) return;
    await showDialPad(
      context,
      contacts: _allContacts,
      favorites: _favs,
      liveContacts: _contactsLive,
      onCallNumber: Phone.call,
      onCallContact: _callContact,
      onSaveNumber: (n) => _newContact(phone: n),
      onNewContact: _newContact,
      onEditContact: _editContact,
      onDeleteContact: _removeContact,
    );
  }

  Future<void> _callContact(DavContact c) async {
    if (c.phones.isEmpty) {
      _snack('${c.name} hat keine Rufnummer.');
      return;
    }
    if (c.phones.length == 1) {
      await Phone.call(c.phones.first.number);
      return;
    }
    final n = await showModalBottomSheet<DavPhone>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(c.name, style: Theme.of(ctx).textTheme.titleMedium)),
            for (final p in c.phones)
              ListTile(
                leading: const Icon(Icons.phone),
                title: Text(p.number),
                subtitle: Text(p.label),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
    if (n != null) await Phone.call(n.number);
  }

  // --------------------------------------------------------------- Hilfen

  static String _two(int n) => n.toString().padLeft(2, '0');
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  String _dayLabel(DateTime d) {
    final today = _day(DateTime.now());
    final diff = _day(d).difference(today).inDays;
    final date = '${_wd[d.weekday - 1]}, ${d.day}. ${_mon[d.month - 1]}';
    if (diff == 0) return 'Heute · $date';
    if (diff == 1) return 'Morgen · $date';
    return date;
  }


  Future<void> _choose() async {
    if (NextcloudDav.notReadyReason() != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Du bist nicht bei Nextcloud angemeldet.')));
      return;
    }
    List<DavCollection> cals, lists;
    try {
      cals = await NextcloudDav.fetchCollections(NcKind.event);
      lists = await NextcloudDav.fetchCollections(NcKind.task);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;
    final selCal = stows.dashCalendars.value.toSet();
    final selList = stows.dashTaskLists.value.toSet();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Startseite: was anzeigen?'),
          content: SizedBox(
            width: 380,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Text('Kalender', style: TextStyle(fontWeight: FontWeight.bold)),
                for (final k in cals)
                  CheckboxListTile(
                    dense: true,
                    secondary: Icon(Icons.circle, size: 14, color: k.color == null ? Theme.of(c).colorScheme.outline : Color(k.color!)),
                    title: Text(k.name),
                    value: selCal.contains(k.url.toString()),
                    onChanged: (v) => set(() => v == true ? selCal.add(k.url.toString()) : selCal.remove(k.url.toString())),
                  ),
                const SizedBox(height: 8),
                const Text('Aufgabenlisten', style: TextStyle(fontWeight: FontWeight.bold)),
                for (final k in lists)
                  CheckboxListTile(
                    dense: true,
                    secondary: Icon(Icons.circle, size: 14, color: k.color == null ? Theme.of(c).colorScheme.outline : Color(k.color!)),
                    title: Text(k.name),
                    value: selList.contains(k.url.toString()),
                    onChanged: (v) => set(() => v == true ? selList.add(k.url.toString()) : selList.remove(k.url.toString())),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Übernehmen')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    stows.dashCalendars.value = selCal.toList();
    stows.dashTaskLists.value = selList.toList();
    await _refresh();
  }

  Future<void> _loadCalls() async {
    final ok = await CallLogReader.hasPermission();
    List<CallEntry> calls = const [];
    if (ok) {
      try {
        calls = await CallLogReader.recent(limit: 15);
      } catch (e) {
        _log.warning('Anrufliste nicht lesbar: $e');
      }
    }
    if (mounted) {
      setState(() {
        _callsOk = ok;
        _calls = calls;
      });
    }
  }

  Future<void> _allowCalls() async {
    await CallLogReader.request();
    await _loadCalls();
  }

  Future<void> _dial(CallEntry c) async {
    if (c.number.isEmpty) return;
    await Phone.call(c.number);
  }

  // ----------------------------------------------------------- Bearbeiten

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<List<DavCollection>?> _collections(NcKind kind) async {
    final reason = NextcloudDav.notReadyReason();
    if (reason != null) {
      _snack(reason);
      return null;
    }
    try {
      if (kind == NcKind.event) return _calCache ??= await NextcloudDav.fetchCollections(kind);
      return _listCache ??= await NextcloudDav.fetchCollections(kind);
    } catch (e) {
      _snack('$e');
      return null;
    }
  }

  /// Voller Termin-Editor (wie im Kalender). `false`, wenn der lokale Kalenderspeicher noch keinen
  /// beschreibbaren Kalender kennt (dann greift der einfache Editor).
  Future<bool> _fullEvent({DavEvent? e, String? title}) async {
    final repo = CalRepo.instance;
    // Der Kalenderspeicher wird sonst erst beim Öffnen der Kalenderansicht geladen.
    await repo.load();
    if (repo.calendars.where((c) => !c.readOnly).isEmpty) await repo.sync();
    if (repo.calendars.where((c) => !c.readOnly).isEmpty) return false;
    CalEvent? ev;
    CalOccurrence? occ;
    if (e != null) {
      ev = _findInRepo(repo, e);
      if (ev == null) {
        await repo.sync(); // Termin ist evtl. neu auf dem Server
        ev = _findInRepo(repo, e);
      }
      if (ev == null) return false;
      occ = CalOccurrence(ev, e.start, e.end);
    }
    if (!mounted) return true;
    final pref = stows.dashCalendars.value.firstOrNull;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EventEditorPage(event: ev, occurrence: occ, initialTitle: title, calendarUrl: pref)),
    );
    if (mounted) await _refresh();
    return true;
  }

  /// Termin der Startseite im Kalenderspeicher: über den Server-Pfad, sonst über Titel und Beginn.
  CalEvent? _findInRepo(CalRepo repo, DavEvent e) {
    final h = e.href;
    final byHref = h == null ? null : repo.eventByHref(h);
    if (byHref != null) return byHref;
    final from = DateTime(e.start.year, e.start.month, e.start.day);
    for (final o in repo.occurrences(from, from.add(const Duration(days: 1)), onlyVisible: false)) {
      if (o.event.title == e.title && o.start == e.start) return repo.master(o.event.calendarUrl, o.event.uid) ?? o.event;
    }
    return null;
  }

  Future<void> _editEvent([DavEvent? e, String? title]) async {
    if (await _fullEvent(e: e, title: title)) return;
    final cals = await _collections(NcKind.event);
    if (cals == null || !mounted) return;
    final pref = stows.dashCalendars.value.firstOrNull;
    final writable = [for (final k in cals) if (!k.subscribed) k];
    if (await showEventEditor(context, event: e, calendars: writable.isEmpty ? cals : writable, preferredCalendarUrl: pref)) {
      await _refresh();
    }
  }

  Future<void> _editTask([DavTask? t, String? title]) async {
    final lists = await _collections(NcKind.task);
    if (lists == null || !mounted) return;
    final pref = stows.dashTaskLists.value.firstOrNull;
    if (await showFullTaskEditor(context, task: t, lists: lists, preferredListUrl: pref, initialText: title)) {
      await _refresh();
    }
  }

  Future<void> _voiceTask() async {
    final lists = await _collections(NcKind.task);
    if (lists == null || !mounted) return;
    final pref = stows.dashTaskLists.value.firstOrNull;
    if (await captureTaskByVoice(context, lists: lists, preferredListUrl: pref)) await _refresh();
  }

  Future<void> _completeTask(DavTask t) async {
    try {
      await NextcloudDav.updateTask(t, complete: true);
      // sofort aus der Anzeige nehmen, dann abgleichen
      if (mounted) {
        setState(() {
          _tasks = [for (final x in _tasks) if (x.href != t.href) x];
          _doneTasks.add(t);
        });
      }
      await _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _rescheduleTask(DavTask t, DateTime day) async {
    final old = t.due;
    final due = t.dueHasTime && old != null ? DateTime(day.year, day.month, day.day, old.hour, old.minute) : DateTime(day.year, day.month, day.day);
    try {
      await NextcloudDav.updateTask(t, changeDue: true, due: due, dueHasTime: t.dueHasTime);
      await _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _setPriority(DavTask t, int p) async {
    try {
      await NextcloudDav.updateTask(t, changePriority: true, priority: p);
      await _refresh();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _pickRescheduleDate(DavTask t) async {
    final d = await wheelDate(
      context: context,
      initialDate: t.due ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) await _rescheduleTask(t, d);
  }

  Future<void> _add() async {
    final what = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.event), title: const Text('Neuer Termin'), onTap: () => Navigator.of(c).pop('event')),
            ListTile(leading: const Icon(Icons.checklist), title: const Text('Neue Aufgabe'), onTap: () => Navigator.of(c).pop('task')),
            if (Speech.supported)
              ListTile(key: const Key('add-task-voice'), leading: const Icon(Icons.mic), title: const Text('Aufgabe per Sprache'), onTap: () => Navigator.of(c).pop('voice')),
            ListTile(key: const Key('add-contact'), leading: const Icon(Icons.person_add_alt_1), title: const Text('Neuer Kontakt'), onTap: () => Navigator.of(c).pop('contact')),
          ],
        ),
      ),
    );
    if (what == 'event') await _editEvent();
    if (what == 'task') await _editTask();
    if (what == 'voice') await _voiceTask();
    if (what == 'contact') await _newContact();
  }

  /// Lädt die Termine des angezeigten Monats für den Monatskalender.
  Future<void> _loadMonth([DateTime? month]) async {
    if (month != null) _monthShown = month;
    final shown = _monthShown;
    final cals = stows.dashCalendars.value;
    if (cals.isEmpty) {
      if (mounted) setState(() => _monthEvents = const []);
      return;
    }
    try {
      final from = DateTime(shown.year, shown.month);
      final to = DateTime(shown.year, shown.month + 1);
      final events = <DavEvent>[];
      for (final c in await NextcloudDav.fetchCollections(NcKind.event).timeout(const Duration(seconds: 15))) {
        if (!cals.contains(c.url.toString())) continue;
        events.addAll(await NextcloudDav.fetchEvents(c, from, to).timeout(const Duration(seconds: 15)));
      }
      events.sort((a, b) => a.start.compareTo(b.start));
      if (mounted && shown == _monthShown) setState(() => _monthEvents = events);
    } catch (e, st) {
      _log.warning('Startseite: Monatsabruf fehlgeschlagen: $e', e, st);
    }
  }

  Future<void> _showDay(DateTime d) async {
    final next = DateTime(d.year, d.month, d.day + 1);
    final list = [
      for (final e in _monthEvents)
        if (e.start.isBefore(next) && (e.end.isAfter(d) || e.start == d)) e,
    ];
    final picked = await showModalBottomSheet<DavEvent?>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text('${_wd[d.weekday - 1]}, ${d.day}. ${_mon[d.month - 1]} ${d.year}', style: Theme.of(ctx).textTheme.titleMedium)),
            if (list.isEmpty) const ListTile(leading: Icon(Icons.event_available), title: Text('Keine Termine')),
            for (final e in list)
              ListTile(
                leading: const Icon(Icons.event),
                title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(e.allDay ? 'ganztägig' : '${_two(e.start.hour)}:${_two(e.start.minute)}–${_two(e.end.hour)}:${_two(e.end.minute)}'),
                onTap: () => Navigator.pop(ctx, e),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      await _editEvent(picked);
      unawaited(_loadMonth());
    }
  }

  // ------------------------------------------------- Widget-Layout (Raster)

  bool _isKnown(String type) => DashRegistry.isKnown(type);

  /// Holt das Layout für Ausrichtung und Spaltenzahl (gespeichert oder Standard).
  DashLayout _layoutFor(int cols, bool landscape, int scale) {
    final key = DashStore.keyFor(landscape: landscape, cols: cols, fine: scale > 1);
    final legacyKey = DashStore.keyFor(landscape: landscape, cols: cols ~/ scale);
    if (_layout == null || key != _layoutKey) {
      _layoutKey = key;
      var l = _store.loadOrDefault(key, cols, known: _isKnown, legacyKey: legacyKey, scale: scale);
      // Einmalig je Layout: Karte „Notiz-Erinnerungen“ unten anhängen. Wer sie danach löscht, behält das.
      final offered = stows.dashNoteRemOffered.value.split(',');
      final type = DashRegistry.byId(DashTypes.notizErinnerungen);
      // Aus dem bisherigen (gröberen) Layout übernommen: dort wurde die Karte schon angeboten.
      final alreadyOffered = scale > 1 && offered.contains(legacyKey);
      if (type != null && !offered.contains(key)) {
        if (!alreadyOffered && !l.items.any((e) => e.type == DashTypes.notizErinnerungen)) {
          final c = type.clampSize(type.defW * scale, type.defH, l.cols, scale: scale);
          l = DashOps.add(l, type.id, c.w, c.h).$1;
          _store.save(key, l);
        }
        stows.dashNoteRemOffered.value = [...offered.where((e) => e.isNotEmpty), key].join(',');
      }
      _layout = l;
    }
    return _layout!;
  }

  void _commitLayout(DashLayout l) {
    setState(() => _layout = l);
    _store.save(_layoutKey, l);
  }

  void _openAllApps() => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AllAppsPage())));

  Future<void> _openFavoritesSheet() async {
    if (LauncherFavorites.favoriteApps(LauncherApi.apps.value, LauncherApi.favorites.value).isEmpty) {
      _openAllApps();
      return;
    }
    final all = await showFavoritesSheet(context);
    if (all == true && mounted) _openAllApps();
  }

  Future<void> _addWidget() async {
    final type = await showDashGallery(context);
    final l = _layout;
    if (type == null || l == null || !mounted) return;
    final scale = _scale;
    final c = type.clampSize(type.defW * scale, type.defH, l.cols, scale: scale);
    if (type.id == DashTypes.androidWidget) {
      final picked = await pickHostWidget(context);
      final cur = _layout;
      if (picked == null || cur == null || !mounted) return;
      final (added, item) = DashOps.add(cur, type.id, c.w, c.h);
      _commitLayout(DashOps.setSettings(added, item.id, {androidWidgetIdKey: picked.id, androidWidgetLabelKey: picked.info.label}));
      return;
    }
    _commitLayout(DashOps.add(l, type.id, c.w, c.h).$1);
  }

  void _deleteWidget(DashItem it) {
    final l = _layout;
    if (l == null) return;
    _commitLayout(DashOps.remove(l, it.id));
    final m = ScaffoldMessenger.of(context)..clearSnackBars();
    m.showSnackBar(
      SnackBar(persist: false, 
        duration: const Duration(seconds: 5),
        content: Text('${DashRegistry.byId(it.type)?.name ?? 'Widget'} entfernt'),
        action: SnackBarAction(
          label: 'Rückgängig',
          onPressed: () {
            final cur = _layout;
            if (cur == null || !mounted) return;
            _commitLayout(DashOps.restore(cur, it));
          },
        ),
      ),
    );
  }

  Future<void> _widgetSettings(DashItem it) async {
    final type = DashRegistry.byId(it.type);
    final l = _layout;
    if (type?.settings == null || l == null) return;
    final res = await type!.settings!(context, this, it);
    if (res == null || !mounted) return;
    final cur = _layout;
    if (cur == null) return;
    _commitLayout(DashOps.setSettings(cur, it.id, res));
  }

  void _resetLayout() {
    final before = _layout;
    if (before == null) return;
    _commitLayout(_scale > 1 ? DashDefaults.scaled(before.cols ~/ _scale, _scale) : DashDefaults.forCols(before.cols));
    final m = ScaffoldMessenger.of(context)..clearSnackBars();
    m.showSnackBar(
      SnackBar(persist: false, 
        duration: const Duration(seconds: 5),
        content: const Text('Auf Standard zurückgesetzt'),
        action: SnackBarAction(label: 'Rückgängig', onPressed: () => _commitLayout(before)),
      ),
    );
  }

  void _setEditing(bool v) {
    if (_editing == v) return;
    setState(() => _editing = v);
  }

  // --------------------------------------------------------- DashHost

  @override
  BuildContext get hostContext => context;
  @override
  List<DavEvent> get events => _events;
  @override
  List<DavEvent> get monthEvents => _monthEvents;
  @override
  List<DavTask> get tasks => _tasks;
  @override
  List<DavTask> get doneTasks => _doneTasks;
  @override
  List<DavContact> get favContacts => _favs;
  @override
  List<CallEntry> get calls => _calls;
  @override
  bool get callsAllowed => _callsOk;
  @override
  bool get nextcloudChosen => !(stows.dashCalendars.value.isEmpty && stows.dashTaskLists.value.isEmpty);
  @override
  DateTime? get filterDay => _filterDay;
  @override
  String? get filterTargetId => _layout?.items.where((i) => i.type == DashTypes.termine).firstOrNull?.id;
  @override
  void setFilterDay(DateTime? d) => setState(() => _filterDay = d);
  @override
  Future<void> editEvent([DavEvent? e]) => _editEvent(e);
  @override
  Future<void> editTask([DavTask? t]) => _editTask(t);
  @override
  Future<void> completeTask(DavTask t) => _completeTask(t);
  @override
  Future<void> setPriority(DavTask t, int p) => _setPriority(t, p);
  @override
  Future<void> rescheduleTask(DavTask t, String when) {
    final base = _day(DateTime.now());
    return switch (when) {
      'today' => _rescheduleTask(t, base),
      'tomorrow' => _rescheduleTask(t, DateTime(base.year, base.month, base.day + 1)),
      'day2' => _rescheduleTask(t, DateTime(base.year, base.month, base.day + 2)),
      'week' => _rescheduleTask(t, DateTime(base.year, base.month, base.day + 7)),
      _ => _pickRescheduleDate(t),
    };
  }

  @override
  Future<void> callContact(DavContact c) => _callContact(c);
  @override
  Future<void> contactSheet(DavContact c) => _contactSheet(c);
  @override
  Future<void> chooseFavContacts() => _chooseFavs();
  @override
  Future<void> allowCalls() => _allowCalls();
  @override
  Future<void> dial(CallEntry c) => _dial(c);
  @override
  Future<void> chooseSources() => _choose();
  @override
  void loadMonth(DateTime month) => unawaited(_loadMonth(month));

  @override
  void onDay(DateTime d) {
    // Mit einem Termine-Widget: Tag dort als Filter zeigen (nochmal antippen hebt ihn auf).
    if (filterTargetId != null) {
      setState(() => _filterDay = _filterDay != null && _day(_filterDay!) == _day(d) ? null : d);
      return;
    }
    unawaited(_showDay(d));
  }

  @override
  bool get editing => _editing;

  @override
  Future<void> configure(DashItem item) => _widgetSettings(item);

  @override
  Future<List<String>> calendarNames() => _names(NcKind.event, stows.dashCalendars.value, {for (final e in _events) ?e.calendar});

  @override
  Future<List<String>> taskListNames() => _names(NcKind.task, stows.dashTaskLists.value, {for (final t in _tasks) ?t.list});

  Future<List<String>> _names(NcKind kind, List<String> chosen, Set<String> fallback) async {
    try {
      final l = await _collections(kind);
      if (l != null) {
        final n = [for (final c in l) if (chosen.contains(c.url.toString())) c.name];
        if (n.isNotEmpty) return n;
      }
    } on Object {
      // dann die Namen aus den geladenen Daten
    }
    return fallback.toList()..sort();
  }

  // --------------------------------------------------------------- Bauen

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    return Scaffold(
      appBar: AppBar(
        // Schmale Kopfzeile: Datum klein, Ort und Wetter in derselben Zeile.
        toolbarHeight: 44,
        titleTextStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
        title: _editing
            ? const Text('Startseite bearbeiten')
            : Row(
                children: [
                  Text('${_wd[now.weekday - 1]}, ${now.day}. ${_mon[now.month - 1]} ${now.year}'),
                  if (WeatherPlaceLine.visible())
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: WeatherPlaceLine(compact: true)),
                      ),
                    ),
                ],
              ),
        actions: _editing
            ? [
                IconButton(key: const Key('dash-add'), tooltip: 'Widget hinzufügen', icon: const Icon(Icons.add), onPressed: _addWidget),
                PopupMenuButton<String>(
                  key: const Key('dash-more'),
                  onSelected: (v) {
                    if (v == 'reset') _resetLayout();
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'reset', child: Text('Auf Standard zurücksetzen'))],
                ),
                TextButton(key: const Key('dash-done'), onPressed: () => _setEditing(false), child: const Text('Fertig')),
              ]
            : [
                IconButton(key: const Key('dash-edit-btn'), tooltip: 'Startseite bearbeiten', icon: const Icon(Icons.edit_outlined), onPressed: () => _setEditing(true)),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else
                  IconButton(
                    tooltip: 'Aktualisieren',
                    icon: const Icon(Icons.refresh),
                    onPressed: () {
                      unawaited(_loadFavs(force: true));
                      unawaited(_loadCalls());
                      unawaited(_refresh());
                    },
                  ),
                PopupMenuButton<String>(
                  key: const Key('dash-menu'),
                  onSelected: (v) {
                    if (v == 'choose') _choose();
                    if (v == 'dups') _openDuplicates();
                    if (v == 'contacts') _openContacts();
                    if (v == 'bookmarks') _openBookmarks();
                    if (v == 'browser') _openBrowser();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'choose', child: Text('Kalender und Aufgabenlisten wählen …')),
                    PopupMenuItem(key: Key('new-contact-btn'), value: 'contacts', child: Text('Kontakte, Abgleich und Favoriten …')),
                    PopupMenuItem(key: Key('bookmarks-btn'), value: 'bookmarks', child: Text('Lesezeichen (Nextcloud) …')),
                    PopupMenuItem(key: Key('browser-btn'), value: 'browser', child: Text('Browser …')),
                    PopupMenuItem(key: Key('dup-contacts-btn'), value: 'dups', child: Text('Doppelte Kontakte suchen …')),
                  ],
                ),
              ],
      ),
      floatingActionButton: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (LauncherApi.supported) ...[
            Semantics(
              label: 'Favoriten und Alle Apps',
              child: GestureDetector(
              // Langes Drücken: gleich „Alle Apps“; Tippen: Schnellauswahl mit den Favoriten.
              onLongPress: _openAllApps,
              child: FloatingActionButton(
            mini: MediaQuery.sizeOf(context).width < 600,
              key: const Key('apps-fab'),
              heroTag: 'apps-fab',
              // Kein tooltip: Der FAB-Tooltip fängt das lange Drücken ab, dann käme „Alle Apps“ nie.
              onPressed: _openFavoritesSheet,
              child: ValueListenableBuilder<Map<String, int>>(
                valueListenable: LauncherApi.badges,
                builder: (context, m, _) {
                  final n = LauncherFavorites.total(m);
                  return Badge(
                    key: const Key('apps-fab-badge'),
                    isLabelVisible: n > 0,
                    label: Text(n > 99 ? '99+' : '$n'),
                    backgroundColor: Colors.red,
                    textColor: Colors.white,
                    child: const Icon(Icons.apps),
                  );
                },
              ),
            ),
            ),
            ),
            SizedBox(width: MediaQuery.sizeOf(context).width < 600 ? 8 : 12),
            FloatingActionButton(
            mini: MediaQuery.sizeOf(context).width < 600,
              key: const Key('camera-fab'),
              heroTag: 'camera-fab',
              tooltip: 'Kamera starten',
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                if (!await LauncherApi.openCamera()) {
                  messenger.showSnackBar(const SnackBar(content: Text('Keine Kamera-App gefunden.')));
                }
              },
              child: const Icon(Icons.photo_camera_outlined),
            ),
            SizedBox(width: MediaQuery.sizeOf(context).width < 600 ? 8 : 12),
          ],
          FloatingActionButton(
            mini: MediaQuery.sizeOf(context).width < 600,
            key: const Key('voice-fab'),
            heroTag: 'voice-fab',
            tooltip: 'Schnelle Sprachaufnahme (startet sofort)',
            onPressed: () => showVoiceSheet(context, autoStart: true),
            child: const Icon(Icons.mic),
          ),
          SizedBox(width: MediaQuery.sizeOf(context).width < 600 ? 8 : 12),
          FloatingActionButton(
            mini: MediaQuery.sizeOf(context).width < 600,
            heroTag: 'dial-fab',
            tooltip: 'Telefon: Nummer wählen, Kontakte',
            onPressed: _openDialPad,
            child: const Icon(Icons.dialpad),
          ),
          SizedBox(width: MediaQuery.sizeOf(context).width < 600 ? 8 : 12),
          FloatingActionButton(
            mini: MediaQuery.sizeOf(context).width < 600,heroTag: 'add-fab', tooltip: 'Termin, Aufgabe oder Kontakt anlegen', onPressed: _add, child: const Icon(Icons.add)),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final cs = Theme.of(context).colorScheme;
          final scale = DashGrid.scaleFor(box.maxWidth);
          _scale = scale;
          final cols = DashGrid.colsFor(box.maxWidth) * scale;
          final layout = _layoutFor(cols, landscape, scale);
          final stand = _stand == null
              ? null
              : Text(
                  'Stand Nextcloud: ${_day(_stand!) == _day(now) ? 'heute' : '${_stand!.day}.${_stand!.month}.'} ${_two(_stand!.hour)}:${_two(_stand!.minute)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                );
          final grid = DashGridView(
            key: ValueKey('dash-grid-$_layoutKey'),
            layout: layout,
            host: this,
            editing: _editing,
            onChanged: _commitLayout,
            onDelete: _deleteWidget,
            onSettings: _widgetSettings,
            onEnterEdit: () {
              HapticFeedback.mediumImpact();
              _setEditing(true);
            },
            // Unten liegen die runden Buttons: darüber endet der Inhalt.
            bottomPadding: 96,
            scale: scale,
          );
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(
              children: [
                if (_editing)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('Ziehen zum Verschieben, Ecke unten rechts zum Vergrößern, × zum Entfernen.', style: Theme.of(context).textTheme.bodySmall),
                  ),
                if (!_editing) const MediaBar(),
                if (_error != null && !_editing) _note(cs, _error!),
                if (_offline && _error == null && !_editing) _calmNote(cs, NetErrors.note(_stand)),
                const SizedBox(height: 8),
                Expanded(
                  child: _editing
                      ? grid
                      : RefreshIndicator(
                          onRefresh: () async {
                            unawaited(_loadFavs(force: true));
                            unawaited(_loadCalls());
                            await _refresh();
                          },
                          child: grid,
                        ),
                ),
                if (stand != null && !_editing) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: stand),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Ruhiger Hinweis (grau) für Netzprobleme.
  Widget _calmNote(ColorScheme cs, String text) => Padding(
    key: const Key('dash-offline-note'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    child: Row(
      children: [
        Icon(Icons.cloud_off_outlined, size: 16, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );

  Widget _note(ColorScheme cs, String text) => Card(
    color: cs.errorContainer,
    child: Padding(padding: const EdgeInsets.all(10), child: Text(text, style: TextStyle(color: cs.onErrorContainer), maxLines: 3, overflow: TextOverflow.ellipsis)),
  );


  /// Langes Drücken auf einen Kontakt: bearbeiten oder löschen (kein ⋮ in der schmalen Karte).
  Future<void> _contactSheet(DavContact c) async {
    final a = await showModalBottomSheet<ContactAction>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(ctx).textTheme.titleMedium)),
            ListTile(key: const Key('contact-sheet-edit'), leading: const Icon(Icons.edit), title: const Text('Bearbeiten …'), onTap: () => Navigator.pop(ctx, ContactAction.edit)),
            ListTile(key: const Key('contact-sheet-delete'), leading: const Icon(Icons.delete_outline), title: const Text('Löschen …'), onTap: () => Navigator.pop(ctx, ContactAction.delete)),
          ],
        ),
      ),
    );
    if (a == ContactAction.edit) await _editContact(c);
    if (a == ContactAction.delete) await _removeContact(c);
  }
}
