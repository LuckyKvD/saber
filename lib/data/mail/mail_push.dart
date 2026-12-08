import 'dart:async';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/prefs.dart';

final _log = Logger('MailPush');

/// Nachricht des Dienstes an die App: Mail-Datenbank hat sich geändert.
const mailPushChanged = 'mail-changed';

/// Steuerung des Sofort-Abrufs aus der App heraus.
class MailPush {
  MailPush._();

  static var _initialized = false;

  static void _init() {
    if (_initialized) return;
    _initialized = true;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'feder_mail_push',
        channelName: 'E-Mail-Überwachung',
        channelDescription: 'Dauerhafte Anzeige, solange Feder auf neue E-Mails wartet. Kann ausgeblendet werden.',
        visibility: NotificationVisibility.VISIBILITY_SECRET,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(60 * 1000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  /// Im Hauptprogramm einmal aufrufen: empfängt Nachrichten des Dienstes und
  /// startet ihn, falls eingeschaltet.
  static Future<void> setup() async {
    if (!Platform.isAndroid) return;
    MailAccounts.onChanged = reload;
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback((data) {
      if (data == mailPushChanged) MailService.instance.refreshFromDb();
    });
    if (!stows.mailPush.loaded) await stows.mailPush.waitUntilRead();
    if (stows.mailPush.value) await start();
  }

  static Future<bool> get isRunning async => Platform.isAndroid && await FlutterForegroundTask.isRunningService;

  static Future<void> start() async {
    if (!Platform.isAndroid) return;
    _init();
    if (await FlutterForegroundTask.checkNotificationPermission() != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    if (await FlutterForegroundTask.isRunningService) {
      FlutterForegroundTask.sendDataToTask('reload');
      return;
    }
    await FlutterForegroundTask.startService(
      serviceId: 4711,
      serviceTypes: [ForegroundServiceTypes.remoteMessaging],
      notificationTitle: 'Feder',
      notificationText: 'E-Mail wird überwacht',
      callback: mailPushStartCallback,
    );
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    if (await FlutterForegroundTask.isRunningService) await FlutterForegroundTask.stopService();
  }

  /// Konten geändert: Dienst lädt sie neu.
  static void reload() {
    if (Platform.isAndroid) FlutterForegroundTask.sendDataToTask('reload');
  }
}

@pragma('vm:entry-point')
void mailPushStartCallback() {
  FlutterForegroundTask.setTaskHandler(MailPushHandler());
}

/// Läuft im Dienst (eigener Isolate): je Konto eine IDLE-Verbindung auf den Posteingang.
class MailPushHandler extends TaskHandler {
  final _watchers = <String, _Watcher>{};
  var _ready = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Der Dienst hat Zugriff auf die Plugins: Einstellungen wirklich lesen.
    Stows.markAsOnMainIsolate();
    try {
      await prepareNoticeIsolate();
      await Future.wait([
        stows.mailAccounts.waitUntilRead(),
        stows.mailNotify.waitUntilRead(),
        stows.mailNotifyContent.waitUntilRead(),
        stows.mailPrefetch.waitUntilRead(),
        stows.mailCacheMb.waitUntilRead(),
        stows.mailPush.waitUntilRead(),
      ]);
      _ready = true;
      await _reload();
    } on Object catch (e, st) {
      _log.warning('Sofort-Abruf startet nicht: $e', e, st);
    }
  }

  Future<void> _reload() async {
    if (!_ready) return;
    if (!stows.mailPush.value || !FederSession.isUnlocked) {
      for (final w in _watchers.values) {
        w.stop();
      }
      _watchers.clear();
      return;
    }
    final accounts = await MailAccounts.load();
    final ids = accounts.map((a) => a.id).toSet();
    for (final id in _watchers.keys.where((k) => !ids.contains(k)).toList()) {
      _watchers.remove(id)!.stop();
    }
    for (final a in accounts) {
      final old = _watchers[a.id];
      if (old != null && old.account.toJson().toString() == a.toJson().toString()) continue;
      old?.stop();
      _watchers[a.id] = _Watcher(a)..run();
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // Wächter: abgestürzte Verbindungen neu starten.
    for (final e in _watchers.entries.toList()) {
      if (!e.value.alive) _watchers[e.key] = _Watcher(e.value.account)..run();
    }
  }

  @override
  void onReceiveData(Object data) {
    if (data == 'reload') unawaited(_reload());
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    for (final w in _watchers.values) {
      w.stop();
    }
    _watchers.clear();
  }
}

/// Eine dauerhafte Verbindung: Posteingang wählen, IDLE, bei Ereignis abgleichen und melden.
class _Watcher {
  _Watcher(this.account);
  final MailAccount account;
  var alive = true;
  var _stopped = false;
  ImapClient? _client;
  Completer<void>? _wake;

  void stop() {
    _stopped = true;
    _wake?.complete();
    final c = _client;
    _client = null;
    if (c != null) unawaited(c.disconnect().catchError((Object _) {}));
  }

  Future<void> run() async {
    var backoff = const Duration(seconds: 15);
    // Beim Start einmal abgleichen (verpasste Mails).
    await _check();
    while (!_stopped) {
      try {
        final db = await MailDb.instance();
        final sync = MailSync(account, db);
        var inbox = db.folders(account.id).where((f) => f.flags == 'inbox').firstOrNull;
        if (inbox == null) {
          await sync.syncFolders();
          inbox = db.folders(account.id).where((f) => f.flags == 'inbox').firstOrNull;
        }
        final c = _client = await sync.connectImap();
        await c.selectMailboxByPath(inbox?.path ?? 'INBOX');
        final idle = c.serverInfo.supports('IDLE');
        backoff = const Duration(seconds: 15);
        var lost = false;
        final sub = c.eventStream.listen((e) {
          if (e is ImapMessagesExistEvent || e is ImapExpungeEvent || e is ImapVanishedEvent || e is ImapFetchEvent) {
            _wake?.complete();
          } else if (e is ImapConnectionLostEvent) {
            lost = true;
            _wake?.complete();
          }
        });
        try {
          while (!_stopped && !lost) {
            _wake = Completer<void>();
            if (idle) await c.idleStart();
            // IDLE nach spätestens 25 Minuten erneuern (Server trennen nach ~30 Minuten).
            await Future.any([_wake!.future, Future<void>.delayed(idle ? const Duration(minutes: 25) : const Duration(minutes: 2))]);
            if (_stopped || lost) break;
            if (idle) await c.idleDone();
            if (_wake!.isCompleted) {
              // Kurz sammeln, falls mehrere Mails kurz hintereinander kommen.
              await Future<void>.delayed(const Duration(seconds: 2));
              await _check();
            } else if (!idle) {
              await _check();
            } else {
              await c.noop();
            }
          }
        } finally {
          await sub.cancel();
          try {
            await c.disconnect();
          } catch (_) {}
          _client = null;
        }
      } on Object catch (e) {
        _log.info('Verbindung ${account.label} unterbrochen: $e');
        if (_stopped) break;
        await Future<void>.delayed(backoff);
        backoff = backoff * 2 > const Duration(minutes: 5) ? const Duration(minutes: 5) : backoff * 2;
      }
    }
    alive = false;
  }

  Future<void> _check() async {
    try {
      final db = await MailDb.instance();
      final fresh = await MailSync(account, db).checkNewInInbox();
      db.setValue('push:last', '${DateTime.now().millisecondsSinceEpoch}|${fresh.length}');
      FlutterForegroundTask.sendDataToMain(mailPushChanged);
      if (fresh.isNotEmpty && stows.mailNotify.value) await showMailNotice(fresh);
    } on Object catch (e) {
      _log.info('Abgleich ${account.label} fehlgeschlagen: $e');
    }
  }
}
