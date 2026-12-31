import 'package:saber/components/theming/feder_palette.dart';
import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/pages/ablage_page.dart';
import 'package:saber/components/launcher/quick_app.dart';
import 'package:saber/components/settings/dock_windows_tile.dart';
import 'package:saber/components/settings/quick_app_tile.dart';
import 'package:saber/components/settings/dragon_settings_tile.dart';
import 'dart:async';
import 'dart:io';

import 'package:saber/pages/jobs_page.dart';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/about_feder.dart';
import 'package:saber/components/settings/ai_settings_tile.dart';
import 'package:saber/components/settings/translate_settings_tile.dart';
import 'package:saber/components/settings/nav_bar_tile.dart';
import 'package:saber/components/settings/notice_tile.dart';
import 'package:saber/components/settings/speech_settings_tile.dart';
import 'package:saber/components/settings/weather_tile.dart';
import 'package:saber/components/settings/sync_detail_tile.dart';
import 'package:saber/components/settings/local_encryption_tile.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/components/settings/nextcloud_profile.dart';
import 'package:saber/components/settings/server_cleanup_tile.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/tape_text_dialog.dart';
import 'package:saber/components/settings/settings_color.dart';
import 'package:saber/components/settings/settings_directory_selector.dart';
import 'package:saber/components/settings/settings_dropdown.dart';
import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/components/settings/settings_sentry.dart';
import 'package:saber/components/settings/network_tile.dart';
import 'package:saber/components/settings/settings_search.dart';
import 'package:saber/components/settings/restart_tile.dart';
import 'package:saber/components/settings/watchdog_tile.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/theming/uni_icon.dart';
import 'package:file_picker/file_picker.dart';
import 'package:saber/components/import/saber_import_tile.dart';
import 'package:saber/data/backup.dart';
import 'package:saber/components/settings/gesamtsicherung_tile.dart';
import 'package:saber/components/settings/launcher_tile.dart';
import 'package:saber/components/settings/phone_images_tile.dart';
import 'package:saber/components/settings/steps_tile.dart';
import 'package:saber/components/settings/phone_role_tile.dart';
import 'package:saber/components/settings/default_targets_tile.dart';
import 'package:saber/components/settings/password_change_page.dart';
import 'package:saber/components/settings/recovery_key_renew_page.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/locales.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/quick_note.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/components/image_library_sheet.dart';
import 'package:saber/data/sentry/sentry_init.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:share_plus/share_plus.dart';
import 'package:stow/stow.dart';

class const SettingsPage({super.key}) extends StatefulWidget {
  @override
  State<SettingsPage> createState() => _SettingsPageState();

  static Future<bool?> showResetDialog({
    required BuildContext context,
    required Stow pref,
    required String prefTitle,
  }) async {
    if (pref.value == pref.defaultValue) return null;
    return await showDialog(useRootNavigator: false, 
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(t.settings.reset.title),
        content: Text(prefTitle),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              pref.value = pref.defaultValue;
              Navigator.of(context).pop(true);
            },
            child: Text(t.settings.reset.button),
          ),
        ],
      ),
    );
  }
}

abstract class _SettingsStows {
  static final appTheme = TransformedStow(
    stows.appTheme,
    (ThemeMode value) => value.index,
    (int value) => ThemeMode.values[value],
  );

  static final platform = TransformedStow(
    stows.platform,
    (TargetPlatform value) => value.index,
    (int value) => TargetPlatform.values[value],
  );

  static final layoutSize = TransformedStow(
    stows.layoutSize,
    (LayoutSize value) => value.index,
    (int value) => LayoutSize.values[value],
  );

  static final editorToolbarAlignment = TransformedStow(
    stows.editorToolbarAlignment,
    (AxisDirection value) => value.index,
    (int value) => AxisDirection.values[value],
  );
}

class _SettingsPageState extends State<SettingsPage> {
  late TargetPlatform platform;

  @override
  void initState() {
    stows.locale.addListener(onChanged);
    UpdateManager.status.addListener(onChanged);
    super.initState();
  }

  void onChanged() {
    setState(() {});
  }

  // In tests, pretend the current platform is the defaultTargetPlatform
  bool get usesCupertinoByDefault =>
      switch (isThisATest ? platform : defaultTargetPlatform) {
        .iOS => true,
        .macOS => true,
        _ => false,
      };
  bool get usesYaruByDefault =>
      switch (isThisATest ? platform : defaultTargetPlatform) {
        .linux => true,
        _ => false,
      };
  bool get usesMaterialByDefault =>
      !usesCupertinoByDefault && !usesYaruByDefault;

  static const cupertinoDirectionIcons = [
    CupertinoIcons.arrow_up_to_line,
    CupertinoIcons.arrow_right_to_line,
    CupertinoIcons.arrow_down_to_line,
    CupertinoIcons.arrow_left_to_line,
  ];
  static const materialDirectionIcons = [
    Icons.north,
    Icons.east,
    Icons.south,
    Icons.west,
  ];

