import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/components/birthdays/birthday_dialog.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/birthdays/birthdays.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Geburtstage aus den Kontakten: Meldung zur gewählten Uhrzeit, Fenster mit Konfetti und Widget.
/// Name und Datum liegen dafür im privaten App-Speicher (nicht in der Sicherung des Systems).
class BirthdayService with WidgetsBindingObserver {
  BirthdayService._();
  static final instance = BirthdayService._();
  static final _log = Logger('Birthdays');
  static const _widget = MethodChannel('de.luckykvd.feder/widget');
  /// Zählt hoch, wenn neu gelesen wurde.
  static final revision = ValueNotifier(0);

  static const _firstId = 71000, _count = 14;
  static const _slots = _count * 2;

  Timer? _timer;
  var _started = false;
  var _showing = false;
  DateTime? _loaded;

  static Future<File?> _file() async {
    if (!Platform.isAndroid) return null;
    return File('${(await getApplicationSupportDirectory()).parent.path}/no_backup/birthdays.json');
  }

  static Future<List<Birthday>> load() async {
    try {
      final f = await _file();
      return f == null || !f.existsSync() ? const [] : decodeBirthdays(await f.readAsString());
    } on Object {
      return const [];
    }
  }

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    for (final s in [stows.noticeBirthdays, stows.birthdayMinute]) {
      s.addListener(() => unawaited(plan()));
    }
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(check()));
    // Erst nach dem Start: Kontakte lesen kostet Netz und Zeit.
    Timer(const Duration(seconds: 20), () => unawaited(refresh()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final last = _loaded;
    if (last == null || DateTime.now().difference(last) > const Duration(hours: 6)) unawaited(refresh());
    unawaited(check());
  }

  /// Liest die Geburtstage neu, merkt sie, plant die Meldungen und füllt das Widget.
  Future<void> refresh() async {
    try {
      final file = await _file();
      if (file == null) return;
      final contacts = <DavContact>[];
      var online = false;
      try {
        if (NextcloudDav.notReadyReason() == null) {
          for (final book in await NextcloudDav.fetchCollections(NcKind.contact)) {
            contacts.addAll(await NextcloudDav.fetchContacts(book));
          }
          online = true;
        }
      } on Object catch (e) {
        _log.fine('Adressbücher nicht erreichbar: ${e.runtimeType}');
      }
      if (!online) contacts.addAll(await cachedContacts());
      // Ohne jeden Kontakt den alten Stand behalten.
      if (contacts.isEmpty) return;
      final all = <Birthday>{for (final c in contacts) ?Birthday.parse(c.name, c.birthday)}.toList();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode([for (final b in all) b.toJson()]), flush: true);
      _loaded = DateTime.now();
      revision.value++;
      await _widget.invokeMethod<void>('updateBirthdays');
      await plan();
      await check();
    } on Object catch (e) {
      _log.warning('Geburtstage nicht gelesen: ${e.runtimeType}');
    }
  }

  /// Plant die Meldungen der nächsten Geburtstage. Läuft auch im Hintergrund, nur aus der Datei.
  Future<void> plan() async {
    try {
      await Future.wait([stows.noticeBirthdays.waitUntilRead(), stows.birthdayMinute.waitUntilRead()]);
      final platform = Notices.instance.platform;
      await platform.init();
      // Eine gerade angezeigte Meldung bleibt stehen; neu geplant wird auf den freien Nummern.
      final shown = await platform.shownIds();
      final free = [for (var i = 0; i < _slots; i++) if (!shown.contains(_firstId + i)) _firstId + i];
      for (final id in free) {
        await platform.cancel(id);
      }
      if (!stows.noticeBirthdays.value) return;
      final plan = birthdayPlan(await load(), DateTime.now(), stows.birthdayMinute.value, count: _count);
      for (final (i, p) in plan.take(free.length).indexed) {
        final names = [for (final b in p.who) b.label(p.when)];
        await platform.schedule(
          NoticeRequest(
            id: free[i],
            title: '🎂 Geburtstag heute',
            body: names.join(', '),
            channel: NoticeChannel.birthday,
            payload: const {'k': 'g'},
          ),
          p.when,
        );
      }
    } on Object catch (e) {
      _log.warning('Geburtstagsmeldungen nicht geplant: ${e.runtimeType}');
    }
  }

  /// Ab der gewählten Uhrzeit einmal am Tag das Fenster, solange Feder offen ist.
  Future<void> check() async {
    if (_showing || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || AppLock.isLocked.value) return;
    _showing = true;
    try {
      await stows.birthdayShown.waitUntilRead();
      final now = DateTime.now();
      final today = '${now.year}-${now.month}-${now.day}';
      if (stows.birthdayShown.value == today || now.hour * 60 + now.minute < stows.birthdayMinute.value) return;
      if (!stows.noticeBirthdays.value || !PopupRules.allows(PopupKind.birthday)) return;
      final who = birthdaysOn(await load(), now);
      if (who.isEmpty) return;
      // Schon im Hintergrund-Fenster gefeiert?
      var seen = false;
      try {
        seen = await _widget.invokeMethod<bool>('takeBirthdayShown') ?? false;
      } on Object {
        seen = false;
      }
      final ctx = kinoNavigatorKey.currentState?.overlay?.context;
      if (ctx == null || !ctx.mounted) return;
      stows.birthdayShown.value = today;
      if (!seen) await showBirthdayDialog(ctx, [for (final b in who) b.label(now)]);
    } on Object catch (e) {
      _log.warning('Geburtstagsfenster: ${e.runtimeType}');
    } finally {
      _showing = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
