import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/data/birthdays/birthday_service.dart';
import 'package:saber/data/move/mood.dart';
import 'package:saber/data/move/mood_notice.dart';
import 'package:saber/data/move/week_plan.dart';
import 'package:saber/data/notify/later_dialog.dart';
import 'package:saber/data/notify/news_popup.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/usage/usage_reminder.dart';
import 'package:saber/data/usage/usage_service.dart';
import 'package:saber/data/usage/usage_tariff.dart';
import 'package:saber/pages/move/mood_page.dart';
import 'package:saber/pages/move/mood_prompt.dart';
import 'package:saber/pages/move/file_finding.dart';
import 'package:saber/pages/import/attach_shared.dart';
import 'package:saber/pages/import/open_special.dart';
import 'package:saber/data/archive/archive_inbox.dart';
import 'package:saber/data/archive/archive_temp.dart';
import 'package:saber/pages/archive/archive_page.dart';
import 'package:saber/data/ablage/ablage_service.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/watchdog.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/pages/attachment_viewer.dart';
import 'package:saber/data/extern/extern_files.dart';
import 'package:saber/data/agenda_changes.dart';
import 'package:saber/data/image_library.dart';
import 'package:saber/data/phone_figure.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/widget_sync.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/agenda_widget.dart';
import 'package:saber/data/mail/mail_background.dart';
import 'package:saber/data/weather/weather_warnings.dart';
import 'package:saber/data/mail/mail_push.dart';
import 'package:saber/data/mail/mail_service.dart';
import 'package:saber/pages/organizer/organizer_page.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/sync_options.dart';
import 'package:saber/data/crypto/local_migration.dart';
import 'package:saber/pages/kino/kino_page.dart';
import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:saber/data/ablage/ablage_share.dart';
import 'package:saber/pages/ablage_share_ui.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyxsdk_pen/onyxsdk_pen.dart';
import 'package:path/path.dart' as p;
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';
import 'package:saber/components/canvas/pencil_shader.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/nextcloud/nc_http_overrides.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/gesamtsicherung_reminder.dart';
import 'package:saber/data/notify/due_popup.dart';
import 'package:saber/data/notify/message_popup.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/pages/kino/kino_detail_page.dart';
import 'package:saber/pages/news/news_page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/call_journal.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/quick_note.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sentry/sentry_init.dart';
import 'package:saber/data/tools/stroke_properties.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/data/search/search_index.dart';
import 'package:saber/pages/calc/calc_page.dart';
import 'package:saber/pages/pdf_library/pdf_split_page.dart';
import 'package:saber/pages/pdf_library/epub_reader_page.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/search/handwriting_search_page.dart';
import 'package:saber/pages/split/split_page.dart';
import 'package:saber/pages/document/document_editor.dart';
import 'package:saber/pages/sheet/sheet_editor.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/logs.dart';
import 'package:saber/pages/usage/usage_entry_page.dart';
import 'package:saber/pages/usage/usage_tariff_page.dart';
import 'package:saber/pages/user/login.dart';
import 'package:window_manager/window_manager.dart';
import 'package:worker_manager/worker_manager.dart';
import 'package:workmanager/workmanager.dart';
import 'package:yaru/yaru.dart';

Future<void> main(List<String> args) async {
  /// To set the flavor config e.g. for the Play Store, use:
  /// flutter build \
  ///   --dart-define=FLAVOR="Google Play" \
  ///   --dart-define=APP_STORE="Google Play" \
  ///   --dart-define=UPDATE_CHECK="false"
  FlavorConfig.setupFromEnvironment();

  await initSentry(() => appRunner(args));
}