  Future<void> _chooseDownloadTarget() async {
    final r = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Browser-Downloads speichern'),
        children: [
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Bei jedem Download fragen'),
            trailing: stows.browserDownloadAsk.value ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, 'ask'),
          ),
          ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: const Text('Standardordner wählen …'),
            subtitle: stows.browserDownloadDir.value.isEmpty ? null : Text(stows.browserDownloadDir.value),
            trailing: !stows.browserDownloadAsk.value && stows.browserDownloadDir.value.isNotEmpty ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, 'dir'),
          ),
        ],
      ),
    );
    if (r == 'ask') {
      stows.browserDownloadAsk.value = true;
    } else if (r == 'dir') {
      final d = await FilePicker.getDirectoryPath(
        dialogTitle: 'Standardordner für Downloads',
        androidOptions: defaultTargetPlatform == .android
            ? const FilePickerAndroidOptions(
                safOptions: .new(grant: .lifetime, accessMode: .readWrite, persistGrant: true),
              )
            : const .new(),
      );
      if (d != null) {
        stows.browserDownloadDir.value = d;
        stows.browserDownloadAsk.value = false;
      }
    }
  }

  static const _lockIntervals = <int, String>{
    0: 'Sofort (bei jedem Verlassen der App)',
    5: 'Alle 5 Minuten',
    15: 'Alle 15 Minuten',
    60: 'Alle 60 Minuten',
    -1: 'Nur einmal am Tag',
  };

  String _lockIntervalLabel(int v) => _lockIntervals[v] ?? _lockIntervals[0]!;

  Future<void> _chooseLockInterval() async {
    final r = await showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Wie oft soll die Sperre fragen?'),
        children: [
          for (final e in _lockIntervals.entries)
            ListTile(
              title: Text(e.value),
              trailing: stows.appLockInterval.value == e.key ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ],
      ),
    );
    if (r != null) stows.appLockInterval.value = r;
  }

  /// Aktiviert die App-Sperre nur, wenn die Authentifizierung funktioniert.
  /// Sonst würde man sich beim nächsten Start aussperren.
  Future<void> _verifyAppLock(bool enabled) async {
    if (!enabled) return;
    final ok =
        await AppLock.isAvailable() &&
        await AppLock.authenticate('App-Sperre aktivieren');
    if (ok) return;
    stows.appLockEnabled.value = false;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'App-Sperre nicht aktiviert. Richte zuerst eine Bildschirmsperre '
          '(PIN, Muster oder Fingerabdruck) in den Android-Einstellungen ein.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    platform = Theme.of(context).platform;
    final cupertino = platform.isCupertino;


    final materialIcon = switch (defaultTargetPlatform) {
      .windows => FontAwesomeIcons.windows,
      _ => Icons.android,
    };

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const .only(bottom: 8),
            sliver: SliverAppBar(
              collapsedHeight: kToolbarHeight,
              expandedHeight: platform.isMaterialNative ? 200 : null,
              pinned: true,
              scrolledUnderElevation: 1,
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  t.home.titles.settings,
                  style: TextStyle(color: colorScheme.onSurface),
                ),
                centerTitle: false,
                titlePadding: const EdgeInsetsDirectional.only(
                  start: 16,
                  bottom: 16,
                ),
              ),
              actions: [
                if (UpdateManager.status.value != .upToDate)
                  IconButton(
                    tooltip: t.home.tooltips.showUpdateDialog,
                    icon: const Icon(Icons.system_update),
                    onPressed: () {
                      UpdateManager.showUpdateDialog(
                        context,
                        userTriggered: true,
                      );
                    },
                  ),
              ],
            ),
          ),
          SliverSafeArea(
            sliver: SliverToBoxAdapter(
              child: SettingsSearchBody(
                children: [
                SettingsSwitch(
                  title: 'Nicht stören',
                  subtitle:
                      'An: keine Meldefenster von Feder, auch nicht im Hintergrund oder auf dem Sperrbildschirm. '
                      'Die Meldungen in der Statusleiste bleiben.',
                  icon: Icons.do_not_disturb_on_outlined,
                  pref: stows.popupDnd,
                ),
                const RestartSettingsTile(),
                SettingsSubtitle(subtitle: 'Netzwerk'),
                const NetworkSettingsTile(),
                SettingsSubtitle(subtitle: 'Startseite'),
                SettingsSwitch(
                  title: 'Gesundheitswerte in der Kopfzeile',
                  subtitle:
                      'Schritte, Puls (Durchschnitt heute), Blutdruck und Blutsauerstoff klein unter dem Datum. '
                      'Die Werte kommen aus Health Connect und bleiben auf diesem Gerät. '
                      'Fehlende Werte erscheinen nicht.',
                  icon: Icons.favorite_border,
                  pref: stows.homeHealthStrip,
                ),
                SettingsSubtitle(subtitle: 'Sicherheit'),
                SettingsSwitch(
                  title: 'App-Sperre',
                  subtitle:
                      'Fingerabdruck, Gesicht oder Geräte-PIN beim Start und '
                      'nach dem Verlassen der App (Häufigkeit darunter). Verbirgt die App in '
                      'der App-Übersicht und sperrt Bildschirmfotos.',
                  icon: Icons.lock,
                  pref: stows.appLockEnabled,
                  afterChange: (enabled) => unawaited(_verifyAppLock(enabled)),
                ),
                ListenableBuilder(
                  listenable: stows.appLockEnabled,
                  builder: (context, _) => Opacity(
                    opacity: stows.appLockEnabled.value ? 1 : 0.5,
                    child: IgnorePointer(
                      ignoring: !stows.appLockEnabled.value,
                      child: SettingsSwitch(
                        title: 'Bildschirmfotos erlauben',
                        subtitle:
                            'Nur mit App-Sperre wirksam. Aus (Standard): Bildschirmfotos sind gesperrt. '
                            'An: Bildschirmfotos gehen, aber die App-Übersicht zeigt dann auch den Inhalt von Feder.',
                        icon: Icons.screenshot_outlined,
                        pref: stows.allowScreenshots,
                      ),
                    ),
                  ),
                ),
                ListenableBuilder(
                  listenable: Listenable.merge([stows.appLockEnabled, stows.appLockInterval]),
                  builder: (context, _) => ListTile(
                    enabled: stows.appLockEnabled.value,
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('App-Sperre: wie oft fragen'),
                    subtitle: Text(_lockIntervalLabel(stows.appLockInterval.value)),
                    onTap: stows.appLockEnabled.value ? _chooseLockInterval : null,
                  ),
                ),
                const LocalEncryptionTile(),
                if (stows.loggedIn && FederSession.isUnlocked)
                  ListenableBuilder(
                    listenable: stows.recKeyDate,
                    builder: (context, _) {
                      final d = DateTime.tryParse(stows.recKeyDate.value)?.toLocal();
                      return SettingsButton(
                        title: 'Neuen Wiederherstellungsschlüssel erzeugen',
                        subtitle:
                            'Ersetzt den Schlüssel, mit dem du bei vergessenem Passwort wieder an deine Daten kommst. Dateien werden nicht neu verschlüsselt. '
                            '${d == null ? 'Auf diesem Gerät noch nicht erneuert.' : 'Zuletzt auf diesem Gerät erneuert am ${d.day}.${d.month}.${d.year}.'}',
                        icon: Icons.key,
                        onPressed: () => showRecoveryRenewPage(context),
                      );
                    },
                  ),
                if (stows.loggedIn && FederSession.isUnlocked)
                  SettingsButton(
                    title: 'Verschlüsselungs-Passwort ändern',
                    subtitle: 'Vergibt ein neues Passwort für den Tresor. Dateien und Wiederherstellungsschlüssel bleiben unverändert.',
                    icon: Icons.password,
                    onPressed: () => showPasswordChangePage(context),
                  ),
                SettingsSubtitle(subtitle: 'Sicherung'),
                const GesamtsicherungTile(),
                SettingsButton(
                  title: 'Sicherung erstellen und weitergeben',
                  subtitle:
                      'Packt alle Notizen und das Tagebuch in eine ZIP-Datei '
                      '(bleibt lokal verschlüsselt). Danach kannst du sie '
                      'z. B. in die Cloud, auf einen USB-Stick oder in eine '
                      'andere App legen.',
                  icon: Icons.backup,
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Sicherung wird erstellt …')),
                    );
                    try {
                      final file = await Backup.create();
                      messenger.hideCurrentSnackBar();
                      await shareOrMail(context, 
                        ShareParams(files: [XFile(file.path)]),
                      );
                    } catch (e) {
                      messenger.hideCurrentSnackBar();
                      messenger.showSnackBar(
                        SnackBar(content: Text('Sicherung fehlgeschlagen: $e')),
                      );
                    }
                  },
                ),
                SettingsButton(
                  title: 'Sicherung der letzten 7 Tage',
                  subtitle:
                      'Packt nur Notizen, Dokumente, Tabellen und Tagebuch, '
                      'die in der letzten Woche geändert wurden (mit '
                      'Vorschau und Anhängen). Lässt sich später auf jeden '
                      'Datenbestand einspielen. Auf dem Gerät erstellen, auf '
                      'dem die Dateien zuletzt bearbeitet wurden.',
                  icon: Icons.date_range,
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Sicherung wird erstellt …')),
                    );
                    try {
                      final file = await Backup.create(lastDays: 7);
                      messenger.hideCurrentSnackBar();
                      await shareOrMail(context, 
                        ShareParams(files: [XFile(file.path)]),
                      );
                    } catch (e) {
                      messenger.hideCurrentSnackBar();
                      messenger.showSnackBar(
                        SnackBar(content: Text('Sicherung fehlgeschlagen: $e')),
                      );
                    }
                  },
                ),
                SettingsButton(
                  title: 'Sicherung einspielen',
                  subtitle:
                      'Stellt Notizen und Tagebuch aus einer ZIP-Sicherung '
                      'wieder her. Du wählst, ob nur Fehlendes ergänzt oder '
                      'alles ersetzt wird.',
                  icon: Icons.settings_backup_restore,
                  onPressed: () => _restoreBackup(context),
                ),
                SettingsButton(
                  title: 'Notizen aus Saber importieren',
                  subtitle:
                      'Liest den Nextcloud-Ordner „Saber“ nur und legt '
                      'Kopien unter „Import aus Saber“ an. Braucht die '
                      'eingerichtete Verschlüsselung und das alte '
                      'Saber-Passwort.',
                  icon: Icons.move_to_inbox,
                  onPressed: () => showSaberImportDialog(context),
                ),
                SettingsSubtitle(subtitle: 'Bildersammlung'),
                SettingsButton(
                  key: const Key('settings-image-library'),
                  title: 'Bildersammlung',
                  subtitle: 'Bilder für Notizbuchrücken, Klebebänder, Kartenrücken, Papier und Hintergrund anlegen, umbenennen und löschen. Überall sonst wählst du nur noch aus.',
                  icon: Icons.photo_library_outlined,
                  onPressed: () => showImageLibrary(context, manage: true),
                ),
                const SpeechSettingsTile(),
                const DragonSettingsTile(),
                const PhoneImagesTile(),
                SettingsSubtitle(subtitle: 'Startbildschirm'),
                SettingsSwitch(
                  key: const Key('settings-dock-bottom'),
                  title: 'Dock unten',
                  subtitle:
                      'An: Dock am unteren Rand mit eigenem Platz, sonst nur eine kleine Ecke. '
                      'Aus: die Knopfleiste am Rand wie bisher.',
                  icon: Icons.call_to_action_outlined,
                  pref: stows.dockBottom,
                ),
                SettingsSwitch(
                  key: const Key('settings-dock-phone-windows'),
                  title: 'Handy: Fenster-Knöpfe ins Dock',
                  subtitle: 'An: Die Fenster-Knöpfe sitzen im Dock. Aus: Sie schweben frei. Große Geräte haben sie immer im Dock.',
                  icon: Icons.vertical_align_bottom,
                  pref: stows.dockPhoneWindows,
                ),
                const DockWindowsTile(),
                const FederPaletteTile(),
                const StepsTile(),
                const LauncherTile(),
                const QuickAppTile(QuickSlot.pay),
                const QuickAppTile(QuickSlot.cards),
                const PhoneRoleTile(),
                SettingsSubtitle(subtitle: 'Konto und Synchronisierung'),
                const NextcloudProfile(),
                SettingsButton(
                  key: const Key('settings-jobs'),
                  title: 'Wartende Aufgaben',
                  subtitle: 'Was noch auf Netz wartet (Aufgaben, Kontakte, Mails): ansehen, übertragen oder verwerfen.',
                  icon: Icons.pending_actions_outlined,
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const JobsPage())),
                ),
                SettingsButton(
                  key: const Key('settings-ablage'),
                  title: 'Ablage',
                  subtitle: 'Verschlüsselte Dokumentenablage: Speicherort wählen, Ordner importieren, prüfen.',
                  icon: Icons.enhanced_encryption_outlined,
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AblagePage())),
                ),
                const DefaultTargetsTile(),
                const SyncDetailTile(),
                const ServerCleanupTile(),
                SettingsSubtitle(subtitle: 'Erscheinungsbild'),
                SettingsDropdown(
                  title: t.settings.prefLabels.locale,
                  icon: cupertino ? CupertinoIcons.globe : Icons.language,
                  pref: stows.locale,
                  options: [
                    ToggleButtonsOption('', Text(t.settings.systemLanguage)),
                    ...AppLocaleUtils.supportedLocales.map((locale) {
                      final localeCode = locale.toLanguageTag();
                      final localeName = localeNames[localeCode];
                      assert(
                        localeName != null,
                        'Missing locale name for $localeCode',
                      );
                      return ToggleButtonsOption(
                        localeCode,
                        Text(localeName ?? localeCode),
                      );
                    }),
                  ],
                ),
                SettingsSelection(
                  title: t.settings.prefLabels.appTheme,
                  iconBuilder: (i) {
                    if (i == ThemeMode.system.index)
                      return Icons.brightness_auto;
                    if (i == ThemeMode.light.index) return Icons.light_mode;
                    if (i == ThemeMode.dark.index) return Icons.dark_mode;
                    return null;
                  },
                  pref: _SettingsStows.appTheme,
                  optionsWidth: 60,
                  options: [
                    ToggleButtonsOption(
                      ThemeMode.system.index,
                      Icon(
                        Icons.brightness_auto,
                        semanticLabel: t.settings.themeModes.system,
                      ),
                    ),
                    ToggleButtonsOption(
                      ThemeMode.light.index,
                      Icon(
                        Icons.light_mode,
                        semanticLabel: t.settings.themeModes.light,
                      ),
                    ),
                    ToggleButtonsOption(
                      ThemeMode.dark.index,
                      Icon(
                        Icons.dark_mode,
                        semanticLabel: t.settings.themeModes.dark,
                      ),
                    ),
                  ],
                ),
                SettingsSelection(
                  title: t.settings.prefLabels.layoutSize,
                  subtitle: switch (stows.layoutSize.value) {
                    .auto => t.settings.layoutSizes.auto,
                    .phone => t.settings.layoutSizes.phone,
                    .tablet => t.settings.layoutSizes.tablet,
                  },
                  afterChange: (_) => setState(() {}),
                  iconBuilder: (i) => switch (LayoutSize.values[i]) {
                    .auto => Icons.aspect_ratio,
                    .phone => Icons.smartphone,
                    .tablet => Icons.tablet,
                  },
                  pref: _SettingsStows.layoutSize,
                  optionsWidth: 60,
                  options: [
                    ToggleButtonsOption(
                      LayoutSize.auto.index,
                      Icon(
                        Icons.aspect_ratio,
                        semanticLabel: t.settings.layoutSizes.auto,
                      ),
                    ),
                    ToggleButtonsOption(
                      LayoutSize.phone.index,
                      Icon(
                        Icons.smartphone,
                        semanticLabel: t.settings.layoutSizes.phone,
                      ),
                    ),
                    ToggleButtonsOption(
                      LayoutSize.tablet.index,
                      Icon(
                        Icons.tablet,
                        semanticLabel: t.settings.layoutSizes.tablet,
                      ),
                    ),
                  ],
                ),
                const NavBarSettingsTile(),
                SettingsColor(
                  title: t.settings.prefLabels.customAccentColor,
                  icon: Icons.colorize,
                  pref: stows.accentColor,
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.hyperlegibleFont,
                  subtitle: t.settings.prefDescriptions.hyperlegibleFont,
                  iconBuilder: (b) {
                    if (b)
                      return cupertino
                          ? CupertinoIcons.textformat
                          : Icons.font_download;
                    return cupertino
                        ? CupertinoIcons.textformat_alt
                        : Icons.font_download_off;
                  },
                  pref: stows.hyperlegibleFont,
                ),

                SettingsSubtitle(subtitle: t.settings.prefCategories.writing),
                SettingsSwitch(
                  title: t.settings.prefLabels.preferGreyscale,
                  subtitle: t.settings.prefDescriptions.preferGreyscale,
                  iconBuilder: (b) {
                    return b
                        ? Icons.monochrome_photos
                        : Icons.enhance_photo_translate;
                  },
                  pref: stows.preferGreyscale,
                ),
                SettingsSelection(
                  title: 'Druckkurve des Stifts',
                  icon: Icons.show_chart,
                  pref: stows.pressureCurve,
                  options: const [
                    ToggleButtonsOption(50, Text('Sehr weich')),
                    ToggleButtonsOption(75, Text('Weich')),
                    ToggleButtonsOption(100, Text('Normal')),
                    ToggleButtonsOption(150, Text('Hart')),
                    ToggleButtonsOption(200, Text('Sehr hart')),
                  ],
                ),
                SettingsSelection(
                  title: 'Druckempfindlichkeit des Füllers',
                  icon: Icons.line_weight,
                  pref: stows.fountainThinning,
                  options: const [
                    ToggleButtonsOption(0, Text('Keine')),
                    ToggleButtonsOption(50, Text('Normal')),
                    ToggleButtonsOption(75, Text('Stark')),
                    ToggleButtonsOption(95, Text('Maximal')),
                  ],
                ),
                SettingsSelection(
                  title: 'Federwinkel der Kalligrafie-Feder',
                  icon: Icons.rotate_right,
                  pref: stows.calligraphyNibAngle,
                  options: const [
                    ToggleButtonsOption(15, Text('15°')),
                    ToggleButtonsOption(30, Text('30°')),
                    ToggleButtonsOption(45, Text('45°')),
                    ToggleButtonsOption(60, Text('60°')),
                    ToggleButtonsOption(75, Text('75°')),
                  ],
                ),
                SettingsSelection(
                  title: 'Radierergröße',
                  icon: FontAwesomeIcons.eraser,
                  pref: stows.eraserSize,
                  options: const [
                    ToggleButtonsOption(5, Text('Fein')),
                    ToggleButtonsOption(10, Text('Normal')),
                    ToggleButtonsOption(20, Text('Groß')),
                    ToggleButtonsOption(35, Text('Sehr groß')),
                    ToggleButtonsOption(60, Text('Riesig')),
                  ],
                ),
                SettingsSwitch(
                  title: 'Radierer löscht nur berührten Teil',
                  subtitle:
                      'Aus: ganze Linie wird gelöscht. An: nur die Stelle unter dem Radierer.',
                  icon: FontAwesomeIcons.eraser,
                  pref: stows.eraserPartial,
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.disableEraserAfterUse,
                  subtitle: t.settings.prefDescriptions.disableEraserAfterUse,
                  icon: FontAwesomeIcons.eraser,
                  pref: stows.disableEraserAfterUse,
                ),
                SettingsSwitch(
                  title: 'Gesten-Schaltflächen am Rand',
                  subtitle:
                      'Zoom-, Ein-Finger- und Achsen-Sperre schweben am linken Rand des Editors. '
                      'Aus: Sie stehen im ⋮-Menü der Werkzeugleiste.',
                  icon: Icons.lock_open,
                  pref: stows.showGestureHud,
                ),
                ValueListenableBuilder(
                  valueListenable: stows.hideFingerDrawingToggle,
                  builder: (context, _, _) {
                    return SettingsSwitch(
                      title: t.settings.prefLabels.hideFingerDrawingToggle,
                      subtitle: () {
                        if (!stows.hideFingerDrawingToggle.value) {
                          return t
                              .settings
                              .prefDescriptions
                              .hideFingerDrawing
                              .shown;
                        } else if (stows.editorFingerDrawing.value) {
                          return t
                              .settings
                              .prefDescriptions
                              .hideFingerDrawing
                              .fixedOn;
                        } else {
                          return t
                              .settings
                              .prefDescriptions
                              .hideFingerDrawing
                              .fixedOff;
                        }
                      }(),
                      icon: CupertinoIcons.hand_draw_fill,
                      pref: stows.hideFingerDrawingToggle,
                    );
                  },
                ),
                ValueListenableBuilder(
                  valueListenable: stows.hideFingerDrawingToggle,
                  builder: (context, hideFingerDrawing, _) {
                    return Collapsible(
                      collapsed: hideFingerDrawing,
                      axis: .vertical,
                      child: SettingsSwitch(
                        title: t
                            .settings
                            .prefLabels
                            .autoDisableFingerDrawingWhenStylusDetected,
                        subtitle: t
                            .settings
                            .prefDescriptions
                            .autoDisableFingerDrawingWhenStylusDetected,
                        icon: CupertinoIcons.pencil,
                        pref: stows.autoDisableFingerDrawingWhenStylusDetected,
                      ),
                    );
                  },
                ),

                SettingsSubtitle(subtitle: t.settings.prefCategories.editor),
                SettingsSelection(
                  title: t.settings.prefLabels.editorToolbarAlignment,
                  subtitle:
                      t.settings.axisDirections[_SettingsStows
                          .editorToolbarAlignment
                          .value],
                  iconBuilder: (num i) {
                    if (i is! int || i >= materialDirectionIcons.length)
                      return null;
                    return cupertino
                        ? cupertinoDirectionIcons[i]
                        : materialDirectionIcons[i];
                  },
                  pref: _SettingsStows.editorToolbarAlignment,
                  optionsWidth: 60,
                  options: [
                    for (final AxisDirection direction in AxisDirection.values)
                      ToggleButtonsOption(
                        direction.index,
                        Icon(
                          cupertino
                              ? cupertinoDirectionIcons[direction.index]
                              : materialDirectionIcons[direction.index],
                          semanticLabel:
                              t.settings.axisDirections[direction.index],
                        ),
                      ),
                  ],
                  afterChange: (_) => setState(() {}),
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.editorToolbarShowInFullscreen,
                  icon: cupertino
                      ? CupertinoIcons.fullscreen
                      : Icons.fullscreen,
                  pref: stows.editorToolbarShowInFullscreen,
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.editorAutoInvert,
                  iconBuilder: (b) {
                    return b ? Icons.invert_colors_on : Icons.invert_colors_off;
                  },
                  pref: stows.editorAutoInvert,
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.editorPromptRename,
                  subtitle: t.settings.prefDescriptions.editorPromptRename,
                  iconBuilder: (b) {
                    if (b)
                      return cupertino
                          ? CupertinoIcons.keyboard
                          : Icons.keyboard;
                    return cupertino
                        ? CupertinoIcons.keyboard_chevron_compact_down
                        : Icons.keyboard_hide;
                  },
                  pref: stows.editorPromptRename,
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.recentColorsDontSavePresets,
                  icon: Icons.palette,
                  pref: stows.recentColorsDontSavePresets,
                ),
                SettingsSelection(
                  title: t.settings.prefLabels.recentColorsLength,
                  icon: Icons.history,
                  pref: stows.recentColorsLength,
                  options: const [
                    ToggleButtonsOption(5, Text('5')),
                    ToggleButtonsOption(10, Text('10')),
                  ],
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.printPageIndicators,
                  subtitle: t.settings.prefDescriptions.printPageIndicators,
                  icon: Icons.numbers,
                  pref: stows.printPageIndicators,
                ),
                SettingsSubtitle(subtitle: 'Internet, Browser und KI'),
                const AiSettingsTile(),
                const TranslateSettingsTile(),
                const LinkBrowserTile(),
                const SearchEngineTile(),
                ListenableBuilder(
                  listenable: Listenable.merge([stows.browserDownloadAsk, stows.browserDownloadDir]),
                  builder: (context, _) => ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: const Text('Browser: Downloads'),
                    subtitle: Text(
                      stows.browserDownloadAsk.value || stows.browserDownloadDir.value.isEmpty
                          ? 'Bei jedem Download nach dem Ziel fragen'
                          : 'Immer in: ${stows.browserDownloadDir.value}',
                    ),
                    onTap: _chooseDownloadTarget,
                  ),
                ),
                SettingsSubtitle(subtitle: 'Widgets, Hinweise und Wetter'),
                SettingsSwitch(
                  title: 'Widget: Vorschau der Schnellnotiz',
                  subtitle:
                      'Zeigt die erste Seite der Notiz „Schnellnotiz“ im '
                      'Widget auf dem Startbildschirm. Achtung: Die Vorschau '
                      'liegt unverschlüsselt im privaten App-Speicher und ist '
                      'auf dem Startbildschirm sichtbar. Ausschalten löscht sie.',
                  icon: Icons.widgets_outlined,
                  pref: stows.widgetPreview,
                  afterChange: (enabled) {
                    if (!enabled) unawaited(QuickNote.clearPreview());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.sticky_note_2_outlined),
                  title: const Text('Widget: Zettelfarbe'),
                  subtitle: ValueListenableBuilder<int>(
                    valueListenable: stows.widgetColor,
                    builder: (context, selected, _) => Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 10,
                        children: [
                          for (final c in const [
                            0xFFFFF59D, // Gelb
                            0xFFF8BBD0, // Rosa
                            0xFFBBDEFB, // Blau
                            0xFFC8E6C9, // Grün
                            0xFFFFE0B2, // Orange
                            0xFFFFFFFF, // Weiß
                          ])
                            GestureDetector(
                              onTap: () {
                                stows.widgetColor.value = c;
                                unawaited(QuickNote.setColor(c));
                              },
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Color(c),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    width: selected == c ? 3 : 1,
                                    color: selected == c
                                        ? ColorScheme.of(context).primary
                                        : Colors.black38,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const NoticeSettingsTile(),
                const WeatherSettingsTile(),
                SettingsSubtitle(subtitle: 'Kino'),
                SettingsButton(
                  title: 'Feder-Kino (nur dieses Gerät)',
                  subtitle:
                      'Filme und Serien aus einem lokalen Ordner mit Plakaten, '
                      'Beschreibung und eigenem Player. Nichts wird kopiert oder '
                      'synchronisiert; der Kino-Knopf erscheint erst nach der '
                      'Ordnerwahl.',
                  icon: Icons.movie,
                  onPressed: () => context.push(RoutePaths.kino),
                ),
                SettingsSwitch(
                  title: 'Kino: Mediathek (ARD, ZDF, Arte …)',
                  subtitle:
                      'Schaltet im Kino die Mediathek der öffentlich-rechtlichen '
                      'Sender ein (Suche über die Community-Schnittstelle '
                      'MediathekViewWeb, nur Streaming). Aus: kein Menüpunkt im Kino.',
                  icon: Icons.live_tv_outlined,
                  pref: stows.kinoMediathekOn,
                ),
                SettingsSwitch(
                  title: 'Kino: Live-TV (ARD, ZDF …)',
                  subtitle:
                      'Schaltet im Kino die Live-Streams der öffentlich-rechtlichen '
                      'Sender ein. Die Adressen ändern sich gelegentlich und lassen '
                      'sich selbst eintragen. Aus: kein Menüpunkt im Kino.',
                  icon: Icons.tv,
                  pref: stows.kinoLiveOn,
                ),
                SettingsSubtitle(
                  subtitle: t.settings.prefCategories.performance,
                ),

                SettingsSwitch(
                  title: 'Leistungsanzeige',
                  subtitle:
                      'Zeigt oben zwei Balken (Zeichnen und Rastern). Hilft, '
                      'Ruckeln zu finden. Normalerweise aus.',
                  icon: Icons.speed,
                  pref: stows.showPerformanceOverlay,
                ),
                SettingsSelection(
                  title: t.settings.prefLabels.maxImageSize,
                  subtitle: t.settings.prefDescriptions.maxImageSize,
                  icon: Icons.photo_size_select_large,
                  pref: stows.maxImageSize,
                  options: const <ToggleButtonsOption<double>>[
                    ToggleButtonsOption(500, Text('500')),
                    ToggleButtonsOption(1000, Text('1000')),
                    ToggleButtonsOption(2000, Text('2000')),
                  ],
                ),
                SettingsSelection(
                  title: t.settings.prefLabels.autosave,
                  subtitle: t.settings.prefDescriptions.autosave,
                  icon: Icons.save,
                  pref: stows.autosaveDelay,
                  options: [
                    const ToggleButtonsOption(5000, Text('5s')),
                    const ToggleButtonsOption(10000, Text('10s')),
                    ToggleButtonsOption(-1, Text(t.settings.autosaveDisabled)),
                  ],
                ),
                SettingsSelection(
                  title: t.settings.prefLabels.shapeRecognitionDelay,
                  subtitle: t.settings.prefDescriptions.shapeRecognitionDelay,
                  icon: FontAwesomeIcons.shapes,
                  pref: stows.shapeRecognitionDelay,
                  options: [
                    const ToggleButtonsOption(500, Text('0.5s')),
                    const ToggleButtonsOption(1000, Text('1s')),
                    ToggleButtonsOption(
                      -1,
                      Text(t.settings.shapeRecognitionDisabled),
                    ),
                  ],
                  afterChange: (ms) {
                    ShapePen.debounceDuration = ShapePen.getDebounceFromPref();
                  },
                ),
                SettingsSwitch(
                  title: 'Suchindex im Hintergrund pflegen',
                  subtitle:
                      'Notizen werden nach dem Speichern und beim Start der App '
                      'leise für die Handschrift-Suche gelesen.',
                  icon: Icons.manage_search,
                  pref: stows.searchBackgroundIndex,
                ),
                SettingsSwitch(
                  title: t.settings.prefLabels.autoStraightenLines,
                  subtitle: t.settings.prefDescriptions.autoStraightenLines,
                  icon: Icons.straighten,
                  pref: stows.autoStraightenLines,
                ),
                SettingsButton(
                  title: 'Texte für Textbänder',
                  subtitle: 'Bis zu 5 eigene Texte für Klebebänder',
                  icon: Icons.label_outline,
                  onPressed: () => showTapeTextDialog(context),
                ),
                SettingsSubtitle(subtitle: t.settings.prefCategories.advanced),
                if (isSentryAvailable) const SettingsSentryConsent(),
                if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
                  SettingsButton(
                    title: t.settings.openDataDir,
                    icon: Icons.folder_open,
                    onPressed: () {
                      if (Platform.isWindows) {
                        Process.run('explorer', [
                          FileManager.documentsDirectory,
                        ]);
                      } else if (Platform.isLinux) {
                        Process.run('xdg-open', [
                          FileManager.documentsDirectory,
                        ]);
                      } else if (Platform.isMacOS) {
                        Process.run('open', [FileManager.documentsDirectory]);
                      }
                    },
                  ),
                SettingsButton(
                  title: t.logs.viewLogs,
                  subtitle: t.logs.debuggingInfo,
                  icon: Icons.receipt_long,
                  onPressed: () => context.push(RoutePaths.logs),
                ),
                SettingsSubtitle(subtitle: 'Wächter'),
                const WatchdogSettingsTile(),
                SettingsSubtitle(subtitle: 'Über Feder'),
                const AboutFeder(),
              ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    stows.locale.removeListener(onChanged);
    UpdateManager.status.removeListener(onChanged);
    super.dispose();
  }
}

/// Feder: Sicherung auswählen, Modus abfragen, einspielen.
Future<void> _restoreBackup(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final picked = await FilePicker.pickFiles(type: FileType.any);
  final path = picked.isEmpty ? null : picked.first.path;
  if (path == null || !context.mounted) return;
  if (!path.toLowerCase().endsWith('.zip')) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Bitte eine ZIP-Sicherung auswählen.')),
    );
    return;
  }
  final mode = await showDialog<String>(useRootNavigator: false, 
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Sicherung einspielen'),
      content: const Text(
        'Nur Fehlendes ergänzen: vorhandene Dateien bleiben unverändert.\n\n'
        'Alles ersetzen: Dateien aus der Sicherung überschreiben vorhandene '
        'mit gleichem Namen. Vorher wird automatisch eine neue Sicherung des '
        'jetzigen Stands erstellt.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop('missing'),
          child: const Text('Nur Fehlendes'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop('all'),
          child: const Text('Alles ersetzen'),
        ),
      ],
    ),
  );
  if (mode == null) return;
  messenger.showSnackBar(
    const SnackBar(content: Text('Sicherung wird eingespielt …')),
  );
  try {
    final result = await Backup.restore(
      File(path),
      replaceExisting: mode == 'all',
    );
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${result.restored} Dateien wiederhergestellt, '
          '${result.skipped} übersprungen.',
        ),
      ),
    );
  } catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text('Einspielen fehlgeschlagen: $e')),
    );
  }
}
