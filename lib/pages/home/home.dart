import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/home/sentry_consent_dialog.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/components/settings/update_manager.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/pages/calc/calc_page.dart';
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
  static const pdfSubpage = 'pdf';
  static const calcSubpage = 'calc';
  static const settingsSubpage = 'settings';
  static const List<String> subpages = [
    dashboardSubpage,
    browseSubpage,
    diarySubpage,
    documentsSubpage,
    sheetsSubpage,
    pdfSubpage,
    calcSubpage,
    settingsSubpage,
  ];
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    DynamicMaterialApp.addFullscreenListener(_setState);
    super.initState();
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
          HomePage.documentsSubpage => const DocumentsPage(),
          HomePage.sheetsSubpage => const SheetsPage(),
          HomePage.pdfSubpage => const PdfLibraryPage(),
          HomePage.calcSubpage => const CalcPage(),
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

    super.dispose();
  }
}