Future<void> appRunner(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final parser = ArgParser()..addFlag('verbose', abbr: 'v', negatable: false);
  final parsedArgs = parser.parse(args);

  // Feder: auch im Release INFO, damit Ladezeiten im Protokoll stehen.
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((record) {
    logsHistory.add(record);

    if (!isSentryEnabled) {
      // ignore: avoid_print
      print('${record.level.name}: ${record.loggerName}: ${record.message}');
    }
  });

  // For some reason, logging errors breaks hot reload while debugging.
  if (!kDebugMode && !isSentryEnabled) {
    final errorLogger = Logger('ErrorLogger');
    FlutterError.onError = (details) {
      errorLogger.severe(
        details.exceptionAsString(),
        details.exception,
        details.stack,
      );
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (error, stackTrace) {
      errorLogger.severe(error, stackTrace);
      // Returns false in debug mode so the error is printed to stderr
      return !kDebugMode;
    };
  }

  // Feder zeigt nur noch die Ubuntu-Ansicht (Yaru).
  StrokeOptionsExtension.setDefaults();
  Stows.markAsOnMainIsolate();

  await Future.wait([
    stows.customDataDir.waitUntilRead().then((_) => FileManager.init()),
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
      windowManager.ensureInitialized(),
    workerManager.init(
      // Fewer isolates in debug mode to avoid slowing down hot reload
      isolatesCount: kDebugMode ? 1 : 2,
    ),
    if (DynamicMaterialApp.useYaruTitlebar)
      YaruWindowTitleBar.ensureInitialized(),
    stows.locale.waitUntilRead(),
    stows.url.waitUntilRead(),
    stows.allowInsecureConnections.waitUntilRead(),
    stows.appLockEnabled.waitUntilRead(),
    stows.platform.waitUntilRead().then((_) {
      if (stows.platform.value != TargetPlatform.linux) {
        stows.platform.value = TargetPlatform.linux;
      }
    }),
    PencilShader.init(),
    Printing.info().then((info) {
      Editor.canRasterPdf = info.canRaster;
    }),
    OnyxSdkPenArea.init(),
  ]);

  setLocale();
  stows.locale.addListener(setLocale);
  stows.customDataDir.addListener(FileManager.migrateDataDir);
  pdfrxFlutterInitialize();

  LicenseRegistry.addLicense(() async* {
    for (final licenseFile in const [
      'assets/google_fonts/Atkinson_Hyperlegible_Next/OFL.txt',
      'assets/google_fonts/Dekko/OFL.txt',
      'assets/google_fonts/Fira_Mono/OFL.txt',
      'assets/google_fonts/Neucha/OFL.txt',
    ]) {
      final license = await rootBundle.loadString(licenseFile);
      yield LicenseEntryWithLineBreaks(const ['google_fonts'], license);
    }
    yield LicenseEntryWithLineBreaks(
      const ['Liberation Fonts'],
      await rootBundle.loadString('assets/fonts/liberation/COPYRIGHT.txt'),
    );
    yield LicenseEntryWithLineBreaks(
      const ['Carlito'],
      await rootBundle.loadString('assets/fonts/carlito/COPYRIGHT.txt'),
    );
    for (final e in const {
      'whisper.cpp / ggml (Offline-Spracherkennung)': 'assets/licenses/whisper_ggml_MIT.txt',
      'Whisper-Modelle (OpenAI)': 'assets/licenses/whisper_openai_MIT.txt',
      'Bouncy Castle (Argon2id)': 'assets/licenses/bouncycastle_MIT.txt',
    }.entries) {
      yield LicenseEntryWithLineBreaks([e.key], await rootBundle.loadString(e.value));
    }
    for (final f in const ['COPYING_GPLv2', 'COPYING_GPLv3']) {
      yield LicenseEntryWithLineBreaks(
        const ['de_DE_frami (Wörterbuch)'],
        await rootBundle.loadString('assets/dict/$f'),
      );
    }
  });

  // Feder: Ein Fehler beim Bauen eines Bildschirmteils soll nur diesen Teil
  // ersetzen, nicht die ganze App lahmlegen.
  ErrorWidget.builder = (details) => Material(
    color: const Color(0x00000000),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          'Hier ist etwas schiefgegangen.\nBitte zurückgehen und es erneut versuchen.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
        ),
      ),
    ),
  );

  HttpOverrides.global = NcHttpOverrides();
  NetPolicy.askContext = () => kinoNavigatorKey.currentContext;
  // Unverschlüsselte Zwischendateien des Archivs aus früheren Läufen entfernen.
  unawaited(ArchiveTemp.sweep());
  runApp(SentryWidget(child: TranslationProvider(child: const App())));
  startSyncAfterLoaded();
  setupBackgroundSync();
  unawaited(startNotices());
}

/// Meldungen in der laufenden App: anbinden, beim Start und bei jeder Änderung
/// der Einstellungen neu planen, Antippen führt zur Lesestube.
Future<void> startNotices() async {
  if (!Platform.isAndroid) return;
  try {
    await Future.wait([
      stows.noticeEvents.waitUntilRead(),
      stows.noticeTasks.waitUntilRead(),
      stows.noticeNews.waitUntilRead(),
      stows.noticeEventLead.waitUntilRead(),
      stows.username.waitUntilRead(),
      stows.key.waitUntilRead(),
    ]);
    final n = Notices.instance;
    n.onOpen = (payload) {
      if (payload['k'] == 'v') {
        unawaited(openUsageNotice(payload));
      } else if (payload['k'] == 'mood') {
        unawaited(openMoodNotice(payload));
      } else if (payload['k'] == 'p') {
        OrganizerPage.open(OrganizerTab.move);
        App._router.go(pathToFunction(RoutePaths.home)({'subpage': HomePage.calendarSubpage}));
      } else if (payload['k'] == 'm') {
        OrganizerPage.open(OrganizerTab.mail);
        App._router.go(pathToFunction(RoutePaths.home)({'subpage': HomePage.calendarSubpage}));
      } else if (payload['k'] == 'b') {
        App._router.go(pathToFunction(RoutePaths.home)({'subpage': HomePage.remindersSubpage}));
      } else if (payload['k'] == 'd') {
        final path = payload['path'];
        if (path is String && path.isNotEmpty && FileManager.doesFileExist('$path${Editor.extension}')) {
          App._router.push(RoutePaths.editFilePath(path));
        }
      } else if (payload['k'] == 'n') {
        kinoNavigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const NewsPage()));
      } else if (payload['k'] == 'w') {
        if (payload['kind'] == 'kino') {
          final key = payload['entry'];
          if (key is String) {
            kinoNavigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => KinoDetailPage(entryKey: key)));
          }
        } else if (payload['kind'] == 'voice') {
          final ctx = kinoNavigatorKey.currentContext;
          if (ctx != null) unawaited(showVoiceSheet(ctx));
        } else if (payload['kind'] == 'pdf') {
          final key = payload['book'];
          if (key is String) App._router.push('${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent(key)}');
        }
      } else if (payload['k'] == 'r') {
        final path = payload['path'];
        if (path is String && path.isNotEmpty) {
          App._router.push(
            RoutePaths.editFilePathAt(
              path,
              page: (payload['page'] as num?)?.toInt(),
              y: (payload['y'] as num?)?.toDouble(),
            ),
          );
        }
      }
    };
    await n.init();
    unawaited(PopupRules.start().then((_) => stows.noticeDialog.waitUntilRead()).then((_) => DuePopup.instance.start()));
    n.onPlanBirthdays = BirthdayService.instance.plan;
    BirthdayService.instance.start();
    WeekPlanService.instance.start();
    MoodNotices.start();
    MoodPrompt.start();
    UsageReminder.start();
    n.onNews = (title, lines, payload) => unawaited(showNewsPopup(title, lines, () => unawaited(n.handleTap(payload, null))));
    Future<void>.delayed(const Duration(seconds: 40), () => unawaited(GesamtsicherungReminder.check()));
    NextcloudDav.onTaskCompleted = (href) => unawaited(AgendaWidget.hideDone(href));
    AgendaChanges.onAgenda = WidgetSync.request;
    // App wurde durch Antippen einer Meldung gestartet: Ziel nach dem Aufbau der Oberfläche öffnen.
    final launch = await n.platform.launchTap();
    if (launch != null) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 1500), () => n.handleTap(launch.payload, launch.actionId)),
      );
    }
    Future<void> apply({bool askPermission = false}) async {
      if (askPermission && n.wantsAny) await n.platform.requestPermission();
      await n.runAll();
    }

    for (final s in [stows.noticeEvents, stows.noticeTasks, stows.noticeNews]) {
      s.addListener(() => unawaited(apply(askPermission: true)));
    }
    stows.noticeEventLead.addListener(() => unawaited(apply()));
    stows.noticeDiary.addListener(() => unawaited(n.planDiary()));
    stows.noticeDiaryMinute.addListener(() => unawaited(n.planDiary()));
    Future<void>.delayed(const Duration(seconds: 20), () => unawaited(n.planDiary()));
    // Notiz-Erinnerungen: Stand aller Geräte lesen, Änderungen anderer Geräte beobachten.
    final notes = NoteReminders.instance;
    notes.onChanged = () async {
      await n.planNotes();
    };
    await notes.load();
    notes.start();
    // „Weiterschauen/Weiterlesen“ (täglich 20:00): neu planen, wenn sich Filmfortschritt oder
    // Lesestand ändern (gebündelt) und kurz nach dem Start, wenn die Bibliotheken geladen sind.
    ResumeReminders.instance.onChanged = () async {
      await n.planResume();
    };
    Timer? resumeTimer;
    void replanResume([Duration after = const Duration(seconds: 30)]) {
      resumeTimer?.cancel();
      resumeTimer = Timer(after, () => unawaited(n.planResume()));
    }

    KinoLibrary.instance.addListener(replanResume);
    PdfLibrary.instance.addListener(replanResume);
    replanResume(const Duration(seconds: 12));
    if (n.wantsAny) await apply();
  } on Object catch (e, st) {
    Logger('Notices').warning('Meldungen konnten nicht gestartet werden: $e', e, st);
  }
}

