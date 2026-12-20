import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/launcher/favorites.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/mail/mail_badge.dart';
import 'package:saber/data/news/news_badge.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/home.dart';

// workaround to assign strings as enum values
abstract class RoutePaths {
  static const home = '$prefixOfHome/:subpage';
  static const edit = '/edit';
  static const login = '/login';
  static const logs = '/logs';
  static const search = '/search';
  static const split = '/split';
  static const doc = '/doc';
  static const sheet = '/sheet';
  static const pdfRead = '/pdfread';
  static const calc = '/calc';
  static const pdfSplit = '/pdfsplit';

  /// Feder-Kino (Filme und Serien aus einem lokalen Ordner dieses Geräts).
  static const kino = '/kino';

  /// Feder: zwei PDFs nebeneinander (Schlüssel der Lesestube).
  static String pdfSplitKeys(String left, String right) =>
      '$pdfSplit?left=${Uri.encodeQueryComponent(left)}'
      '&right=${Uri.encodeQueryComponent(right)}';

  /// Feder: Textdokument öffnen (Pfad ohne Endung).
  static String docPath(String path) =>
      '$doc?path=${Uri.encodeQueryComponent(path)}';

  /// Feder: Tabelle öffnen (Pfad ohne Endung).
  static String sheetPath(String path) =>
      '$sheet?path=${Uri.encodeQueryComponent(path)}';

  /// Feder: zwei Notizen nebeneinander.
  static String splitPaths(String left, String right) =>
      '$split?left=${Uri.encodeQueryComponent(left)}'
      '&right=${Uri.encodeQueryComponent(right)}';

  /// Feder: Suche nur in einer Notiz oder einem Ordner.
  static String searchIn(String scope) =>
      '$search?scope=${Uri.encodeQueryComponent(scope)}';

  static const prefixOfHome = '/home';

  static String editFilePath(String filePath) {
    return '$edit?path=${Uri.encodeQueryComponent(filePath)}';
  }

  /// Feder: Notiz öffnen und direkt zu Seite [pageIndex] (ab 0) springen.
  static String editFilePathPage(String filePath, int pageIndex) {
    return '$edit'
        '?path=${Uri.encodeQueryComponent(filePath)}'
        '&page=$pageIndex';
  }

  /// Feder: Notiz öffnen, Seite [page] (ab 0) und darauf zur Höhe [y] (Seitenmaße) scrollen.
  static String editFilePathAt(String filePath, {int? page, double? y}) {
    return '$edit'
        '?path=${Uri.encodeQueryComponent(filePath)}'
        '${page == null ? '' : '&page=$page'}'
        '${y == null ? '' : '&y=${y.toStringAsFixed(1)}'}';
  }

  static String editImportPdf(String filePath, String pdfPath) {
    return '$edit'
        '?path=${Uri.encodeQueryComponent(filePath)}'
        '&pdfPath=${Uri.encodeQueryComponent(pdfPath)}';
  }
}

abstract class HomeRoutes {
  static String browseFilePath(String? filePath) {
    var path = routes[1].path;
    if (filePath != '/' && filePath != '' && filePath != null) {
      path += '?path=${Uri.encodeQueryComponent(filePath)}';
    }
    return path;
  }

  static final PathFunction _homeFunction = pathToFunction(RoutePaths.home);

