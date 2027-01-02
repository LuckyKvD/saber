import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/home/home_layout_button.dart';
import 'package:saber/components/home/sort_button.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/data/codecs/base64_codec.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/net/net_countries.dart';
import 'package:saber/data/quota.dart';
import 'package:saber/data/sentry/sentry_consent.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:sbn/canvas_background_pattern.dart';
import 'package:sbn/tool_id.dart';
import 'package:stow/stow.dart';
import 'package:stow_codecs/stow_codecs.dart';
import 'package:stow_plain/stow_plain.dart';
import 'package:stow_secure/stow_secure.dart';

/// If false, all stows are stuck at their default values.
var _isOnMainIsolate = false;

final stows = Stows();

class Stows {
  new() {
    recentColorsLength.addListener(() {
      // truncate if needed
      while (recentColorsLength.value < recentColorsPositioned.value.length) {
        // remove oldest color
        final removed = recentColorsChronological.value.removeAt(0);
        recentColorsPositioned.value.remove(removed);
      }
    });
  }

  /// Call this before [runApp] to set [_isOnMainIsolate] to true.
  static void markAsOnMainIsolate() {
    _isOnMainIsolate = true;
  }

  final log = Logger('Stows');

  final customDataDir = PlainStow<String?>(
    'customDataDir',
    null,
    volatile: !_isOnMainIsolate,
  );

  final allowInsecureConnections = SecureStow.bool(
    'allowInsecureConnections',
    false,
    volatile: !_isOnMainIsolate,
  );
  final url = SecureStow('url', '', volatile: !_isOnMainIsolate);
  final username = SecureStow('username', '', volatile: !_isOnMainIsolate);

  /// the password used to login to Nextcloud
  final ncPassword = SecureStow('ncPassword', '', volatile: !_isOnMainIsolate);