void startSyncAfterLoaded() async {
  await stows.username.waitUntilRead();
  await stows.key.waitUntilRead();
  // Bildersammlung (Rücken, Bänder, Kartenrücken, Hintergrund) früh laden.
  unawaited(ImageLibrary.instance.load());
  // Telefon-Männchen (eigene Figur, unabhängig von den Animationsfiguren) für den Anrufbildschirm bereitstellen.
  unawaited(PhoneFigure.instance.load());

  stows.username.removeListener(startSyncAfterLoaded);
  stows.key.removeListener(startSyncAfterLoaded);
  if (!stows.loggedIn) {
    // try again when logged in
    stows.username.addListener(startSyncAfterLoaded);
    stows.key.addListener(startSyncAfterLoaded);
    return;
  }

  // wait for other prefs to load
  await Future.delayed(const Duration(milliseconds: 100));

  // lokale Dateien automatisch verschlüsseln (einmalig, danach nur Neues)
  await LocalMigration.encryptAll();

  // Feder: Zeitpunkt der letzten Übertragung merken (Anzeige in den Einstellungen)
  if (!_syncStampHooked) {
    _syncStampHooked = true;
    void stamp(_) => stows.lastSyncAt.value = DateTime.now();
    syncer.downloader.transferStream.listen(stamp);
    syncer.uploader.transferStream.listen(stamp);
  }

  // start syncing
  syncer.downloader.refresh();
  syncer.uploader.refresh();
}

var _syncStampHooked = false;

void setLocale() {
  if (stows.locale.value.isNotEmpty &&
      AppLocaleUtils.supportedLocalesRaw.contains(stows.locale.value)) {
    LocaleSettings.setLocaleRaw(stows.locale.value);
  } else {
    LocaleSettings.useDeviceLocale();
  }
}

/// Name des Hintergrundauftrags für Meldungen (Termine, Aufgaben, News).
const noticeTaskName = 'feder-notices';

void setupBackgroundSync() {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  if (!stows.syncInBackground.loaded) {
    return stows.syncInBackground.addListener(setupBackgroundSync);
  } else {
    stows.syncInBackground.removeListener(setupBackgroundSync);
  }

  Workmanager().initialize(doBackgroundSync);
  setupNoticeTask();
  setupMailTask();
  setupAblageTask();
  setupMoveTask();
  setupWeatherTask();

  const uniqueName = 'background-sync';
  Future<void> apply() async {
    await Future.wait([
      stows.syncIntervalMin.waitUntilRead(),
      stows.syncMobileData.waitUntilRead(),
      stows.syncRoaming.waitUntilRead(),
    ]);
    await Workmanager().cancelByUniqueName(uniqueName);
    if (!stows.syncInBackground.value) return;
    final every = Duration(minutes: SyncOptions.background(stows.syncIntervalMin.value));
    final constraints = Constraints(
      networkType: SyncOptions.network(mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value),
      requiresBatteryNotLow: true,
      requiresCharging: false,
      // „Untätig“ nur beim Tagesintervall verlangen; sonst liefe der Sync kaum.
      requiresDeviceIdle: stows.syncIntervalMin.value >= 600,
      requiresStorageNotLow: true,
    );
    if (Platform.isAndroid) {
      await Workmanager().registerPeriodicTask(uniqueName, uniqueName, frequency: every, initialDelay: every, constraints: constraints);
    } else if (Platform.isIOS) {
      await Workmanager().registerOneOffTask(uniqueName, uniqueName, initialDelay: every, constraints: constraints);
    }
  }

  unawaited(apply());
  for (final s in [stows.syncInBackground, stows.syncIntervalMin, stows.syncMobileData, stows.syncRoaming]) {
    s.addListener(() => unawaited(apply()));
  }
}

