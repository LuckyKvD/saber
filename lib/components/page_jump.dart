import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Sprung zu einer Seitenzahl in einer Notiz.
abstract final class PageJump {
  /// Eingabe (1-basiert) in einen Seitenindex (0-basiert) umrechnen.
  /// Zahlen außerhalb werden auf 1 bis [total] begrenzt. `null` bei leerer oder ungültiger Eingabe.
  static int? parse(String text, int total) {
    if (total < 1) return null;
    final n = int.tryParse(text.trim());
    if (n == null) return null;
    return n.clamp(1, total) - 1;
  }
}

/// Fragt nach einer Seitenzahl. Gibt den Seitenindex (0-basiert) zurück, `null` bei Abbruch.
Future<int?> askPageJump(BuildContext context, {required int total, required int current}) {
  final controller = TextEditingController(text: '${current + 1}');
  controller.selection = TextSelection(baseOffset: 0, extentOffset: controller.text.length);
  return showDialog<int>(useRootNavigator: false, 
    context: context,
    builder: (c) {
      void submit() => Navigator.pop(c, PageJump.parse(controller.text, total));
      return AlertDialog(
        title: const Text('Zu Seite springen'),
        content: TextField(contextMenuBuilder: federContextMenu, 
          key: const Key('page-jump-field'),
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Seite (1 bis $total)'),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
          FilledButton(key: const Key('page-jump-ok'), onPressed: submit, child: const Text('Springen')),
        ],
      );
    },
  );
}
