import 'package:material_ui/material_ui.dart';

/// Roter Punkt mit Zahl (ab 100 „99+“) oben rechts auf einem App-Symbol.
class AppBadgeCount extends StatelessWidget {
  const AppBadgeCount({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(9)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600, height: 1.1)),
    );
  }
}