/// Meldungen: alle 30 Minuten (Android erlaubt mindestens 15) Kalender und News
/// prüfen, solange mindestens eine Meldungsart eingeschaltet ist.
void setupNoticeTask() {
  if (!Platform.isAndroid) return;
  Future<void> apply({bool replace = false}) async {
    await Future.wait([
      stows.noticeEvents.waitUntilRead(),
      stows.noticeTasks.waitUntilRead(),
      stows.noticeNews.waitUntilRead(),
      stows.noticeIntervalMin.waitUntilRead(),
      stows.resumeScheduled.waitUntilRead(),
      stows.syncMobileData.waitUntilRead(),
      stows.syncRoaming.waitUntilRead(),
    ]);
    final on = stows.noticeEvents.value || stows.noticeTasks.value || stows.noticeNews.value;
    // Nur „Weiterschauen/-lesen“ geplant: seltener Lauf (alle 12 Std.), der nur den Vorrat verlängert.
    if (on || stows.resumeScheduled.value) {
      if (replace) await Workmanager().cancelByUniqueName(noticeTaskName);
      await Workmanager().registerPeriodicTask(
        noticeTaskName,
        noticeTaskName,
        frequency: Duration(minutes: on ? SyncOptions.background(stows.noticeIntervalMin.value.clamp(15, 1440).toInt()) : 720),
        constraints: Constraints(networkType: SyncOptions.network(mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value)),
      );
    } else {
      await Workmanager().cancelByUniqueName(noticeTaskName);
    }
  }

  unawaited(apply());
  stows.noticeIntervalMin.addListener(() => unawaited(apply(replace: true)));
  for (final s in [stows.noticeEvents, stows.noticeTasks, stows.noticeNews]) {
    s.addListener(() => unawaited(apply(replace: true)));
  }
  stows.resumeScheduled.addListener(() => unawaited(apply()));
  for (final s in [stows.syncMobileData, stows.syncRoaming]) {
    s.addListener(() => unawaited(apply(replace: true)));
  }
}

/// Wetterwarnungen (Frost, Regen): alle 3 Stunden die gemerkten Orte prüfen, solange die Warnung an ist
/// und es mindestens einen Ort gibt (gemerkt oder letzter Standort).
void setupWeatherTask() {
  if (!Platform.isAndroid) return;
  Future<void> apply({bool replace = false}) async {
    await Future.wait([
      stows.weatherWarn.waitUntilRead(),
      stows.weatherPlaces.waitUntilRead(),
      stows.weatherHome.waitUntilRead(),
      stows.syncMobileData.waitUntilRead(),
      stows.syncRoaming.waitUntilRead(),
    ]);
    final hasPlaces = stows.weatherPlaces.value.length > 2 || stows.weatherHome.value.isNotEmpty;
    if (!stows.weatherWarn.value || !hasPlaces) {
      await Workmanager().cancelByUniqueName(weatherTaskName);
      return;
    }
    if (replace) await Workmanager().cancelByUniqueName(weatherTaskName);
    await Workmanager().registerPeriodicTask(
      weatherTaskName,
      weatherTaskName,
      frequency: const Duration(hours: 3),
      existingWorkPolicy: replace ? ExistingPeriodicWorkPolicy.replace : ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: SyncOptions.network(mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value)),
    );
  }

  unawaited(apply());
  for (final s in [stows.weatherWarn, stows.weatherPlaces, stows.syncMobileData, stows.syncRoaming]) {
    s.addListener(() => unawaited(apply(replace: true)));
  }
}

