import 'dart:async';
import 'dart:convert';

import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/components/tasks/new_contact_dialog.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/pages/home/duplicate_contacts_page.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/dashboard_edit.dart';
import 'package:saber/pages/home/dial_pad.dart';
import 'package:saber/pages/home/dashboard_month.dart';
import 'package:saber/pages/home/favorites_strip.dart';
import 'package:saber/pages/home/home.dart';
import 'package:url_launcher/url_launcher.dart';

/// Feder-Startseite: Termine und Aufgaben der nächsten Tage aus Nextcloud,
/// Favoriten-Kontakte und Sprünge in die Bereiche.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  /// Wie viele Kalendertage (ab heute) Termine und Aufgaben gezeigt werden.
  static const days = 3;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with WidgetsBindingObserver {
  static final _log = Logger('Dashboard');

  List<DavEvent> _events = const [];
  List<DavTask> _tasks = const [];
  List<DavEvent> _monthEvents = const [];
  DateTime _monthShown = DateTime(DateTime.now().year, DateTime.now().month);
  List<DavContact> _favs = const [];
  List<DavContact> _allContacts = const [];
  String? _error;
  var _loading = false;
  DateTime? _stand;
  List<CallEntry> _calls = const [];
  bool _callsOk = false;
  List<DavCollection>? _calCache, _listCache;

  static const _wd = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
  static const _mon = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readCache();
    unawaited(KinoLibrary.instance.load().then((_) {
      if (mounted) setState(() {});
    }));
    unawaited(_loadCalls());
    // Termine und Aufgaben zuerst; die große Kontaktliste erst danach, damit sie
    // die Verbindung zu Nextcloud nicht beim Start blockiert.
    unawaited(_refresh().whenComplete(_loadFavs));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadFavs());
      unawaited(_loadCalls());
      unawaited(_refresh());
    }
  }

  // ----------------------------------------------------------------- Daten

  void _readCache() {
    try {
      final raw = stows.dashCache.value;
      if (raw.isEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _events = [for (final e in (j['e'] as List)) DavEvent.fromJson((e as Map).cast<String, dynamic>())];
      _tasks = [for (final e in (j['t'] as List)) DavTask.fromJson((e as Map).cast<String, dynamic>())];
      _stand = DateTime.fromMillisecondsSinceEpoch(j['s'] as int);
    } catch (e) {
      _log.warning('Zwischenspeicher der Startseite unlesbar: $e');
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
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
    } catch (e, st) {
      _log.warning('Startseite: Abruf fehlgeschlagen: $e', e, st);
      if (mounted) {
        setState(() => _error = e is TimeoutException
            ? 'Nextcloud hat nicht rechtzeitig geantwortet (zeige letzten Stand). Zum Wiederholen nach unten ziehen oder auf Aktualisieren tippen.'
            : 'Abruf nicht möglich (zeige letzten Stand). $e');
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
      final events = <DavEvent>[];
      final tasks = <DavTask>[];
      if (cals.isNotEmpty) {
        for (final c in await NextcloudDav.fetchCollections(NcKind.event).timeout(const Duration(seconds: 15))) {
          if (!cals.contains(c.url.toString())) continue;
          events.addAll(await NextcloudDav.fetchEvents(c, from, to).timeout(const Duration(seconds: 15)));
        }
      }
      if (lists.isNotEmpty) {
        for (final c in await NextcloudDav.fetchCollections(NcKind.task).timeout(const Duration(seconds: 15))) {
          if (!lists.contains(c.url.toString())) continue;
          tasks.addAll(await NextcloudDav.fetchOpenTasks(c).timeout(const Duration(seconds: 15)));
        }
      }
      events.sort((a, b) => a.start.compareTo(b.start));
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
    } on TimeoutException {
      // Eine langsame Antwort einmal wiederholen, bevor ein Fehler gezeigt wird.
      if (!retryOnTimeout) rethrow;
      await _fetchAll(cals, lists, retryOnTimeout: false);
    }
  }

  /// Favoriten: Kontakte, die in Nextcloud als Favorit/„starred“ markiert sind,
  /// plus die hier von Hand gewählten.
  DateTime? _favsLoadedAt;

  Future<void> _loadFavs({bool force = false}) async {
    // Alle Kontakte aller Adressbücher zu laden ist teuer (Netz und Auswertung):
    // nicht bei jedem Zurückkehren in die App, nur alle 15 Minuten oder auf Wunsch.
    final last = _favsLoadedAt;
    if (!force && last != null && _allContacts.isNotEmpty && DateTime.now().difference(last) < const Duration(minutes: 15)) {
      return;
    }
    if (_favs.isEmpty) {
      try {
        final raw = stows.dashFavCache.value;
        if (raw.isNotEmpty) {
          final l = [for (final e in jsonDecode(raw) as List) DavContact.fromJson(e)].whereType<DavContact>().toList();
          if (mounted) setState(() => _favs = l);
        }
      } catch (_) {}
    }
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
      if (mounted) {
        setState(() {
          _allContacts = all;
          _favs = favs;
        });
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
    if (_allContacts.isEmpty) {
      try {
        await _loadFavs(force: true).timeout(const Duration(seconds: 8));
      } on Object {
        // ohne Kontaktliste geht die Tastatur trotzdem
      }
    }
    if (!mounted) return;
    await showDialPad(
      context,
      contacts: _allContacts,
      favorites: _favs,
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

  void _go(String subpage) => context.go('${RoutePaths.prefixOfHome}/$subpage');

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
                    title: Text(k.name),
                    value: selCal.contains(k.url.toString()),
                    onChanged: (v) => set(() => v == true ? selCal.add(k.url.toString()) : selCal.remove(k.url.toString())),
                  ),
                const SizedBox(height: 8),
                const Text('Aufgabenlisten', style: TextStyle(fontWeight: FontWeight.bold)),
                for (final k in lists)
                  CheckboxListTile(
                    dense: true,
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

  Future<void> _editEvent([DavEvent? e]) async {
    final cals = await _collections(NcKind.event);
    if (cals == null || !mounted) return;
    final pref = stows.dashCalendars.value.firstOrNull;
    if (await showEventEditor(context, event: e, calendars: cals, preferredCalendarUrl: pref)) {
      await _refresh();
    }
  }

  Future<void> _editTask([DavTask? t]) async {
    final lists = await _collections(NcKind.task);
    if (lists == null || !mounted) return;
    final pref = stows.dashTaskLists.value.firstOrNull;
    if (await showTaskEditor(context, task: t, lists: lists, preferredListUrl: pref)) {
      await _refresh();
    }
  }

  Future<void> _completeTask(DavTask t) async {
    try {
      await NextcloudDav.updateTask(t, complete: true);
      // sofort aus der Anzeige nehmen, dann abgleichen
      if (mounted) setState(() => _tasks = [for (final x in _tasks) if (x.href != t.href) x]);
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
    final d = await showDatePicker(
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
            ListTile(key: const Key('add-contact'), leading: const Icon(Icons.person_add_alt_1), title: const Text('Neuer Kontakt'), onTap: () => Navigator.of(c).pop('contact')),
          ],
        ),
      ),
    );
    if (what == 'event') await _editEvent();
    if (what == 'task') await _editTask();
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

  // --------------------------------------------------------------- Bauen

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final nothingChosen = stows.dashCalendars.value.isEmpty && stows.dashTaskLists.value.isEmpty;
    _flow = MediaQuery.sizeOf(context).width < 520;
    final events = _panel(
      cs,
      Icons.event,
      'Termine',
      nothingChosen ? [_choosePrompt()] : _eventRows(cs),
      onAdd: () => _editEvent(),
    );
    final tasks = _panel(
      cs,
      Icons.checklist,
      'Aufgaben',
      nothingChosen ? [_choosePrompt()] : _taskRows(cs),
      onAdd: () => _editTask(),
    );
    final month = DashMonthCard(events: _monthEvents, onMonth: (m) => unawaited(_loadMonth(m)), onDay: _showDay);
    final monthSmall = DashMonthCard(events: _monthEvents, onMonth: (m) => unawaited(_loadMonth(m)), onDay: _showDay, compact: true);
    final recent = _panel(cs, Icons.star, 'Kontakte', _favRows(cs), onAdd: _chooseFavs);
    final calls = _panel(cs, Icons.phone, 'Anrufe', _callRows(cs));
    return Scaffold(
      appBar: AppBar(
        title: Text('${_wd[now.weekday - 1]}, ${now.day}. ${_mon[now.month - 1]} ${now.year}'),
        actions: [
          IconButton(key: const Key('dup-contacts-btn'), tooltip: 'Doppelte Kontakte suchen', icon: const Icon(Icons.people_alt_outlined), onPressed: _openDuplicates),
          IconButton(key: const Key('new-contact-btn'), tooltip: 'Neuer Kontakt', icon: const Icon(Icons.person_add_alt_1), onPressed: () => _newContact()),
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
          IconButton(tooltip: 'Kalender und Aufgabenlisten wählen', icon: const Icon(Icons.tune), onPressed: _choose),
        ],
      ),
      floatingActionButton: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton(
            key: const Key('voice-fab'),
            heroTag: 'voice-fab',
            tooltip: 'Schnelle Sprachaufnahme (startet sofort)',
            onPressed: () => showVoiceSheet(context, autoStart: true),
            child: const Icon(Icons.mic),
          ),
          const SizedBox(width: 12),
          FloatingActionButton(
            heroTag: 'dial-fab',
            tooltip: 'Telefon: Nummer wählen, Kontakte',
            onPressed: _openDialPad,
            child: const Icon(Icons.dialpad),
          ),
          const SizedBox(width: 12),
          FloatingActionButton(heroTag: 'add-fab', tooltip: 'Termin, Aufgabe oder Kontakt anlegen', onPressed: _add, child: const Icon(Icons.add)),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 520;
          final stand = _stand == null
              ? null
              : Text(
                  'Stand Nextcloud: ${_day(_stand!) == _day(now) ? 'heute' : '${_stand!.day}.${_stand!.month}.'} ${_two(_stand!.hour)}:${_two(_stand!.minute)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                );
          // Große Tablets (S11 Ultra): vier Listen nebeneinander (quer) bzw. 2×2 (hoch),
          // rechts ein breiter Monatskalender. Kleinere Geräte behalten ihr Layout.
          if (MediaQuery.sizeOf(context).shortestSide >= 840) {
            final landscape = box.maxWidth >= 1100;
            final month = DashMonthCard(events: _monthEvents, onMonth: (m) => unawaited(_loadMonth(m)), onDay: _showDay);
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  _jumpRow(cs),
                  const FavoritesStrip(),
                  if (_error != null) _note(cs, _error!),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: landscape
                              ? Row(
                                  children: [
                                    Expanded(child: events),
                                    const SizedBox(width: 8),
                                    Expanded(child: tasks),
                                    const SizedBox(width: 8),
                                    Expanded(child: recent),
                                    const SizedBox(width: 8),
                                    Expanded(child: calls),
                                  ],
                                )
                              : Column(
                                  children: [
                                    Expanded(child: Row(children: [Expanded(child: events), const SizedBox(width: 8), Expanded(child: tasks)])),
                                    const SizedBox(height: 8),
                                    Expanded(child: Row(children: [Expanded(child: recent), const SizedBox(width: 8), Expanded(child: calls)])),
                                  ],
                                ),
                        ),
                        const SizedBox(width: 8),
                        // Unten rechts liegen die drei runden Buttons: darüber endet der Kalender.
                        SizedBox(
                          width: landscape ? 380 : 320,
                          child: Column(children: [Expanded(child: month), const SizedBox(height: 68)]),
                        ),
                      ],
                    ),
                  ),
                  if (stand != null) Padding(padding: const EdgeInsets.only(top: 4), child: stand),
                ],
              ),
            );
          }
          if (wide) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  _jumpRow(cs),
                  const FavoritesStrip(),
                  if (_error != null) _note(cs, _error!),
                  const SizedBox(height: 8),
                  Expanded(
                    flex: 6,
                    child: Row(
                      children: [
                        Expanded(child: events),
                        const SizedBox(width: 8),
                        Expanded(child: tasks),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    flex: 4,
                    child: Row(
                      children: [
                        Expanded(child: recent),
                        const SizedBox(width: 8),
                        Expanded(child: calls),
                        const SizedBox(width: 8),
                        // Unten rechts liegen die drei runden Buttons: darüber endet der Kalender.
                        SizedBox(
                          width: 200,
                          child: Column(children: [Expanded(child: monthSmall), const SizedBox(height: 68)]),
                        ),
                      ],
                    ),
                  ),
                  if (stand != null) Padding(padding: const EdgeInsets.only(top: 4), child: stand),
                ],
              ),
            );
          }
          // schmale Fenster: untereinander, Seite scrollt
          return RefreshIndicator(
            onRefresh: () async {
              unawaited(_loadFavs(force: true));
              unawaited(_loadCalls());
              await _refresh();
            },
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _jumpRow(cs),
                const FavoritesStrip(),
                if (_error != null) _note(cs, _error!),
                const SizedBox(height: 8),
                events,
                const SizedBox(height: 8),
                tasks,
                const SizedBox(height: 8),
                recent,
                const SizedBox(height: 8),
                calls,
                const SizedBox(height: 8),
                SizedBox(height: 300, child: month),
                if (stand != null) Padding(padding: const EdgeInsets.only(top: 4), child: stand),
                const SizedBox(height: 72),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _choosePrompt() => ListTile(
    leading: const Icon(Icons.add_circle_outline),
    title: const Text('Kalender und Aufgabenlisten wählen'),
    subtitle: const Text('Nur die gewählten werden angezeigt.'),
    onTap: _choose,
  );

  Widget _note(ColorScheme cs, String text) => Card(
    color: cs.errorContainer,
    child: Padding(padding: const EdgeInsets.all(10), child: Text(text, style: TextStyle(color: cs.onErrorContainer), maxLines: 3, overflow: TextOverflow.ellipsis)),
  );

  Widget _jumpRow(ColorScheme cs) {
    Widget b(IconData icon, String label, String sub) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10)),
          onPressed: () => _go(sub),
          child: Column(children: [Icon(icon), const SizedBox(height: 2), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))]),
        ),
      ),
    );
    return Row(
      children: [
        b(Icons.auto_stories, 'Tagebuch', HomePage.diarySubpage),
        b(Icons.description, 'Dokumente', HomePage.documentsSubpage),
        b(Icons.table_chart, 'Tabellen', HomePage.sheetsSubpage),
        b(Icons.edit_note, 'Notizen', HomePage.browseSubpage),
        b(Icons.menu_book, 'Lesestube', HomePage.pdfSubpage),
        // Feder-Kino nur auf Geräten, auf denen ein Filmordner gewählt wurde (pro Gerät).
        if (KinoLibrary.instance.rootUri != null)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: FilledButton.tonal(
                key: const Key('jump-kino'),
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10)),
                onPressed: () => _go(HomePage.kinoSubpage),
                child: const Column(children: [Icon(Icons.movie), SizedBox(height: 2), Text('Kino', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12))]),
              ),
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10)),
              onPressed: () => _go(HomePage.calcSubpage),
              child: const Column(children: [Icon(Icons.calculate), SizedBox(height: 2), Text('Rechner', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12))]),
            ),
          ),
        ),
      ],
    );
  }

  /// Karte mit Kopfzeile und eigener, scrollbarer Liste.
  /// Schmale Anzeige: Felder wachsen mit ihrem Inhalt, nur die Seite scrollt (kein Scrollen im Scrollen).
  bool _flow = false;

  Widget _panel(ColorScheme cs, IconData icon, String title, List<Widget> rows, {VoidCallback? onAdd}) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Icon(icon, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              if (onAdd != null) IconButton(tooltip: 'Neu', visualDensity: VisualDensity.compact, icon: const Icon(Icons.add), onPressed: onAdd),
            ],
          ),
        ),
        if (_flow)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows))
        else
          Expanded(child: Scrollbar(child: ListView(padding: const EdgeInsets.only(bottom: 8), children: rows))),
      ],
    ),
  );

  List<Widget> _eventRows(ColorScheme cs) {
    final today = _day(DateTime.now());
    final end = DateTime(today.year, today.month, today.day + DashboardPage.days);
    final byDay = <DateTime, List<DavEvent>>{};
    for (final e in _events) {
      // mehrtägige Termine an jedem Tag im Zeitraum zeigen
      var d = _day(e.start).isBefore(today) ? today : _day(e.start);
      final last = e.allDay ? e.end.subtract(const Duration(seconds: 1)) : e.end;
      do {
        if (d.isBefore(end)) byDay.putIfAbsent(d, () => []).add(e);
        d = DateTime(d.year, d.month, d.day + 1);
      } while (!d.isAfter(_day(last)));
    }
    if (byDay.isEmpty) {
      return [const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Keine Termine in den nächsten Tagen.'))];
    }
    final days = byDay.keys.toList()..sort();
    return [
      for (final d in days) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(_dayLabel(d), style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
        ),
        for (final e in byDay[d]!)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: SizedBox(
              width: 86,
              child: Text(
                e.allDay ? 'ganztägig' : '${_two(e.start.hour)}:${_two(e.start.minute)}–${_two(e.end.hour)}:${_two(e.end.minute)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [if (e.location != null) e.location!, if (e.calendar != null) e.calendar!, if (e.recurring) 'Serie'].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _editEvent(e),
          ),
      ],
    ];
  }

  List<Widget> _taskRows(ColorScheme cs) {
    final today = _day(DateTime.now());
    final end = DateTime(today.year, today.month, today.day + DashboardPage.days);
    final shown = [
      for (final t in _tasks)
        if (t.due != null && t.due!.isBefore(end)) t,
    ]..sort((a, b) {
        // Erst nach Tag, innerhalb des Tages nach Priorität (hoch zuerst), dann Uhrzeit, dann Titel.
        final d = _day(a.due!).compareTo(_day(b.due!));
        if (d != 0) return d;
        final p = a.priorityRank.compareTo(b.priorityRank);
        if (p != 0) return p;
        final t = a.due!.compareTo(b.due!);
        return t != 0 ? t : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    final undated = _tasks.where((t) => t.due == null).length;
    final rows = <Widget>[];
    for (final t in shown) {
      final late = t.dueHasTime ? t.due!.isBefore(DateTime.now()) : _day(t.due!).isBefore(today);
      final d = t.due!;
      final when = _day(d) == today ? 'heute' : '${d.day}.${d.month}.';
      rows.add(
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: const EdgeInsets.only(left: 4, right: 0),
          leading: Checkbox(value: false, onChanged: t.href == null ? null : (_) => _completeTask(t)),
          title: Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${late ? 'überfällig · ' : ''}$when${t.dueHasTime ? ' ${_two(d.hour)}:${_two(d.minute)}' : ''}${t.list == null ? '' : ' · ${t.list}'}',
            style: late ? TextStyle(color: cs.error) : null,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PopupMenuButton<int>(
                tooltip: 'Priorität',
                icon: Icon(
                  t.priority == 0 ? Icons.outlined_flag : Icons.flag,
                  size: 20,
                  color: switch (taskPriorityBucket(t.priority)) { 1 => cs.error, 5 => Colors.orange, 9 => cs.primary, _ => null },
                ),
                onSelected: t.href == null ? null : (v) => _setPriority(t, v),
                itemBuilder: (c) => const [
                  PopupMenuItem(value: 1, child: Text('Hoch')),
                  PopupMenuItem(value: 5, child: Text('Mittel')),
                  PopupMenuItem(value: 9, child: Text('Niedrig')),
                  PopupMenuItem(value: 0, child: Text('Keine')),
                ],
              ),
              PopupMenuButton<String>(
            tooltip: 'Neu terminieren',
            icon: const Icon(Icons.event_repeat, size: 20),
            onSelected: (v) {
              final base = _day(DateTime.now());
              switch (v) {
                case 'today':
                  _rescheduleTask(t, base);
                case 'tomorrow':
                  _rescheduleTask(t, DateTime(base.year, base.month, base.day + 1));
                case 'day2':
                  _rescheduleTask(t, DateTime(base.year, base.month, base.day + 2));
                case 'week':
                  _rescheduleTask(t, DateTime(base.year, base.month, base.day + 7));
                default:
                  _pickRescheduleDate(t);
              }
            },
            itemBuilder: (c) => const [
              PopupMenuItem(value: 'today', child: Text('Heute')),
              PopupMenuItem(value: 'tomorrow', child: Text('Morgen')),
              PopupMenuItem(value: 'day2', child: Text('Übermorgen')),
              PopupMenuItem(value: 'week', child: Text('In einer Woche')),
              PopupMenuItem(value: 'pick', child: Text('Datum wählen …')),
            ],
          ),
            ],
          ),
          onTap: () => _editTask(t),
        ),
      );
    }
    if (rows.isEmpty) {
      rows.add(const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Keine fälligen Aufgaben in den nächsten Tagen.')));
    }
    if (undated > 0) {
      rows.add(Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('Dazu $undated Aufgabe(n) ohne Fälligkeitsdatum.', style: Theme.of(context).textTheme.bodySmall)));
    }
    return rows;
  }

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

  List<Widget> _favRows(ColorScheme cs) {
    if (_favs.isEmpty) {
      return [
        ListTile(
          leading: const Icon(Icons.star_border),
          title: const Text('Keine Favoriten'),
          subtitle: const Text('Antippen und Kontakte wählen. In Nextcloud markierte Favoriten erscheinen automatisch.'),
          onTap: _chooseFavs,
        ),
      ];
    }
    return [
      for (final c in _favs)
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: ContactAvatar(c),
          title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            c.phones.isEmpty ? 'Keine Rufnummer' : (c.phones.length == 1 ? c.phones.first.number : '${c.phones.length} Rufnummern'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Icon(Icons.phone, size: 20, color: cs.primary),
          onTap: () => _callContact(c),
          onLongPress: () => _contactSheet(c),
        ),
    ];
  }

  List<Widget> _callRows(ColorScheme cs) {
    if (!_callsOk) {
      return [
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: const Text('Anrufliste anzeigen'),
          subtitle: const Text('Feder liest nur die letzten Anrufe, nichts verlässt das Gerät.'),
          onTap: _allowCalls,
        ),
      ];
    }
    if (_calls.isEmpty) {
      return [const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text('Keine Anrufe.'))];
    }
    final today = _day(DateTime.now());
    return [
      for (final c in _calls)
        ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: Icon(
            c.missed ? Icons.call_missed : (c.outgoing ? Icons.call_made : Icons.call_received),
            color: c.missed ? cs.error : null,
          ),
          title: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.missed ? TextStyle(color: cs.error) : null),
          subtitle: Text(
            '${_day(c.date) == today ? 'heute' : '${c.date.day}.${c.date.month}.'} ${_two(c.date.hour)}:${_two(c.date.minute)}'
            '${c.missed ? ' · verpasst' : (c.duration > 0 ? ' · ${c.duration ~/ 60}:${_two(c.duration % 60)} min' : '')}',
          ),
          onTap: () => _dial(c),
        ),
    ];
  }
}