  static List<HomeRoute> get routes => <HomeRoute>[
    HomeRoute._(
      _homeFunction({'subpage': HomePage.dashboardSubpage}),
      destination: const NavigationDestination(
        label: 'Start',
        icon: AdaptiveIcon(
          icon: Icons.dashboard,
          cupertinoIcon: CupertinoIcons.square_grid_2x2_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.browseSubpage}),
      destination: const NavigationDestination(
        label: 'Notizen',
        icon: AdaptiveIcon(
          icon: Icons.edit_note,
          cupertinoIcon: CupertinoIcons.square_pencil_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.diarySubpage}),
      destination: const NavigationDestination(
        label: 'Tagebuch',
        icon: AdaptiveIcon(
          icon: Icons.auto_stories,
          cupertinoIcon: CupertinoIcons.book_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.documentsSubpage}),
      destination: const NavigationDestination(
        label: 'Dokumente',
        icon: AdaptiveIcon(
          icon: Icons.description,
          cupertinoIcon: CupertinoIcons.doc_text_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.sheetsSubpage}),
      destination: const NavigationDestination(
        label: 'Tabellen',
        icon: AdaptiveIcon(
          icon: Icons.table_chart,
          cupertinoIcon: CupertinoIcons.table,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.ablageSubpage}),
      destination: const NavigationDestination(
        label: 'Ablage',
        icon: AdaptiveIcon(
          icon: Icons.folder_copy,
          cupertinoIcon: CupertinoIcons.folder_fill,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.calendarSubpage}),
      destination: const NavigationDestination(
        label: 'Organizer',
        icon: _UnreadBadge(
          mail: true,
          child: AdaptiveIcon(
            icon: Icons.event_note,
            cupertinoIcon: CupertinoIcons.calendar,
          ),
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.remindersSubpage}),
      destination: const NavigationDestination(
        label: 'Erinnerungen',
        icon: _HintBadge(
          child: AdaptiveIcon(
            icon: Icons.notifications_active,
            cupertinoIcon: CupertinoIcons.bell_fill,
          ),
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.pdfSubpage}),
      destination: const NavigationDestination(
        label: 'Lesestube',
        icon: _UnreadBadge(
          child: AdaptiveIcon(
            icon: Icons.menu_book,
            cupertinoIcon: CupertinoIcons.book,
          ),
        ),
      ),
    ),
    if (KinoLibrary.instance.rootUri != null)
      HomeRoute._(
        _homeFunction({'subpage': HomePage.kinoSubpage}),
        destination: const NavigationDestination(
          label: 'Kino',
          icon: AdaptiveIcon(
            icon: Icons.movie,
            cupertinoIcon: CupertinoIcons.film,
          ),
        ),
      ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.calcSubpage}),
      destination: const NavigationDestination(
        label: 'Rechner',
        icon: AdaptiveIcon(
          icon: Icons.calculate,
          cupertinoIcon: CupertinoIcons.plus_slash_minus,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.gamesSubpage}),
      destination: const NavigationDestination(
        label: 'Spiele',
        icon: AdaptiveIcon(
          icon: Icons.sports_esports,
          cupertinoIcon: CupertinoIcons.game_controller,
        ),
      ),
    ),
    HomeRoute._(
      _homeFunction({'subpage': HomePage.settingsSubpage}),
      destination: NavigationDestination(
        label: t.home.tabs.settings,
        icon: const AdaptiveIcon(
          icon: Icons.settings,
          cupertinoIcon: CupertinoIcons.settings_solid,
        ),
      ),
    ),
  ];
}

/// Rote Zahl der ungelesenen Nachrichten am Symbol der Lesestube (Nextcloud News).
/// Roter Punkt, sobald irgendeine andere App offene Hinweise hat (Messenger usw., siehe Launcher).
class _HintBadge extends StatelessWidget {
  const _HintBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<String, int>>(
    valueListenable: LauncherApi.badges,
    builder: (context, m, _) => Badge(
      key: const Key('nav-hint-badge'),
      isLabelVisible: LauncherFavorites.total(m) > 0,
      backgroundColor: Colors.red,
      child: child,
    ),
  );
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.child, this.mail = false});

  final Widget child;

  /// Zähler der ungelesenen E-Mails statt der News.
  final bool mail;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: mail ? MailBadge.unread : NewsBadge.unread,
    builder: (context, n, _) => Badge(
      key: Key(mail ? 'nav-mail-badge' : 'nav-news-badge'),
      isLabelVisible: n != null && n > 0,
      label: Text(n != null && n > 99 ? '99+' : '$n'),
      backgroundColor: Colors.red,
      textColor: Colors.white,
      child: child,
    ),
  );
}

class const HomeRoute._(
  final String path, {
  required final NavigationDestination destination,
});
