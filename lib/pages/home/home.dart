import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/components/home/sentry_consent_dialog.dart';
import 'package:saber/components/navbar/office_tabs.dart';
import 'package:saber/data/news/news_badge.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/pages/kino/kino_page.dart';
import 'package:saber/pages/ablage_browser_page.dart';
import 'package:saber/pages/calc/calc_page.dart';
import 'package:saber/pages/games/games_page.dart';
import 'package:saber/pages/organizer/organizer_page.dart';
import 'package:saber/pages/calendar/note_reminders_page.dart';
import 'package:saber/pages/home/browse.dart';
import 'package:saber/pages/home/dashboard.dart';
import 'package:saber/pages/home/diary.dart';
import 'package:saber/pages/home/documents.dart';
import 'package:saber/pages/home/settings.dart';
import 'package:saber/pages/home/sheets.dart';
import 'package:saber/pages/pdf_library/pdf_library_page.dart';

class HomePage extends StatefulWidget {
  const new({super.key, required this.subpage, required this.path});

  final String subpage;
  final String? path;

  @override
  State<HomePage> createState() => _HomePageState();

  static const dashboardSubpage = 'start';
  static const recentSubpage = 'recent';
  static const browseSubpage = 'browse';
  static const diarySubpage = 'diary';
  static const documentsSubpage = 'documents';
  static const sheetsSubpage = 'sheets';
  static const ablageSubpage = 'ablage';
  static const calendarSubpage = 'calendar';
  static const remindersSubpage = 'reminders';
  static const pdfSubpage = 'pdf';
  static const kinoSubpage = 'kino';
  static const calcSubpage = 'calc';
  static const gamesSubpage = 'games';
  static const settingsSubpage = 'settings';

  /// Reihenfolge wie die Navigationsleiste ([HomeRoutes.routes]). Das Kino steht nur
  /// auf Geräten darin, auf denen ein Filmordner gewählt ist.
  static List<String> get subpages => [
    dashboardSubpage,
    browseSubpage,
    diarySubpage,
    documentsSubpage,
    sheetsSubpage,
    ablageSubpage,
    calendarSubpage,
    remindersSubpage,
    pdfSubpage,
    if (KinoLibrary.instance.rootUri != null) kinoSubpage,
    calcSubpage,
    gamesSubpage,
    settingsSubpage,
  ];
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    DynamicMaterialApp.addFullscreenListener(_setState);
    super.initState();
    // Kino-Eintrag der Leiste hängt am gewählten Filmordner dieses Geräts.
    KinoLibrary.instance.addListener(_setState);
    KinoLibrary.instance.load().then((_) => _setState());
    // Zahl der ungelesenen News für das Symbol in der Leiste (erst Zwischenspeicher, dann Server).
    unawaited(NewsBadge.refresh());
    // Knopfleiste am rechten Rand über der ganzen App.
    WidgetsBinding.instance.addPostFrameCallback((_) => FederDock.install());
    _showDialogs();
  }

  void _showDialogs() async {
    await null; // initState must be completed before using context
    if (!mounted) return;
    UpdateManager.showUpdateDialog(context);
    SentryConsentDialog.showIfNeeded(context);
  }

  void _setState() {
    if (mounted) setState(() {});
  }

  Widget get body {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: KeyedSubtree(
        key: ValueKey(widget.subpage),
        child: switch (widget.subpage) {
          HomePage.dashboardSubpage => const DashboardPage(),
          HomePage.browseSubpage ||
          HomePage.recentSubpage => BrowsePage(path: widget.path),
          HomePage.diarySubpage => const DiaryPage(),
          HomePage.documentsSubpage => const OfficeTabs(current: 'Dokumente', child: DocumentsPage()),
          HomePage.sheetsSubpage => const OfficeTabs(current: 'Tabellen', child: SheetsPage()),
          HomePage.ablageSubpage => const OfficeTabs(current: 'Ablage', child: AblageBrowserPage()),
          HomePage.calendarSubpage => const OrganizerPage(),
          HomePage.remindersSubpage => const NoteRemindersPage(),
          HomePage.pdfSubpage => const PdfLibraryPage(),
          HomePage.kinoSubpage => const KinoPage(),
          HomePage.calcSubpage => const OfficeTabs(current: 'Rechner', child: CalcPage()),
          HomePage.gamesSubpage => const GamesPage(),
          HomePage.settingsSubpage => const SettingsPage(),
          _ => BrowsePage(path: widget.path),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveNavbar(
      selectedIndex: widget.subpage == HomePage.recentSubpage
          ? 1
          : HomePage.subpages.indexOf(widget.subpage),
      body: body,
    );
  }

  @override
  void dispose() {
    DynamicMaterialApp.removeFullscreenListener(_setState);
    KinoLibrary.instance.removeListener(_setState);

    super.dispose();
  }
}