/// Antippen der Zählerstands-Meldung: Erfassen, oder mit „Später“ neu vormerken.
Future<void> openUsageNotice(Map<String, Object?> payload) async {
  for (var i = 0; i < 40; i++) {
    final nav = kinoNavigatorKey.currentState;
    final ctx = nav?.overlay?.context;
    if (nav != null && ctx != null && ctx.mounted) {
      if (payload['c'] != null) {
        await UsageService.repo.load();
        final tariff = UsageService.repo.state.tariffs.where((t) => t.id == payload['c']).firstOrNull;
        if (tariff == null || !ctx.mounted) return;
        if (payload['a'] == 'usageCancelled') return contractAction(ctx, UsageService.repo, tariff, 'cancel');
        if (payload['a'] == 'usageKeep') return contractAction(ctx, UsageService.repo, tariff, 'keep');
        if (payload['a'] == 'usageLater') {
          final wait = await showLaterDialog(ctx);
          if (wait == null) return;
          await Notices.instance.platform.schedule(
            UsageReminder.contractRequest(72496, 'Vertrag: Kündigungstermin ansehen', tariff.id),
            DateTime.now().add(wait),
          );
          return;
        }
        await nav.push(MaterialPageRoute<void>(builder: (_) => UsageTariffPage(repo: UsageService.repo)));
        return;
      }
      if (payload['a'] == 'usageLater') {
        final wait = await showLaterDialog(ctx);
        if (wait == null) return;
        stows.usageLater.value = DateTime.now().add(wait).millisecondsSinceEpoch;
        await UsageReminder.apply(UsageService.repo);
        return;
      }
      await UsageService.repo.load();
      final only = UsageReminder.metersOf(payload['z']);
      await nav.push(
        MaterialPageRoute<void>(
          builder: (_) => UsageEntryPage(repo: UsageService.repo, only: only.isEmpty ? null : only, month: payload['mo'] as String?),
        ),
      );
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}

/// Antippen der Befinden-Meldung: Fenster für genau diese Abfrage, auch beim Kaltstart.
Future<void> openMoodNotice(Map<String, Object?> payload) async {
  final slot = MoodSlot.values.where((s) => s.name == payload['s']).firstOrNull ?? MoodSlot.at(DateTime.now());
  final day = DateTime.tryParse('${payload['d']}') ?? DateTime.now();
  for (var i = 0; i < 40; i++) {
    final ctx = kinoNavigatorKey.currentState?.overlay?.context;
    if (ctx != null && ctx.mounted) return showMoodDialog(ctx, MoveService.repo, day, slot);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}

const moveTaskName = 'feder-move-sync';

/// „Bewegung“: wartende Änderungen auch im Hintergrund hochladen, sobald die Rubrik benutzt wird.
void setupMoveTask() {
  if (!Platform.isAndroid) return;
  Future<void> apply({bool replace = false}) async {
    await Future.wait([stows.moveActive.waitUntilRead(), stows.syncMobileData.waitUntilRead(), stows.syncRoaming.waitUntilRead()]);
    if (!stows.moveActive.value) return Workmanager().cancelByUniqueName(moveTaskName);
    if (replace) await Workmanager().cancelByUniqueName(moveTaskName);
    await Workmanager().registerPeriodicTask(
      moveTaskName,
      moveTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: replace ? ExistingPeriodicWorkPolicy.replace : ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: SyncOptions.network(mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value)),
    );
  }

  unawaited(apply());
  stows.moveActive.addListener(() => unawaited(apply()));
  for (final s in [stows.syncMobileData, stows.syncRoaming]) {
    s.addListener(() => unawaited(apply(replace: true)));
  }
}

const ablageTaskName = 'feder-ablage-sync';

/// Ablage-Abgleich mit Nextcloud im Hintergrund (Android: frühestens alle 15 Minuten), solange der Schalter an ist.
void setupAblageTask() {
  if (!Platform.isAndroid) return;
  Future<void> apply({bool replace = false}) async {
    await Future.wait([
      stows.ablageSync.waitUntilRead(),
      stows.ablageTree.waitUntilRead(),
      stows.syncMobileData.waitUntilRead(),
      stows.syncRoaming.waitUntilRead(),
    ]);
    if (!stows.ablageSync.value || stows.ablageTree.value.isEmpty) {
      await Workmanager().cancelByUniqueName(ablageTaskName);
      return;
    }
    if (replace) await Workmanager().cancelByUniqueName(ablageTaskName);
    await Workmanager().registerPeriodicTask(
      ablageTaskName,
      ablageTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: replace ? ExistingPeriodicWorkPolicy.replace : ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: SyncOptions.network(mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value)),
    );
  }

  unawaited(apply());
  for (final s in [stows.ablageSync, stows.ablageTree, stows.syncMobileData, stows.syncRoaming]) {
    s.addListener(() => unawaited(apply(replace: true)));
  }
}

/// Feder-Post: Abruf der Posteingänge im Hintergrund (Android: mindestens 15 Minuten).
void setupMailTask() {
  if (!Platform.isAndroid) return;
  Future<void> apply({bool replace = false}) async {
    await Future.wait([
      stows.mailFetchMin.waitUntilRead(),
      stows.mailAccounts.waitUntilRead(),
      stows.syncMobileData.waitUntilRead(),
      stows.syncRoaming.waitUntilRead(),
    ]);
    final minutes = stows.mailFetchMin.value;
    final hasAccounts = stows.mailAccounts.value.length > 2;
    if (minutes <= 0 || !hasAccounts) {
      await Workmanager().cancelByUniqueName(mailTaskName);
      return;
    }
    // Beim App-Start den laufenden Plan behalten (sonst beginnt die Wartezeit bei
    // jedem Öffnen von vorn); nur bei geänderten Einstellungen ersetzen.
    if (replace) await Workmanager().cancelByUniqueName(mailTaskName);
    await Workmanager().registerPeriodicTask(
      mailTaskName,
      mailTaskName,
      frequency: Duration(minutes: minutes < 15 ? 15 : minutes),
      existingWorkPolicy: replace ? ExistingPeriodicWorkPolicy.replace : ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: SyncOptions.network(mobile: stows.syncMobileData.value, roaming: stows.syncRoaming.value)),
    );
  }

  unawaited(apply());
  for (final s in [stows.mailFetchMin, stows.mailAccounts, stows.syncMobileData, stows.syncRoaming]) {
    s.addListener(() => unawaited(apply(replace: true)));
  }
}

