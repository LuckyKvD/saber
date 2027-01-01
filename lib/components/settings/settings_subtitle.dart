import 'package:material_ui/material_ui.dart';

class SettingsSubtitle extends StatelessWidget {
  const new({super.key, required this.subtitle, this.icon});

  final String subtitle;

  /// Symbol des Menüpunkts, unter dem dieser Abschnitt steht.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Padding(
      padding: const .only(top: 32, left: 16, right: 16, bottom: 0),
      child: Text(
        subtitle,
        style: TextStyle(color: colorScheme.primary, fontWeight: .w500),
      ),
    );
  }
}