  /// the password used to encrypt/decrypt notes
  final encPassword = SecureStow(
    'encPassword',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Whether the user is logged in and has provided both passwords.
  /// Please ensure that the relevant Prefs are loaded before using this.
  ///
  /// Feder: Statt des Verschlüsselungspassworts wird nur der Hauptschlüssel
  /// ([key]) gespeichert; das Passwort selbst nie.
  bool get loggedIn =>
      username.value.isNotEmpty &&
      ncPassword.value.isNotEmpty &&
      key.value.isNotEmpty;

  final key = SecureStow('key', '', volatile: !_isOnMainIsolate);

  /// Feder-Post: Mailkonten als JSON (inkl. Passwörter), nur im sicheren Speicher.
  final mailAccounts = SecureStow('mailAccounts', '[]', volatile: !_isOnMainIsolate);

  /// Feder-Post: Aktion beim Wischen nach rechts/links (move, archive, trash, delete, none).
  final mailSwipeRight = PlainStow('mailSwipeRight', 'move', volatile: !_isOnMainIsolate);
  final mailSort = PlainStow('mailSort', 'date', volatile: !_isOnMainIsolate);
  /// Launcher-Favoriten: JSON-Liste von Paketnamen; leer = noch nichts gewählt (Voreinstellung gilt).
  /// Musik-Leiste im Dashboard ausgeklappt (true) oder auf eine Zeile eingeklappt.
  final mediaBarOpen = PlainStow('mediaBarOpen', true, volatile: !_isOnMainIsolate);

  /// Knopfleiste am rechten Rand: angeheftet auf der Startseite / in allen anderen Bereichen,
  /// Höhe (Anteil der Bildschirmhöhe) und die frei setzbaren Fenster-Knöpfe (an/aus, Lage als JSON).
  final payApp = PlainStow('payApp', '', volatile: !_isOnMainIsolate);
  final cardsApp = PlainStow('cardsApp', '', volatile: !_isOnMainIsolate);
  final dockPinDash = PlainStow('dockPinDash', true, volatile: !_isOnMainIsolate);
  final dockPinOther = PlainStow('dockPinOther', false, volatile: !_isOnMainIsolate);
  /// Dock unten (an) oder die Knopfleiste am Rand (aus).
  final dockBottom = PlainStow('dockBottom', true, volatile: !_isOnMainIsolate);
  /// Eigene Apps im Dock unten: JSON-Liste von App-Schlüsseln.
  final dockApps = PlainStow('dockApps', '', volatile: !_isOnMainIsolate);
  /// Handy: Fenster-Knöpfe ins Dock statt frei schwebend.
  final dockPhoneWindows = PlainStow('dockPhoneWindows', false, volatile: !_isOnMainIsolate);
  final dockWindowOrder = PlainStow('dockWindowOrder', '', volatile: !_isOnMainIsolate);
  /// Abgeschaltete Fenster-Knöpfe: Namen durch Komma getrennt (neue Fenster sind damit zunächst an).
  final dockWindowsOff = PlainStow('dockWindowsOff', '', volatile: !_isOnMainIsolate);

  /// Gewählte Farbmischung (gilt ohne eigene Akzentfarbe).
  final federPalette = PlainStow('federPalette', 'nacht', volatile: !_isOnMainIsolate);
  final dockY = PlainStow<double>('dockY', 0.5, volatile: !_isOnMainIsolate);
  final dockBubbles = PlainStow('dockBubbles', false, volatile: !_isOnMainIsolate);
  final dockBubblePos = PlainStow('dockBubblePos', '', volatile: !_isOnMainIsolate);

  /// Die vier Fenster-Knöpfe gemeinsam verschieben (sonst jeden einzeln).
  final dockBubbleGroup = PlainStow('dockBubbleGroup', false, volatile: !_isOnMainIsolate);

  /// Knopfleiste am linken statt am rechten Rand.
  final dockLeft = PlainStow('dockLeft', false, volatile: !_isOnMainIsolate);
  /// Apps, deren neue Nachrichten als Fenster erscheinen: JSON-Liste von Paketnamen; leer = aus.
  final messageAlertApps = PlainStow('messageAlertApps', '', volatile: !_isOnMainIsolate);
  /// Ordner in „Alle Apps“: JSON-Liste mit Name und Paketnamen; leer = keine.
  /// Zeitpunkt der letzten eigenen Änderung an Favoriten, Ordnern und Nachrichten-Apps (ms seit 1970; 0 = nie).
  final launcherUpdated = PlainStow('launcherUpdated', 0, volatile: !_isOnMainIsolate);
  /// Zuletzt bekannte App-Liste (JSON) für den schnellen Start von „Alle Apps“.
  final launcherAppCache = PlainStow('launcherAppCache', '', volatile: !_isOnMainIsolate);
  final launcherFolders = PlainStow('launcherFolders', '', volatile: !_isOnMainIsolate);
  /// Buchstabenleiste in „Alle Apps“ links (true, für Linkshänder) oder rechts.
  final launcherRailLeft = PlainStow('launcherRailLeft', true, volatile: !_isOnMainIsolate);
  /// Versteckte Apps (JSON-Liste von Paketnamen, nur lokal).
  final launcherHidden = PlainStow('launcherHidden', '', volatile: !_isOnMainIsolate);
  /// Eigene Symbole (JSON-Liste von Paketnamen mit gespeichertem Bild, nur lokal).
  final launcherIcons = PlainStow('launcherIcons', '', volatile: !_isOnMainIsolate);
  final launcherFavorites = PlainStow('launcherFavorites', '', volatile: !_isOnMainIsolate);
  final mailSortAsc = PlainStow('mailSortAsc', false, volatile: !_isOnMainIsolate);
  final mailSwipeLeft = PlainStow('mailSwipeLeft', 'trash', volatile: !_isOnMainIsolate);

  /// Feder-Post: Abruf im Hintergrund in Minuten (0 = aus), Meldungen, Inhalt in Meldungen.
  final mailFetchMin = PlainStow('mailFetchMin', 15, volatile: !_isOnMainIsolate);
  /// Feder-Post: Sekunden für „Rückgängig“ vor dem Senden (0 = sofort).
  final mailUndoSec = PlainStow('mailUndoSec', 5, volatile: !_isOnMainIsolate);
  /// Feder-Post: Ordner-Seitenreiter, Stufe (0 Symbole, 1 schmal mit kleiner Schrift, 2 breit) und Anheften (-1 automatisch je nach Breite, 0 aus = Überlagerung, 1 fest geteilter Bildschirm).
  final mailPanelStage = PlainStow('mailPanelStage', 2, volatile: !_isOnMainIsolate);
  final mailPanelPin = PlainStow('mailPanelPin', -1, volatile: !_isOnMainIsolate);
  final mailNotify = PlainStow('mailNotify', true, volatile: !_isOnMainIsolate);
  final mailNotifyContent = PlainStow('mailNotifyContent', true, volatile: !_isOnMainIsolate);

  /// Feder-Post: Größe des verschlüsselten Mail-Zwischenspeichers in MB.
  final mailCacheMb = PlainStow('mailCacheMb', 1024, volatile: !_isOnMainIsolate);

  /// Feder-Post: so viele neueste Mails je Ordner komplett offline vorhalten.
  final mailPrefetch = PlainStow('mailPrefetch', 100, volatile: !_isOnMainIsolate);

  /// Feder-Post: Sofort-Abruf (dauerhafter Dienst, IMAP IDLE).
  final mailPush = PlainStow('mailPush', false, volatile: !_isOnMainIsolate);
  final iv = SecureStow('iv', '', volatile: !_isOnMainIsolate);

  final pfp = PlainStow<Uint8List?>(
    'pfp',
    null,
    codec: const Base64StowCodec(),
    volatile: !_isOnMainIsolate,
  );
  final syncInBackground = PlainStow(
    'syncInBackground',
    true,
    volatile: !_isOnMainIsolate,
  );

  final appTheme = PlainStow(
    'appTheme',
    ThemeMode.system,
    codec: const EnumCodec(ThemeMode.values),
    volatile: !_isOnMainIsolate,
  );

  /// The type of platform to theme. Default value is [defaultTargetPlatform].
  final platform = PlainStow(
    'platform',
    defaultTargetPlatform,
    codec: const EnumCodec(TargetPlatform.values),
    volatile: !_isOnMainIsolate,
  );
  final layoutSize = PlainStow(
    'layoutSize',
    LayoutSize.auto,
    codec: LayoutSize.codec,
    volatile: !_isOnMainIsolate,
  );

  /// The accent color of the app. If 0, the system accent color will be used.
  final accentColor = PlainStow<Color?>(
    'accentColor',
    null,
    codec: const ColorCodec(),
    volatile: !_isOnMainIsolate,
  );
  final hyperlegibleFont = PlainStow(
    'hyperlegibleFont',
    false,
    volatile: !_isOnMainIsolate,
  );

  final editorToolbarAlignment = PlainStow(
    'editorToolbarAlignment',
    AxisDirection.down,
    codec: const EnumCodec(AxisDirection.values),
    volatile: !_isOnMainIsolate,
  );
  final editorToolbarShowInFullscreen = PlainStow(
    'editorToolbarShowInFullscreen',
    true,
    volatile: !_isOnMainIsolate,
  );
  /// Feder: Standard „aus“ (frische Geräte). Bestehende Einstellungen bleiben.
  /// Gilt je Gerät und wird bewusst nicht synchronisiert (S-Pen- und Finger-Geräte
  /// brauchen unterschiedliche Werte).
  final editorFingerDrawing = PlainStow(
    'editorFingerDrawing',
    false,
    volatile: !_isOnMainIsolate,
  );
  /// Feder: schwebende Gesten-Schaltflächen (Zoom-, Finger-, Achsen-Sperre) am
  /// linken Rand des Editors. Aus: sie stehen im ⋮-Menü der Werkzeugleiste.
  final showGestureHud = PlainStow(
    'showGestureHud',
    false,
    volatile: !_isOnMainIsolate,
  );
  final editorAutoInvert = PlainStow(
    'editorAutoInvert',
    true,
    volatile: !_isOnMainIsolate,
  );
  final preferGreyscale = PlainStow(
    'preferGreyscale',
    false,
    volatile: !_isOnMainIsolate,
  );
  final editorPromptRename = PlainStow(
    'editorPromptRename',
    isDesktop,
    volatile: !_isOnMainIsolate,
  );
  final autosaveDelay = PlainStow(
    'autosaveDelay',
    10000,
    volatile: !_isOnMainIsolate,
  );
  final shapeRecognitionDelay = PlainStow(
    'shapeRecognitionDelay',
    500,
    volatile: !_isOnMainIsolate,
  );
  /// Formen-Halten für alle Stifte (Knopf in der Stift-Leiste).
  final autoShape = PlainStow(
    'autoShape',
    false,
    volatile: !_isOnMainIsolate,
  );
  final autoStraightenLines = PlainStow(
    'autoStraightenLines',
    true,
    volatile: !_isOnMainIsolate,
  );

  final printPageIndicators = PlainStow(
    'printPageIndicators',
    false,
    volatile: !_isOnMainIsolate,
  );

  final maxImageSize = PlainStow<double>(
    'maxImageSize',
    2000,
    volatile: !_isOnMainIsolate,
  );

  final disableEraserAfterUse = PlainStow(
    'disableEraserAfterUse',
    false,
    volatile: !_isOnMainIsolate,
  );
  final hideFingerDrawingToggle = PlainStow(
    'hideFingerDrawingToggle',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// People don't know to turn off finger drawing when using a stylus,
  /// so we can do it automatically.
  final autoDisableFingerDrawingWhenStylusDetected = PlainStow(
    'autoDisableFingerDrawingWhenStylusDetected',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// KI-Anbieter (Feder): 'mistral', 'claude' oder 'gemini'. Schlüssel liegen
  /// verschlüsselt im Android-Keystore (SecureStow), werden nicht synchronisiert.
  final aiProvider = PlainStow(
    'aiProvider',
    'mistral',
    volatile: !_isOnMainIsolate,
  );
  /// Anbieter im Fenster „KI“; leer = der in den Einstellungen gewählte.
  final aiAskProvider = PlainStow(
    'aiAskProvider',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Modelle je Stufe: `aiSmall*`, `aiMedium*` und `aiModel*` (= Groß).
  final aiSmallMistral = PlainStow('aiSmallMistral', 'mistral-small-latest', volatile: !_isOnMainIsolate);
  final aiSmallClaude = PlainStow('aiSmallClaude', 'claude-haiku-5-5', volatile: !_isOnMainIsolate);
  final aiSmallGemini = PlainStow('aiSmallGemini', 'gemini-3.5-flash-lite', volatile: !_isOnMainIsolate);
  final aiMediumMistral = PlainStow('aiMediumMistral', 'mistral-medium-latest', volatile: !_isOnMainIsolate);
  final aiMediumClaude = PlainStow('aiMediumClaude', 'claude-sonnet-5-6', volatile: !_isOnMainIsolate);
  final aiMediumGemini = PlainStow('aiMediumGemini', 'gemini-flash-latest', volatile: !_isOnMainIsolate);
  /// Gewählte Stufe je Aufgabe (JSON); fehlt eine, gilt die Vorgabe der Aufgabe.
  final aiTiers = PlainStow('aiTiers', '', volatile: !_isOnMainIsolate);
  /// Eigene dauerhafte Anweisungen an die KI; bleiben auf dem Gerät, gehen nur mit einer Anfrage mit.
  final aiInstructions = PlainStow('aiInstructions', '', volatile: !_isOnMainIsolate);
  final aiModelMistral = PlainStow(
    'aiModelMistral',
    'mistral-large-latest',
    volatile: !_isOnMainIsolate,
  );
  final aiModelClaude = PlainStow(
    'aiModelClaude',
    'claude-opus-5-6',
    volatile: !_isOnMainIsolate,
  );
  final aiModelGemini = PlainStow(
    'aiModelGemini',
    'gemini-3.1-pro-preview',
    volatile: !_isOnMainIsolate,
  );
  final aiKeyMistral = SecureStow(
    'aiKeyMistral',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Feder: TMDB-Schlüssel und Trakt-Zugang der Filmbibliothek (JSON), siehe kino_secrets.dart.
  final kinoSecrets = SecureStow('kinoSecrets', '', volatile: !_isOnMainIsolate);

  final aiKeyClaude = SecureStow('aiKeyClaude', '', volatile: !_isOnMainIsolate);
  final aiKeyGemini = SecureStow(
    'aiKeyGemini',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// DeepL-API-Schlüssel (Keystore, nicht synchronisiert). Schlüssel, die auf
  /// `:fx` enden, gehören zum kostenlosen API-Tarif (eigener Server).
  final deeplKey = SecureStow('deeplKey', '', volatile: !_isOnMainIsolate);

  /// Zielsprache der Übersetzung (DeepL-Code, z. B. DE, EN-GB).
  final translateTarget = PlainStow('translateTarget', 'DE', volatile: !_isOnMainIsolate);

  /// E-Mails in fremder Sprache beim Öffnen automatisch übersetzen.
  /// Standard aus: der Text geht dabei an DeepL bzw. den KI-Anbieter.
  final translateAuto = PlainStow('translateAuto', false, volatile: !_isOnMainIsolate);

  /// Suchmaschine der Adressleiste im Feder-Browser (Kennung, siehe `BrowserInput.engines`).
  final searchEngine = PlainStow('searchEngine', 'duckduckgo', volatile: !_isOnMainIsolate);

  /// Offene Browser-Tabs merken (Adressen im Keystore, nicht synchronisiert).
  final epubFontSize = PlainStow('epubFontSize', 18, volatile: !_isOnMainIsolate);
  final epubDark = PlainStow('epubDark', false, volatile: !_isOnMainIsolate);
  final browserZoomBar = PlainStow('browserZoomBar', true, volatile: !_isOnMainIsolate);
  final browserZoomHosts = PlainStow('browserZoomHosts', '', volatile: !_isOnMainIsolate);
  /// Zoom: 'text' = nativer Text-Zoom des WebViews (vor dem Aufbau, ohne Sprünge), 'page' = ganze Seite per CSS (nach dem Laden).
  final browserZoomMode = PlainStow('browserZoomMode', 'text', volatile: !_isOnMainIsolate);
  /// Seiten, die immer in einem Chrome Custom Tab geöffnet werden (JSON-Liste von Hosts).
  final browserChromeHosts = PlainStow('browserChromeHosts', '', volatile: !_isOnMainIsolate);
  /// Name des Menschen bei Mau-Mau (frei wählbar).
  final maumauName = PlainStow('maumauName', '', volatile: !_isOnMainIsolate);
  /// Bestenliste der Spiele (JSON, nur dieses Gerät).
  final gameStats = PlainStow('gameStats', '', volatile: !_isOnMainIsolate);
  /// Gemerkte Partien (Schach, Dame, Ludo) als JSON, nur auf diesem Gerät.
  final savedGames = PlainStow('savedGames', '', volatile: !_isOnMainIsolate);

  /// Eigene Spiele-Regal: Paketnamen installierter Apps/Emulatoren in gewählter Reihenfolge (JSON), nur dieses Gerät.
  final gameApps = PlainStow('gameApps', '', volatile: !_isOnMainIsolate);
  final kinoApps = PlainStow('kinoApps', '', volatile: !_isOnMainIsolate);
  /// Selbst geschobene Reihenfolgen (JSON-Listen von Kennungen).
  /// Symbolpaket für alle Apps (Paketname oder `feder` für den Feder-Stil); leer = Originalsymbole. Nur auf diesem Gerät.
  final iconPack = PlainStow('iconPack', '', volatile: !_isOnMainIsolate);
  /// Rubrik „Bewegung“: eingerichtet (Hintergrundlauf an), wartende Übertragung, letzte erfolgreiche Übertragung.
  final moveActive = PlainStow('moveActive', false, volatile: !_isOnMainIsolate);
  final movePending = PlainStow('movePending', false, volatile: !_isOnMainIsolate);
  final moveLastSync = PlainStow('moveLastSync', 0, volatile: !_isOnMainIsolate);
  final gameOrder = PlainStow('gameOrder', '', volatile: !_isOnMainIsolate);
  final dockOrder = PlainStow('dockOrder', '', volatile: !_isOnMainIsolate);
  final navOrder = PlainStow('navOrder', '', volatile: !_isOnMainIsolate);
  final readApps = PlainStow('readApps', '', volatile: !_isOnMainIsolate);

  /// Spielgeräusche (Karten, Steine, Würfel).
  final gameSound = PlainStow('gameSound', true, volatile: !_isOnMainIsolate);
  /// Pyrojet: true = eine Taste feuert Laser und Bombe, false = zwei Tasten.
  final pyroClassic = PlainStow('pyroClassic', true, volatile: !_isOnMainIsolate);
  /// Pyrojet: Touch-Tasten einblenden.
  final pyroTouch = PlainStow('pyroTouch', true, volatile: !_isOnMainIsolate);
  /// Pyrojet: Musik, Effekte, Controller-Rüttler und ihre Lautstärken.
  final pyroMusic = PlainStow('pyroMusic', true, volatile: !_isOnMainIsolate);
  final pyroMusicVol = PlainStow('pyroMusicVol', 0.5, volatile: !_isOnMainIsolate);
  final pyroSfx = PlainStow('pyroSfx', true, volatile: !_isOnMainIsolate);
  final pyroSfxVol = PlainStow('pyroSfxVol', 0.8, volatile: !_isOnMainIsolate);
  final pyroRumble = PlainStow('pyroRumble', true, volatile: !_isOnMainIsolate);
  /// Pyrojet: Schwierigkeitsgrad (0 leicht bis 3 extrem) und Darstellung (true = hochauflösend).
  final pyroDiff = PlainStow('pyroDiff', 1, volatile: !_isOnMainIsolate);
  final pyroHd = PlainStow('pyroHd', false, volatile: !_isOnMainIsolate);
  /// Pyrojet: eigene Musikdatei (leer = mitgelieferte Schleife).
  final pyroMusicPath = PlainStow('pyroMusicPath', '', volatile: !_isOnMainIsolate);

  /// Tiefenlicht: Rüttler (0 aus bis 3 stark), Gerät ersatzweise vibrieren, Totzone, Sticks tauschen,
  /// Linkshänder, Größe und Deckkraft der Touch-Knöpfe, Bildschirmwackeln.
  final tlDiff = PlainStow('tlDiff', 1, volatile: !_isOnMainIsolate);
  final tlRumble = PlainStow('tlRumble', 2, volatile: !_isOnMainIsolate);
  final tlDeviceRumble = PlainStow('tlDeviceRumble', false, volatile: !_isOnMainIsolate);
  final tlDeadZone = PlainStow('tlDeadZone', 0.15, volatile: !_isOnMainIsolate);
  final tlSwapSticks = PlainStow('tlSwapSticks', false, volatile: !_isOnMainIsolate);
  final tlLeftHanded = PlainStow('tlLeftHanded', false, volatile: !_isOnMainIsolate);
  final tlPadSize = PlainStow('tlPadSize', 1.0, volatile: !_isOnMainIsolate);
  final tlPadAlpha = PlainStow('tlPadAlpha', 0.6, volatile: !_isOnMainIsolate);
  final tlShake = PlainStow('tlShake', true, volatile: !_isOnMainIsolate);
  final tlSound = PlainStow('tlSound', true, volatile: !_isOnMainIsolate);
  final tlMusic = PlainStow('tlMusic', true, volatile: !_isOnMainIsolate);
  final tlMusicVol = PlainStow('tlMusicVol', 0.5, volatile: !_isOnMainIsolate);
  final tlFade = PlainStow('tlFade', 2.5, volatile: !_isOnMainIsolate);

  /// Stufe des Computergegners bei Schach und Dame (1 leicht, 2 mittel, 3 schwer).
  final duelLevel = PlainStow('duelLevel', 2, volatile: !_isOnMainIsolate);
  /// Solitär: 1 oder 3 Karten ziehen.
  final solitaerDraw = PlainStow('solitaerDraw', 1, volatile: !_isOnMainIsolate);
  /// Laufende Solitär- und Mau-Mau-Partie (JSON); leer = keine. Wird beim Unterbrechen gesichert.
  final solitaerSave = PlainStow('solitaerSave', '', volatile: !_isOnMainIsolate);
  final maumauSave = PlainStow('maumauSave', '', volatile: !_isOnMainIsolate);
  /// Laufendes Skatspiel samt Spielliste (JSON); leer = keins.
  final skatSave = PlainStow('skatSave', '', volatile: !_isOnMainIsolate);
  /// Skat: Namen und Bilder der drei Spieler (JSON {n: [Namen], i: [Bildnummern]}); leer = noch nicht festgelegt.
  final skatPlayers = PlainStow('skatPlayers', '', volatile: !_isOnMainIsolate);
  /// Skat: Wenn alle passen, wird Ramsch gespielt statt einzupassen.
  final skatRamsch = PlainStow('skatRamsch', false, volatile: !_isOnMainIsolate);
  /// Skat: Kontra und Re vor der ersten Karte (Vereinsregel).
  final skatKontra = PlainStow('skatKontra', false, volatile: !_isOnMainIsolate);

  /// Skat: Ansagen per Sprachausgabe (Android-Synthese) und kleine Sprüche dazwischen.
  final skatVoice = PlainStow('skatVoice', false, volatile: !_isOnMainIsolate);
  final skatQuips = PlainStow('skatQuips', true, volatile: !_isOnMainIsolate);
  /// Skat: Bockrunden (Spielwert verdoppelt nach Kontra/Re, Ramsch oder Einpassen).
  final skatBock = PlainStow('skatBock', false, volatile: !_isOnMainIsolate);
  /// Startseite: Gesundheitswerte (Schritte, Puls, Blutdruck, Blutsauerstoff) klein unter dem Datum.
  final homeHealthStrip = PlainStow('homeHealthStrip', true, volatile: !_isOnMainIsolate);

  /// Gesundheitswerte auf diesem Gerät überhaupt zeigen (Kopfzeile und Dashboard).
  final healthShow = PlainStow('healthShow', true, volatile: !_isOnMainIsolate);

  /// Ordner für Befunde („Adresse\nName“), je Gerät.
  final healthFolderLab = PlainStow('healthFolderLab', '', volatile: !_isOnMainIsolate);
  final healthFolderEkg = PlainStow('healthFolderEkg', '', volatile: !_isOnMainIsolate);
  final healthFolderDoc = PlainStow('healthFolderDoc', '', volatile: !_isOnMainIsolate);

  /// Von diesem Gerät übernommene Befunde, die noch beurteilt werden müssen.
  final healthPending = PlainStow('healthPending', '', volatile: !_isOnMainIsolate);

  /// Schon gelesene Dateien der Befund-Ordner (eine je Zeile).
  final healthSeen = PlainStow('healthSeen', '', volatile: !_isOnMainIsolate);

  /// Schon gefeierte Pokale („Datum:Kennung,…“).
  final healthCelebrated = PlainStow('healthCelebrated', '', volatile: !_isOnMainIsolate);

  /// Ausgeblendete Werte der Kopfzeile, durch Komma getrennt.
  final homeHealthHidden = PlainStow('homeHealthHidden', '', volatile: !_isOnMainIsolate);

  /// Wochenresümee zur Gesundheit beim Öffnen von selbst erstellen (schickt Werte an die KI).
  final healthAutoWeekly = PlainStow('healthAutoWeekly', false, volatile: !_isOnMainIsolate);

  /// Gesundheitsakte monatlich in der Ablage sichern.
  final healthArchive = PlainStow('healthArchive', true, volatile: !_isOnMainIsolate);
  /// Deckkraft des eigenen Hintergrundbilds der Startseite (0 bis 1).
  /// Nummer des Hintergrundbilds der Startseite aus der Bildersammlung (0 = keins).
  final wallpaperImage = PlainStow('wallpaperImage', 0, volatile: !_isOnMainIsolate);
  /// Nummer des Kartenrücken-Bilds aus der Bildersammlung (0 = Standardmuster).
  final cardBackImage = PlainStow('cardBackImage', 0, volatile: !_isOnMainIsolate);
  /// Kartenstil: 0 = gezeichnet, 1 = Bildkarten (falls ein Kartensatz da ist).
  final cardStyle = PlainStow('cardStyle', 0, volatile: !_isOnMainIsolate);
  /// Figurenstil bei Ludo, Schach und Dame: 0 = gezeichnet, 1 = Bildfiguren (falls ein Satz da ist).
  final figureStyle = PlainStow('figureStyle', 0, volatile: !_isOnMainIsolate);
  /// Bildbretter (Ludo, Backgammon) statt der schlichten Standardbretter: 0 Standard, 1 Bild.
  final boardStyle = PlainStow('boardStyle', 0, volatile: !_isOnMainIsolate);
  /// Hand zieht die Figuren des Computers (braucht die Handbilder im Figurensatz; sonst nur langsamere Züge).
  final gameHand = PlainStow('gameHand', true, volatile: !_isOnMainIsolate);
  /// Tempo der Computerzüge: 0 langsam, 1 normal, 2 schnell.
  final gameSpeed = PlainStow('gameSpeed', 1, volatile: !_isOnMainIsolate);
  /// Rückseite der Bildkarten: Farbe 0 Kreuz, 1 Pik, 2 Karo, 3 Herz.
  final cardBackSuit = PlainStow('cardBackSuit', 1, volatile: !_isOnMainIsolate);
  /// Deckkraft der Widget-Karten, solange ein Hintergrundbild gesetzt ist (0 bis 1).
  final widgetOpacity = PlainStow('widgetOpacity', 0.55, volatile: !_isOnMainIsolate);
  /// Spracherkennung beim Abschreiben: 'android' (Systemdienst), 'whisper-base' oder 'whisper-small' (offline).
  /// Gemerkte Längen der Sprachnotizen (JSON: Pfad → Sekunden), damit die Liste sie ohne Neuberechnung zeigt.
  final voiceDurations = PlainStow('voiceDurations', '{}');
  final speechEngine = PlainStow('speechEngine', 'android');
  /// Kleiner Drache, der ab und zu über den Bildschirm läuft (Schalter und Größe).
  final dragon = PlainStow('dragon', true);
  final dragonSize = PlainStow('dragonSize', 1.3);
  final dragonSigns = PlainStow('dragonSigns', true);

  /// Welche Animationsfigur läuft: 0 = eingebauter Drache, 1 bis 4 = zugeladenes Paket.
  final dragonFigure = PlainStow('dragonFigure', 0);

  /// SIM-Karte für Anrufe aus Feder (Kennung von Android); leer = Standard des Telefons.
  final dialSim = PlainStow('dialSim', '');
  /// Tagebuch: Papierbild für alle Einträge; gilt, bis man es entfernt (0 = keins).
  /// Feder: Tagebucheinträge gleich zum Tippen öffnen (sonst zum Schreiben mit dem Stift).
  final diaryTyping = PlainStow('diaryTyping', false);
  final diaryPaperImage = PlainStow('diaryPaperImage', 0);
  final diaryPaperOpacity = PlainStow('diaryPaperOpacity', 0.18);
  final wallpaperOpacity = PlainStow('wallpaperOpacity', 0.25, volatile: !_isOnMainIsolate);
  final browserRememberTabs = PlainStow('browserRememberTabs', true, volatile: !_isOnMainIsolate);
  final browserDesktop = PlainStow('browserDesktop', false, volatile: !_isOnMainIsolate);
  final browserTabs = SecureStow('browserTabs', '', volatile: !_isOnMainIsolate);

  /// Lesezeichenzeile im Feder-Browser zeigen.
  final browserBookmarkBar = PlainStow('browserBookmarkBar', true, volatile: !_isOnMainIsolate);

  /// Links (News, Mails, Lesezeichen) im Feder-Browser öffnen statt extern.
  final linksInFeder = PlainStow('linksInFeder', true, volatile: !_isOnMainIsolate);

  /// App-Sperre per Biometrie oder Geräte-PIN (Feder).
  final appLockEnabled = PlainStow(
    'appLockEnabled',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Browser-Downloads: bei jedem Download nach dem Ziel fragen (sonst Standardordner).
  final browserDownloadAsk = PlainStow('browserDownloadAsk', true, volatile: !_isOnMainIsolate);

  /// Verlauf der Browser-Downloads (JSON-Liste, höchstens 50 Einträge).
  final browserDownloadLog = PlainStow('browserDownloadLog', '[]', volatile: !_isOnMainIsolate);

  /// Standardordner für Browser-Downloads ('' = keiner gewählt).
  final browserDownloadDir = PlainStow('browserDownloadDir', '', volatile: !_isOnMainIsolate);

  /// Wie oft die App-Sperre fragt: 0 = sofort (bei jedem Verlassen), Minuten (5, 15, 60)
  /// oder -1 = nur einmal am Tag.
  final appLockInterval = PlainStow('appLockInterval', 0, volatile: !_isOnMainIsolate);

  /// Zeitpunkt der letzten erfolgreichen Entsperrung (Millisekunden seit 1970).
  final appLockLastUnlock = PlainStow('appLockLastUnlock', 0, volatile: !_isOnMainIsolate);

  /// Druckkurve des Stifts in Prozent (100 = normal), siehe
  /// `applyPressureCurve`.
  final pressureCurve = PlainStow(
    'pressureCurve',
    100,
    volatile: !_isOnMainIsolate,
  );

  /// Radierer: false = ganzen Strich löschen, true = nur berührten Teil.
  final eraserPartial = PlainStow(
    'eraserPartial',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Radiergröße (Radius in Punkten).
  final eraserSize = PlainStow(
    'eraserSize',
    10,
    volatile: !_isOnMainIsolate,
  );

  /// Federwinkel der Kalligrafie-Feder in Grad (Prototyp).
  final calligraphyNibAngle = PlainStow(
    'calligraphyNibAngle',
    45,
    volatile: !_isOnMainIsolate,
  );

  /// Stempel-Symbol (Index) und Größe in Seitenpunkten.
  final stampSymbol = PlainStow('stampSymbol', 0, volatile: !_isOnMainIsolate);
  final stampScale = PlainStow('stampScale', 48, volatile: !_isOnMainIsolate);

  /// Schnellnotiz-Widget zeigt eine Vorschau der Notiz.
  final widgetPreview = PlainStow(
    'widgetPreview',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Zettelfarbe des Schnellnotiz-Widgets (ARGB, Standard: Gelb).
  final widgetColor = PlainStow(
    'widgetColor',
    0xFFFFF59D,
    volatile: !_isOnMainIsolate,
  );

  /// Glitzerstift in Regenbogenfarben (statt einer gewählten Farbe).
  final glitterRainbow = PlainStow(
    'glitterRainbow',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Zuletzt gewählte Nextcloud-Aufgabenliste (Adresse), nur als Vorauswahl.
  final taskLastList = PlainStow(
    'taskLastList',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Zuletzt gewählter Nextcloud-Kalender (Adresse), nur als Vorauswahl.
  final eventLastCalendar = PlainStow(
    'eventLastCalendar',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Zuletzt gewähltes Nextcloud-Adressbuch (Adresse), nur als Vorauswahl.
  final contactLastBook = PlainStow(
    'contactLastBook',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Zuletzt benutzte Farbe je Stift (JSON: Stiftname -> ARGB).
  final penColors = PlainStow('penColors', '{}', volatile: !_isOnMainIsolate);

  /// Muster-Stift: 0 = gestrichelt, sonst Zeichen-Nummer.
  final patternSymbol = PlainStow(
    'patternSymbol',
    0,
    volatile: !_isOnMainIsolate,
  );

  /// Textmarker zieht gerade Linien.
  final highlighterStraight = PlainStow(
    'highlighterStraight',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Druckempfindlichkeit des Füllers in Prozent (perfect_freehand `thinning`).
  final fountainThinning = PlainStow(
    'fountainThinning',
    50,
    volatile: !_isOnMainIsolate,
  );

  final recentColorsChronological = PlainStow(
    'recentColorsChronological',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  final recentColorsPositioned = PlainStow(
    'recentColorsPositioned',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  final pinnedColors = PlainStow(
    'pinnedColors',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  final recentColorsDontSavePresets = PlainStow(
    'dontSavePresetColors',
    false,
    volatile: !_isOnMainIsolate,
  );
  final recentColorsLength = PlainStow(
    'recentColorsLength',
    5,
    volatile: !_isOnMainIsolate,
  );

  final lastTool = PlainStow(
    'lastTool',
    ToolId.fountainPen,
    codec: ToolId.codec,
    volatile: !_isOnMainIsolate,
  );
  static StrokeOptions _strokeOptionsFromJson(Object json) =>
      StrokeOptions.fromJson(json as Map<String, dynamic>);
  final lastFountainPenOptions = PlainStow.json(
        'lastFountainPenProperties',
        Pen.fountainPenOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastBallpointPenOptions = PlainStow.json(
        'lastBallpointPenProperties',
        Pen.ballpointPenOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastHighlighterOptions = PlainStow.json(
        'lastHighlighterProperties',
        Pen.highlighterOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastTapeOptions = PlainStow.json(
        'lastTapeProperties',
        Pen.tapeOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastPencilOptions = PlainStow.json(
        'lastPencilProperties',
        Pen.pencilOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      ),
      lastShapePenOptions = PlainStow.json(
        'lastShapePenProperties',
        Pen.shapePenOptions,
        fromJson: _strokeOptionsFromJson,
        volatile: !_isOnMainIsolate,
      );
  final lastFountainPenColor = PlainStow(
        'lastFountainPenColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastBallpointPenColor = PlainStow(
        'lastBallpointPenColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastHighlighterColor = PlainStow(
        'lastHighlighterColor',
        Colors.yellow.withAlpha(Highlighter.alpha).toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastPencilColor = PlainStow(
        'lastPencilColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      ),
      lastShapePenColor = PlainStow(
        'lastShapePenColor',
        Colors.black.toARGB32(),
        volatile: !_isOnMainIsolate,
      );
  /// Schreibfeld: Breite des Rahmens auf dem Blatt in Seitenpunkten
  /// (0 = automatisch, zwei Kästchen hoch).
  final easyWritingWidth = PlainStow(
    'easyWritingWidth',
    0,
    volatile: !_isOnMainIsolate,
  );

  /// Entwicklerhilfe: Messbalken für Zeichnen (UI) und Rastern (GPU).
  final showPerformanceOverlay = PlainStow(
    'showPerformanceOverlay',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Korrekturwörterbuch der Handschrifterkennung (JSON: erkannt → richtig).
  final handwritingCorrections = PlainStow(
    'handwritingCorrections',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Schreibfeld: Höhe der Eingabefläche in Pixeln (0 = automatisch).
  final easyWritingHeight = PlainStow(
    'easyWritingHeight',
    0,
    volatile: !_isOnMainIsolate,
  );

  /// Schreibfeld: Lage der Umbruch-Marke in Prozent der Feldbreite.
  final easyWritingMarker = PlainStow(
    'easyWritingMarker',
    72,
    volatile: !_isOnMainIsolate,
  );

  /// Muster des Klebebands (-1 = einfarbig).
  final lastTapePattern = PlainStow(
    'lastTapePattern',
    7,
    volatile: !_isOnMainIsolate,
  );

  /// Feder: Suchindex im Hintergrund aktuell halten (nach dem Speichern und
  /// beim Start der App).
  final searchBackgroundIndex = PlainStow(
    'searchBackgroundIndex',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Feder: Eigene Texte für die Textbänder 1–5 (nur lokal, nicht im Code).
  final tapeText1 = PlainStow('tapeText1', '', volatile: !_isOnMainIsolate);
  final tapeText2 = PlainStow('tapeText2', '', volatile: !_isOnMainIsolate);
  final tapeText3 = PlainStow('tapeText3', '', volatile: !_isOnMainIsolate);
  final tapeText4 = PlainStow('tapeText4', '', volatile: !_isOnMainIsolate);
  final tapeText5 = PlainStow('tapeText5', '', volatile: !_isOnMainIsolate);
  /// Feder: Bandfarben der Textbänder 1–5 (ARGB als int).
  final tapeColor1 = PlainStow('tapeColor1', 0xFF1E5AA8, volatile: !_isOnMainIsolate);
  final tapeColor2 = PlainStow('tapeColor2', 0xFF111111, volatile: !_isOnMainIsolate);
  final tapeColor3 = PlainStow('tapeColor3', 0xFF8E1B2D, volatile: !_isOnMainIsolate);
  final tapeColor4 = PlainStow('tapeColor4', 0xFF2E7D32, volatile: !_isOnMainIsolate);
  final tapeColor5 = PlainStow('tapeColor5', 0xFF5E35B1, volatile: !_isOnMainIsolate);
  List<PlainStow<int>> get tapeColors => [
    tapeColor1,
    tapeColor2,
    tapeColor3,
    tapeColor4,
    tapeColor5,
  ];
  List<PlainStow<String>> get tapeTexts => [
    tapeText1,
    tapeText2,
    tapeText3,
    tapeText4,
    tapeText5,
  ];
  final lastBackgroundPattern = PlainStow(
    'lastBackgroundPattern',
    CanvasBackgroundPattern.none,
    codec: const EnumCodec(CanvasBackgroundPattern.values),
    volatile: !_isOnMainIsolate,
  );
  static const defaultLineHeight = 40;
  static const defaultLineThickness = 3;
  final lastLineHeight = PlainStow(
    'lastLineHeight',
    defaultLineHeight,
    volatile: !_isOnMainIsolate,
  );
  final lastLineThickness = PlainStow(
    'lastLineThickness',
    defaultLineThickness,
    volatile: !_isOnMainIsolate,
  );
  final lastZoomLock = PlainStow(
        'lastZoomLock',
        false,
        volatile: !_isOnMainIsolate,
      ),
      lastSingleFingerPanLock = PlainStow(
        'lastSingleFingerPanLock',
        false,
        volatile: !_isOnMainIsolate,
      ),
      lastAxisAlignedPanLock = PlainStow(
        'lastAxisAlignedPanLock',
        false,
        volatile: !_isOnMainIsolate,
      );

  // Feder: neuer Schluessel, damit das Regal als Standard gilt.
  final homeLayout = PlainStow(
    'homeLayoutFeder',
    HomeLayout.shelf,
    codec: HomeLayout.codec,
    volatile: !_isOnMainIsolate,
  );
  final browseSortMetric = PlainStow(
    'browseSortMetric',
    SortMetric.nameAToZ,
    codec: SortMetric.codec,
    volatile: !_isOnMainIsolate,
  );
  /// Feder: Notizbücher, die horizontal (wie ein Buch) geblättert werden.
  final horizontalPagingFiles = PlainStow(
    'horizontalPagingFiles',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Startseite: gewählte Nextcloud-Kalender und Aufgabenlisten (Adressen)
  /// sowie der zuletzt geladene Stand für die Anzeige ohne Netz.
  final dashCalendars = PlainStow(
    'dashCalendars',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Startseite: von Hand gewählte Favoriten-Kontakte (UIDs) und der
  /// zuletzt geladene Stand der Favoriten (JSON) für die Anzeige ohne Netz.
  final dashFavContacts = PlainStow(
    'dashFavContacts',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  /// Feder: Favoriten über alle Bereiche (Notizen, Tabellen, Dokumente) als JSON:
  /// Pfad ohne Endung → [1/0, Zeit in ms]. Wird über Nextcloud abgeglichen.
  final favItems = PlainStow(
    'favItems',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Tischrechner: Druckgeräusch und Nachkommastellen (-1 = Gleitkomma).
  final calcSound = PlainStow(
    'calcSound',
    true,
    volatile: !_isOnMainIsolate,
  );
  final calcDecimals = PlainStow(
    'calcDecimals',
    2,
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Kino: Mediathek und Live-TV (öffentlich-rechtliche Sender) ein-/ausschalten; ohne beides fehlt der Menüpunkt im Kino.
  final kinoMediathekOn = PlainStow(
    'kinoMediathekOn',
    false,
    volatile: !_isOnMainIsolate,
  );
  final kinoLiveOn = PlainStow(
    'kinoLiveOn',
    false,
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Kino: eigene Live-Sender (JSON-Liste aus Name und Adresse).
  final kinoLiveCustom = PlainStow(
    'kinoLiveCustom',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Kino: Stand, auf den die eigene Senderliste nachgezogen wurde (`LiveTv.version`).
  final kinoLiveVersion = PlainStow(
    'kinoLiveVersion',
    0,
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Kino: geänderte Adressen der Parlaments-Übertragungen (JSON, Name → Adresse).
  final parliamentUrls = PlainStow(
    'parliamentUrls',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Kino: geänderte Adressen der Sport-Streams (JSON, Name → Adresse).
  final sportUrls = PlainStow(
    'sportUrls',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Kino: gemerkte Mediathek-Beiträge (JSON-Liste).
  final kinoMediathekFavs = PlainStow(
    'kinoMediathekFavs',
    '',
    volatile: !_isOnMainIsolate,
  );
  final dashFavCache = PlainStow(
    'dashFavCache',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Standardkalender / Standardaufgabenliste für neue Einträge (Adresse; leer = erster ausgewählter).
  final defaultCalendar = PlainStow('defaultCalendar', '', volatile: !_isOnMainIsolate);
  final defaultTaskList = PlainStow('defaultTaskList', '', volatile: !_isOnMainIsolate);
  final dashTaskLists = PlainStow(
    'dashTaskLists',
    <String>[],
    volatile: !_isOnMainIsolate,
  );
  /// Kennung dieses Geräts für den Favoriten-Abgleich der Lesestube.
  final pdfDeviceId = PlainStow(
    'pdfDeviceId',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Benachrichtigungen: Erinnerungen für Termine und Aufgaben (aus den
  /// Nextcloud-Kalendern/-Listen der Startseite) und Meldungen über neue News.
  final noticeEvents = PlainStow(
    'noticeEvents',
    false,
    volatile: !_isOnMainIsolate,
  );
  final noticeTasks = PlainStow(
    'noticeTasks',
    false,
    volatile: !_isOnMainIsolate,
  );
  /// Zeitpunkt (ISO, UTC), an dem auf diesem Gerät zuletzt ein neuer Wiederherstellungsschlüssel erzeugt wurde.
  final recKeyDate = PlainStow('recKeyDate', '', volatile: !_isOnMainIsolate);

  /// Zielordner der verschlüsselten Gesamtsicherung (leer = bei jeder Sicherung nachfragen).
  final gesamtDir = PlainStow('gesamtDir', '', volatile: !_isOnMainIsolate);
  final gesamtLast = PlainStow('gesamtLast', '', volatile: !_isOnMainIsolate);

  /// Erinnerung an die Gesamtsicherung nach so vielen Tagen ohne Sicherung (0 = aus).
  final gesamtRemindDays = PlainStow('gesamtRemindDays', 30, volatile: !_isOnMainIsolate);

  /// Wann zuletzt an die Gesamtsicherung erinnert wurde (ISO, UTC); höchstens einmal am Tag.
  final gesamtRemindAsked = PlainStow('gesamtRemindAsked', '', volatile: !_isOnMainIsolate);

  /// Bildschirmfotos trotz App-Sperre erlauben (dann zeigt die App-Übersicht auch den Inhalt).
  final hideFromRecents = PlainStow('hideFromRecents', true, volatile: !_isOnMainIsolate);
  final allowScreenshots = PlainStow('allowScreenshots', false, volatile: !_isOnMainIsolate);

  /// Fenster in der Mitte, wenn bei offener App ein Termin oder eine Aufgabe fällig wird.
  final noticeDialog = PlainStow(
    'noticeDialog',
    true,
    volatile: !_isOnMainIsolate,
  );
  /// „Nicht stören“: keine Meldefenster in Feder.
  final popupDnd = PlainStow('popupDnd', false, volatile: !_isOnMainIsolate);
  final popupMail = PlainStow('popupMail', true, volatile: !_isOnMainIsolate);
  final popupEvents = PlainStow('popupEvents', true, volatile: !_isOnMainIsolate);
  final popupTasks = PlainStow('popupTasks', true, volatile: !_isOnMainIsolate);
  final popupWeather = PlainStow('popupWeather', true, volatile: !_isOnMainIsolate);
  final popupNews = PlainStow('popupNews', false, volatile: !_isOnMainIsolate);
  final popupApps = PlainStow('popupApps', true, volatile: !_isOnMainIsolate);
  final popupBirthdays = PlainStow('popupBirthdays', true, volatile: !_isOnMainIsolate);
  /// Geburtstage aus den Kontakten: Meldung an/aus, Uhrzeit (Minuten seit Mitternacht), zuletzt gefeiert.
  final noticeBirthdays = PlainStow('noticeBirthdays', true, volatile: !_isOnMainIsolate);
  final birthdayMinute = PlainStow('birthdayMinute', 9 * 60, volatile: !_isOnMainIsolate);
  final birthdayShown = PlainStow('birthdayShown', '', volatile: !_isOnMainIsolate);
  /// Tagebuch: einmal am Tag ein früherer Tag, Uhrzeit in Minuten seit Mitternacht.
  final noticeDiary = PlainStow('noticeDiary', true, volatile: !_isOnMainIsolate);
  final noticeDiaryMinute = PlainStow('noticeDiaryMinute', 19 * 60, volatile: !_isOnMainIsolate);
  final noticeWeek = PlainStow('noticeWeek', true, volatile: !_isOnMainIsolate);
  final popupWeek = PlainStow('popupWeek', true, volatile: !_isOnMainIsolate);
  /// Verbrauch: Erinnerung zum Monatsende, Fenster dazu, „Später“ (ms) und zuletzt nachgeholter Tag.
  final noticeUsage = PlainStow('noticeUsage', true, volatile: !_isOnMainIsolate);
  final popupUsage = PlainStow('popupUsage', true, volatile: !_isOnMainIsolate);
  final popupMood = PlainStow('popupMood', true, volatile: !_isOnMainIsolate);
  final usageLater = PlainStow('usageLater', 0, volatile: !_isOnMainIsolate);
  final usageShown = PlainStow('usageShown', '', volatile: !_isOnMainIsolate);
  final usageContractShown = PlainStow('usageContractShown', '', volatile: !_isOnMainIsolate);
  final weekPlanMinute = PlainStow('weekPlanMinute', 8 * 60, volatile: !_isOnMainIsolate);
  final weekPlanShown = PlainStow('weekPlanShown', '', volatile: !_isOnMainIsolate);
  final weekCardOpen = PlainStow('weekCardOpen', false, volatile: !_isOnMainIsolate);
  /// Absender und Text auch auf dem gesperrten Bildschirm zeigen.
  final popupLockContent = PlainStow('popupLockContent', false, volatile: !_isOnMainIsolate);

  final noticeNews = PlainStow(
    'noticeNews',
    false,
    volatile: !_isOnMainIsolate,
  );
  /// Obere Leiste auf allen Seiten: 0 = aus, 1 = an (ein-/ausblendbar), 2 = dauerhaft an.
  final navBarMode = PlainStow(
    'navBarMode',
    1,
    volatile: !_isOnMainIsolate,
  );

  /// Obere Leiste (bei „an“) gerade eingeklappt.
  final navBarCollapsed = PlainStow(
    'navBarCollapsed',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Dashboard-Layouts (Schlüssel, mit Komma getrennt), denen die Karte „Notiz-Erinnerungen“
  /// schon einmal von selbst angehängt wurde. Danach entscheidet allein der Nutzer.
  final dashNoteRemOffered = PlainStow(
    'dashNoteRemOffered',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Vorlauf der Termin-Erinnerung in Minuten.
  final noticeEventLead = PlainStow(
    'noticeEventLead',
    15,
    volatile: !_isOnMainIsolate,
  );
  /// Kalender: Hinweis „auf dem Server unverschlüsselt“ wurde einmal bestätigt.
  final calendarHintSeen = PlainStow(
    'calendarHintSeen',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Tag (Jahr-Monat-Tag), an dem die volle Start-Einblendung zuletzt kam.
  final splashDay = PlainStow(
    'splashDay',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Kalender: Standard-Erinnerung je Kalender (JSON: Adresse -> Minuten).
  final calendarAlarmByCal = PlainStow(
    'calendarAlarmByCal',
    '{}',
    volatile: !_isOnMainIsolate,
  );

  /// Es sind „Weiterschauen/-lesen“-Meldungen geplant (hält den Hintergrundlauf zum Verlängern am Leben).
  final resumeScheduled = PlainStow(
    'resumeScheduled',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Die Meldungs-Erlaubnis wurde wegen „Weiterschauen/-lesen“ schon einmal erfragt.
  final resumePermAsked = PlainStow(
    'resumePermAsked',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Hintergrundprüfung für Meldungen (Kalender/News) alle n Minuten.
  final noticeIntervalMin = PlainStow(
    'noticeIntervalMin',
    30,
    volatile: !_isOnMainIsolate,
  );

  /// Aus der Favoriten-Leiste ausgeblendete angefangene Filme: Schlüssel -> Stand (ts) beim Ausblenden (JSON).
  final stripHidden = PlainStow(
    'stripHidden',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Termine der Startseite in einen lokalen Android-Kalender „Feder“ spiegeln (für Android Auto u. a.).
  final mirrorCalendar = PlainStow(
    'mirrorCalendar',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Wetter in der Kopfzeile der Startseite (Standort per GPS, Daten von Open-Meteo).
  final weatherOn = PlainStow(
    'weatherOn',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Wetter bei Terminen mit Ort (sendet nur den Ortsnamen an Open-Meteo).
  final weatherEvents = PlainStow(
    'weatherEvents',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Letzter Standort (gerundet) und Ortsname für den schnellen Start (JSON).
  final weatherHome = PlainStow(
    'weatherHome',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Heimatort der Tagebuch-Karte (JSON wie ein Wetter-Ort), nur auf diesem Gerät.
  final diaryHome = PlainStow(
    'diaryHome',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Gemerkte Wetter-Orte (JSON-Liste, höchstens 5) für das Wetter-Fenster und die Warnungen.
  final weatherPlaces = PlainStow(
    'weatherPlaces',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Frost- und Regenwarnung für die gemerkten Orte und den letzten Standort (Meldung im Hintergrund).
  final weatherWarn = PlainStow(
    'weatherWarn',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Merkzettel der Wetterwarnungen (JSON): wann je Ort zuletzt gewarnt wurde.
  final weatherWarned = PlainStow(
    'weatherWarned',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Ortsname aus Terminen -> Koordinaten (JSON), damit nicht jedes Mal gesucht wird.
  final weatherGeo = PlainStow(
    'weatherGeo',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Zuletzt erzeugte Briefings (JSON, je Zeitraum eines).
  final briefingSaved = PlainStow(
    'briefingSaved',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Hintergrund-Sync der Notizen: Abstand in Minuten (1440 = einmal am Tag).
  final syncIntervalMin = PlainStow(
    'syncIntervalMin',
    1440,
    volatile: !_isOnMainIsolate,
  );

  /// Hintergrundläufe (Sync, Meldungen) dürfen mobile Daten nutzen.
  final syncMobileData = PlainStow(
    'syncMobileData',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Wächter: Feder beendet sich selbst (und startet als Startbildschirm neu), wenn die Oberfläche hängt.
  final watchdog = PlainStow(
    'watchdog',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Datensparmodus: große Downloads und Filme warten im Mobilfunk auf WLAN.
  final dataSaver = PlainStow(
    'dataSaver',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Hintergrundläufe dürfen auch im Roaming laufen.
  final syncRoaming = PlainStow(
    'syncRoaming',
    false,
    volatile: !_isOnMainIsolate,
  );

  /// Roaming nur in Ländern der Liste [roamingCountries]; sonst wartet alles auf WLAN oder eine Freigabe.
  final roamingEuOnly = PlainStow(
    'roamingEuOnly',
    true,
    volatile: !_isOnMainIsolate,
  );

  /// Ländercodes (klein, durch Komma getrennt), in denen Roaming erlaubt ist.
  final roamingCountries = PlainStow(
    'roamingCountries',
    NetCountries.defaultText,
    volatile: !_isOnMainIsolate,
  );

  /// Ab dieser Größe (MB) gilt eine Übertragung als „groß“ (Datensparmodus).
  final bigFileLimitMb = PlainStow(
    'bigFileLimitMb',
    50,
    volatile: !_isOnMainIsolate,
  );

  /// Ablage: vom Nutzer gewählter Ordner (Android-Ordneradresse) dieses Geräts und sein Anzeigename.
  final ablageTree = PlainStow(
    'ablageTree',
    '',
    volatile: !_isOnMainIsolate,
  );

  final ablageTreeName = PlainStow(
    'ablageTreeName',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// Ablage: lokale Sicherungsziele (SD, USB, Ordner), als JSON-Liste (pro Gerät).
  final ablageTargets = PlainStow('ablageTargets', '', volatile: !_isOnMainIsolate);

  /// Ablage-Abgleich mit Nextcloud (pro Gerät).
  final ablageSync = PlainStow('ablageSync', false, volatile: !_isOnMainIsolate);

  /// true = „Alles lokal vorhalten“, false = „Nur bei Bedarf laden“.
  final ablageKeepLocal = PlainStow('ablageKeepLocal', true, volatile: !_isOnMainIsolate);

  /// Beim Ablegen eines Feder-Dokuments oder einer -Tabelle zusätzlich eine Kopie als Word/Excel in die Ablage legen.
  /// Reihenfolge der Bereiche im Organizer (Namen, durch Komma getrennt).
  final organizerOrder = PlainStow('organizerOrder', 'mail,calendar,todo,contacts,calc', volatile: !_isOnMainIsolate);

  final ablageOfficeCopy = PlainStow('ablageOfficeCopy', false, volatile: !_isOnMainIsolate);

  /// Name dieses Geräts in der Ablage (erscheint in Konflikt-Kopien). Leer = automatisch.
  final ablageDevice = PlainStow('ablageDevice', '', volatile: !_isOnMainIsolate);

  /// Tage, die gelöschte Ablage-Dokumente im Papierkorb bleiben.
  final ablageTrashDays = PlainStow('ablageTrashDays', 30, volatile: !_isOnMainIsolate);

  /// Zeitpunkt (ms) und Ergebnis des letzten Abgleichs.
  final ablageLastSync = PlainStow('ablageLastSync', 0, volatile: !_isOnMainIsolate);
  /// Fehlertexte des letzten Abgleichs (eine Zeile je Fehler).
  final ablageLastErrors = PlainStow('ablageLastErrors', '', volatile: !_isOnMainIsolate);
  final ablageLastSyncText = PlainStow('ablageLastSyncText', '', volatile: !_isOnMainIsolate);

  /// Kalender: 0 = nur Termine, 1 = Termine und Aufgaben mit Datum, 2 = nur Aufgaben.
  final calendarMode = PlainStow(
    'calendarMode',
    0,
    volatile: !_isOnMainIsolate,
  );

  /// Kalender: Aufgabenlisten, die im Kalender erscheinen (leer = alle).
  final calendarTaskLists = PlainStow(
    'calendarTaskLists',
    <String>[],
    volatile: !_isOnMainIsolate,
  );

  /// Kalender: Standard-Erinnerung für neue Termine in Minuten vor Beginn (-1 = keine).
  final calendarDefaultAlarm = PlainStow(
    'calendarDefaultAlarm',
    15,
    volatile: !_isOnMainIsolate,
  );

  /// Kalender: Ansicht beim Öffnen (0 = Monat, 1 = Agenda).
  final calendarView = PlainStow(
    'calendarView',
    0,
    volatile: !_isOnMainIsolate,
  );
  /// Feder-Startseite: Widget-Layouts (JSON, je Ausrichtung und Spaltenzahl), nur lokal.
  /// Feder-Widget „Countdown“: Anlässe als JSON-Liste.
  final countdowns = PlainStow('countdowns', '', volatile: !_isOnMainIsolate);

  /// Feder-Widget „Kurse“: beobachtete Wertpapiere als JSON-Liste.
  final quotes = PlainStow('quotes', '', volatile: !_isOnMainIsolate);

  final dashLayouts = PlainStow(
    'dashLayouts',
    '',
    volatile: !_isOnMainIsolate,
  );
  /// Vom System vergebene Widget-IDs für Widgets anderer Apps (JSON-Liste), nur lokal; für das Aufräumen.
  final hostWidgetIds = PlainStow('hostWidgetIds', '', volatile: !_isOnMainIsolate);
  final dashCache = PlainStow(
    'dashCache',
    '',
    volatile: !_isOnMainIsolate,
  );
  final recentFiles = PlainStow(
    'recentFiles',
    <String>[],
    volatile: !_isOnMainIsolate,
  );

  /// File paths that have been deleted locally
  final fileSyncAlreadyDeleted = PlainStow(
    'fileSyncAlreadyDeleted',
    <String>{},
    volatile: !_isOnMainIsolate,
  );

  /// Feder: Pfade, die lokal gelöscht/verschoben wurden und deren Löschung
  /// noch nicht auf dem Server angekommen ist. Solange sie hier stehen, wird
  /// die alte Server-Datei nicht zurückgeladen.
  final fileSyncPendingDeletes = PlainStow(
    'fileSyncPendingDeletes',
    <String>{},
    volatile: !_isOnMainIsolate,
  );

  /// Feder: JSON-Zuordnung Pfad -> Zeitstempel (ms) der Version, die zuletzt
  /// mit dem Server abgeglichen war. Dient der Erkennung von Konflikten.
  final fileSyncKnownMtimes = PlainStow(
    'fileSyncKnownMtimes',
    '',
    volatile: !_isOnMainIsolate,
  );

  /// File paths that are known to be corrupted on Nextcloud
  final fileSyncCorruptFiles = PlainStow(
    'fileSyncCorruptFiles',
    <String>{},
    volatile: !_isOnMainIsolate,
  );

  /// Set when we want to resync everything.
  /// Files on the server older than this date will be
  /// reuploaded with the local version.
  /// By default, we resync everything uploaded before v0.18.4, since uploads before then resulted in 0B files.
  final fileSyncResyncEverythingDate = PlainStow(
    'fileSyncResyncEverythingDate',
    DateTime.parse('2023-12-10T10:06:31.000Z'),
    codec: const DateTimeCodec(),
    volatile: !_isOnMainIsolate,
  );

  /// Feder: Zeitpunkt der letzten Dateiübertragung (Hoch- oder Herunterladen).
  /// 1970 = noch keine.
  final lastSyncAt = PlainStow(
    'lastSyncAt',
    DateTime.fromMillisecondsSinceEpoch(0),
    codec: const DateTimeCodec(),
    volatile: !_isOnMainIsolate,
  );

  /// The last storage quota that was fetched from Nextcloud
  final lastStorageQuota = PlainStow<Quota?>(
    'lastStorageQuota',
    null,
    codec: const QuotaCodec(),
    volatile: !_isOnMainIsolate,
  );

  final shouldCheckForUpdates = PlainStow(
    'shouldCheckForUpdates',
    FlavorConfig.shouldCheckForUpdatesByDefault && !Platform.isLinux,
    volatile: !_isOnMainIsolate,
  );
  final shouldAlwaysAlertForUpdates = PlainStow(
    'shouldAlwaysAlertForUpdates',
    kDebugMode ? true : false,
    volatile: !_isOnMainIsolate,
  );

  final locale = PlainStow('locale', '', volatile: !_isOnMainIsolate);

  final sentryConsent = PlainStow(
    'sentryConsent',
    SentryConsent.unknown,
    codec: SentryConsent.codec,
    volatile: !_isOnMainIsolate,
  );

  @pragma('vm:platform-const')
  static final isDesktop =
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;
}

/// An [Stow] that transforms the value of another [Stow].
class TransformedStow<T_in, T_out> extends Stow<dynamic, T_out, dynamic> {
  final Stow<dynamic, T_in, dynamic> parent;
  final T_out Function(T_in) transform;
  final T_in Function(T_out) reverseTransform;

  @override
  T_out get value => transform(parent.value);

  @override
  set value(T_out value) => parent.value = reverseTransform(value);

  new(this.parent, this.transform, this.reverseTransform)
    : super(parent.key, transform(parent.defaultValue), volatile: true) {
    parent.addListener(notifyListeners);
  }

  @override
  Future<dynamic> protectedRead() async => null;

  @override
  Future<void> protectedWrite(dynamic value) async {}

  @override
  String toString() {
    return 'TransformedPref<$T_in, $T_out>(from ${parent.key}, $value)';
  }

  @override
  void dispose() {
    parent.removeListener(notifyListeners);
    super.dispose();
  }
}