@pragma('vm:entry-point')
void doBackgroundSync() {
  Workmanager().executeTask((task, _) async {
    // Der Hintergrund-Isolate von WorkManager hat Zugriff auf die Plugins. Ohne diese
    // Markierung wären alle Einstellungen „volatile“ (nichts gelesen, alles Standard):
    // keine Konten, kein Server, kein Schlüssel.
    Stows.markAsOnMainIsolate();
    // Zentrale Netzprüfung: im Roaming außerhalb der Länderliste und bei gesperrtem Mobilfunk wartet der Lauf
    // auf das nächste Mal (Hintergrund fragt nie nach). Der Widget-Haken wird später erneut versucht.
    if (!await NetPolicy.backgroundOk()) return widgetDoneHref(task) == null;
    if (task == noticeTaskName) return runNoticeBackground();
    if (task == mailTaskName) return runMailBackground();
    if (task == ablageTaskName) return runAblageBackground();
    if (task == weatherTaskName) return runWeatherBackground();
    final doneHref = widgetDoneHref(task);
    if (doneHref != null) return runWidgetDone(doneHref);
    if (task == moveTaskName) {
      FlavorConfig.setupFromEnvironment();
      // Vor allem die Gerätekennung muss gelesen sein, sonst entstünde im Hintergrund eine zweite.
      await Future.wait([
        stows.key.waitUntilRead(),
        stows.username.waitUntilRead(),
        stows.ncPassword.waitUntilRead(),
        stows.url.waitUntilRead(),
        stows.allowInsecureConnections.waitUntilRead(),
        stows.pdfDeviceId.waitUntilRead(),
        stows.movePending.waitUntilRead(),
        stows.moveLastSync.waitUntilRead(),
      ]);
      await Future.wait([FileManager.init(), workerManager.init(isolatesCount: 1)]);
      return runMoveBackgroundUpload();
    }
    FlavorConfig.setupFromEnvironment();
    StrokeOptionsExtension.setDefaults();
    Editor.canRasterPdf = false;

    await Future.wait([
      FileManager.init(),
      workerManager.init(
        // Fewer isolates in debug mode to avoid slowing down hot reload
        isolatesCount: kDebugMode ? 1 : 2,
      ),
      stows.url.waitUntilRead(),
      stows.allowInsecureConnections.waitUntilRead(),
    ]);

    /// Only sync a few files to avoid using too much data/battery
    const maxFilesSynced = 10;
    var filesSynced = 0;
    final completer = Completer<bool>();
    late final StreamSubscription<SaberSyncFile> transferSubscription;
    void transferListener([_]) {
      filesSynced++;
      if (filesSynced >= maxFilesSynced ||
          syncer.downloader.numPending <= 0 ||
          completer.isCompleted) {
        transferSubscription.cancel();
        if (!completer.isCompleted) completer.complete(filesSynced > 0);
      }
    }

    transferSubscription = syncer.downloader.transferStream.listen(
      transferListener,
    );
    return completer.future;
  });
}

class const App({super.key}) extends StatefulWidget {
  static final log = Logger('App');

  static String initialLocation = pathToFunction(RoutePaths.home)({
    'subpage': HomePage.dashboardSubpage,
  });
  /// Widget angetippt, Feder läuft schon (z. B. in der Lesestube): zur Startseite wechseln; sie öffnet das Ziel.
  static Future<void> showDashboardForWidget() async {
    kinoNavigatorKey.currentState?.popUntil((r) => r.isFirst);
    _router.go(pathToFunction(RoutePaths.home)({'subpage': HomePage.dashboardSubpage}));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    AgendaWidget.dashboardPoke?.call();
  }

  /// „Zurück“ ohne weitere Seite (Feder als Startbildschirm): außerhalb der Startseite dorthin wechseln.
  static void backToDashboard() {
    final here = _router.routerDelegate.currentConfiguration.uri.path;
    if (here == Uri.parse(initialLocation).path) return;
    _router.go(initialLocation);
  }

  static final _router = GoRouter(
    observers: [NavTopObserver.instance],
    navigatorKey: kinoNavigatorKey,
    initialLocation: initialLocation,
    routes: <GoRoute>[
      GoRoute(path: '/', redirect: (context, state) => initialLocation),
      GoRoute(
        path: RoutePaths.home,
        builder: (context, state) => HomePage(
          subpage: state.pathParameters['subpage'] ?? HomePage.browseSubpage,
          path: state.uri.queryParameters['path'],
        ),
      ),
      GoRoute(
        path: RoutePaths.edit,
        builder: (context, state) => Editor(
          path: state.uri.queryParameters['path'],
          pdfPath: state.uri.queryParameters['pdfPath'],
          initialPage: int.tryParse(state.uri.queryParameters['page'] ?? ''),
          initialY: double.tryParse(state.uri.queryParameters['y'] ?? ''),
        ),
      ),
      GoRoute(
        path: RoutePaths.doc,
        builder: (context, state) =>
            DocumentEditorPage(path: state.uri.queryParameters['path'] ?? ''),
      ),
      GoRoute(
        path: RoutePaths.sheet,
        builder: (context, state) =>
            SheetEditorPage(path: state.uri.queryParameters['path'] ?? ''),
      ),
      GoRoute(
        path: RoutePaths.pdfSplit,
        builder: (context, state) => PdfSplitPage(
          left: state.uri.queryParameters['left'] ?? '',
          right: state.uri.queryParameters['right'],
        ),
      ),
      GoRoute(
        path: RoutePaths.kino,
        builder: (context, state) => const KinoPage(),
      ),
      GoRoute(
        path: RoutePaths.calc,
        builder: (context, state) => const CalcPage(),
      ),
      GoRoute(
        path: RoutePaths.pdfRead,
        builder: (context, state) =>
            LibraryBookReader(bookKey: state.uri.queryParameters['key'] ?? ''),
      ),
      GoRoute(
        path: RoutePaths.split,
        builder: (context, state) => SplitPage(
          left: state.uri.queryParameters['left'],
          right: state.uri.queryParameters['right'],
        ),
      ),
      GoRoute(
        path: RoutePaths.search,
        builder: (context, state) => HandwritingSearchPage(
          scope: state.uri.queryParameters['scope'],
        ),
      ),
      GoRoute(
        path: RoutePaths.login,
        builder: (context, state) => const NcLoginPage(),
      ),
      GoRoute(path: '/profile', redirect: (context, state) => RoutePaths.login),
      GoRoute(
        path: RoutePaths.logs,
        builder: (context, state) => const LogsPage(),
      ),
    ],
  );

