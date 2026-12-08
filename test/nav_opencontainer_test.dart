import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/mail/mail_folder_panel.dart';

class _R extends ModalRoute<void> {
  _R(String name) : super(settings: RouteSettings(name: name));
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  bool get opaque => true;
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Widget buildPage(BuildContext c, Animation<double> a, Animation<double> s) => const SizedBox();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('OpenContainer-Notizroute zaehlt als oberste Seite und hat keine eigene Leiste', () {
    final o = NavTopObserver();
    final home = PageRouteBuilder<void>(
      settings: const RouteSettings(name: RoutePaths.home),
      pageBuilder: (_, __, ___) => const SizedBox(),
    );
    final note = _R(RoutePaths.editFilePath('/a/b.sbe'));
    o.didPush(home, null);
    expect(isOwnNavPage(o.topPage!), isTrue);
    o.didPush(note, home);
    expect(o.topPage, same(note));
    expect(isOwnNavPage(o.topPage!), isFalse);
    o.didPop(note, home);
    expect(o.topPage, same(home));
  });

  test('Ordnerpanel: Schrift hat immer Kontrast zum Hintergrund', () {
    expect(mailPanelFg(const Color(0xFFFFFFFF)).computeLuminance() < 0.2, isTrue);
    expect(mailPanelFg(const Color(0xFFF3EDF7)).computeLuminance() < 0.2, isTrue);
    expect(mailPanelFg(const Color(0xFF232323)).computeLuminance() > 0.8, isTrue);
  });
}
