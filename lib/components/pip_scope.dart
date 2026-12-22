import 'package:material_ui/material_ui.dart';

/// Feder: Damit Seiten merken, dass sie in einem schwebenden Fenster laufen.
class PipScope extends InheritedWidget {
  const PipScope({super.key, required this.setLarge, required this.minimize, required super.child});

  /// Fenster vorübergehend bildschirmfüllend (zum Schreiben) und wieder zurück.
  final void Function(bool large) setLarge;

  /// Zur Blase verkleinern, damit man sieht, was dahinter liegt.
  final VoidCallback minimize;

  static PipScope? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<PipScope>();

  @override
  bool updateShouldNotify(PipScope oldWidget) => false;
}