  /// Feder: Seite per Adresse öffnen (für Dateien, die von außen geöffnet werden).
  static void pushLocation(String location) => _router.push(location);

  /// Springt zur Ablage (Office → Ablage).
  static void showAblage() => _router.go(pathToFunction(RoutePaths.home)({'subpage': HomePage.ablageSubpage}));

  /// Alles, was von außen geteilt wird: Notizen und PDFs gehen wie bisher ihren Weg,
  /// alles andere (Bilder, Word, Excel, Archive …) landet im Ablage-Ordner „Eingang“.
  static void handleShared(List<SharedFile> files) {
    final other = <String>[];
    for (final f in files) {
      final v = f.value;
      if (v == null) continue;
      final media = f.type == SharedMediaType.FILE || f.type == SharedMediaType.IMAGE || f.type == SharedMediaType.VIDEO;
      if (!media) continue;
      if (SpecialFiles.handles(v)) {
        unawaited(_openSpecial(v));
      } else if (f.type == SharedMediaType.FILE && AblageShare.isHandledElsewhere(v)) {
        openFile(f);
      } else {
        other.add(v);
      }
    }
    final ctx = kinoNavigatorKey.currentContext;
    if (other.isNotEmpty && ctx != null) unawaited(_sharedFiles(ctx, other));
  }

  /// Beliebige geteilte Dateien: in die Ablage oder an Termin bzw. Aufgabe.
  static Future<void> _sharedFiles(BuildContext context, List<String> paths) async {
    final what = await showDialog<String>(
      useRootNavigator: false,
      context: context,
      builder: (d) => SimpleDialog(
        title: Text(paths.length == 1 ? p.basename(paths.single) : '${paths.length} Dateien', maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          ListTile(key: const Key('shared-mail'), leading: const Icon(Icons.mail_outline), title: const Text('Per E-Mail senden'), onTap: () => Navigator.pop(d, 'mail')),
          ListTile(key: const Key('shared-ablage'), leading: const Icon(Icons.folder_copy_outlined), title: const Text('In die Ablage (Eingang)'), onTap: () => Navigator.pop(d, 'ablage')),
          ListTile(key: const Key('shared-event'), leading: const Icon(Icons.event), title: const Text('An einen Termin hängen'), onTap: () => Navigator.pop(d, 'event')),
          ListTile(key: const Key('shared-task'), leading: const Icon(Icons.task_alt), title: const Text('An eine Aufgabe hängen'), onTap: () => Navigator.pop(d, 'task')),
        ],
      ),
    );
    if (what == null || !context.mounted) return;
    if (what == 'mail') {
      await mailFiles(context, paths);
    } else if (what == 'ablage') {
      await receiveSharedFiles(context, paths, show: showAblage);
    } else {
      await attachShared(context, paths, task: what == 'task');
    }
  }

  static Future<void> _openSpecial(String path) async {
    // Beim Kaltstart braucht die Oberfläche einen Moment.
    for (var i = 0; i < 20 && kinoNavigatorKey.currentContext == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final ctx = kinoNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final bytes = await File(path).readAsBytes();
    if (ctx.mounted) await SpecialFiles.open(ctx, p.basename(path), bytes);
  }

  static void openFile(SharedFile file) async {
    final filePath = file.value;
    if (file.type != SharedMediaType.FILE || filePath == null) return;
    log.info('Opening file: (${file.type}) $filePath');

    var extension = p.extension(filePath);
    if (extension.isEmpty) {
      extension = '.sbn2';
    }

    if (extension == '.sbn' || extension == '.sbn2' ||
        extension == '.sba' ||
        extension == '.fba') {
      final path = await FileManager.importFile(
        filePath,
        null,
        extension: extension,
      );
      if (path == null) return;

      // allow file to finish writing
      await Future.delayed(const Duration(milliseconds: 100));

      _router.push(RoutePaths.editFilePath(path));
    } else if (extension == '.pdf' && Editor.canRasterPdf) {
      // Feder: Von außen geteilte PDFs (WhatsApp, Mail-Apps …) erst fragen: Lesestube oder Notiz.
      final ctx = kinoNavigatorKey.currentContext;
      if (ctx != null) {
        final what = await showDialog<String>(useRootNavigator: false, 
          context: ctx,
          builder: (d) => SimpleDialog(
            title: Text(p.basename(filePath), maxLines: 2, overflow: TextOverflow.ellipsis),
            children: [
              ListTile(key: const Key('shared-pdf-mail'), leading: const Icon(Icons.mail_outline), title: const Text('Per E-Mail senden'), onTap: () => Navigator.pop(d, 'mail')),
              ListTile(key: const Key('shared-pdf-library'), leading: const Icon(Icons.local_library_outlined), title: const Text('In Lesestube ablegen'), subtitle: const Text('Ordner wählen, PDF bleibt unverändert'), onTap: () => Navigator.pop(d, 'library')),
              ListTile(key: const Key('shared-pdf-note'), leading: const Icon(Icons.edit_note), title: const Text('Als Notiz bearbeiten'), subtitle: const Text('Zum Schreiben und Unterschreiben'), onTap: () => Navigator.pop(d, 'note')),
              ...findingTiles(d, 'shared-pdf'),
              saveToTile(d, 'shared-pdf'),
              const Divider(),
              ListTile(key: const Key('shared-pdf-archive'), leading: const Icon(Icons.inventory_2_outlined), title: const Text('Ins Archiv'), subtitle: const Text('Mit Fingerabdruck und PIN, für die Suche'), onTap: () => Navigator.pop(d, 'archive')),
              ListTile(key: const Key('shared-pdf-event'), leading: const Icon(Icons.event), title: const Text('An einen Termin hängen'), onTap: () => Navigator.pop(d, 'event')),
              ListTile(key: const Key('shared-pdf-task'), leading: const Icon(Icons.task_alt), title: const Text('An eine Aufgabe hängen'), onTap: () => Navigator.pop(d, 'task')),
              ListTile(key: const Key('shared-pdf-ablage'), leading: const Icon(Icons.folder_copy_outlined), title: const Text('In die Ablage (Eingang)'), subtitle: const Text('Verschlüsselt ablegen, später einsortieren'), onTap: () => Navigator.pop(d, 'ablage')),
            ],
          ),
        );
        if (what == null) return;
        if (what == 'mail') {
          final c8 = kinoNavigatorKey.currentContext;
          if (c8 != null && c8.mounted) await mailFiles(c8, [filePath]);
          return;
        }
        if (findingChoice(what) case final kind?) {
          final bytes = await File(filePath).readAsBytes();
          final c6 = kinoNavigatorKey.currentContext;
          if (c6 != null && c6.mounted) await fileAsFinding(c6, kind, bytes);
          return;
        }
        if (what == 'save') {
          final bytes = await File(filePath).readAsBytes();
          final c7 = kinoNavigatorKey.currentContext;
          if (c7 != null && c7.mounted) await saveToChosen(c7, p.basename(filePath), bytes);
          return;
        }
        if (what == 'archive') {
          ArchiveInbox.add(filePath);
          final c4 = kinoNavigatorKey.currentContext;
          if (ArchiveInbox.openPages == 0 && c4 != null && c4.mounted) {
            unawaited(Navigator.of(c4).push(MaterialPageRoute<void>(builder: (_) => const ArchivePage())));
          }
          return;
        }
        if (what == 'event' || what == 'task') {
          final c5 = kinoNavigatorKey.currentContext;
          if (c5 != null && c5.mounted) await attachShared(c5, [filePath], task: what == 'task');
          return;
        }
        if (what == 'ablage') {
          final c3 = kinoNavigatorKey.currentContext;
          if (c3 != null && c3.mounted) await receiveSharedFiles(c3, [filePath], show: showAblage);
          return;
        }
        if (what == 'library') {
          final bytes = await File(filePath).readAsBytes();
          final c2 = kinoNavigatorKey.currentContext;
          if (c2 != null && c2.mounted) await pdfToLibrary(c2, p.basename(filePath), bytes);
          return;
        }
      }
      final fileNameWithoutExtension = p.basenameWithoutExtension(filePath);
      final sbnFilePath = await FileManager.suffixFilePathToMakeItUnique(
        '/$fileNameWithoutExtension',
      );
      _router.push(RoutePaths.editImportPdf(sbnFilePath, filePath));
    } else {
      log.warning('openFile: Unsupported file type: $extension');
    }
  }

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  StreamSubscription? _intentDataStreamSubscription;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Feder: beim Zurückkehren in die App den Suchindex leise aktualisieren.
    if (state == AppLifecycleState.resumed) {
      SearchIndex.scheduleBackgroundRefresh(delay: const Duration(seconds: 90));
      unawaited(AblageAuto.tick());
      // Feder: neue Anrufe ins Anrufjournal übernehmen.
      unawaited(CallJournal.capture());
    }
  }

  @override
  void initState() {
    setupSharingIntent();
    WidgetsBinding.instance.addObserver(this);
    SearchIndex.scheduleBackgroundRefresh();
    // Feder-Post: Posteingänge selbstständig abgleichen (Start, Rückkehr, alle 3 Minuten).
    Future<void>.delayed(const Duration(seconds: 4), () {
      MailService.instance.start();
      unawaited(MailPush.setup());
      AblageAuto.start();
    });
    // Feder: Schnellnotiz-Widget startet die feste Notiz.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        QuickNote.onWidgetOpen = App.showDashboardForWidget;
        LauncherApi.onHome = App.showDashboardForWidget;
        LauncherApi.onBackAtRoot = App.backToDashboard;
        MessagePopup.instance.start();
        unawaited(LauncherApi.init());
        unawaited(Attachments.purgeTemp());
        unawaited(ExternalFiles.init());
        unawaited(LauncherApi.refresh());
        unawaited(LauncherApi.markReady());
        unawaited(Watchdog.start());
        unawaited(CallNotes.load());
        unawaited(CallJournal.capture());
        QuickNote.onCallNote = () => CallNotes.start(
          (path) => App._router.push(RoutePaths.editFilePath(path)),
        );
        QuickNote.setup(
          (path) => App._router.push(RoutePaths.editFilePath(path)),
        );
      });
    });
    super.initState();
  }

  void setupSharingIntent() {
    if (Platform.isAndroid || Platform.isIOS) {
      // for files opened while the app is closed
      FlutterSharingIntent.instance.getInitialSharing().then((
        List<SharedFile> files,
      ) {
        App.handleShared(files);
      });

      // for files opened while the app is open
      final stream = FlutterSharingIntent.instance.getMediaStream();
      _intentDataStreamSubscription = stream.listen(App.handleShared);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DynamicMaterialApp(title: 'Feder', router: App._router);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _intentDataStreamSubscription?.cancel();
    super.dispose();
  }
}
